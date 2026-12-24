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

/// The late attach's rules (`LateLimiterAttach`): a stream whose track missed the 6 s window gets
/// its tap once the track turns up, on the loaded item only, until the cap. On 2026-12-02 one
/// such stream played about 65 minutes through the phone's speaker with no limiter.
final class LateLimiterAttachTests: XCTestCase {
    private func step(current: Bool = true, mix: Bool = false, dead: Bool = false,
                      track: Bool = false, elapsed: Double = 10,
                      cap: Double = LateLimiterAttach.capSeconds) -> LateLimiterAttach.Step {
        LateLimiterAttach.step(isCurrentItem: current, hasAudioMix: mix, pipelineDead: dead,
                               trackKnown: track, elapsed: elapsed, cap: cap)
    }

    func testAReplacedItemIsDroppedWhateverElseIsTrue() {
        // Item-level news is filed by item: a track for an item a newer load replaced never goes on.
        XCTAssertEqual(step(current: false, track: true), .replaced)
        XCTAssertEqual(step(current: false, mix: true, dead: true, track: true, elapsed: 999), .replaced)
    }

    func testAnItemThatAlreadyHasATapGetsNoSecond() {
        XCTAssertEqual(step(mix: true, track: true), .alreadyTapped)
    }

    func testADeadPlayersItemIsLeftToTheRebuild() {
        // The rebuild loads a fresh item, which gets its own tap.
        XCTAssertEqual(step(dead: true, track: true), .pipelineDead)
    }

    func testTheTapGoesOnWhenTheTrackTurnsUp() {
        XCTAssertEqual(step(track: true, elapsed: 7), .attach)
        // A look that comes late (the app was suspended) still taps a loaded item whose track is known.
        XCTAssertEqual(step(track: true, elapsed: 400), .attach)
    }

    func testItWaitsUntilTheCapThenGivesUp() {
        XCTAssertEqual(LateLimiterAttach.capSeconds, 180, "three minutes, the stall watchdog's ride-out")
        XCTAssertEqual(step(elapsed: 6), .wait)
        XCTAssertEqual(step(elapsed: 179.9), .wait)
        XCTAssertEqual(step(elapsed: 180), .gaveUp)
        XCTAssertEqual(step(elapsed: .nan), .gaveUp, "a clock that isn't a number ends the wait")
        XCTAssertEqual(step(elapsed: 0, cap: 0), .gaveUp)
    }

    func testItLooksQuicklyWhileTheItemLoads() {
        // So the tap goes on as the item becomes ready, before its sound starts: on an item
        // already sounding the mix change pauses it about 0.3 s (simulator).
        XCTAssertEqual(LateLimiterAttach.nextLook(itemStillLoading: true), 0.05)
        XCTAssertEqual(LateLimiterAttach.nextLook(itemStillLoading: false), 1)
    }

    func testALateTapOnASoundingStreamStartsAtItsLevel() {
        // Starting at 0 would dip the voice to silence and ease it back over ~0.36 s.
        XCTAssertEqual(LateLimiterAttach.startLevel(target: 0.42, sounding: true), 0.42)
        // AVPlayer.volume, which carried the level until now, clamps to 0…1.
        XCTAssertEqual(LateLimiterAttach.startLevel(target: 1.4, sounding: true), 1)
        XCTAssertEqual(LateLimiterAttach.startLevel(target: -0.1, sounding: true), 0)
        XCTAssertEqual(LateLimiterAttach.startLevel(target: .nan, sounding: true), 0)
    }

    func testATapThatGoesOnBeforeTheSoundStartsSilent() {
        // Paused, buffering or not yet playing: it eases up with the play's fade-in like any start.
        XCTAssertEqual(LateLimiterAttach.startLevel(target: 0.42, sounding: false), 0)
        XCTAssertEqual(LateLimiterAttach.startLevel(target: 1, sounding: false), 0)
    }

