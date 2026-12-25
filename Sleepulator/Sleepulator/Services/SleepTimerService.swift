import Foundation
import UIKit
import Combine
import AVFoundation
import UserNotifications
import os
#if canImport(ActivityKit)
import ActivityKit
#endif

/// A redundant, out-of-process backstop for the sleep timer's terminal stop. The in-process
/// fade + stop (GCD timer + RMS/AVPlayer keep-alive) is the primary path; this only exists so
/// that if iOS suspends the app *through* the deadline, there is still (a) a user-visible signal
/// in Notification Center, and (b) a launch hook that lets `reconcileIfExpired` stop audio the
/// instant the app is foregrounded again. Injected so it can be spied in unit tests.
protocol SleepTimerBackstopScheduling {
    /// Schedule the backstop to fire `seconds` from now, replacing any previously scheduled one.
    func schedule(after seconds: TimeInterval)
    /// Remove any pending/delivered backstop (the in-process stop fired, or the timer was cancelled).
    func cancel()
}

/// Default backstop: a single local notification. Uses *provisional* authorization, which is
/// granted silently (no permission prompt) and delivers quietly to Notification Center — a net
/// that never nags a user whose timer ended normally (we cancel it on the in-process fire).
final class NotificationBackstopScheduler: SleepTimerBackstopScheduling {
    static let identifier = "app.sleepulator.sleeptimer.backstop"
    private var requestedAuth = false

    // Explicitly nonisolated: the implicit MainActor-isolated deinit aborts on iOS 18.4–26.3
    // runtimes (CLAUDE.md, "Isolated deinits"). Only releases stored properties.
    nonisolated deinit {}

    func schedule(after seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let center = UNUserNotificationCenter.current()
        requestProvisionalAuthIfNeeded(center)

        let content = UNMutableNotificationContent()
        content.title = "Sleep timer finished"
        content.body = "Sleepulator stopped playback."
        content.sound = nil   // quiet — the point is to stop sound, not make more

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let req = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.add(req)
    }

    func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    private func requestProvisionalAuthIfNeeded(_ center: UNUserNotificationCenter) {
        guard !requestedAuth else { return }
        requestedAuth = true
        center.requestAuthorization(options: [.alert, .provisional]) { _, _ in }
    }
}

/// The night on an untimed ("All night") Sleep session, the default. It used to get none of the
/// night design: no timer meant `nightProgress` stayed 0, so the scenes never darkened or
/// stilled, and comets and meteors fired at bedtime strength until auto-lock. Now the night
/// settles on the clock, reaching the same dark, still end state a timer reaches at its fade.
/// Pure, so the rules are unit-tested.
enum UntimedNight {
    /// How long an untimed night takes to settle fully.
    static let settle: TimeInterval = 45 * 60
    /// A pause shorter than this (headphones out, a call, a podcast between episodes) keeps the
    /// night it had: resuming at 2am must not light the scenes back up to bedtime.
    static let resumeWindow: TimeInterval = 30 * 60

    /// Where a session starting now begins its night: the night already under way if the sound
    /// stopped less than `resumeWindow` ago (or never stopped), else a new night from now.
    static func start(previous: Date?, stoppedAt: Date?, now: Date) -> Date {
        guard let previous else { return now }
        guard let stoppedAt else { return previous }
        return now.timeIntervalSince(stoppedAt) < resumeWindow ? previous : now
    }

    /// 0 → 1 across `settle` from the night's start. Back to 0 once the sound has been off for
    /// longer than `resumeWindow`: that night is over, and the next evening opens at bedtime.
    static func progress(start: Date?, stoppedAt: Date?, now: Date) -> Double {
        guard let start else { return 0 }
        if let stoppedAt, now.timeIntervalSince(stoppedAt) >= resumeWindow { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / settle))
    }
}

/// What the sleep timer's lock-screen card needs at a moment the app looks: the foreground, the
/// background, or the sound stopping. Pure, so the rules are unit-tested.
///
/// Only a running app can end a card, and a silent app in the background is suspended within
/// seconds. On 2026-12-01 the AirPods went at 02:59 with a timer due at 03:28; the app slept from
/// then, and its card stayed on the lock screen until 07:15, when the app next ran. So a card
/// whose app may sleep through the timer's end is handed to the system: ended, to be removed at
/// that end (`ActivityUIDismissalPolicy.after`). Ended, it can't change any more: no "+15m", and
/// no tail line if the sound comes back and runs into one. Back in the foreground with the timer
/// still running, a fresh card goes up (which also gives one to a timer started from the lock
/// screen, where iOS refuses a new card).
enum SleepTimerCardRule {
    enum Step: Equatable {
        case keep
        /// Put up a fresh card, ending any other first.
        case putUp
        /// End this run's card, to be removed at the timer's end.
        case handOff
        /// No timer runs, yet cards are listed: end them.
        case clearLeftovers
    }

    /// - Parameters:
    ///   - timerRunning: a timer runs and hasn't stopped yet.
    ///   - cardUp: this run holds a card it can still update.
    ///   - leftovers: the system lists a card that isn't this run's and that it hasn't ended.
    ///   - playing: any sound plays (a playing app isn't suspended, and its timer stops on time).
    ///   - appActive: the app is in the foreground, where iOS lets it put up a card.
    static func step(timerRunning: Bool, cardUp: Bool, leftovers: Bool, playing: Bool,
                     appActive: Bool) -> Step {
        guard timerRunning else { return appActive && leftovers ? .clearLeftovers : .keep }
        if appActive { return cardUp ? .keep : .putUp }
        return cardUp && !playing ? .handOff : .keep
    }
}

/// Terminal-stop guarantee, layered (know the boundary before "fixing" any one layer):
/// 1. GCD wall-clock timer (1 Hz) — primary, but iOS may curtail it when backgrounded.
/// 2. `backgroundTick()` — driven ~20×/s off the limiter RMS tap / AVPlayer observer; as long
///    as audio is actually playing the app isn't suspended, so this is what really carries the
///    fade + stop through a locked night.
/// 3. `reconcileIfExpired()` on foreground — catches a deadline that passed while suspended.
///    A tick that finds one `overdueAfter` late, or an interruption's end, stops the same way:
///    reconciled, ended at the deadline. A person's Play closes it without a stop, and plays.
/// 4. `NotificationBackstopScheduler` — out-of-process, quiet notification; last resort.
/// The unguarded case: iOS suspends the app *with audio somehow still owed a stop* and the user
/// never foregrounds it. That requires the audio path to already be dead (no tap ticks), so
/// there is nothing left to stop — accepted. Verify on device per TESTING.md §3C.

final class SleepTimerService: ObservableObject {
    /// What kind of timer is running. `.endOfEpisode` is driven by the podcast playback clock
    /// (via `externalTick`) rather than the wall-clock GCD timer, so it tracks pauses/seeks/speed.
    enum TimerKind { case none, duration, endOfEpisode }
    @Published private(set) var kind: TimerKind = .none
    /// True while the active timer follows the current episode rather than a fixed duration.
    var isEndOfEpisode: Bool { kind == .endOfEpisode }

    @Published var timerRemaining: TimeInterval = 0
    /// The timer's original length — denominator for `nightProgress` so the moon knows
    /// how far through the night it should be. 0 when no timer is running.
    @Published var timerTotal: TimeInterval = 0

