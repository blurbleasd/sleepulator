import XCTest
@testable import Sleepulator

/// The podcast limiter tap's sound path (`LimiterDSP`), fed buffers shaped like AVPlayer's.
///
/// On 2026-11-30 a second pair of headphones connected and left mid-episode, and the podcast came
/// back silent with its clock running, the tap still fed real programme and the level at 0.98,
/// until a new episode loaded. The tap's Sleep EQ filters are recursive, so one NaN or infinite
/// sample stayed in them for good, and the limiter's clamp turned the NaN after it into a flat +1.
/// These pin the fix: such a sample is played as silence, bad state is put back, and only the
/// frames the source provided are touched.
final class LimiterTapTests: XCTestCase {
    private let sr: Float = 44100
    private let frames = 4096

    /// A tap as the phone had it that morning: limiter on, Sleep EQ on at 1.975, level 0.98,
    /// already eased in.
    private func makeState(limiter: Bool = true, eq: Bool = true) -> UnsafeMutablePointer<LimiterState> {
        let s = UnsafeMutablePointer<LimiterState>.allocate(capacity: 1)
        s.initialize(to: .fresh())
        s.pointee.prepare(sampleRate: sr)
        s.pointee.enabled = limiter ? 1 : 0
        s.pointee.eqEnabled = eq ? 1 : 0
        s.pointee.eqIntensity = 1.975
        s.pointee.volTarget = 0.98
        s.pointee.volume = 0.98
        addTeardownBlock {
            s.deinitialize(count: 1)
            s.deallocate()
        }
        return s
    }