    func testTheLogLines() {
        // TESTING.md §3D.5 looks for the first one in the exported playback log.
        XCTAssertEqual(LateLimiterAttach.attachedLine(afterSeconds: 8.6), "night limiter on: attached late after 9s")
        XCTAssertEqual(LateLimiterAttach.gaveUpLine(afterSeconds: 180.2),
                       "night limiter off: no audio track after 180s, the stream plays on without it")
        XCTAssertEqual(LateLimiterAttach.attachedLine(afterSeconds: .nan), "night limiter on: attached late after 0s")
    }
}

/// A tap put on a playing item must show it's fed before the dead-pipeline watchdog judges it
/// (`LateTapProof`); a tap never fed would otherwise read as a dead pipeline and rebuild a stream
/// that may be playing fine.
final class LateTapProofTests: XCTestCase {
    func testAnyBufferThroughTheTapIsProof() {
        var proof = LateTapProof(pullsAtAttach: 500)
        XCTAssertEqual(proof.observe(pulls: 500, clock: 60, playing: true), .waiting)
        XCTAssertEqual(proof.observe(pulls: 512, clock: 61, playing: true), .fed)
    }

    func testTenSecondsOfPlayWithNothingThroughIsNotTakenUp() {
        var proof = LateTapProof(pullsAtAttach: 7)
        var verdicts: [LateTapProof.Verdict] = []
        for second in 0...10 { verdicts.append(proof.observe(pulls: 7, clock: 100 + Double(second), playing: true)) }
        XCTAssertEqual(Array(verdicts.prefix(10)), Array(repeating: .waiting, count: 10))
        XCTAssertEqual(verdicts.last, .notTakenUp)
    }

    func testTimeNotPlayingHereDoesNotCount() {
        // Paused, buffering, or rendered elsewhere (AirPlay): the tap legitimately idles.
        var proof = LateTapProof(pullsAtAttach: 7)
        for second in 0...30 {
            XCTAssertEqual(proof.observe(pulls: 7, clock: 100 + Double(second), playing: false), .waiting)
        }
        XCTAssertEqual(proof.unfedSeconds, 0)
    }

    func testASeekIsNotPlay() {
        var proof = LateTapProof(pullsAtAttach: 7)
        _ = proof.observe(pulls: 7, clock: 10, playing: true)
        XCTAssertEqual(proof.observe(pulls: 7, clock: 70, playing: true), .waiting, "a jump forward is a seek")
        XCTAssertEqual(proof.observe(pulls: 7, clock: 40, playing: true), .waiting, "and so is one back")
        XCTAssertEqual(proof.unfedSeconds, 0)
    }

    func testPlayEitherSideOfAPauseAddsUp() {
        var proof = LateTapProof(pullsAtAttach: 7)
        for second in 0...6 { _ = proof.observe(pulls: 7, clock: Double(second), playing: true) }
        _ = proof.observe(pulls: 7, clock: 6, playing: false)
        var last: LateTapProof.Verdict = .waiting
        for second in 6...10 { last = proof.observe(pulls: 7, clock: Double(second), playing: true) }
        XCTAssertEqual(last, .notTakenUp)
        XCTAssertEqual(proof.unfedSeconds, 10, accuracy: 0.001)
    }
}

/// The late attach on a real AVPlayer (simulator), like `PodcastLoadHoldTests`: the window forced
/// to miss (`trackLoadWindowSeconds = 0`), a local file whose track the item then knows at once.
@MainActor
final class LateLimiterAttachPlayerTests: XCTestCase {
    private var fileURL: URL!