    /// 0 at bedtime and in Focus, →1 as the night settles. With a timer it runs across the timer
    /// (from wherever the night stood when it began); on an untimed ("All night") Sleep night it
    /// runs on the clock (`UntimedNight`). It holds where the night stood through a pause or after
    /// the timer's stop, and returns to 0 once the sound has been off for `resumeWindow`.
    /// Visual only: it darkens, stills and quiets the scenes and calms the orb. The audio fade
    /// has its own path (`updateFadeMultFn`), so an untimed night never fades the sound.
    var nightProgress: Double {
        if timerTotal > 0 {
            let f = min(1, max(0, 1 - timerRemaining / timerTotal))
            return timedBase + (1 - timedBase) * f
        }
        return UntimedNight.progress(start: untimedStart, stoppedAt: untimedStoppedAt, now: now())
    }

    /// Where the night already stood when the running timer began: an untimed night 40 minutes
    /// in, or a timer restarted mid-night. The timer settles the rest of the way from there.
    /// Starting a timer at 2am used to snap the scenes back to bedtime: the orb breathing again,
    /// meteors returning.
    private var timedBase: Double = 0

    // MARK: The untimed night
    /// When the current Sleep night's sound started, and when it last stopped (nil while playing).
    /// AudioEngine reports the session's edges; a short pause keeps the night (`UntimedNight`).
    private(set) var untimedStart: Date?
    private(set) var untimedStoppedAt: Date?
    /// The clock, injectable for tests.
    var now: () -> Date = Date.init

    /// A Sleep session started playing from rest.
    func noteSleepSessionStarted() {
        untimedStart = UntimedNight.start(previous: untimedStart, stoppedAt: untimedStoppedAt, now: now())
        untimedStoppedAt = nil
    }

    /// The Sleep session's sound stopped (a pause, a call, the timer's stop).
    func noteSleepSessionStopped() {
        if untimedStart != nil, untimedStoppedAt == nil { untimedStoppedAt = now() }
    }

    /// Leaving Sleep ends the night outright.
    func endUntimedNight() {
        untimedStart = nil
        untimedStoppedAt = nil
    }

    /// The night's timer reached its natural end at `at`: record it as the night's stop, so the
    /// settled night (which `cancelTimer`'s carry leaves at 1) lasts `UntimedNight.resumeWindow`
    /// from the real end and then is over. A stop over silence has no session edge to record it,
    /// and the settled night never expired. Keeps an earlier stop (the sound already paused): a
    /// deadline reconciled the next morning must not revive last night. Only over a Sleep night.
    private func recordNightEnd(at: Date) {
        guard untimedStart != nil else { return }
        untimedStoppedAt = min(untimedStoppedAt ?? at, at)
    }

    /// The terminal stop, once per timer: record the night's end, stop everything, clear the
    /// timer (whose cancel holds the night settled). One place for the four paths (the duration
    /// fade, the episode's end, a deadline passed while suspended, found on the foreground or by
    /// the first tick after a Play), so none can miss a step.
    /// `endedAt` is when the night really ended, if earlier than now.
    /// `stopping` is false only for a Play that found the timer already over
    /// (`endOverdueTimerBeforePlay`): nothing sounds yet, and a stop would undo that Play.
    private func fireTerminalStop(_ reason: String, endedAt: Date? = nil, reconciled: Bool = false,
                                  stopping: Bool = true) {
        if timerRemaining != 0 { timerRemaining = 0 }
        didFire = true
        Log.timer.notice("terminal stop: \(reason, privacy: .public)")
        let end = endedAt ?? now()
        recordNightEnd(at: end)
        // Before stopAllFn: stopping everything reports a pause on the session edge, and the
        // night journal must hear "ended by the timer" first, or it closes the night as a pause.
        onTerminalStop?(kind == .endOfEpisode, reconciled, end)
        if stopping { stopAllFn?() }
        cancelTimer()
        ranOutAt = end   // after cancelTimer, which forgets it
    }

    // MARK: 15 more minutes (docs/designs/GLANCE-MORE-TIME-AND-VOLUME.md)
    /// When the night's last timer ran out, until a person cancels, stops or picks a length, or a
    /// session starts. A Play later that night gets 15 minutes (`SessionGuards.givesMoreMinutes`).
    /// Kept across a relaunch: silent after the stop, the app is suspended and iOS may end it
    /// before that Play. Rarely changes, so publishing it is cheap.
    @Published private(set) var ranOutAt: Date? {
        didSet {
            guard ranOutAt != oldValue else { return }
            if let ranOutAt { defaults?.set(ranOutAt, forKey: Self.ranOutKey) } else { defaults?.removeObject(forKey: Self.ranOutKey) }
        }
    }
    /// This phone's memory of tonight, so not in `Backup.kinds`.
    static let ranOutKey = "sleepTimerRanOutAt"
    private let defaults: UserDefaults?

    /// Nothing is stored in a test host or a UI-test run: one test's stop must not shorten another's
    /// Play. A test of the storing passes its own suite.
    init(defaults: UserDefaults? = AppInfo.isUnitTestHost || AppInfo.isUITestRun ? nil : .standard) {
        self.defaults = defaults
        ranOutAt = defaults?.object(forKey: Self.ranOutKey) as? Date
    }

    /// Whether a Play now gets 15 more minutes.
    var givesMoreMinutes: Bool { SessionGuards.givesMoreMinutes(timerRanOutAt: ranOutAt, now: now()) }

    /// What a Play from rest will time: `ring`, or 15 minutes once the night's timer has run out.
    /// Whatever names the length at rest (Home's line, the Ends row) reads it through this.
    func lengthOnPlay(ring: Double) -> Double { givesMoreMinutes ? Double(SessionGuards.moreMinutes) : ring }

    /// The next Play goes by the ring: a person just picked a length, or a session took this one.
    func forgetRunOut() {
        ranOutAt = nil
        // Quiet for a Play that got no 15-minute timer (its load failed, then a length was picked).
        if kind == .none, rise != nil {
            rise = nil
            setFades(podcast: 1, bed: 1)
        }
    }

    /// A person pressed Play. If the timer's deadline passed while the sound was paused (earbuds
    /// out, the app asleep), close that timer first, ended at its deadline, without stopping
    /// anything: left running, its first tick stopped the sound a moment after the Play. Never
    /// called for sound that comes back by itself (a call's end, Auto-Play). True if it closed one:
    /// the owner must then see that the Play gets a timer (`AudioEngine.endOverdueTimerBeforePlay`).
    func endOverdueTimerBeforePlay() -> Bool {
        guard let ended = overdueSince else { return false }
        fireTerminalStop("duration timer already over at Play", endedAt: ended, reconciled: true, stopping: false)
        return true
    }

    /// A person started the podcast in the ambient tail: end the tail (the fade goes back to full)
    /// and remember that the night's timer ran out, when the podcast stopped. True if it ended one:
    /// the owner must then see that the Play gets a timer (`AudioEngine.readyForPodcastPlay`).
    func endTailBeforePlay() -> Bool {
        guard inTail, let end = sleepTimerEnd else { return false }
        let ended = now().addingTimeInterval(end.timeIntervalSince(Date()) - tailDuration)
        cancelTimer()
        ranOutAt = ended   // after cancelTimer, which forgets it
        return true
    }

    /// The deadline of a duration timer that has passed unstopped, on the scenes' clock (which
    /// tests inject), or nil.
    private var overdueSince: Date? {
        guard kind == .duration, !didFire, let end = sleepTimerEnd, Date() >= end else { return nil }
        return now().addingTimeInterval(-Date().timeIntervalSince(end))
    }

