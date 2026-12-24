import Foundation

/// Pure rules for the moments where one half-asleep tap could cost the night: a mode switch that
/// would end or reshape a live session, a timer committed over silence, the night veil dropping
/// over nothing. Kept free of SwiftUI state so the unit tests can pin them (like
/// `HomeScreensaverPolicy`).
enum SessionGuards {
    struct ModeSwitchWarning: Equatable {
        let title: String
        let message: String
        let confirm: String
        let cancel: String
    }

    /// The confirm to show before switching mode, or nil to switch straight away. Sleep → Focus
    /// warns whenever a sleep session is live: the switch cancels the sleep timer, swaps the bed
    /// into the Focus palette and (when the limiter follows the mode) drops the limiter, so a
    /// stray tap at 2am would quietly end the night. Focus → Sleep only warns over a running
    /// Pomodoro, which the switch stops; moving toward Sleep is otherwise the natural direction.
    static func modeSwitchWarning(toFocus: Bool,
                                  sleepTimerActive: Bool,
                                  sleepSoundsPlaying: Bool,
                                  pomodoroRunning: Bool) -> ModeSwitchWarning? {
        if toFocus {
            guard sleepTimerActive || sleepSoundsPlaying else { return nil }
            return ModeSwitchWarning(
                title: "Switch to Focus?",
                message: sleepTimerActive
                    ? "Your sleep timer stops and your sounds change to the Focus set."
                    : "Your sounds change to the Focus set.",
                confirm: "Switch to Focus",
                cancel: "Stay in Sleep")
        }
        guard pomodoroRunning else { return nil }
        return ModeSwitchWarning(
            title: "Switch to Sleep?",
            message: "Your focus session ends.",
            confirm: "Switch to Sleep",
            cancel: "Stay in Focus")
    }

    /// The night veil drops over a Sleep session that is actually playing: everywhere while a
    /// timer runs, and on the bedside screens (Home, or the Now Playing sheet) for an untimed (All
    /// night) night. A countdown
    /// over silence (timer running, everything paused) used to blank the screen on nothing. It
    /// used to need a timer, so All night, the default, never got the veil and the scene showed at
    /// bedtime brightness until auto-lock; on any tab it would black out daytime listening in
    /// Sleep mode (reading show notes in Podcasts).
    static func mayNightDim(autoNightDim: Bool, focusMode: Bool, playing: Bool,
                            timerActive: Bool, onBedsideScreen: Bool) -> Bool {
        autoNightDim && !focusMode && playing && (timerActive || onBedsideScreen)
    }

    enum Begin: Equatable { case resume, firstBed, transport }

    /// What the orb starts from rest: the last mix if there is one, else (only before any session
    /// has started) the layered first bed, noise + binaural, so the first tap shows what the app
    /// does; else the transport's own resume. Its own flag, not the first-run tip's: dismissing
    /// the tip (touching the ring counts) used to cost the first bed, and play started bare Brown.
    static func begin(hasResumableMix: Bool, firstSessionStarted: Bool) -> Begin {
        if hasResumableMix { return .resume }
        return firstSessionStarted ? .transport : .firstBed
    }

    /// The optional breathing wind-down comes before Sleep playback (never in Focus: a Pomodoro
    /// starts now).
    static func breathesFirst(onRamp: Bool, focusMode: Bool) -> Bool { onRamp && !focusMode }

    enum VeilTimeout: Equatable { case drop, wait, stand, closeSheet }

    /// The 3am glance's timing: it shows for `glanceHold`, then fades over `glanceFade`.
    static let glanceHold: TimeInterval = 6
    static let glanceFade: TimeInterval = 2

    /// The glance's hold for this launch. A Debug build takes a longer one from the argument domain
    /// (`-veilGlanceSeconds <real>40</real>`) so NightVeilUITests' wake tap can't land after the
    /// glance: on CI a 5 s accessibility query, and once an 8 s wait on a system banner, pushed it
    /// past the real 8 s. Held to 6…60 s. Never a setting, and Release always holds 6 s.
    static func glanceHold(override: Double) -> TimeInterval {
        #if DEBUG
        if override > 0 { return max(glanceHold, min(60, override)) }
        #endif
        return glanceHold
    }
    /// A second tap this soon after the first is the same reach for the phone, not a request to
    /// wake: it would skip the glance while it's still arriving.
    static let glanceSettle: TimeInterval = 0.8

    enum VeilTap: Equatable { case glance, wake, ignore }

