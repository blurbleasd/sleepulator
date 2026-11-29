import XCTest
@testable import Sleepulator

/// The Night Limiter's softening stage (`NightLeveler`), fed steady tones. Speech-like tuning
/// was done offline; these pin the shape: what it leaves alone, how far it brings a loud passage
/// down, how fast it bites and lets go, and that a bad sample can't wedge it.
final class NightLevelerTests: XCTestCase {
    private let sr: Float = 48000

    /// Plays a sine of `rmsDB` (dBFS RMS) through the leveler and returns what comes out.
    private func play(_ leveler: inout NightLeveler, rmsDB: Float, seconds: Float) -> [Float] {
        let amp = powf(10, rmsDB / 20) * sqrtf(2)
        let n = Int(seconds * sr)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let x = amp * sinf(2 * .pi * 220 * Float(i) / sr)
            out[i] = x * leveler.next(left: x, right: x)
        }
        return out
    }

    private func rmsDB(_ x: ArraySlice<Float>) -> Float {
        let ms = x.reduce(Float(0)) { $0 + $1 * $1 } / Float(x.count)
        return 10 * log10f(max(ms, 1e-20))
    }

    private func db(_ gain: Float) -> Float { 20 * log10f(gain) }

    func testBelowTheThresholdNothingChanges() {
        var leveler = NightLeveler(sampleRate: sr)
        _ = play(&leveler, rmsDB: NightLeveler.thresholdDB - 6, seconds: 2)
        XCTAssertEqual(leveler.gain, 1, accuracy: 0.001)
    }

    func testALoudPassageComesOutCloseToAQuietOne() {
        var leveler = NightLeveler(sampleRate: sr)
        let quiet = play(&leveler, rmsDB: -20, seconds: 4)
        let loud = play(&leveler, rmsDB: -10, seconds: 4)
        let quietOut = rmsDB(quiet[(quiet.count - Int(sr))...])
        let loudOut = rmsDB(loud[(loud.count - Int(sr))...])
        // 10 dB louder going in, ratio 10 above the threshold: about 1 dB louder coming out.
        XCTAssertLessThan(loudOut - quietOut, 2, "the loud passage still stands out")
        XCTAssertGreaterThan(loudOut - quietOut, 0, "louder in stays a little louder out")
        XCTAssertLessThan(loudOut, -10 - 10, "the loud passage loses at least 10 dB")
    }

    func testItNeverCutsMoreThanMaxCut() {
        var leveler = NightLeveler(sampleRate: sr)
        _ = play(&leveler, rmsDB: -3, seconds: 3)       // would want ~19 dB off
        XCTAssertEqual(db(leveler.gain), -NightLeveler.maxCutDB, accuracy: 0.2)
    }

    func testItBitesFastAndLetsGoSlowly() {
        var leveler = NightLeveler(sampleRate: sr)
        _ = play(&leveler, rmsDB: -10, seconds: 3)
        let settled = db(leveler.gain)

        var bite = NightLeveler(sampleRate: sr)
        _ = play(&bite, rmsDB: -10, seconds: 0.2)
        XCTAssertLessThan(db(bite.gain), settled * 0.8, "most of the cut lands within 200 ms")

        _ = play(&leveler, rmsDB: -90, seconds: 0.3)
        XCTAssertLessThan(db(leveler.gain), settled * 0.5, "it doesn't snap back in a pause between words")
        _ = play(&leveler, rmsDB: -90, seconds: 8)
        XCTAssertGreaterThan(leveler.gain, 0.99, "it lets go fully in a long quiet")
    }

    func testABadSampleCannotWedgeIt() {
        var leveler = NightLeveler(sampleRate: sr)
        _ = play(&leveler, rmsDB: -10, seconds: 1)
        XCTAssertTrue(leveler.next(left: .nan, right: .nan).isFinite)
        XCTAssertTrue(leveler.next(left: .infinity, right: 0).isFinite)
        _ = play(&leveler, rmsDB: -40, seconds: 8)
        XCTAssertGreaterThan(leveler.gain, 0.99, "after a NaN it recovers instead of muting the night")
    }

    func testTheTimingFollowsTheSampleRate() {
        var at44 = NightLeveler(sampleRate: 44100)
        var at48 = NightLeveler(sampleRate: 48000)
        // 60 ms in, the cut is still landing, so a coefficient that ignored the rate would show.
        for i in 0..<Int(0.06 * 44100) { let x: Float = 0.3 * sinf(Float(i) * 0.03); _ = at44.next(left: x, right: x) }
        for i in 0..<Int(0.06 * 48000) { let x: Float = 0.3 * sinf(Float(i) * 0.03); _ = at48.next(left: x, right: x) }
        XCTAssertLessThan(db(at48.gain), -1, "the cut has started")
        XCTAssertEqual(db(at44.gain), db(at48.gain), accuracy: 0.25, "60 ms is 60 ms at either rate")
    }
}