    private var sleepTimer: DispatchSourceTimer?
    /// When the running timer ends, on the wall clock. Readable so tests can tick against the
    /// deadline the timer stored, not one taken after `startSleepTimer` returns (its Live Activity
    /// request can take seconds in a test host).
    private(set) var sleepTimerEnd: Date?
    // tick() runs from the GCD timer AND from backgroundTick() (RMS tap + AVPlayer observer),
    // so several threads can hit expiry at once. This guards the terminal stop to fire exactly
    // once. Checked/set only on the main queue, so no extra locking is needed.
    private var didFire = false

    
    #if canImport(ActivityKit)
    /// The lock-screen cards (Live Activities). Injected so a test can see which cards a start or
    /// a stop ends.
    var cards: SleepTimerCardHosting = LiveSleepTimerCards()
    /// This run's card while it can still be updated. Nil when none went up (Live Activities off,
    /// or a timer started with the app in the background: "Target is not foreground").
    private(set) var cardId: String?
    /// Cards this run has already ended, so a second look in the same moment (the list is only
    /// updated once ActivityKit has the end) doesn't end them again.
    private var cardsEnded: Set<String> = []
    #endif
    /// Whether any sound plays now (the owner's state). Read when the card is looked at.
    var isPlayingFn: () -> Bool = { false }
    /// Whether the app is in the foreground now. Injectable for tests.
    var isAppActiveFn: () -> Bool = { UIApplication.shared.applicationState == .active }
    /// Runs a block on the next main-queue turn. Injectable, so a test runs it when it chooses.
    var nextTurn: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }

    var stopAllFn: (() -> Void)?
    /// The terminal stop, reported before `stopAllFn`: whether it ended on the episode's own clock
    /// (a stop-after-episode timer that handed off to the tail or the wall clock ends as a
    /// duration), whether it was a deadline found already passed (on the morning foreground, or by
    /// the first tick after a Play: `overdueAfter`), and when the night really ended.
    var onTerminalStop: ((_ episode: Bool, _ reconciled: Bool, _ endedAt: Date) -> Void)?
    var updateFadeMultFn: ((Double) -> Void)?
    /// The same for the bed (noise + binaural), which has a fade of its own: when a tail will follow,
    /// only the podcast fades out at the timer's end (`bedFade`).
    var updateBedFadeFn: ((Double) -> Void)?

    // MARK: Ambient tail — "keep the bed going after the podcast fades"
    /// Seconds of ambient-only playback appended after the podcast stops at expiry (0 = off).
    /// Read live from the owner so a Settings change applies to the running timer.
    var ambientTailFn: () -> TimeInterval = { 0 }
    /// True when a tail makes sense right now: a podcast is playing AND an ambient bed is on.
    var tailEligibleFn: () -> Bool = { false }
    /// Stops just the podcast at phase-1 expiry; the noise/binaural bed plays through the tail.
    var stopPodcastFn: (() -> Void)?

    /// Published (rare — flips at most twice a night) so in-app bump surfaces can hide with
    /// the Live Activity's "+15m": bumpTimer() drops the intent in-tail, and a visible button
    /// that haptics-then-does-nothing at the drowsiest moment of the night is worse than none.
    @Published private(set) var inTail = false
    /// The timer that's running won't start a tail when it ends: it's in one, or it's the 15 more
    /// minutes. The Ends page says so.
    var skipsTail: Bool { inTail || (timerRemaining > 0 && !allowsTail) }
    private var tailDuration: TimeInterval = 1
    /// The bed's level at the moment the tail began: full, unless the tail was only chosen once the
    /// bed had begun to fade. The tail holds it, then fades it over its last ten minutes — never a
    /// jump back up right as the podcast drops out (that's a wake-up).
    private var tailStartMult: Double = 1.0
    /// Last multipliers handed to `updateFadeMultFn` and `updateBedFadeFn` (the tail's start).
    private var lastFadeMult: Double = 1.0
    private var lastBedFade: Double = 1.0

    /// The bed's level while the timer's own fade is at `mult`. With a tail to follow it holds where
    /// it is: it used to fade with the podcast, so the "60 more minutes" of sounds started at 3%.
    /// Held, never raised: a tail chosen mid-fade keeps the level the bed has reached.
    private func bedFade(at mult: Double) -> Double {
        guard mult < 1 else { return 1 }
        return allowsTail && ambientTailFn() > 0 && tailEligibleFn() ? lastBedFade : mult
    }

    /// `at` is the tick's own time.
    private func setFades(podcast: Double, bed: Double, at time: Date = Date()) {
        lastFadeMult = podcast
        lastBedFade = bed
        updateFadeMultFn?(podcast * (rise?.podcastLevel(at: time) ?? 1))
        updateBedFadeFn?(bed * (rise?.bedLevel(at: time) ?? 1))
    }

    // MARK: The gentle restart
    /// A Play after the night's timer starts quietly and rises over 30 s (`AudioMath.gentleStart`):
    /// in a silent room at night the usual level, back in under half a second, was a shock. It rides
    /// on the 15-minute timer's ticks, on top of its fade. The bed and the podcast each rise from
    /// when they start: an episode can take many seconds to load.
    private struct Rise {
        var bedFrom = AudioMath.gentleStartLevel
        /// Nil while paused mid-rise: held at the quiet level until it starts again.
        var bedStart: Date? = Date()
        var podcastStart: Date?
        func bedLevel(at time: Date) -> Double {
            bedStart.map { AudioMath.gentleStart(elapsed: time.timeIntervalSince($0), from: bedFrom) } ?? bedFrom
        }
        func podcastLevel(at time: Date) -> Double {
            podcastStart.map { AudioMath.gentleStart(elapsed: time.timeIntervalSince($0)) } ?? AudioMath.gentleStartLevel
        }
    }
    private var rise: Rise?

    /// The bed's level in the timer's own fade, read before a Play ends the tail.
    var bedLevel: Double { lastBedFade }

    /// Sound is about to start from rest: if this Play gets the 15 more minutes, it starts at the
    /// quiet level from its first sample, before its timer exists (that waits for the session edge).
    /// True if it will rise. `forgetRunOut` takes it back if no such timer follows.
    @discardableResult
    func prepareGentleStart() -> Bool {
        guard kind == .none, givesMoreMinutes else { return false }
        rise = Rise()
        setFades(podcast: 1, bed: 1)
        return true
    }

    /// Paused before the rise was done: it starts over with the next Play, which would otherwise come
    /// back at full level. `everything` is false when only the podcast paused and the bed plays on.
    func risePaused(everything: Bool, at now: Date = Date()) {
        guard kind != .none, let r = rise else { return }
        if r.podcastLevel(at: now) < 1 { rise?.podcastStart = nil }
        if everything, r.bedLevel(at: now) < 1 {
            rise?.bedStart = nil
            rise?.bedFrom = AudioMath.gentleStartLevel
        }
        setFades(podcast: lastFadeMult, bed: lastBedFade, at: now)
    }

    /// The bed waits at the quiet level, paused mid-rise.
    var bedRiseWaits: Bool { kind != .none && rise != nil && rise?.bedStart == nil }

    /// Sound is back after a pause: a waiting bed rises again.
    func riseResumed() {
        if bedRiseWaits { rise?.bedStart = Date() }
    }

    /// The podcast really plays: its rise starts at the first of these, and until then it is held at
    /// the quiet level. Counted from the press, a slow stream or a rebuilt player used the rise up
    /// in silence and came in loud. A pause and Play later in the 15 minutes don't repeat it.
    func podcastIsSounding() {
        guard kind != .none, rise != nil, rise?.podcastStart == nil else { return }
        rise?.podcastStart = Date()
    }

    /// Phase 1 → 2 of the terminal stop: silence the podcast, extend the deadline by the tail,
    /// and let the ambient bed carry on at its level, fading out over the tail's last ten minutes.
    /// Runs on the main queue (callers are tick()/externalTick() main-queue blocks).
    private func beginTail() {
        inTail = true
        tailDuration = max(60, ambientTailFn())
        tailStartMult = lastBedFade
        stopPodcastFn?()
        let end = Date().addingTimeInterval(tailDuration)
        sleepTimerEnd = end
        let reached = nightProgress
        timerTotal += tailDuration
        timerRemaining = tailDuration
        // Re-base so the night carries straight on from where it stood and keeps easing down
        // across the tail: growing the total alone dropped it back by tail / (total + tail) the
        // moment the podcast stopped.
        let f = 1 - timerRemaining / timerTotal
        timedBase = f < 1 ? max(0, min(1, (reached - f) / (1 - f))) : reached
        backstop.schedule(after: tailDuration)
        updateLiveActivity()
        Log.timer.notice("ambient tail begin: podcast stopped, bed continues \(Int(self.tailDuration), privacy: .public)s")
    }

    /// Out-of-process safety net for the terminal stop (see protocol doc). Injectable for tests.
    var backstop: SleepTimerBackstopScheduling = NotificationBackstopScheduler()

    // Explicitly nonisolated: the implicit MainActor-isolated deinit aborts on iOS 18.4–26.3
    // runtimes (CLAUDE.md, "Isolated deinits"). Only releases stored properties.
    nonisolated deinit {}

    /// False for a "15 more minutes" timer: it fades out and stops, with no ambient tail.
    private var allowsTail = true

    /// `risingFrom`: the bed's level to rise from, for a Play after the night's timer (`Rise`).
    func startSleepTimer(minutes: Int, allowsTail: Bool = true, risingFrom: Double? = nil) {
        let base = nightProgress
        cancelTimer()
        self.allowsTail = allowsTail
        timedBase = base
        kind = .duration
        let endDate = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTimerEnd = endDate
        didFire = false
        self.timerRemaining = Double(minutes) * 60
        self.timerTotal = Double(minutes) * 60
        rise = risingFrom.map { Rise(bedFrom: $0) }
        setFades(podcast: 1, bed: 1)

        backstop.schedule(after: Double(minutes) * 60)

        startLiveActivity()

        armTick()
        Log.timer.notice("sleep timer started: \(minutes, privacy: .public)m")
    }

    /// Create + start the 1 Hz GCD wall-clock timer. Split out of `startSleepTimer` so the
    /// end-of-episode → ambient-tail handoff (which becomes a duration timer) can arm it too.
    private func armTick() {
        sleepTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        t.schedule(deadline: .now() + 1.0, repeating: 1.0)
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        t.resume()
        sleepTimer = t
    }

    /// Start an "until this episode ends" timer. There's no GCD timer — `AudioEngine` feeds the
    /// episode's remaining time through `externalTick(remaining:)` off the AVPlayer observer, so
    /// it naturally tracks pauses, seeks, and playback speed. The fade + terminal stop reuse the
    /// same machinery as the duration timer. `remaining` is the real-time seconds left.
    func startEndOfEpisode(remaining: TimeInterval) {
        let base = nightProgress
        cancelTimer()
        timedBase = base
        kind = .endOfEpisode
        didFire = false
        sleepTimerEnd = Date().addingTimeInterval(remaining)   // approx, for the Live Activity countdown
        self.timerRemaining = remaining
        self.timerTotal = remaining
        setFades(podcast: 1, bed: 1)
        // Approximate net only — the real episode end is driven by the playback clock via
        // externalTick, but if the app is suspended through it this still flags the deadline.
        backstop.schedule(after: remaining)
        startLiveActivity()
    }

    /// The episode this timer follows is over: its last clock tick, or the player's end-of-item
    /// report, whichever lands first (the 1 Hz tick only catches the final 0.4 s on some episodes,
    /// so the end-of-item path used to hard-stop with no tail the night line had promised).
    /// Ambient tail when one is set and there's a bed to carry: hand off to a duration timer for the
    /// tail span so the bed eases you the rest of the way down instead of cutting with the episode
    /// (beginTail() pauses the podcast before AVPlayer would auto-advance). Otherwise the terminal
    /// stop. Idempotent: a second caller finds the timer already moved on.
    func episodeEnded() {
        guard kind == .endOfEpisode, !didFire else { return }
        if !inTail, ambientTailFn() > 0, tailEligibleFn() {
            kind = .duration
            beginTail()
            armTick()   // end-of-episode had no wall-clock timer; the tail needs one
            return
        }
        fireTerminalStop("end-of-episode reached")
    }

    /// The podcast this timer follows has paused (AirPods out, a call, the lock screen) while the
    /// sounds may carry on. This timer only advances on the playback clock, so left alone it never
    /// ran out and the bed played all night. Keep the same end, counted on the wall clock now.
    func podcastPaused() {
        guard kind == .endOfEpisode, !didFire, timerRemaining > 0 else { return }
        kind = .duration
        sleepTimerEnd = Date().addingTimeInterval(timerRemaining)
        backstop.schedule(after: timerRemaining)
        armTick()
        Log.timer.notice("end-of-episode timer: podcast paused, \(Int(self.timerRemaining), privacy: .public)s left now counted on the wall clock")
    }

    /// Called when the app returns to the foreground. If a fixed-duration timer's deadline already
    /// passed while the app was suspended (so neither the GCD tick nor the keep-alive could fire),
    /// run the terminal stop immediately. The end-of-episode timer needs no equivalent: its stop is
    /// driven by the playback clock, which resumes ticking — and fires `onQueueAdvance` at the true
    /// episode end — as soon as the player is foregrounded.
    /// Also called when an interruption ends. Says whether it stopped anything.
    @discardableResult
    func reconcileIfExpired() -> Bool {
        // The night ended at the deadline, not now.
        guard let ended = overdueSince else { return false }
        fireTerminalStop("duration timer expired while suspended (reconciled)", endedAt: ended, reconciled: true)
        return true
    }

    /// Drive the end-of-episode timer from the podcast clock. Runs on the main queue (its caller
    /// dispatches there). Fades over the final stretch and fires the terminal stop once.
    func externalTick(remaining: TimeInterval) {
        guard kind == .endOfEpisode, !didFire else { return }
        if remaining <= 0.4 {
            episodeEnded()
            return
        }
        if Int(remaining) != Int(self.timerRemaining) { self.timerRemaining = remaining }
        // Carry the ambient bed gently down to silence as the episode ends. Fade only over the
        // final 90 s (or the whole episode if it's shorter than that), full volume before then.
        let fadeDur = min(90.0, max(1.0, self.timerTotal))
        let mult = Double(AudioMath.getFadeMultiplier(timerRemaining: remaining, fadeDuration: fadeDur))
        setFades(podcast: mult, bed: bedFade(at: mult))
    }

    func backgroundTick() {
        tick()
    }
    
    private func tick() {
        // tick() runs on the GCD timer's global queue AND from backgroundTick() (RMS tap / AVPlayer
        // observer). Read all timer state on the main queue to avoid racing the main-thread writers
        // (start/cancel); only the fire time is captured off-main here.
        let now = Date()

        DispatchQueue.main.async {
            self.handleTick(at: now)
        }
    }

    /// A deadline a tick finds further past than this wasn't reached while the sound played: the
    /// ticks stopped with it (a pause, AirPods out, and the app suspended), and this is the first
    /// one after Play. Ticks run at 1 Hz and ~20 Hz while anything renders.
    static let overdueAfter: TimeInterval = 5

    /// The main-queue half of `tick()`, at the wall-clock time the tick fired (tests pass theirs).
    func handleTick(at now: Date) {
        // Only the wall-clock duration timer ticks here. The end-of-episode timer is driven by
        // externalTick() off the playback clock; backgroundTick() still calls this ~20×/sec, so
        // without this guard the (approximate) wall-clock end would race the real episode end.
        guard self.kind == .duration, let end = self.sleepTimerEnd else { return }
        let remaining = end.timeIntervalSince(now)
        if remaining <= 0 {
            if !self.didFire, remaining < -Self.overdueAfter {
                // Found late, as the morning foreground finds one, and stopped the same way: no
                // tail, the night ended at the deadline (on the scenes' clock), not at this Play,
                // and never counts clean. A person's Play closes it first
                // (`endOverdueTimerBeforePlay`), so this never undoes one.
                let ended = self.now().addingTimeInterval(end.timeIntervalSince(Date()))
                self.fireTerminalStop("duration timer found \(Int(-remaining))s past its deadline",
                                      endedAt: ended, reconciled: true)
                return
            }
            // Ambient tail (phase 1 → 2): with a tail configured and a podcast still in the
            // mix, stop only the podcast and extend the deadline — the bed plays on at its level
            // and fades at the tail's end. The final stop fires at the new deadline.
            if self.allowsTail, !self.inTail, !self.didFire, self.ambientTailFn() > 0, self.tailEligibleFn() {
                self.beginTail()
                return
            }
            // Publish the terminal value once, then fire exactly once.
            if self.timerRemaining != 0 { self.timerRemaining = 0 }
            guard !self.didFire else { return }
            self.fireTerminalStop("duration timer fade complete")
            return
        }

        // Coalesce the @Published write to ~1Hz. backgroundTick() fires ~20×/sec from the
        // limiter RMS tap (the all-night keep-alive that drives the fade + terminal stop
        // even when iOS curtails the GCD timer), but publishing `timerRemaining` 20×/sec
        // re-rendered every view observing the engine — the podcast-list scroll storm.
        // Only the SwiftUI publish is throttled to whole-second changes (the display is in
        // minutes anyway); the fade update + expiry check below still run on every tick.
        if Int(remaining) != Int(self.timerRemaining) {
            self.timerRemaining = remaining
        }
        // In the tail the podcast is paused and stays at the level its fade reached; the bed holds
        // `tailStartMult`, then fades over the last ten minutes as any night's end does.
        if self.inTail {
            let fade = Double(AudioMath.getFadeMultiplier(timerRemaining: remaining, fadeDuration: min(600, self.tailDuration)))
            self.setFades(podcast: self.lastFadeMult, bed: self.tailStartMult * fade, at: now)
        } else {
            let mult = Double(AudioMath.getFadeMultiplier(timerRemaining: remaining))
            self.setFades(podcast: mult, bed: self.bedFade(at: mult), at: now)
        }
    }

    func bumpTimer() {
        // Only meaningful for the fixed-duration timer; you can't extend an episode.
        guard kind == .duration else { return }
        // Never during the ambient tail: the snap to full volume below would blast an
        // already-faded bed to 100% mid-drift-off — the exact wake-up the tail exists to
        // prevent — and the tail fade math would then freeze near-silent for the added span.
        // The Live Activity hides "+15m" while in-tail (ContentState.isInTail), but the
        // notification can still arrive from a stale render or a Shortcut; drop it here too.
        guard !inTail else { return }
        if let currentEnd = sleepTimerEnd {
            let newEnd = currentEnd.addingTimeInterval(15 * 60)
            sleepTimerEnd = newEnd
            self.timerRemaining += 15 * 60
            // Grow the total too, so the moon eases back up the arc proportionally.
            self.timerTotal += 15 * 60

            if self.timerRemaining > 600 {
                self.setFades(podcast: 1, bed: 1)
            }

            Log.timer.notice("sleep timer +15m → \(Int(self.timerRemaining), privacy: .public)s left")
            // Move the out-of-process net to the new, later deadline.
            backstop.schedule(after: self.timerRemaining)

            updateLiveActivity()
        }
    }

    func cancelTimer() {
        // A cancel mid-night (the ring to All night, a manual start in the tail) hands the night
        // back to the untimed clock at the point it had reached, so the scene never brightens.
        let reached = nightProgress
        sleepTimer?.cancel()
        sleepTimer = nil
        sleepTimerEnd = nil
        kind = .none
        allowsTail = true
        ranOutAt = nil
        timerRemaining = 0
        inTail = false
        tailStartMult = 1.0
        rise = nil
        // Tear down the out-of-process net too: the in-process stop fired, or the user/mode
        // switch cancelled the timer. (Also fires on the terminal stop, which calls this.)
        backstop.cancel()
        timerTotal = 0
        if let start = untimedStart {
            untimedStart = min(start, now().addingTimeInterval(-reached * UntimedNight.settle))
        }
        setFades(podcast: 1, bed: 1)

        endLiveActivity()
        

    }
    
    // MARK: - Live Activity (the lock-screen card)
    // The card outlives the process that put it up: a force-quit, a crash or an install over the
    // app leaves it on the lock screen, where iOS keeps it for up to 8 hours and then up to 4 more.
    // Ending only this run's handle (the old code) left such a card counting a timer nobody runs;
    // on 2026-12-01 a run that died at 23:10 left its 22:10 card up past its 00:10 end. So every
    // end below ends every sleep-timer card the system lists, as the Pomodoro's does.

    /// A new run owns no card: any listed is one an earlier run left up (no timer survives a
    /// relaunch). Called once at launch, foreground or not: a launch in the background for the
    /// card's own "+15m" or "Stop audio" is the likeliest moment to find one.
    func endLeftoverCards() {
        #if canImport(ActivityKit)
        guard kind == .none, cardId == nil else { return }
        endEveryCard(why: "left up by an earlier run")
        #endif
    }

    /// A timer runs that hasn't stopped yet.
    private var timerRunning: Bool { kind != .none && !didFire && sleepTimerEnd != nil }

    /// Looks at the card (`SleepTimerCardRule`). The app calls it on the foreground and the
    /// background; `soundStopped` calls it when the sound stops in the background.
    func reviewCard(appActive: Bool) {
        #if canImport(ActivityKit)
        let leftovers = cards.listed().contains { $0 != cardId && !cardsEnded.contains($0) }
        switch SleepTimerCardRule.step(timerRunning: timerRunning, cardUp: cardId != nil, leftovers: leftovers,
                                       playing: isPlayingFn(), appActive: appActive) {
        case .keep:
            break
        case .putUp:
            endEveryCard(why: "a fresh card in the foreground")
            startLiveActivity()
        case .handOff:
            handOffCard()
        case .clearLeftovers:
            endEveryCard(why: "no timer runs")
        }
        #endif
    }

    /// The sound stopped (the session's stop edge). With the app in the background it may now be
    /// suspended through the timer's end. One main-queue turn first: a stop that clears the timer
    /// (Stop audio, the terminal stop) clears it right after the sound goes, and the card then
    /// just ends.
    func soundStopped() {
        nextTurn { [weak self] in
            guard let self, !self.isAppActiveFn() else { return }
            self.reviewCard(appActive: false)
        }
    }

    #if canImport(ActivityKit)
    /// Ends this run's card to be removed at the timer's end, so it goes on time even if the app
    /// is asleep then. It keeps counting down meanwhile, without "+15m" (`isHandedOff`).
    private func handOffCard() {
        guard let id = cardId, let end = sleepTimerEnd else { return }
        cardId = nil
        var state = cardState()
        state.isHandedOff = true
        Log.timer.notice("card: handed to the system, removed at the timer's end in \(Int(end.timeIntervalSinceNow), privacy: .public)s")
        cards.end([id], ActivityContent(state: state, staleDate: end), removeAt: end)
    }
    #endif

    private func startLiveActivity() {
        #if canImport(ActivityKit)
        guard cards.enabled else { return }
        // No cleanup of its own: every caller ended what was up first (cancelTimer), and a second
        // end here, read before the first one lands, would end the same cards twice.
        cardId = cards.request(ActivityContent(state: cardState(), staleDate: sleepTimerEnd))
        if cardId != nil { Log.timer.notice("card: put up") }
        #endif
    }

    private func updateLiveActivity() {
        #if canImport(ActivityKit)
        guard let id = cardId else { return }
        cards.update(id, ActivityContent(state: cardState(), staleDate: sleepTimerEnd))
        #endif
    }

    private func endLiveActivity() {
        #if canImport(ActivityKit)
        cardId = nil
        endEveryCard(why: "timer cleared")
        #endif
    }

    #if canImport(ActivityKit)
    /// Ends every sleep-timer card the system lists that this run hasn't already ended: this
    /// run's and any an earlier run left. The list is read now, before this returns: a card put up
    /// right after this call (a restart) is never one it ends.
    private func endEveryCard(why: String) {
        let ids = cards.listed().filter { !cardsEnded.contains($0) }
        guard !ids.isEmpty else { return }
        cardsEnded.formUnion(ids)
        Log.timer.notice("card: ending \(ids.count, privacy: .public) (\(why, privacy: .public))")
        cards.end(ids, ActivityContent(state: .init(timerRemaining: 0, endDate: nil), staleDate: nil), removeAt: nil)
    }

    private func cardState() -> SleepTimerAttributes.ContentState {
        .init(timerRemaining: timerRemaining, endDate: sleepTimerEnd, isEndOfEpisode: kind == .endOfEpisode,
              isInTail: inTail)
    }
    #endif
}