    /// What a tap on the veil does. The first shows the glance (the ember and the night line on
    /// black); a tap while the glance shows or is still fading wakes the scene and the controls.
    /// VoiceOver and Switch Control wake in one step: the veil's label already says what it is,
    /// and they never needed the light. `sinceGlance` is nil when no glance has shown this veil.
    /// `hold` is this launch's `glanceHold(override:)`.
    static func veilTap(sinceGlance: TimeInterval?, assistiveTech: Bool, hold: TimeInterval = glanceHold) -> VeilTap {
        if assistiveTech { return .wake }
        // Negative only if the clock behind it stepped back: treat it as a stale glance.
        guard let t = sinceGlance, t >= 0, t < hold + glanceFade else { return .glance }
        return t < glanceSettle ? .ignore : .wake
    }

    /// Seconds from the last touch to the veil.
    static let veilDelay: TimeInterval = 60

    /// The veil's delay for this launch. A Debug build takes a shorter one from the argument domain
    /// (`-veilDelaySeconds <real>15</real>`) so NightVeilUITests needn't wait out the real minute;
    /// held to 5…60 s. Never a setting, and Release always waits the minute.
    static func veilDelay(override: Double) -> TimeInterval {
        #if DEBUG
        if override > 0 { return max(5, min(veilDelay, override)) }
        #endif
        return veilDelay
    }

    /// What the veil's countdown does when it runs out (~60 s after the last touch). The veil is
    /// part of the root view, so a sheet, dialog or full-screen cover sits above it: dropping it
    /// then left that presentation lit on a black screen (a red "Switch to Focus?" at 2am). It
    /// waits another round instead, which also spares the untouched breathing exercise.
    ///
    /// The exception is an idle player: the Tonight sheet, or the old Now Playing one
    /// (`idleSheetUp`). It's the brightest surface on the night screen, and with no touch for the
    /// veil's minute nobody is using it, so it closes and the veil drops (`.closeSheet`). Not with
    /// a dialog over it (`dialogOverSheet`, "Name your mix"): that waits, as any dialog does.
    ///
    /// Never under VoiceOver or Switch Control: they navigate without the touches that restart
    /// the countdown, so the veil dropped every minute mid-navigation (the same reason Home's
    /// screensaver stands down for them, `HomeScreensaverPolicy.mayFade`).
    static func veilTimeout(mayDim: Bool, presenting: Bool, idleSheetUp: Bool = false,
                            dialogOverSheet: Bool = false, assistiveTech: Bool = false) -> VeilTimeout {
        guard mayDim, !assistiveTech else { return .stand }
        guard presenting else { return .drop }
        return idleSheetUp && !dialogOverSheet ? .closeSheet : .wait
    }

    /// Whether the status bar and home indicator go: under the veil, and under the Sleep
    /// screensaver, where a white clock and battery were the brightest thing in a dark room all
    /// night. Focus's screensaver keeps them; it's the daytime desk, where the clock is useful.
    static func hidesSystemOverlays(nightDimmed: Bool, screensaver: Bool, focusMode: Bool) -> Bool {
        nightDimmed || (screensaver && !focusMode)
    }

    /// Play in Sleep honours the night ring: the minutes to time, or nil in Focus (the Pomodoro is
    /// its timer), for All night, or when a countdown is already running (resuming from a pause
    /// keeps the night you set). The stored length is sanitized: a restored backup could hold
    /// anything, and `Int` of a huge Double traps.
    static func timerOnPlay(focusMode: Bool, lengthMinutes: Double, timerActive: Bool) -> Int? {
        let length = NightRingMath.sanitized(lengthMinutes)
        guard !focusMode, !timerActive, length >= 5 else { return nil }
        return Int(length)
    }

    /// What a Play gives once the night's timer has run out: the person is still awake.
    static let moreMinutes = 15

    /// Whether a Play now gets `moreMinutes`, not the ring's length: the night's last timer ran out
    /// (`timerRanOutAt`: its own stop, or a deadline that passed while paused) in the same night,
    /// 18:00 to 05:00 by the morning read-back's hours. An afternoon nap's timer never shortens
    /// bedtime, and from 05:00 a Play is a new session.
    static func givesMoreMinutes(timerRanOutAt: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let ranOut = timerRanOutAt, ranOut <= now else { return false }
        let hour = calendar.component(.hour, from: ranOut)
        let evening = hour >= MorningReadback.nightFromHour
        guard evening || hour < MorningReadback.nightUntilHour else { return false }
        let day = calendar.startOfDay(for: ranOut)
        guard let morning = calendar.date(byAdding: .day, value: evening ? 1 : 0, to: day),
              let end = calendar.date(bySettingHour: MorningReadback.nightUntilHour, minute: 0, second: 0, of: morning)
        else { return false }
        return now < end
    }

