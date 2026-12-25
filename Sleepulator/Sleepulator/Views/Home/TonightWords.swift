import Foundation

/// What Tonight's three rows on Sleep Home say (Sounds, Listening, Ends), the same words for
/// VoiceOver, and the one phrase for time left ("38 min left") that the rows and the veil's glance
/// share. Pure, so the tests pin it (docs/designs/TONIGHT-ROWS-AND-SHEET.md, "What each row can
/// say").
nonisolated enum TonightWords {

    // MARK: Time left

    /// Whole minutes left, rounded up, as `PlayerClock.short` rounds a countdown: it never claims
    /// less than is left, and the last seconds read "1 min left".
    static func minutesLeft(_ seconds: Double) -> Int {
        max(1, Int((PlayerClock.clamped(seconds) / 60).rounded(.up)))
    }

    /// "38 min left", "1 hr 12 min left", "2 hr left": the one phrase for time left, on Home's
    /// rows, the Listening row and the veil's glance.
    static func timeLeft(_ seconds: Double) -> String {
        PlayerClock.short(seconds, roundingUp: true) + " left"
    }

    /// "38 minutes left", "1 hour 12 minutes left".
    static func timeLeftSpoken(_ seconds: Double) -> String {
        minutesSpoken(minutesLeft(seconds)) + " left"
    }

    /// "1 minute", "45 minutes", "2 hours", "1 hour 30 minutes".
    static func minutesSpoken(_ minutes: Int) -> String {
        let h = max(0, minutes) / 60, m = max(0, minutes) % 60
        func count(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        if h == 0 { return count(m, "minute") }
        return m == 0 ? count(h, "hour") : "\(count(h, "hour")) \(count(m, "minute"))"
    }

    // MARK: Sounds

    /// The sounds the row names, in the order they're layered: the noise bed, the layers stacked
    /// on it (only with the bed on, as they only play with it), then the binaural beat. Names are
    /// `SoundNames`' ("Brown", "Deep").
    static func soundNames(noiseOn: Bool, noise: String, layers: [String],
                           binauralOn: Bool, binaural: String) -> [String] {
        var names: [String] = []
        if noiseOn { names.append(noise); names.append(contentsOf: layers) }
        if binauralOn { names.append(binaural) }
        return names
    }

    /// "Off", "Brown", "Brown + Deep", and past two names "Brown + Rain + 2 more".
    static func sounds(_ names: [String]) -> String {
        switch names.count {
        case 0: return "Off"
        case 1, 2: return names.joined(separator: " + ")
        default: return "\(names[0]) + \(names[1]) + \(names.count - 2) more"
        }
    }

    /// Every name, for VoiceOver: "Brown and Deep", "Brown, Rain, Ocean and Deep".
    static func soundsSpoken(_ names: [String]) -> String {
        guard let last = names.last else { return "Off" }
        guard names.count > 1 else { return last }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    // MARK: Listening

    /// Where tonight's listening stands, from the player and the queue.
    enum Listening: Equatable {
        /// Nothing loaded or queued, and no shows in the library.
        case noShows
        /// Shows, but nothing loaded or queued.
        case choose
        /// Nothing loaded; this episode waits at the head of the queue.
        case upNext(String)
        case loading
        case failed
        /// Playing, with this long left at the playing speed.
        case playing(String, left: Double)
        case paused(String)
        /// A stream with no end.
        case live(String)
        /// Paused at the end of the episode.
        case finished(String)
    }

    /// `phase` is the player's (`AudioEngine.playerPhase`); `elapsed`, `duration` and `speed`
    /// give the time left while it plays.
    static func listening(loadedTitle: String?, phase: NowPlayingState.Phase, elapsed: Double,
                          duration: Double, speed: Double, nextTitle: String?,
                          libraryEmpty: Bool) -> Listening {
        guard let title = loadedTitle else {
            if let nextTitle { return .upNext(nextTitle) }
            return libraryEmpty ? .noShows : .choose
        }
        switch phase {
        case .ready:
            // Loaded but not yet reporting: what the player says while it gets there.
            return .loading
        case .loading: return .loading
        case .failed: return .failed
        case .live: return .live(title)
        case .paused: return .paused(title)
        case .finished: return .finished(title)
        case .playing:
            let s = speed.isFinite && speed > 0 ? speed : 1
            return .playing(title, left: max(0, duration - elapsed) / s)
        }
    }

    /// The row's value in two parts. The title is the part cut short (at its end, in layout), so
    /// the detail after it always shows: "Ship in a Bottle…" + "58 min left".
    struct Value: Equatable {
        var title: String?
        var detail: String?
    }

    static func listening(_ state: Listening) -> Value {
        switch state {
        case .noShows: return Value(detail: "Add a podcast")
        case .choose: return Value(detail: "Choose an episode")
        case .upNext(let t): return Value(title: "Up next: " + t)
        case .loading: return Value(detail: "Loading…")
        case .failed: return Value(detail: "Couldn't play")
        case .playing(let t, let left): return Value(title: t, detail: timeLeft(left))
        case .paused(let t): return Value(title: t, detail: "paused")
        case .live(let t): return Value(title: t, detail: "live")
        case .finished(let t): return Value(title: t, detail: "finished")
        }
    }

    /// The whole title for VoiceOver, never cut: "Ship in a Bottle, 58 minutes left".
    static func listeningSpoken(_ state: Listening) -> String {
        switch state {
        case .noShows: return "Add a podcast"
        case .choose: return "Choose an episode"
        case .upNext(let t): return "Up next, " + t
        case .loading: return "Loading"
        case .failed: return NowPlayingState.failedCopy
        case .playing(let t, let left): return "\(t), \(timeLeftSpoken(left))"
        case .paused(let t): return "\(t), paused"
        case .live(let t): return "\(t), live"
        case .finished(let t): return "\(t), finished"
        }
    }

    // MARK: Ends

    /// How tonight ends: "All night", "45 min" (set, at rest), "38 min left", "With the episode",
    /// "Sounds only, 42 min left". `remaining` is the sleep timer's (0 when none runs); playing with no
    /// timer is honestly All night, whatever length the ring keeps for the next Play.
    static func ends(remaining: TimeInterval, inTail: Bool, endOfEpisode: Bool,
                     playing: Bool, lengthMinutes: Double) -> String {
        if inTail { return "Sounds only, " + timeLeft(remaining) }
        if remaining > 0 { return endOfEpisode ? "With the episode" : timeLeft(remaining) }
        if playing { return "All night" }
        let length = setLength(lengthMinutes)
        return length > 0 ? "\(length) min" : "All night"
    }

    /// The same, in words: "45 minutes", "38 minutes left".
    static func endsSpoken(remaining: TimeInterval, inTail: Bool, endOfEpisode: Bool,
                           playing: Bool, lengthMinutes: Double) -> String {
        if inTail { return "Sounds only, " + timeLeftSpoken(remaining) }
        if remaining > 0 { return endOfEpisode ? "With the episode" : timeLeftSpoken(remaining) }
        if playing { return "All night" }
        let length = setLength(lengthMinutes)
        return length > 0 ? minutesSpoken(length) : "All night"
    }

    /// The ring's remembered length in whole minutes, 0 for All night (under 5 is All night).
    private static func setLength(_ minutes: Double) -> Int {
        let m = NightRingMath.sanitized(minutes)
        return m >= Double(NightRingMath.step) ? Int(m) : 0
    }

    // MARK: The glance

    /// What the veil's first tap shows under the ember: the night, in the rows' words. On a black
    /// screen there is no "Ends" label beside it, so the episode's end says so in full.
    static func glance(remaining: TimeInterval, inTail: Bool, endOfEpisode: Bool, playing: Bool) -> String {
        guard playing else { return "Sounds off" }
        if inTail { return "Sounds only, " + timeLeft(remaining) }
        if remaining > 0 { return endOfEpisode ? "Ends with the episode" : timeLeft(remaining) }
        return "All night"
    }
}