#if canImport(ActivityKit)
/// The sleep timer's lock-screen cards, named by id. ActivityKit can't put one up in XCTest, so
/// this is injected, and a test can check which cards a start, a stop or a launch ends.
protocol SleepTimerCardHosting {
    var enabled: Bool { get }
    /// Every sleep-timer card the system lists: this run's and any an earlier run left up.
    func listed() -> [String]
    /// Puts up a new card; its id, or nil when ActivityKit refuses (logged).
    func request(_ content: ActivityContent<SleepTimerAttributes.ContentState>) -> String?
    func update(_ id: String, _ content: ActivityContent<SleepTimerAttributes.ContentState>)
    /// Ends exactly these: gone from the lock screen at once (`removeAt` nil), or left showing
    /// `content` until `removeAt`. ActivityKit's end is async, so it finishes on a task of its own.
    func end(_ ids: [String], _ content: ActivityContent<SleepTimerAttributes.ContentState>, removeAt: Date?)
}

/// The real ones: `Activity<SleepTimerAttributes>`.
struct LiveSleepTimerCards: SleepTimerCardHosting {
    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func listed() -> [String] { Activity<SleepTimerAttributes>.activities.map(\.id) }

    func request(_ content: ActivityContent<SleepTimerAttributes.ContentState>) -> String? {
        do {
            return try Activity.request(attributes: SleepTimerAttributes(), content: content).id
        } catch {
            Log.audio.error("Failed to start Live Activity: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func update(_ id: String, _ content: ActivityContent<SleepTimerAttributes.ContentState>) {
        guard let card = Activity<SleepTimerAttributes>.activities.first(where: { $0.id == id }) else { return }
        Task { await card.update(content) }
    }

    func end(_ ids: [String], _ content: ActivityContent<SleepTimerAttributes.ContentState>, removeAt: Date?) {
        // Resolved here, not in the task: a card requested after this call is never one it ends.
        let ending = Activity<SleepTimerAttributes>.activities.filter { ids.contains($0.id) }
        guard !ending.isEmpty else { return }
        let states = ending.map { "\($0.activityState)" }.joined(separator: ",")
        let policy: ActivityUIDismissalPolicy = removeAt.map { .after($0) } ?? .immediate
        // The terminal stop silences everything just before this, and a silent app in the
        // background is suspended within seconds. Hold it awake until ActivityKit has the end,
        // so the end can't be left waiting in a suspended process with the card still up.
        let hold = BackgroundHold("sleep-timer-card-end")
        Task {
            for card in ending { await card.end(content, dismissalPolicy: policy) }
            // The line that says the end got out. A `card: ending` line with no `reached` line
            // after it means the process stopped before ActivityKit had it.
            Log.timer.notice("card end reached the system: \(ending.count, privacy: .public) [\(states, privacy: .public)]")
            hold.release()
        }
    }
}

/// Keeps the app from being suspended until `release()`, or until iOS's own allowance (about 30 s)
/// runs out.
final class BackgroundHold {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.release() }
    }

