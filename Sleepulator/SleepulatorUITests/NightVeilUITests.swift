import XCTest

/// The night veil and Focus's readout are view wiring with no pure rule behind them
/// (`SessionGuards` holds the rules, ContentView / FocusSessionReadout the wiring), so only a
/// running app shows them working: the veil dropping over an untimed night, the 3am glance on the
/// first tap, the second tap bringing Home's controls back, and the readout naming the sounds once.
///
/// Settings ride the launch arguments (the argument domain), so the veil test changes no persisted
/// mode or night length (the unit tests run hosted in this same app and read both). The Focus test
/// switches modes through the switcher, which persists, so a teardown block puts it back in Sleep.
final class NightVeilUITests: XCTestCase {

    /// Skips the first-run and "the timer moved" cards and the breathing on-ramp, whatever the
    /// simulator last saw. Plist literals: the app reads some of these with `as? Bool`.
    /// Moving scenes off too: with the scenes, orb and ring redrawing every frame the app never
    /// idles, and on a loaded CI runner XCUITest waited up to 4 s for it before each tap, long
    /// enough for Home's controls to fade under it. Nothing here tests motion.
    private static let quietHome = [
        "-uiTestIsolated", "<true/>",                       // throwaway night store, no rating ask
        "-hasCompletedFirstRun", "<true/>",
        "-hasSeenNightRingTip", "<true/>",
        "-hasStartedFirstSession", "<true/>",
        "-breathingOnRamp", "<false/>",
        "-ambientMotion", "<false/>",
    ]

    private static let veilLabel = "Screen dimmed for sleep. Tap to wake."

    /// How long the glance shows here, a Debug-only launch argument (`-veilGlanceSeconds`): a real
    /// night's is 6 s, pinned by a unit test. Between this test's two taps CI once spent 5 s on one
    /// accessibility query, and once XCUITest held the wake tap ~7 s for a system banner; either
    /// pushed the wake past the real glance, where it's a fresh glance by design.
    private static let glanceSeconds: TimeInterval = 40
    /// The glance and its 2 s fade (`SessionGuards.glanceFade`): a tap inside it wakes.
    private static let glanceWindow = glanceSeconds + 2

    /// The noise bed's switch in the mixer is labelled with the noise's name (Sleep's and Focus's
    /// palettes, as `WarmMixerRow` titles them).
    private static let noiseNames = ["Brown", "Rain", "Ocean", "Pink", "Green", "Forest",
                                     "Fan", "White", "Gray"]

    // Value: protects=an All-night Sleep session gets the veil a set delay after the last touch (60 s; 15 s here), tap 1 is a glance, tap 2 brings Home's controls back and restarts their fade; fails_when=the veil only drops under a timer, the 1st tap wakes outright, or the 2nd leaves the "Show controls" layer over hidden controls; why_new=ContentView's scheduleDim/veilTapped wiring had no test (SessionGuardsTests pin the rules, not the overlay or the tap sequence); seam=-veilDelaySeconds, -veilGlanceSeconds (Debug-only); no_claim=the real 6 s + 2 s glance (VeilDelayTests pins it)
    @MainActor
    func testAllNightVeilThenGlanceThenWake() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // An untimed night in Sleep with the veil on, for this launch only. The veil drops 15 s
        // after the last touch rather than the real minute (a Debug-only override): the rules
        // don't change with the delay, and waiting out the minute made this the slowest test.
        app.launchArguments = Self.quietHome + [
            "-nightLengthMinutes", "<real>0</real>",
            "-focusMode", "<false/>",
            "-autoNightDim", "<true/>",
            "-veilDelaySeconds", "<real>15</real>",
            "-veilGlanceSeconds", "<real>\(Self.glanceSeconds)</real>",
        ]
        app.launch()

        let wake = app.buttons["Show controls"]
        let pause = app.buttons["Pause all audio"]
        let veil = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", Self.veilLabel)).firstMatch

        XCTAssertTrue(app.buttons["tonightSounds"].waitForExistence(timeout: 15), "No Sleep Home")
        // The last touch is the sheet's close: the veil's delay runs from there.
        startNoiseFromTheMixer(app)