    override func setUpWithError() throws {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("late-\(UUID().uuidString).wav")
        try PodcastPlayerRebuildTests.quietWav(seconds: 20).write(to: fileURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// A player on its own store (it writes saved places on a stop), with the window missed.
    private func makePlayer() -> PodcastPlayer {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("test.sleepulator.\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let p = PodcastPlayer(storage: StorageManager(directory: dir))
        p.trackLoadWindowSeconds = 0
        return p
    }

    private func waitUntil(_ timeout: TimeInterval = 8, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    private func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    func testAMissedWindowPutsTheTapOnThePlayingItem() async throws {
        let p = makePlayer()
        defer { p.stop() }
        // One look at the start (no track yet), the next 5 s in (room for a slow audio start on CI): well into playback, the case
        // the quick early looks make rare.
        p.lateAttachLookOverride = 5
        var said: [String] = []
        p.onLimiterUnavailable = { said.append("off") }
        p.onLimiterAttachedLate = { said.append("on late") }
        p.play(url: fileURL.absoluteString, id: "late-\(UUID().uuidString)", title: "Late", resume: false)
        let item = try XCTUnwrap(p.currentItem)

        // Mid-play: the item plays untapped first (the miss), then gets its tap.
        var clockAtTap: Double?
        var lastClock = 0.0
        var wentBack = false
        let tapped = await waitUntil(12) {
            let clock = p.currentPositionSeconds ?? 0
            if clock + 0.05 < lastClock { wentBack = true }
            lastClock = clock
            if item.audioMix != nil, clockAtTap == nil { clockAtTap = clock }
            return clockAtTap != nil
        }
        XCTAssertTrue(tapped, "the late attach never put the tap on")
        XCTAssertGreaterThan(clockAtTap ?? 0, 1, "it should land on a stream already playing")
        XCTAssertTrue(item === p.currentItem)
        XCTAssertEqual(item.audioMix?.inputParameters.count, 1, "one tap, for the one audio track")
        XCTAssertEqual(said, ["off", "on late"], "the miss is said, then taken back")

        // The tap is taken up: fed real programme, and the watchdog's hold on it lifts.
        let wallAtTap = Date()
        let fed = await waitUntil(4) {
            let clock = p.currentPositionSeconds ?? 0
            if clock + 0.05 < lastClock { wentBack = true }
            lastClock = clock
            return p.renderHeartbeat.signal > 0 && !p.hasUnprovenLateTap
        }
        XCTAssertTrue(fed, "the tap on the playing item was never fed")
        // A mix set on a sounding item pauses it briefly, then it goes on from the same spot. On the
        // iOS 26 simulator (2026-12-03) the clock stood still about 0.3 s with the player still
        // .playing; a no-attach control didn't pause. Never back, never a restart from the top.
        await settle(1.0)
        let clockAfter = p.currentPositionSeconds ?? 0
        let wall = Date().timeIntervalSince(wallAtTap)
        XCTAssertFalse(wentBack, "the clock went back at the attach")
        XCTAssertGreaterThan(clockAfter, (clockAtTap ?? 0) + 0.3, "it goes on after the attach")
        XCTAssertLessThan(wall - (clockAfter - (clockAtTap ?? 0)), 2.5,
                          "more than a short pause at the attach")
        XCTAssertEqual(p.renderHeartbeat.prepares, 1, "one prepare: the tap went on once")
    }

    func testTheTapGoesOnAsTheItemBecomesReady() async throws {
        // The usual case, with the app's own looks: the tap is on by the time the sound starts, or
        // within a moment of it, not a second into the voice.
        let p = makePlayer()
        defer { p.stop() }
        p.play(url: fileURL.absoluteString, id: "r-\(UUID().uuidString)", title: "Ready", resume: false)
        let item = try XCTUnwrap(p.currentItem)
        var clockAtTap: Double?
        let tapped = await waitUntil(8) {
            if item.audioMix != nil, clockAtTap == nil { clockAtTap = p.currentPositionSeconds ?? 0 }
            return clockAtTap != nil
        }
        XCTAssertTrue(tapped)
        XCTAssertLessThan(clockAtTap ?? 99, 0.5, "the early looks should catch the item as it becomes ready")
        let fed = await waitUntil(4) { p.renderHeartbeat.signal > 0 && !p.hasUnprovenLateTap }
        XCTAssertTrue(fed)
    }

    func testANewLoadNeverTapsTheItemItReplaced() async throws {
        let p = makePlayer()
        defer { p.stop() }
        var lateAttaches = 0
        p.onLimiterAttachedLate = { lateAttaches += 1 }
        p.lateAttachLookOverride = 0.5                // A's second look comes well after the switch
        p.play(url: fileURL.absoluteString, id: "a-\(UUID().uuidString)", title: "A", resume: false)
        let a = try XCTUnwrap(p.currentItem)
        // A's load is in and its late wait has begun (it can't know the track this soon).
        let inA = await waitUntil { p.hasPlayer && !p.isLoadingItem }
        XCTAssertTrue(inA)
        XCTAssertNil(a.audioMix)

        p.play(url: fileURL.absoluteString, id: "b-\(UUID().uuidString)", title: "B", resume: false)
        let b = try XCTUnwrap(p.currentItem)
        let bTapped = await waitUntil(8) { b.audioMix != nil }
        XCTAssertTrue(bTapped, "the new item gets its own late tap")
        await settle(1.5)                             // past A's next look, had it still been waiting
        XCTAssertNil(a.audioMix, "the replaced item must never get a tap")
        XCTAssertEqual(lateAttaches, 1)
    }

    func testAStopDoesNotEndTheWait() async throws {
        // The item stays loaded after the timer's stop: a later play of it should be softened too.
        let p = makePlayer()
        var said: [String] = []
        p.onLimiterUnavailable = { said.append("off") }
        p.onLimiterAttachedLate = { said.append("on late") }
        p.play(url: fileURL.absoluteString, id: "s-\(UUID().uuidString)", title: "Stopped", resume: false)
        let item = try XCTUnwrap(p.currentItem)
        p.stop()                                      // inside the load: it lands held, paused
        let tapped = await waitUntil(8) { item.audioMix != nil }
        XCTAssertTrue(tapped, "the held item still gets its tap")
        XCTAssertEqual(said, ["off", "on late"])
        XCTAssertLessThan(p.currentPositionSeconds ?? 0, 0.3, "a tap going on doesn't start it")

        p.resume()                                    // and a later play goes through the tap
        let fed = await waitUntil(6) { p.renderHeartbeat.signal > 0 && !p.hasUnprovenLateTap }
        XCTAssertTrue(fed)
        p.stop()
    }

    /// Value: protects=the "limiter off" line goes once a rebuild's item has its tap; fails_when=a
    /// rebuild attaches without telling the owner; why_new=only late attaches were told; seam=none
    func testARebuildThatGetsItsTapTakesBackTheMiss() async throws {
        let p = makePlayer()
        defer { p.stop() }
        p.lateAttachCapSeconds = 0                    // the miss stands: no late attach
        var said: [String] = []
        p.onLimiterUnavailable = { said.append("off") }
        p.onLimiterAttachedLate = { said.append("on") }
        p.play(url: fileURL.absoluteString, id: "m-\(UUID().uuidString)", title: "Rebuilt", resume: false)
        let playing = await waitUntil { (p.currentPositionSeconds ?? 0) > 0.5 }
        XCTAssertTrue(playing)
        XCTAssertEqual(said, ["off"])

        p.trackLoadWindowSeconds = PodcastPlayer.trackLoadTimeoutSeconds
        p.handleMediaServicesReset()
        if p.needsRebuild { p.resume() }
        let tapped = await waitUntil { p.currentItem?.audioMix != nil }
        XCTAssertTrue(tapped)
        let told = await waitUntil { said == ["off", "on"] }
        XCTAssertTrue(told, "\(said)")
    }

    func testPastTheCapTheStreamPlaysOnWithoutTheTap() async throws {
        let p = makePlayer()
        defer { p.stop() }
        p.lateAttachCapSeconds = 0
        var said: [String] = []
        p.onLimiterUnavailable = { said.append("off") }
        p.onLimiterAttachedLate = { said.append("on late") }
        p.play(url: fileURL.absoluteString, id: "c-\(UUID().uuidString)", title: "Capped", resume: false)
        let item = try XCTUnwrap(p.currentItem)
        let playing = await waitUntil { (p.currentPositionSeconds ?? 0) > 1.5 }
        XCTAssertTrue(playing, "it plays, untapped")
        XCTAssertNil(item.audioMix)
        XCTAssertEqual(said, ["off"])
        XCTAssertEqual(p.renderHeartbeat.pulls, 0, "no tap, nothing through one")
    }
}