    /// Interleaved stereo programme: a 220 Hz tone at -20 dBFS peak, continuing from frame `start`.
    private func tone(start: Int) -> [Float] {
        var buf = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            let x = 0.1 * sinf(2 * .pi * 220 * Float(start + i) / sr)
            buf[2 * i] = x
            buf[2 * i + 1] = x
        }
        return buf
    }

    /// Runs `buffers` buffers of the tone through the tap, letting `spoil` damage each one first.
    /// `process` says how many frames of each buffer the tap is given.
    private func run(_ state: UnsafeMutablePointer<LimiterState>, buffers: Int,
                     process: Int? = nil,
                     spoil: (Int, inout [Float]) -> Void = { _, _ in }) -> (out: [[Float]], reports: [TapBufferReport]) {
        var outs: [[Float]] = []
        var reports: [TapBufferReport] = []
        for b in 0..<buffers {
            var buf = tone(start: b * frames)
            spoil(b, &buf)
            let n = process ?? frames
            let report = buf.withUnsafeMutableBufferPointer { p in
                LimiterDSP.process(state, left: p.baseAddress!, right: p.baseAddress! + 1, frames: n, stride: 2)
            }
            outs.append(buf)
            reports.append(report)
        }
        return (outs, reports)
    }

    private func rmsDB(_ x: [Float]) -> Float {
        let ms = x.reduce(Float(0)) { $0 + $1 * $1 } / Float(x.count)
        return 10 * log10f(max(ms, 1e-20))
    }

    private func mean(_ x: [Float]) -> Float { x.reduce(0, +) / Float(x.count) }

    /// The programme is back as it would have been: same level, centred on zero (not the flat
    /// +1 the old clamp made of a NaN), every sample a number in range.
    private func assertPlaysLikeClean(_ out: [Float], clean: [Float], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(out.allSatisfy { $0.isFinite && abs($0) <= 1 }, "every sample a number in range", file: file, line: line)
        XCTAssertEqual(rmsDB(out), rmsDB(clean), accuracy: 0.5, "level back to the clean run's", file: file, line: line)
        XCTAssertEqual(mean(out), 0, accuracy: 0.01, "no flat offset", file: file, line: line)
        XCTAssertGreaterThan(rmsDB(out), -60, "audible", file: file, line: line)
    }

    // MARK: - The morning's failure

    func testOneNaNSampleNoLongerMutesTheRestOfTheEpisode() {
        let clean = run(makeState(), buffers: 12).out
        let (out, reports) = run(makeState(), buffers: 12) { b, buf in
            if b == 2 { buf[200] = .nan }               // one left-channel sample, early on
        }
        XCTAssertEqual(reports[2].repaired, 1)
        XCTAssertFalse(reports[2].healed, "cleaned at the door, nothing inside went bad")
        XCTAssertTrue(out[2].allSatisfy(\.isFinite))
        XCTAssertGreaterThan(reports[11].outputPeak, 1e-5)
        assertPlaysLikeClean(out[11], clean: clean[11])
    }

    func testAnInfiniteSampleToo() {
        let clean = run(makeState(), buffers: 12).out
        let (out, reports) = run(makeState(), buffers: 12) { b, buf in
            if b == 2 { buf[300] = .infinity; buf[301] = -.infinity }
        }
        XCTAssertEqual(reports[2].repaired, 2)
        assertPlaysLikeClean(out[11], clean: clean[11])
    }

    func testWithTheLimiterOffANaNPlaysAsSilenceNotNaN() {
        let clean = run(makeState(limiter: false), buffers: 12).out
        let (out, _) = run(makeState(limiter: false), buffers: 12) { b, buf in
            if b == 2 { buf[200] = .nan; buf[201] = .nan }
        }
        XCTAssertTrue(out[2].allSatisfy(\.isFinite), "no clamp to catch it: it never reaches the output")
        assertPlaysLikeClean(out[11], clean: clean[11])

        // With nothing in the path but the level, the bad sample is exactly silence.
        let bare = makeState(limiter: false, eq: false)
        let (plain, _) = run(bare, buffers: 1) { _, buf in buf[200] = .nan }
        XCTAssertEqual(plain[0][200], 0)
    }

    func testMonoToo() {
        let s = makeState()
        var buf = [Float](repeating: 0.05, count: frames)
        buf[10] = .nan
        let report = buf.withUnsafeMutableBufferPointer { p in
            LimiterDSP.process(s, left: p.baseAddress!, right: nil, frames: frames, stride: 1)
        }
        XCTAssertEqual(report.repaired, 1)
        XCTAssertFalse(report.healed)
        XCTAssertTrue(buf.allSatisfy(\.isFinite))
    }

    // MARK: - Garbage past the frames provided

    /// A short read: the source filled the first 1000 frames, the rest of the buffer is memory it
    /// didn't touch this time. The tap leaves that alone.
    func testOnlyTheFramesTheSourceProvidedAreTouched() {
        let provided = 1000
        let n = LimiterDSP.framesToProcess(requested: frames, provided: provided, capacity: frames)
        XCTAssertEqual(n, provided)
        let (out, reports) = run(makeState(), buffers: 1, process: n) { _, buf in
            for i in (provided * 2)..<buf.count { buf[i] = i.isMultiple(of: 3) ? .nan : 3e38 }
        }
        XCTAssertEqual(reports[0].repaired, 0)
        let tail = out[0][(provided * 2)...]
        XCTAssertTrue(tail.enumerated().allSatisfy { i, x in
            let j = provided * 2 + i
            return j.isMultiple(of: 3) ? x.isNaN : x == 3e38
        }, "untouched past the frames provided")
    }

    /// And if garbage does reach the filters, it still can't stick.
    func testGarbageRunThroughTheFiltersStillCantStick() {
        let clean = run(makeState(), buffers: 12).out
        let (out, reports) = run(makeState(), buffers: 12) { b, buf in
            guard b == 2 else { return }
            for i in 2000..<buf.count { buf[i] = i.isMultiple(of: 3) ? .nan : (i.isMultiple(of: 2) ? 3e38 : -1e20) }
        }
        XCTAssertEqual(reports[2].repaired, frames * 2 - 2000, "every one of them played as silence")
        XCTAssertFalse(reports[2].healed)
        assertPlaysLikeClean(out[11], clean: clean[11])
    }

    func testFramesToProcess() {
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: 4096, capacity: 4096), 4096)
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: 512, capacity: 4096), 512)
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: 9000, capacity: 4096), 4096)
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: 4096, capacity: 1024), 1024)
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: 0, capacity: 4096), 0)
        XCTAssertEqual(LimiterDSP.framesToProcess(requested: 4096, provided: -1, capacity: 4096), 0)
    }

    // MARK: - Bad state is put back

    func testPoisonedStateIsPutBackAfterOneBuffer() {
        let clean = run(makeState(), buffers: 12).out
        let s = makeState()
        s.pointee.lpHighL = .nan
        s.pointee.lpLowR = .infinity
        s.pointee.gain = .nan
        s.pointee.volume = .nan
        let (out, reports) = run(s, buffers: 12)
        XCTAssertTrue(reports[0].healed)
        XCTAssertTrue(out[0].allSatisfy { $0.isFinite && abs($0) <= 1 }, "nothing that isn't a number leaves, even then")
        XCTAssertFalse(reports[1].healed, "once put back, it stays good")
        assertPlaysLikeClean(out[11], clean: clean[11])
    }

    func testTheClampPlaysANaNAsSilence() {
        XCTAssertEqual(LimiterDSP.clampUnit(.nan), 0)
        XCTAssertEqual(LimiterDSP.clampUnit(2), 1)
        XCTAssertEqual(LimiterDSP.clampUnit(-3), -1)
        XCTAssertEqual(LimiterDSP.clampUnit(0.5), 0.5)
        XCTAssertEqual(LimiterDSP.clampUnit(.infinity), 1)
    }

    // MARK: - Unchanged

    /// With the limiter and the EQ off and the level settled at full, the tap passes the
    /// programme through bit for bit.
    func testCleanProgrammeIsUntouchedWithEverythingOff() {
        let s = makeState(limiter: false, eq: false)
        s.pointee.volTarget = 1
        s.pointee.volume = 1
        let input = tone(start: 0)
        let (out, reports) = run(s, buffers: 1)
        XCTAssertEqual(out[0], input)
        XCTAssertEqual(reports[0].repaired, 0)
        XCTAssertEqual(reports[0].sourcePeak, reports[0].outputPeak)
    }

    func testPrepareStartsTheFiltersCleanForTheNewRate() {
        var state = LimiterState.fresh()
        // The values the tap's init used to spell out for 48 kHz.
        XCTAssertEqual(state.aHigh, 0.4076, accuracy: 0.0001)
        XCTAssertEqual(state.aLow, 0.0207, accuracy: 0.0001)
        XCTAssertEqual(state.volCoef, 0.000174, accuracy: 0.000001)
        XCTAssertEqual(state.volume, 0, "a new tap eases in")
        state.lpHighL = 0.3
        state.lpLowR = -0.2
        state.gain = 0.5
        state.prepare(sampleRate: 44100)
        XCTAssertEqual(state.sampleRate, 44100)
        XCTAssertEqual(state.lpHighL, 0)
        XCTAssertEqual(state.lpLowR, 0)
        XCTAssertEqual(state.gain, 1)
        XCTAssertGreaterThan(state.aHigh, 0.4076, "a lower rate needs a larger step")
        state.prepare(sampleRate: 0)
        XCTAssertEqual(state.sampleRate, 44100, "a format with no rate changes nothing")
    }
}