    func release() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }

    // Explicitly nonisolated: the implicit MainActor-isolated deinit aborts on iOS 18.4–26.3
    // runtimes (CLAUDE.md, "Isolated deinits"). Only releases stored properties.
    nonisolated deinit {}
}
#endif

// MARK: - Pomodoro (focus mode timer)

#if canImport(ActivityKit)
/// The Pomodoro's Live Activities, named by id. ActivityKit can't put one up in XCTest, so this is
/// injected, and a test can check which activities a start or a stop ends.
protocol PomodoroActivityHosting {
    var enabled: Bool { get }
    /// Every Pomodoro activity up right now: this session's and any an earlier run left behind.
    func listed() -> [String]
    /// Puts up a new activity; its id, or nil when ActivityKit refuses.
    func request(_ content: ActivityContent<PomodoroAttributes.ContentState>) -> String?
    func update(_ id: String, _ content: ActivityContent<PomodoroAttributes.ContentState>)
    /// Ends exactly these. ActivityKit's end is async, so it finishes on a task of its own.
    func end(_ ids: [String], _ content: ActivityContent<PomodoroAttributes.ContentState>)
}

/// The real ones: `Activity<PomodoroAttributes>`.
struct LivePomodoroActivities: PomodoroActivityHosting {
    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func listed() -> [String] { Activity<PomodoroAttributes>.activities.map(\.id) }

