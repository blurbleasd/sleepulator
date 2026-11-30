import Foundation

/// The Night Limiter's softening stage: a feed-forward RMS leveler that runs ahead of the tap's
/// peak ceiling (`PodcastPlayer.makeLimiterTap`).
///
/// The ceiling alone (-3 dBFS) can't tell a loud ad from the show. Published podcasts and the
/// ads inserted into them both peak near -1 dBFS; an ad is louder by density, not by peak. An
/// offline run of the tap's loop on synthetic speech took 0 dB off an ad 5 dB louder than the
/// show. This rides the level instead: above `thresholdDB` (RMS, dBFS) every 10 dB in comes out
/// as 1 dB, never more than `maxCutDB` off. It bites in about 70 ms and lets go over about
/// 1.5 s, so it follows an ad or a sting without pumping on syllables.
///
/// Tuned offline on that synthetic speech (a mastered show at about -19 dB, an ad 5 dB louder at
/// the same peak): the ad comes out about 2 dB louder than the show instead of 5, its first
/// 100 ms hits about 4 dB over the show instead of 7, and the show itself plays about 7 dB
/// quieter. Not yet heard on a phone (TESTING.md §3D).
///
/// Real-time safe: `next` is plain arithmetic and one `powf`, with no allocation, lock or log.
/// It lives inside the tap's `LimiterState`; `init(sampleRate:)` runs in the tap's `init` and
/// `prepare` callbacks, never on the render thread.
nonisolated struct NightLeveler {
    static let thresholdDB: Float = -24
    static let ratio: Float = 10
    static let maxCutDB: Float = 15
    static let detectSeconds: Float = 0.03
    static let attackSeconds: Float = 0.04
    static let releaseSeconds: Float = 1.5

    /// The gain `next` last returned (1 = untouched).
    private(set) var gain: Float = 1
    private var meanSquare: Float = 0
    private let thresholdMS: Float
    private let exponent: Float
    private let floorGain: Float
    private let detectCoef: Float
    private let attackCoef: Float
    private let releaseCoef: Float

    init(sampleRate: Float) {
        let sr = max(sampleRate, 8000)
        thresholdMS = powf(10, Self.thresholdDB / 10)
        exponent = (1 / Self.ratio - 1) / 2          // gain = (ms / thresholdMS) ^ exponent
        floorGain = powf(10, -Self.maxCutDB / 20)
        detectCoef = 1 - expf(-1 / (Self.detectSeconds * sr))
        attackCoef = 1 - expf(-1 / (Self.attackSeconds * sr))
        releaseCoef = 1 - expf(-1 / (Self.releaseSeconds * sr))
    }

    /// Back to untouched (gain 1, nothing in the detector), keeping the tuning.
    mutating func reset() {
        gain = 1
        meanSquare = 0
    }

    /// Advances one frame and returns the gain to apply to it. For mono, pass the sample twice.
    @inline(__always)
    mutating func next(left: Float, right: Float) -> Float {
        meanSquare += ((left * left + right * right) * 0.5 - meanSquare) * detectCoef
        // Flushes the silent tail before it turns denormal; a NaN fails the test too, so one
        // bad sample can't stick in the detector and mute the rest of the night.
        if !(meanSquare >= 1e-12) { meanSquare = 0 }
        let target = meanSquare > thresholdMS ? max(floorGain, powf(meanSquare / thresholdMS, exponent)) : 1
        gain += (target - gain) * (target < gain ? attackCoef : releaseCoef)
        return gain
    }
}
