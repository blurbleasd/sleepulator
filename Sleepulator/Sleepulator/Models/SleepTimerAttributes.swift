import Foundation
import AppIntents
#if canImport(ActivityKit)
import ActivityKit

public struct SleepTimerAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var timerRemaining: TimeInterval
        var endDate: Date?
        /// When true the timer ends with the current episode (not a fixed duration), so the
        /// Live Activity hides the "+15m" button — you can't extend an episode.
        var isEndOfEpisode: Bool = false
        /// True during the ambient tail (podcast stopped, bed easing to silence). The Live
        /// Activity hides "+15m": bumping mid-tail would snap the faded bed to full volume —
        /// a wake-up — so the service also drops the intent (see bumpTimer()).
        var isInTail: Bool = false
        /// The app handed this card to the system to remove at the timer's end: the sound stopped
        /// with the app in the background, where it may sleep through the end. Ended, the card
        /// can't change any more, so it offers no "+15m" (`SleepTimerService.handOffCard`).
        var isHandedOff: Bool = false
    }

    public init() {}
}

extension SleepTimerAttributes.ContentState {
    /// Manual decode with optional Bool keys. Synthesized Codable ignores `= false` defaults
    /// and throws on a missing key — but ActivityKit persists activity payloads across app
    /// updates, so a Live Activity started by a build without `isInTail` (or the older
    /// `isEndOfEpisode`) must still decode in the new widget binary instead of dying on the
    /// lock screen. In an extension so the synthesized memberwise init and encode survive.
    public init(from decoder: Decoder) throws {
        enum Keys: String, CodingKey { case timerRemaining, endDate, isEndOfEpisode, isInTail, isHandedOff }
        let c = try decoder.container(keyedBy: Keys.self)
        self.init(
            timerRemaining: try c.decode(TimeInterval.self, forKey: .timerRemaining),
            endDate: try c.decodeIfPresent(Date.self, forKey: .endDate),
            isEndOfEpisode: try c.decodeIfPresent(Bool.self, forKey: .isEndOfEpisode) ?? false,
            isInTail: try c.decodeIfPresent(Bool.self, forKey: .isInTail) ?? false,
            isHandedOff: try c.decodeIfPresent(Bool.self, forKey: .isHandedOff) ?? false
        )
    }
}

/// What the sleep timer's card shows, from its content and the moment it's drawn. Pure, so it's
/// unit-tested; the widget draws it.
///
/// A card is drawn again when it goes stale (its stale date is the timer's end) and when the lock
/// screen wakes. Drawn after the end, it used to fall back to the content's `timerRemaining`: the
/// length the timer started with (or had at its last +15m), so a card the app couldn't end read
/// "2:11:11", a timer apparently still running, all night. Past its end it says so now.
struct SleepTimerCardFace: Equatable {
    /// The end it counts down to, or nil: the timer is over and the card reads 0:00.
    var countsDownTo: Date?
    var subtitle: String
    /// "+15m" is offered: not for an episode's end, not in the ambient tail, not on a card handed
    /// to the system (it can't show the later end), not once it's over.
    var offersBump: Bool

    static let endedSubtitle = "Timer ended"

    init(_ state: SleepTimerAttributes.ContentState, isStale: Bool, now: Date) {
        guard let end = state.endDate, end > now, !isStale else {
            countsDownTo = nil
            subtitle = Self.endedSubtitle
            offersBump = false
            return
        }
        countsDownTo = end
        if state.isInTail {
            subtitle = "Winding down — ambient only"
        } else {
            subtitle = state.isEndOfEpisode ? "Stops when the episode ends" : "Audio fades out, then stops"
        }
        offersBump = !state.isEndOfEpisode && !state.isInTail && !state.isHandedOff
    }
}

/// Focus-mode Pomodoro Live Activity — the phase ring you actually glance at. Shared with the
/// widget target the same way as SleepTimerAttributes (this file is in both memberships).
public struct PomodoroAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var isWork: Bool
        var isLongBreak: Bool
        /// The current phase's end — ActivityKit renders the countdown from this for free.
        var endDate: Date?
        var cycle: Int
        var totalCycles: Int
    }

    public init() {}
}
#endif

// MARK: - Live Activity intents (shared app + widget target)
//
// LiveActivityIntent runs in the APP's process (waking it in the background if needed), so these
// can drive the running engine. They stay decoupled by posting the same NotificationCenter
// names AudioEngine already listens for — no direct reference to the engine from the widget.

@available(iOS 17.0, *)
struct BumpSleepTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Add 15 Minutes"
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: Notification.Name("BumpSleepulatorTimer"), object: nil)
        return .result()
    }
}

@available(iOS 17.0, *)
struct StopSleepTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop"
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: Notification.Name("StopSleepulatorTimer"), object: nil)
        return .result()
    }
}