    func request(_ content: ActivityContent<PomodoroAttributes.ContentState>) -> String? {
        (try? Activity.request(attributes: PomodoroAttributes(), content: content))?.id
    }

    func update(_ id: String, _ content: ActivityContent<PomodoroAttributes.ContentState>) {
        guard let activity = Activity<PomodoroAttributes>.activities.first(where: { $0.id == id }) else { return }
        Task { await activity.update(content) }
    }

    func end(_ ids: [String], _ content: ActivityContent<PomodoroAttributes.ContentState>) {
        // Resolved here, not in the task: an activity requested after this call is never one it ends.
        let ending = Activity<PomodoroAttributes>.activities.filter { ids.contains($0.id) }
        Task { for activity in ending { await activity.end(content, dismissalPolicy: .immediate) } }
    }
}
#endif

/// Where the Pomodoro's phase-end notification goes. Injected so the unit tests stay off
/// UNUserNotificationCenter, and a test can read what a session schedules. PomodoroService builds
/// the request; this only hands it to the system.
protocol PomodoroNotifying {
    /// Quiet provisional authorization: granted with no permission prompt.
    func requestProvisionalAuthorization()
    func add(_ request: UNNotificationRequest)
    func removePending(_ ids: [String])
    func removeDelivered(_ ids: [String])
}

/// The real one: `UNUserNotificationCenter.current()`.
struct LivePomodoroNotifications: PomodoroNotifying {
    func requestProvisionalAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .provisional]) { _, _ in }
    }

    func add(_ request: UNNotificationRequest) { UNUserNotificationCenter.current().add(request) }

    func removePending(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    func removeDelivered(_ ids: [String]) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }
}

/// A looping work/break timer for Focus mode. Unlike the sleep timer it never fades
/// or stops the audio — it just marks interval boundaries with a chime. Ambient and
/// binaural keep playing the whole time.
final class PomodoroService: ObservableObject {
    enum Phase { case work, rest }