        // Sleep's controls fade 3 s into a session: that wake layer proves the session is live
        // (the screensaver only engages over one) and that the query below can see it.
        XCTAssertTrue(wake.waitForExistence(timeout: 10), "No screensaver over the session")

        // A slow runner's looks after the wake tap can all come too late to tell (see
        // lookAfterTheWake): then go round once more. The veil drops again 15 s after that tap.
        var look = veilGlanceThenWake(app, veil: veil, wake: wake)
        if look == .tooLateToTell { look = veilGlanceThenWake(app, veil: veil, wake: wake) }
        XCTAssertNotEqual(look, .tooLateToTell,
                          "Runner too slow: twice, no look after the wake tap came before the controls' 3 s fade")
        XCTAssertEqual(look, .woke, "The second tap left the screensaver's \"Show controls\" layer over Home's controls")
        XCTAssertTrue(pause.exists, "The orb stopped offering Pause after the wake")

        // And the controls' idle fade restarted: they settle back to the scene 3 s later.
        XCTAssertTrue(wake.waitForExistence(timeout: 8), "Home's idle fade didn't restart after the wake")
        // Left playing: the next test's launch ends the session, and nothing it leaves persists.
        // Pausing here meant a wake tap then Pause inside Sleep's 3 s fade, and a slow CI runner
        // took longer than that between the two taps every round, so the test failed after
        // checking everything it's for. (Focus's test pauses inside its 10 s fade, and asserts it.)
    }

    // Value: protects=an idle Tonight sheet closes and the veil drops over it, as the old player's did; fails_when=ContentView stops counting the sheet (veilTimeout's idleSheetUp), so the lit page waits all night; why_new=the sheet moved to ContentView and step 1's made the veil wait; seam=-veilDelaySeconds (Debug-only)
    @MainActor
    func testAnIdleListeningPageClosesForTheVeil() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = Self.quietHome + [
            "-nightLengthMinutes", "<real>0</real>",
            "-focusMode", "<false/>",
            "-autoNightDim", "<true/>",
            "-veilDelaySeconds", "<real>15</real>",
        ]
        app.launch()
        let page = app.buttons["tonightPageListening"]
        let veil = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", Self.veilLabel)).firstMatch
        XCTAssertTrue(app.buttons["tonightSounds"].waitForExistence(timeout: 15), "No Sleep Home")
        // Sounds on, and the sheet left up, turned to Listening: that tap is the last touch.
        startNoiseFromTheMixer(app, leaveSheetUp: true)
        for _ in 0..<3 where !page.isSelected {
            page.tap()
            _ = waitUntil(timeout: 3) { page.isSelected }
        }
        XCTAssertTrue(page.isSelected, "The sheet didn't turn to Listening")
        XCTAssertTrue(veil.waitForExistence(timeout: 35), "No veil: the idle sheet held it off")
        XCTAssertTrue(page.waitForNonExistence(timeout: 5), "The sheet stayed lit over the veil")
    }

    /// What the looks after the veil's wake tap saw (`lookAfterTheWake`).
    private enum WakeLook { case woke, screensaverStayed, tooLateToTell }

    /// One round of the night veil: it drops 15 s after the last touch, the first tap glances and
    /// the second wakes. Returns what the looks after the wake tap saw, once the veil has lifted.
    @MainActor
    private func veilGlanceThenWake(_ app: XCUIApplication, veil: XCUIElement, wake: XCUIElement) -> WakeLook {
        // No timer runs (All night), yet the veil still drops after the last touch (15 s here).
        XCTAssertTrue(veil.waitForExistence(timeout: 35), "No veil over an untimed night")
        // XCUITest lists the veil the moment it's inserted, at the start of its 0.8 s fade-in, when
        // a tap doesn't reach it yet (CI tapped there, and the glance came a tap late, so the
        // "wake" tap only glanced). A sleepy tap lands on a screen already black: let it settle.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        // (Not asserted: that only the veil answers "Wake" under it. XCUITest on iOS 26 still lists
        // SwiftUI elements hidden from accessibility, even Home's opacity-0 chrome, so it can't
        // tell; TESTING.md §Q.5 checks it with Voice Control on a device.)

        // A sleepy tap anywhere on the black.
        let tapPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))

        // First tap: the glance. The veil stays (the glance itself is hidden from accessibility, so
        // the test reads it off the screen: its dim line, brighter than the caption). A loaded simulator sometimes
        // drops a synthesized tap (CLAUDE.md); then nothing lights, and the later "wake" tap only
        // glanced, so the test failed on the wake (once with two simulators running). Go round
        // once more only when nothing lit. A "first tap wakes" regression lights the whole scene,
        // skips the retry and still fails the veil check below.
        XCTAssertFalse(screenIsLit(), "Something brighter than the caption shows on the veil before the first tap")
        // Taken before the tap: the touch lands after it, so the gap below can only be overstated.
        var firstTap = Date()
        tapPoint.tap()
        if !waitUntil(timeout: 2, { self.screenIsLit() }) {
            // Let any glance that did start run out first, so the retry reads as a fresh glance,
            // never as the wake a slow-to-light glance would make it.
            RunLoop.current.run(until: firstTap.addingTimeInterval(Self.glanceWindow + 0.5))
            firstTap = Date()
            tapPoint.tap()
            XCTAssertTrue(waitUntil(timeout: 2) { self.screenIsLit() }, "The first tap showed no glance, twice")
        }
        // Held past the veil's 1.6 s fade-out, so a wake in progress can't pass for a glance.
        XCTAssertTrue(holds(for: 2) { veil.exists }, "The first tap woke the screen instead of a glance")

        // Second tap, while the glance shows or fades (`glanceWindow`, SessionGuards.veilTap): the
        // veil lifts and Home's controls are back and take taps, not a bare scene behind the
        // screensaver's "Show controls" layer that needs a third tap.
        let tapped = Date()
        tapPoint.tap()
        let tapReturned = Date()
        let look = lookAfterTheWake(wake, tapped: tapped, tapReturned: tapReturned)
        // Measured once the tap has returned: XCUITest can hold a tap (the banner did), so a check
        // before it can't say when the touch landed. Both touches fell inside this span.
        let gap = tapReturned.timeIntervalSince(firstTap)
        XCTAssertLessThan(gap, Self.glanceWindow, "Runner too slow: the wake tap may have landed after the glance (\(gap) s)")
        // The veil goes for good (its delay restarts from the tap), so it's checked after the look.
        XCTAssertTrue(waitUntil(timeout: 5) { !veil.exists }, "The second tap didn't lift the veil")
        return look
    }

    /// Whether the wake tap brought Home's controls back, read off the screensaver's "Show controls"
    /// layer: the one thing over them that would need a third tap. It leaves in a 1 s fade after the
    /// tap and comes back with the controls' idle fade 3 s after it (Sleep's
    /// `HomeScreensaverPolicy.idleDelay`), so only a look inside that window can say it stayed.
    /// Asked alongside the veil and the orb, CI's simulator once took 3.7 s over the first answer,
    /// and by then the layer was back over controls that had come and gone.
    @MainActor
    private func lookAfterTheWake(_ wake: XCUIElement, tapped: Date, tapReturned: Date) -> WakeLook {
        // The touch landed between `tapped` and `tapReturned`, so this window is inside the real one.
        let opens = tapReturned.addingTimeInterval(1), closes = tapped.addingTimeInterval(3)
        var lookedInside = false
        while Date() < closes {
            let asked = Date()
            if !wake.exists { return .woke }
            if asked >= opens && Date() <= closes { lookedInside = true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return lookedInside ? .screensaverStayed : .tooLateToTell
    }

    // Value: protects=Focus's readout says what Play resumes at rest and, while sound plays, names the sounds once in the pills with no status line under the orb; fails_when=the readout shows the status line again while playing ("Pink" over a "Pink" pill), or drops the at-rest "Tap to begin"/"Resume" line; why_new=FocusSessionReadout's branches are view code with no pure seam, and HomeLayoutUITests never plays sound in Focus; seam=none
    @MainActor
    func testFocusReadoutShowsPillsNotADuplicateStatusWhilePlaying() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = Self.quietHome
        app.launch()
        // Back to Sleep even when an assertion stops the test mid-way in Focus.
        addTeardownBlock { @MainActor in Self.leaveInSleep(app) }

        // Focus from either start state, as HomeLayoutUITests does (and back to Sleep at the end).
        XCTAssertTrue(app.buttons["modeMenu"].waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Focus"), "Couldn't switch Home to Focus")
        XCTAssertTrue(app.buttons["Start focus session"].waitForExistence(timeout: 5), "Not in Focus")

        let status = app.staticTexts.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Tap to begin", "Resume")).firstMatch
        let pills = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Active sounds: ")).firstMatch

        // At rest: the status line says what Play would bring back, and there are no pills.
        XCTAssertTrue(status.waitForExistence(timeout: 5), "Focus at rest shows no status line")
        XCTAssertFalse(pills.exists, "Pills at rest, with nothing playing")

        startNoiseFromTheMixer(app)

        // Playing: the pills name the sounds...
        XCTAssertTrue(pills.waitForExistence(timeout: 5), "No active-sound pills while Focus plays")
        let names = String(pills.label.dropFirst("Active sounds: ".count)).components(separatedBy: ", ")
        XCTAssertFalse(names.isEmpty || names == [""], "The pills name no sound: \(pills.label)")
        // ...and the status line doesn't say them again. Playing, it read the layers joined
        // ("Pink", "Pink + Focus") right above the pills naming the same sounds. The pills' own
        // texts sit inside the pills element in XCUITest's tree (VoiceOver reads the row as one
        // phrase), so only a text outside it is the status line.
        let duplicate = NSPredicate(format: "label == %@", names.joined(separator: " + "))
        XCTAssertEqual(app.staticTexts.matching(duplicate).count, pills.staticTexts.matching(duplicate).count,
                       "The status line repeats the pills (\"\(names.joined(separator: " + "))\")")
        XCTAssertFalse(status.exists, "The at-rest status line stayed up while sound plays")

        // Paused again, the readout goes back to the status line.
        pauseAudio(app)
        XCTAssertTrue(status.waitForExistence(timeout: 5), "No status line once the sound stops")
        XCTAssertFalse(pills.exists, "Pills stayed up after the sound stopped")

        // Leave the app in Sleep: the unit tests run hosted in this same app and read its
        // persisted mode, so a run after this one must not start out in Focus.
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home back to Sleep")
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Start focus session"].exists, "Still in Focus at the end")
    }

    /// Back to Sleep, even after a failure in Focus: the unit tests run hosted in this same app
    /// and read its persisted mode, so a run after this one must not start out in Focus.
    @MainActor
    private static func leaveInSleep(_ app: XCUIApplication) {
        guard app.state == .runningForeground else { return }
        let wake = app.buttons["Show controls"]
        if wake.exists { wake.tap() }
        app.pickMode("Sleep")
    }

    /// Starts sound from the mixer's noise switch, then closes the mixer: in Sleep the Tonight
    /// sheet's Sounds page (from the Sounds row), in Focus the Build mix drawer. Not the orb: the
    /// orb resumes the saved "Last Night" mix, which on a test simulator can be a podcast episode
    /// that won't load (then nothing plays). The switch always starts the generative bed.
    @MainActor
    private func startNoiseFromTheMixer(_ app: XCUIApplication, leaveSheetUp: Bool = false) {
        let tonight = app.homeMode != "Focus"
        let noise = app.switches.matching(NSPredicate(format: "label IN %@", Self.noiseNames)).firstMatch
        if tonight {
            let sounds = app.buttons["tonightSounds"]
            XCTAssertTrue(sounds.waitForExistence(timeout: 5), "No Sounds row")
            // Gone round like every tap that matters here (CI drops synthesized taps).
            for _ in 0..<3 where !noise.exists {
                if sounds.exists { sounds.tap() }
                _ = noise.waitForExistence(timeout: 3)
            }
        } else {
            let buildMix = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Build mix")).firstMatch
            XCTAssertTrue(buildMix.waitForExistence(timeout: 5), "No Build mix button")
            buildMix.tap()
        }
        XCTAssertTrue(noise.waitForExistence(timeout: 5), "No noise switch in the mixer")
        // A slow CI simulator sometimes drops a synthesized tap on the switch (it never moves, on
        // target, enabled and hittable), so go round again, a different way in: a tap, a drag
        // toward on, a tap again. (The app draws its own switch now, so there is no UISwitch
        // inside it to tap.) It's re-read before each try, so a late one can't be undone by the
        // next.
        let attempts: [() -> Void] = [
            { noise.tap() },
            { noise.swipeRight() },
            { noise.tap() },
        ]
        var on = false
        for attempt in attempts {
            on = (noise.value as? String) == "1"
            if on { break }
            attempt()
            on = waitUntil(timeout: 3) { (noise.value as? String) == "1" }
        }
        if !on {
            // Twice on CI and once locally, every tap on this switch went nowhere for a whole
            // launch, each time after an earlier test failed. It hasn't reproduced on demand, so
            // keep what it looked like.
            let state = XCTAttachment(string: "switch: enabled \(noise.isEnabled), hittable \(noise.isHittable), "
                                      + "frame \(noise.frame), value \(String(describing: noise.value))\n\n"
                                      + app.debugDescription)
            state.name = "Noise switch that won't turn on"
            state.lifetime = .keepAlways
            add(state)
        }
        XCTAssertTrue(on, "The noise switch didn't turn on")

        if tonight {
            // Close the sheet by its xmark, checked and gone round.
            if leaveSheetUp { return }
            let close = app.buttons["Close"]
            for _ in 0..<3 where noise.exists {
                if close.exists { close.tap() }
                _ = waitUntil(timeout: 3) { !noise.exists }
            }
            XCTAssertFalse(noise.exists, "The Tonight sheet didn't close")
        } else {
            // Close the mixer: drag its header to the bottom edge (a quick swipe there doesn't).
            let header = app.staticTexts["Your mix"]
            XCTAssertTrue(header.exists, "No mixer header")
            header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            XCTAssertTrue(waitUntil(timeout: 5) { !header.exists }, "The mixer didn't close")
        }
        // Playing: the orb offers Pause, or (Sleep, 3 s on) the controls have already faded.
        let pause = app.buttons["Pause all audio"], wake = app.buttons["Show controls"]
        XCTAssertTrue(waitUntil(timeout: 3) { pause.exists || wake.exists }, "The noise switch started no session")
    }

    /// Stops the session from the orb, waking the faded controls first. They fade again 3 s (Sleep)
    /// or 10 s (Focus) after a touch, and XCUITest's idle waits can eat most of that, so tap Pause
    /// straight after the wake (XCUITest lists the orb even while faded) and check briefly. A tap
    /// that lands on the wake layer instead just wakes the controls, so the next round pauses.
    @MainActor
    private func pauseAudio(_ app: XCUIApplication) {
        let pause = app.buttons["Pause all audio"]
        let wake = app.buttons["Show controls"]
        let play = app.buttons["Play"]
        for _ in 0..<5 {
            if wake.exists { wake.tap() }
            if pause.exists { pause.tap() }
            if play.waitForExistence(timeout: 1.5) { return }
        }
        XCTFail("Couldn't pause the session from the orb")
    }

    /// Whether the glance is lit: its night line is the dim tone at 55% (about 100 of 255) on the
    /// veil's black. The veil's caption (white at 16%, about 41) stays under the
    /// threshold, and so does the ember (8%). The tenths at each end are skipped: a touch can bring
    /// the home indicator back for a moment.
    @MainActor
    private func screenIsLit() -> Bool {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return false }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return false }
        var lit = 0
        for y in stride(from: h / 10, to: h - h / 10, by: 3) {
            for x in stride(from: 0, to: w, by: 3) {
                let i = (y * w + x) * 4
                if max(pixels[i], pixels[i + 1], pixels[i + 2]) > 60 { lit += 1 }
            }
        }
        return lit >= 60
    }

    /// Polls `condition` on the main run loop until it holds or `timeout` passes.
    @MainActor
    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }

    /// Polls `condition` for `duration`; true only if it held at every look.
    @MainActor
    private func holds(for duration: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            if !condition() { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }
}
