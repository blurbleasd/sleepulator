import Foundation

/// How playback begins from rest, for the orb and the Ends page's Play alike: resume the last mix,
/// the first-run layered bed, or the transport's own resume (which always lands on at least the
/// noise bed). The choice is `SessionGuards.begin`'s; this runs it.
enum SessionStart {
    /// Set by the first session started from here; until then, Play starts the layered first bed.
    static let firstSessionKey = "hasStartedFirstSession"

    /// The mix the orb's and the Ends page's Play would resume, if it holds anything.
    static func resumableMix(_ audio: AudioEngine) -> SavedMix? {
        audio.mixStore.lastMix.flatMap { $0.noiseOn || $0.binauralOn || $0.podcastUrl != nil ? $0 : nil }
    }

    /// A podcast with sounds under it: what plays now or, at rest, what Play would start. The tail
    /// needs both (`SleepTimerService.tailEligibleFn`).
    static func hasPodcastAndSounds(_ audio: AudioEngine) -> Bool {
        if !audio.isAnythingPlaying, let mix = resumableMix(audio) {
            return mix.podcastUrl != nil && (mix.noiseOn || mix.binauralOn)
        }
        return (audio.podcastInSession || audio.podcastIsPlayingOrStarting) && (audio.noiseOn || audio.binauralOn)
    }

    /// Decided now, run later (the breathing on-ramp may hold it), and only then counted as the
    /// first session.
    static func resolve(audio: AudioEngine) -> () -> Void {
        let mix = resumableMix(audio)
        let begin = SessionGuards.begin(hasResumableMix: mix != nil,
                                        firstSessionStarted: UserDefaults.standard.bool(forKey: firstSessionKey))
        return {
            UserDefaults.standard.set(true, forKey: firstSessionKey)
            switch begin {
            case .resume: if let mix { audio.resumeMix(mix) }
            case .firstBed: audio.startDefaultMix()
            case .transport: audio.toggleMasterTransport()
            }
        }
    }

    /// The timer page's Play: the mix, then its countdown, so a sleep timer never runs over
    /// silence. The page has already set the ring to `minutes` (or All night when nil), so the
    /// engine's session-start rule times the night as the mix begins; the timer is started here
    /// only if that didn't (no churn). All night starts no timer. A countdown left running by a
    /// pause is ended first: the session-start rule keeps a running one, so the length just picked
    /// was ignored and the old deadline stopped the sound. Even with none running now: it may have
    /// run out during the on-ramp, and the cancel also forgets that (no 15 minutes over the pick).
    static func resolve(audio: AudioEngine, timedFor minutes: Int?) -> () -> Void {
        let begin = resolve(audio: audio)
        return {
            if minutes != nil { audio.sleepTimer.cancelTimer() }
            begin()
            if let minutes, audio.sleepTimer.timerRemaining <= 0 { audio.sleepTimer.startSleepTimer(minutes: minutes) }
        }
    }
}