    @Published var isRunning = false
    @Published var phase: Phase = .work
    @Published var remaining: TimeInterval = 0
    /// Work intervals finished in the current set — drives the cycle dots.
    @Published var completedCycles = 0
    /// True while the active rest is a long break (every `cyclesBeforeLongBreak`th).
    @Published var restIsLong = false

    var workMinutes: Int { didSet { UserDefaults.standard.set(workMinutes, forKey: "pomoWork") } }
    var restMinutes: Int { didSet { UserDefaults.standard.set(restMinutes, forKey: "pomoRest") } }
    var longRestMinutes: Int { didSet { UserDefaults.standard.set(longRestMinutes, forKey: "pomoLongRest") } }
    var cyclesBeforeLongBreak: Int { didSet { UserDefaults.standard.set(cyclesBeforeLongBreak, forKey: "pomoCycles") } }

    /// Called when the session moves on to a new phase (a tick or a skip) so the owner can play a
    /// chime: once per move, however many boundaries a late tick passed (`advancePhase`).
    var chimeFn: (() -> Void)?
    /// Fired on start, each move to a new phase (once per move, with the phase the session is in
    /// now), and stop — (newPhase, isRunning). AudioEngine uses it to soften the ambient bed
    /// during breaks (FOCUS-MODE-SPEC R6).
    var phaseChangedFn: ((Phase, Bool) -> Void)?

    private var timer: DispatchSourceTimer?
    /// When the current phase ends, on the wall clock. Readable so tests can tick against it.
    private(set) var phaseEnd: Date?
    /// When the app moved onto the current phase: a start, a skip, or the tick that found the
    /// boundary. That tick can come minutes after the phase began (`advancePhase`), and the ring's
    /// refill eases in from here, not from the phase's start.
    private var phaseShownAt: Date?
    static let phaseNotifId = "app.sleepulator.pomodoro.phase"
    /// The phase-end notification's center. Injected so a test can stand in for it.
    var notifications: PomodoroNotifying = LivePomodoroNotifications()
    private var requestedNotifAuth = false
    #if canImport(ActivityKit)
    /// The Live Activities this drives. Injected so a test can see which ones a start or a stop ends.
    var activities: PomodoroActivityHosting = LivePomodoroActivities()
    /// This session's activity.
    private var pomoActivityId: String?
    #endif
    /// Length of the phase currently counting down — denominator for `progress`.
    private var phaseTotal: TimeInterval = 0

    /// Fraction of the current phase already elapsed (0…1) — drives the ring fill.
    var progress: Double {
        guard phaseTotal > 0 else { return 0 }
        return min(1, max(0, 1 - remaining / phaseTotal))
    }

    /// Continuous elapsed fraction at `now`, computed from the phase end-date rather than the
    /// 1 Hz-published `remaining` — lets the Focus ring deplete smoothly between ticks instead of
    /// stepping once a second. Reads `phaseEnd`/`phaseTotal` (set on the main thread); call on the
    /// main thread. Falls back to the published `progress` when idle.
    func progress(at now: Date) -> Double {
        guard isRunning, phaseTotal > 0, let end = phaseEnd else { return progress }
        let remainingNow = max(0, end.timeIntervalSince(now))
        return min(1, max(0, 1 - remainingNow / phaseTotal))
    }

    /// Seconds since the current phase came up in the app (0 at that moment), which is when the
    /// phase began unless a late tick caught up to it. Lets the ring ease its arc back in over the
    /// first moment of a new phase instead of snapping from empty to full; measured from the
    /// phase's own start, a tick even half a second late skipped the ease. Same main-thread read
    /// discipline as `progress(at:)`; 0 when idle.
    func phaseElapsed(at now: Date) -> TimeInterval {
        guard isRunning, let shown = phaseShownAt else { return 0 }
        return max(0, now.timeIntervalSince(shown))
    }

    /// The lengths when none are saved. Settings' steppers show the same defaults
    /// (`SettingsView`'s @AppStorage), so the two can't disagree on a fresh install.
    static let defaultLengths = (work: 25, rest: 5, longRest: 15, cycles: 4)

    /// The saved lengths, or the defaults.
    private static func storedLengths() -> (work: Int, rest: Int, longRest: Int, cycles: Int) {
        let d = UserDefaults.standard
        return (d.object(forKey: "pomoWork") as? Int ?? defaultLengths.work,
                d.object(forKey: "pomoRest") as? Int ?? defaultLengths.rest,
                d.object(forKey: "pomoLongRest") as? Int ?? defaultLengths.longRest,
                d.object(forKey: "pomoCycles") as? Int ?? defaultLengths.cycles)
    }

    init() {
        (workMinutes, restMinutes, longRestMinutes, cyclesBeforeLongBreak) = Self.storedLengths()
    }

    /// Re-read the lengths after a Backup restore or its Undo. They're otherwise read once, at
    /// launch: Settings showed the restored 50 min while the next session still ran 25.
    func reloadLengths() {
        (workMinutes, restMinutes, longRestMinutes, cyclesBeforeLongBreak) = Self.storedLengths()
    }

    deinit { timer?.cancel() }

    func start() {
        stop()
        phase = .work
        completedCycles = 0
        restIsLong = false
        let now = Date()
        beginPhase(minutes: workMinutes, at: now, now: now)
        isRunning = true
        phaseChangedFn?(.work, true)
        schedulePhaseEndNotification()
        startLiveActivity()

        let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        t.schedule(deadline: .now() + 1.0, repeating: 1.0)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
        phaseEnd = nil
        phaseShownAt = nil
        isRunning = false
        remaining = 0
        cancelPhaseEndNotification()
        endLiveActivity()
        phaseChangedFn?(phase, false)
    }

    /// Skip the rest of the current phase — end a break early, or bail out of a work interval
    /// (which still counts the cycle, matching the natural boundary's accounting). A phase that
    /// already ended is caught up to instead, as a tick would: in the moment after unlock, before
    /// the first tick, the screen still shows it, and skipping from it started the next phase late.
    func skipPhase(at now: Date = Date()) {
        guard isRunning else { return }
        if let end = phaseEnd, end <= now {
            advancePhase(from: end, now: now)
        } else {
            advancePhase(from: now, now: now)
        }
    }

    /// Starts a phase of `minutes` at `start`, as the app sees it at `now`.
    private func beginPhase(minutes: Int, at start: Date, now: Date) {
        let secs = Double(minutes) * 60
        let end = start.addingTimeInterval(secs)
        phaseEnd = end
        phaseTotal = secs
        phaseShownAt = now
        remaining = max(0, end.timeIntervalSince(now))
    }

    private func tick() {
        // Runs on the GCD timer's global queue; read phaseEnd on main to avoid racing start/stop.
        let now = Date()
        DispatchQueue.main.async {
            self.handleTick(at: now)
        }
    }

    /// The main-queue half of `tick()`, at the wall-clock time the tick fired (tests pass theirs).
    func handleTick(at now: Date) {
        guard isRunning, let end = phaseEnd else { return }
        let r = end.timeIntervalSince(now)
        if r <= 0 {
            advancePhase(from: end, now: now)
        } else {
            remaining = r
        }
    }