    /// The timer sheet's commit button. With nothing playing it starts the mix as well, so the
    /// timer can never be set against silence. With All night chosen it plays with no timer, or
    /// turns a running timer off. Already playing all night it has nothing to change, so there is
    /// no button (nil): it never reads "Done", which promised to keep a pick only a commit keeps
    /// (docs/designs/TONIGHT-ROWS-AND-SHEET.md, "Ends page").
    static func timerCommitTitle(playing: Bool, timerActive: Bool, allNight: Bool = false) -> String? {
        if allNight { return !playing || timerActive ? "Play all night" : nil }
        if !playing { return "Play & start timer" }
        return timerActive ? "Restart timer" : "Start timer"
    }
}

// MARK: - The rating and tip asks (docs/designs/APP-STORE-LAUNCH-1.0.md: RP-1, TJ-1, NT-1;
// design D6, D10–D13)

extension SessionGuards {
    /// The asks land only in the day: from 09:00 to 20:00 local, the wind-down hour kept clear
    /// (design D11), and at least 2 hours after the last night ended.
    static let askOpensAtHour = 9
    static let askClosesAtHour = 20
    static let askAfterNight: TimeInterval = 2 * 3600
    static let ratingAfterCleanNights = 3
    static let tipCardAfterCleanNights = 5

    static func askWindowOpen(now: Date, lastNightEnd: Date?, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: now)
        guard hour >= askOpensAtHour, hour < askClosesAtHour else { return false }
        if let lastNightEnd, now.timeIntervalSince(lastNightEnd) < askAfterNight { return false }
        return true
    }

    /// Whether Apple's rating prompt may be requested now, at a natural break (a sheet just
    /// closed, or the person just left Settings; design D12). Either mode (design D10). Once per
    /// app version, never on a day the tip card showed, nor while it's showing: due with Sleep
    /// Home on screen (`tipCardShowing`; leaving Settings for Home would raise both at once). A
    /// due card elsewhere doesn't hold the rating back: an ignored card would hold it for good.
    static func mayAskForRating(cleanNights: Int, askedThisVersion: Bool, tipCardShownToday: Bool,
                                tipCardShowing: Bool, playing: Bool, veilDown: Bool, now: Date,
                                lastNightEnd: Date?, calendar: Calendar = .current) -> Bool {
        guard cleanNights >= ratingAfterCleanNights, !askedThisVersion, !tipCardShownToday,
              !tipCardShowing, !playing, !veilDown else { return false }
        return askWindowOpen(now: now, lastNightEnd: lastNightEnd, calendar: calendar)
    }

    /// Whether the tip card is on screen: Home is the tab, and its coachmark band shows the card
    /// (`CoachmarkContent.current`, the rule Home renders by), not the first-run card or the
    /// night-ring note ahead of it. A due card waiting behind those, or on another tab, isn't
    /// showing, so it never holds the rating back.
    static func tipCardShowing(onHomeTab: Bool, focusMode: Bool, hasCompletedFirstRun: Bool,
                               hasSeenNightRingTip: Bool, tipCardDue: Bool, sessionActive: Bool,
                               tonight: Bool = false) -> Bool {
        onHomeTab && CoachmarkContent.current(focusMode: focusMode, hasCompletedFirstRun: hasCompletedFirstRun,
                                              hasSeenNightRingTip: hasSeenNightRingTip, tipCardDue: tipCardDue,
                                              sessionActive: sessionActive, tonight: tonight) == .tip
    }

    /// Whether the tip card is due on Sleep Home. It waits (never lapses) while anything plays,
    /// outside the window, on a day the rating prompt was asked, until the tips can be bought,
    /// and in Focus (design D10). It ends only on an answer (`spent`, design D6) or a tip.
    static func tipCardDue(cleanNights: Int, tipped: Bool, spent: Bool, productsReady: Bool,
                           focusMode: Bool, playing: Bool, ratingAskedToday: Bool, now: Date,
                           lastNightEnd: Date?, calendar: Calendar = .current) -> Bool {
        guard cleanNights >= tipCardAfterCleanNights, !tipped, !spent, productsReady, !focusMode,
              !playing, !ratingAskedToday else { return false }
        return askWindowOpen(now: now, lastNightEnd: lastNightEnd, calendar: calendar)
    }
}