    /// Phase boundaries, natural (a tick) or a skip: chime, flip work↔rest, notify the owner, and
    /// re-arm the backgrounded-phase-end notification + Live Activity.
    ///
    /// The next phase starts at `boundary`: the old phase's end once it has passed (a tick, or a
    /// skip of a phase that already ended, `skipPhase(at:)`), else now for a skip. A silent session has no audio to keep the app awake, so with the phone locked it's suspended,
    /// and the first tick after unlock can come minutes past the boundary. Starting the phase at
    /// that tick ran the break late by the whole wait, on the ring, the Focus scenes and the Live
    /// Activity, while the boundary's notification had come on time. Every boundary passed by
    /// `now` is taken in turn, so each finished work interval counts and a long break comes when
    /// due. One chime and one `phaseChangedFn` for the lot: a run of bells on unlock is noise, and
    /// the owner only acts on the phase the session is in now. The walk runs on locals and
    /// publishes once: a clock set forward by hand can put thousands of boundaries behind one
    /// tick, and every published write notifies each Focus view.
    private func advancePhase(from boundary: Date, now: Date) {
        chimeFn?()
        var next = phase, cycles = completedCycles, isLong = restIsLong
        var start = boundary
        while true {
            let minutes: Int
            if next == .work {
                // Finished a work interval. Every Nth one earns a long break.
                cycles += 1
                isLong = cycles % max(1, cyclesBeforeLongBreak) == 0
                next = .rest
                minutes = isLong ? longRestMinutes : restMinutes
            } else {
                isLong = false
                next = .work
                minutes = workMinutes
            }
            let end = start.addingTimeInterval(Double(minutes) * 60)
            // A zero-length phase (no setting allows one) can't spin here.
            if end > now || minutes <= 0 {
                (phase, completedCycles, restIsLong) = (next, cycles, isLong)
                beginPhase(minutes: minutes, at: start, now: now)
                break
            }
            start = end
        }
        phaseChangedFn?(phase, true)
        schedulePhaseEndNotification()
        updateLiveActivity()
    }

    // MARK: Backgrounded phase-end notification (FOCUS-MODE-SPEC R5)
    // The chime only sounds while the app is rendering audio; pause the bed and background the
    // app and phase boundaries would pass silently. A local notification at each phase end
    // covers that — iOS suppresses it while the app is foreground (no delegate opts in), so
    // active users just hear the chime. Provisional auth: quiet, no permission prompt.

    private func schedulePhaseEndNotification() {
        if !requestedNotifAuth {
            requestedNotifAuth = true
            notifications.requestProvisionalAuthorization()
        }
        notifications.removePending([Self.phaseNotifId])
        guard let end = phaseEnd else { return }
        let secs = end.timeIntervalSinceNow
        guard secs > 1 else { return }

        let content = UNMutableNotificationContent()
        if phase == .work {
            content.title = "Focus interval finished"
            content.body = "Time for a \(restIsLongNext ? "long break" : "break")."
        } else {
            content.title = "Break's over"
            content.body = "Back to focus."
        }
        content.sound = nil   // the in-app chime covers foreground; keep the net quiet
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, secs), repeats: false)
        notifications.add(UNNotificationRequest(identifier: Self.phaseNotifId, content: content, trigger: trigger))
    }

    /// Whether the break that FOLLOWS the current work interval will be a long one.
    private var restIsLongNext: Bool {
        (completedCycles + 1) % max(1, cyclesBeforeLongBreak) == 0
    }

    private func cancelPhaseEndNotification() {
        notifications.removePending([Self.phaseNotifId])
        notifications.removeDelivered([Self.phaseNotifId])
    }

    // MARK: Live Activity (lock screen / Dynamic Island ring for the running session)
    // Updated only at phase boundaries — ActivityKit's own countdown text ticks per-second
    // for free via `endDate`, so no per-second updates are pushed.

    private func startLiveActivity() {
        #if canImport(ActivityKit)
        guard activities.enabled else { return }
        // No cleanup of its own: start() opened with stop(), which already ended every activity
        // that was up (the last session's, or one a previous run left), so a fresh one never
        // stacks on a duplicate that a later Stop can't reach.
        let content = ActivityContent(state: pomoState(), staleDate: phaseEnd)
        pomoActivityId = activities.request(content)
        #endif
    }

    private func updateLiveActivity() {
        #if canImport(ActivityKit)
        guard let id = pomoActivityId else { return }
        activities.update(id, ActivityContent(state: pomoState(), staleDate: phaseEnd))
        #endif
    }

    private func endLiveActivity() {
        #if canImport(ActivityKit)
        pomoActivityId = nil
        let final = ActivityContent(state: pomoState(), staleDate: nil)
        // End the tracked activity AND any persisted/orphaned ones. After an app relaunch the
        // in-memory handle is nil while a Pomodoro ring is still on the lock screen / Dynamic
        // Island — ending only the handle (the old code) is why Stop left it stuck. Ending every
        // activity of the type dismisses it no matter how it got there.
        // The list is read now, before this returns. start() calls stop() and then requests the
        // new session's activity; read later, in the end's task, the list held that one too and
        // ended it as soon as it went up.
        activities.end(activities.listed(), final)
        #endif
    }

    #if canImport(ActivityKit)
    private func pomoState() -> PomodoroAttributes.ContentState {
        PomodoroAttributes.ContentState(
            isWork: phase == .work,
            isLongBreak: restIsLong,
            endDate: phaseEnd,
            cycle: min((completedCycles % max(1, cyclesBeforeLongBreak)) + 1, max(1, cyclesBeforeLongBreak)),
            totalCycles: max(1, cyclesBeforeLongBreak)
        )
    }
    #endif
}

// MARK: - Chime

/// Plays a soft synthesized bell at Pomodoro boundaries. Built once in memory as a
/// WAV and played through AVAudioPlayer, which mixes with the engine and AVPlayer.
final class ChimePlayer {
    private var player: AVAudioPlayer?

    init() {
        guard let data = ChimePlayer.makeBell() else { return }
        player = try? AVAudioPlayer(data: data)
        player?.volume = 0.6
        player?.prepareToPlay()
    }

    // Explicitly nonisolated: the implicit MainActor-isolated deinit aborts on iOS 18.4–26.3
    // runtimes (CLAUDE.md, "Isolated deinits"). Only releases stored properties.
    nonisolated deinit {}

    func play() {
        player?.currentTime = 0
        player?.play()
    }

    private static func makeBell() -> Data? {
        let sr = 44100.0
        let n = Int(sr * 1.1)
        var samples = [Int16](repeating: 0, count: n)
        let f0 = 587.33 // D5
        let partials: [(Double, Double)] = [(1.0, 1.0), (2.0, 0.5), (2.76, 0.25)]
        let ampSum = 1.75
        for i in 0..<n {
            let t = Double(i) / sr
            let env = exp(-t * 4.0)
            let attack = min(1.0, t / 0.005) // 5ms attack to avoid a click
            var s = 0.0
            for (ratio, amp) in partials { s += sin(2 * .pi * f0 * ratio * t) * amp }
            s *= env * attack * 0.28 / ampSum
            let v = max(-1.0, min(1.0, s))
            samples[i] = Int16(v * 32767)
        }
        return ChimePlayer.wav(samples: samples, sampleRate: Int(sr))
    }

    private static func wav(samples: [Int16], sampleRate: Int) -> Data {
        func u32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        func u16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        let dataSize = samples.count * 2
        var d = Data()
        d.append("RIFF".data(using: .ascii)!)
        d.append(u32(UInt32(36 + dataSize)))
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!)
        d.append(u32(16))
        d.append(u16(1))                      // PCM
        d.append(u16(1))                      // mono
        d.append(u32(UInt32(sampleRate)))
        d.append(u32(UInt32(sampleRate * 2))) // byte rate
        d.append(u16(2))                      // block align
        d.append(u16(16))                     // bits per sample
        d.append("data".data(using: .ascii)!)
        d.append(u32(UInt32(dataSize)))
        for s in samples { d.append(u16(UInt16(bitPattern: s))) }
        return d
    }
}
