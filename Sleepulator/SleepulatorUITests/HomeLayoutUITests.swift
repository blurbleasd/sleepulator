import XCTest

/// Home's bottom row must sit above the floating mini-player and take taps. The clearance is
/// measured at runtime (`HomeView.homeClearance`), so only a real layout can catch it going wrong:
/// on iOS 26 the row once sat entirely under the "Nothing playing" bar in Focus, which left the
/// Pomodoro with no way to start (its only control is that row's "Focus session" button).
/// Sleep Home is the Tonight one (`AppConfig.tonightHomeEnabled`): three rows above the tab bar
/// and no mini-player; the mode is picked from the corner button's menu.
final class HomeLayoutUITests: XCTestCase {

    @MainActor
    func testFocusRowClearsTheMiniPlayerAndStartsASession() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Moving scenes off, for this launch only (the argument domain): with the scene, orb and
        // ring redrawing every frame the app never idles, and on a loaded CI runner XCUITest
        // waited up to 4 s before each tap, so Stop kept landing after the controls had faded.
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>"]
        app.launch()
        // Back to Sleep even when an assertion stops the test mid-way in Focus.
        addTeardownBlock { @MainActor in Self.leaveInSleep(app) }

        // Focus from either start state: a no-op when the last run left the app in Focus.
        XCTAssertTrue(app.buttons["modeMenu"].waitForExistence(timeout: 15), "No mode button on Home")
        let session = app.buttons["Start focus session"]
        // This is often the run's first tap, and CI once lost it: Sleep still selected, no alert,
        // and the screen never moved. `pickMode` checks each tap took and goes round again.
        XCTAssertTrue(app.pickMode("Focus"), "Couldn't switch Home to Focus")

        // An exact label: on a fresh install the first-run tip is a button that says "Build mix" too.
        let buildMix = app.buttons["Build mix"]
        let miniPlayer = app.descendants(matching: .any)["miniPlayer"]
        XCTAssertTrue(session.waitForExistence(timeout: 5), "No Focus session button")
        XCTAssertTrue(buildMix.exists, "No Build mix button")
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5), "No mini-player in Focus")

        // The bar fades in and the clearance eases over ~1 s after the switch: wait for it to land.
        let cleared = waitUntil(timeout: 5) {
            session.frame.maxY <= miniPlayer.frame.minY && buildMix.frame.maxY <= miniPlayer.frame.minY
        }
        XCTAssertTrue(cleared, """
            Home's row is under the mini-player: session \(session.frame), \
            Build mix \(buildMix.frame), bar \(miniPlayer.frame)
            """)

        // And a tap really lands on it (a covered button would hand the tap to the bar instead).
        XCTAssertTrue(session.isHittable)
        session.tap()
        let stop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Stop focus session")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "Tapping Focus session didn't start the Pomodoro")
        // A running session lets Home's controls fade after 10 s (HomeScreensaverPolicy). A slow CI
        // runner can take that long between these steps, and then the tap lands on the faded
        // screen's wake layer instead of Stop, and the session runs on. Wake the controls first,
        // and go round again if the tap still woke them instead (CI's took 4 s to land, just as
        // the controls faded). Stop is re-checked before each tap, so a stopped session isn't
        // restarted by a tap on the "Focus session" button in its place.
        let wake = app.buttons["Show controls"]
        var stopped = false
        for _ in 0..<3 where !stopped {
            if wake.exists { wake.tap() }
            if stop.exists { stop.tap() }
            stopped = session.waitForExistence(timeout: 3)
        }

        // A live session would put the Sleep switch behind its confirm.
        XCTAssertTrue(stopped, "Couldn't stop the Focus session")

        // A tap on the shown bar reaches it. ContentView's wrapper switches the bar's hit testing
        // off while it's hidden; on the wrong side of that gate every bar control is dead while the
        // bar still exists and sits in place. "No episode playing" leads to Podcasts; an "Up next" bar
        // (a queue an earlier run left behind) opens Now Playing. Over Focus Home a tap that falls
        // through lands on the backdrop, so a failure here changes nothing.
        // Value: protects=a tap on the shown mini-player acts through ContentView's hiding wrapper;
        // fails_when=the wrapper's hit-test gate is inverted or stuck off, so taps fall through the
        // bar; why_new=no test sends the bar a tap, the Podcasts check reads only its accessibility
        // hit point; seam=none
        // Recorded here, checked after the switch to Sleep, so a failure still leaves the app in Sleep.
        let podcastsTab = app.tabBars.buttons["Podcasts"]
        let nowPlayingClose = app.buttons["Close"]   // the sheet's xmark (SheetCloseButton)
        // CI sometimes drops a synthesized tap, so each tap that matters checks its effect and goes
        // round again; the effect is re-read before each tap, so a late one isn't doubled.
        var barTapActed = false
        if miniPlayer.waitForExistence(timeout: 5) {
            let acted = { podcastsTab.isSelected || nowPlayingClose.exists }
            for _ in 0..<3 where !barTapActed {
                if !acted(), miniPlayer.exists { miniPlayer.tap() }
                barTapActed = waitUntil(timeout: 3, acted)
            }
            // Back to Focus Home: close Now Playing, or leave Podcasts.
            for _ in 0..<3 where acted() {
                if nowPlayingClose.exists { nowPlayingClose.tap() } else { app.tabBars.buttons["Focus"].tap() }
                _ = waitUntil(timeout: 3) { !acted() }
            }
            _ = session.waitForExistence(timeout: 5)
        }

        // Leave the app in Sleep before any check below can stop the test: the unit tests run hosted
        // in this same app and read its persisted mode, so a run after this one must not start out
        // in Focus (the teardown is the fallback). So the bar's top is read before the switch and
        // checked after it.
        let barTop = miniPlayer.waitForExistence(timeout: 5) ? miniPlayer.frame.minY : nil
        // Checked and gone round like the Focus switch above: a lost tap here failed the bar check
        // below for a reason that had nothing to do with the bar. The session is stopped, so no
        // confirm comes up.
        app.pickMode("Sleep")
        guard let barTop else { return XCTFail("No mini-player in Focus after the session") }
        XCTAssertTrue(barTapActed, "A tap on the mini-player in Focus did nothing: it didn't reach the bar")

        // Sleep Home: the bar fades out and leaves the tree, and Tonight's rows sit low, about 24 pt
        // above the tab bar, in the spot it held. ContentView keeps the bar's last measurement while
        // it's out; Home must not use it.
        // Value: protects=Sleep drops the Focus bar and its room, the rows take its spot;
        // fails_when=the bar fades but stays in the tree, or Home keeps room for the held measurement;
        // why_new=no test checks Home's rows once the bar is gone; seam=none
        let ends = app.buttons["tonightEnds"]
        XCTAssertTrue(waitUntil(timeout: 5) { !miniPlayer.exists && ends.exists && ends.frame.maxY > barTop }, """
            Sleep Home kept the mini-player or its room: bar exists \(miniPlayer.exists), \
            Ends row \(ends.frame), the bar's top was \(barTop)
            """)
        XCTAssertTrue(ends.isHittable, "The Ends row is covered where the mini-player was")
    }

    /// The tip card (TS-2; design D3, D13, D16). DEBUG-only seams (EV-2) supply three test products
    /// and make the card due, so the test never waits on StoreKit or the clock. It sits in the
    /// coachmark band above Tonight's rows, its two answers are separate buttons, Home's controls stay
    /// hittable, and "No thanks" takes it out of the hierarchy.
    /// Value: protects=the card fits the band without blocking Home; fails_when=the card leaves the
    /// band or covers a control, or "No thanks" only hides it; why_new=no UI test shows the card;
    /// seam=uiTestTipProducts + uiTestTipCardDue (DEBUG-only); no_claim=real product loading (TS-1, TESTING §3U)
    @MainActor
    func testTipCardSitsInTheBandAndLeavesOnNoThanks() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>",
                               "-uiTestTipProducts", "<true/>", "-uiTestTipCardDue", "<true/>",
                               "-hasCompletedFirstRun", "<true/>", "-hasSeenNightRingTip", "<true/>",
                               "-tipCardSpent", "<false/>", "-tippedOnThisPhone", "<false/>"]
        app.launch()

        let modeMenu = app.buttons["modeMenu"]
        XCTAssertTrue(modeMenu.waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home to Sleep")

        let leaveTip = app.buttons["Leave a tip"]
        let noThanks = app.buttons["No thanks"]
        let sounds = app.buttons["tonightSounds"]
        XCTAssertTrue(leaveTip.waitForExistence(timeout: 10), "The tip card didn't show on Sleep Home")
        XCTAssertTrue(noThanks.exists, "\"No thanks\" isn't its own button")
        XCTAssertTrue(sounds.waitForExistence(timeout: 5), "No Sounds row")
        XCTAssertTrue(sounds.isHittable, "The tip card covers the Sounds row")
        XCTAssertTrue(modeMenu.isHittable, "The tip card clipped the mode button out of the hit test")
        XCTAssertTrue(leaveTip.isHittable && noThanks.isHittable, "The card's answers aren't hittable")
        XCTAssertLessThanOrEqual(leaveTip.frame.maxY, sounds.frame.minY,
                                 "The card isn't in the band above the rows: \(leaveTip.frame) vs \(sounds.frame)")

        // CI's simulators sometimes drop a synthesized tap: check the effect and go round again.
        for _ in 0..<3 where leaveTip.exists {
            noThanks.tap()
            if leaveTip.waitForNonExistence(timeout: 3) { break }
        }
        XCTAssertTrue(leaveTip.waitForNonExistence(timeout: 5),
                      "The tip card stayed in the hierarchy after \"No thanks\"")
        XCTAssertTrue(sounds.isHittable, "The Sounds row is covered after the card left")
    }

    /// The card's main answer (design D5, D6): "Leave a tip" opens the sheet with the three tips,
    /// and closing the sheet spends the card, so it leaves the hierarchy and the rows take taps
    /// again. The same DEBUG-only seams as the test above; under them the spend stays in memory for
    /// this run, so nothing persists.
    /// Value: protects=the card's main answer opens the three tips and closing the sheet spends
    /// the card; fails_when=onLeaveTip is unwired, the sheet's onDismiss stops spending the card,
    /// or TipRows render nothing for ready products; why_new=the only UI test taps No thanks;
    /// seam=uiTestTipProducts + uiTestTipCardDue (DEBUG-only); no_claim=a real purchase (TESTING
    /// §3U.6), and the persisted tipCardSpent write (the seam spends in memory)
    @MainActor
    func testLeaveATipOpensTheTipsAndClosingSpendsTheCard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>",
                               "-uiTestTipProducts", "<true/>", "-uiTestTipCardDue", "<true/>",
                               "-hasCompletedFirstRun", "<true/>", "-hasSeenNightRingTip", "<true/>",
                               "-tipCardSpent", "<false/>", "-tippedOnThisPhone", "<false/>"]
        app.launch()

        XCTAssertTrue(app.buttons["modeMenu"].waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home to Sleep")

        let leaveTip = app.buttons["Leave a tip"]
        let sounds = app.buttons["tonightSounds"]
        XCTAssertTrue(leaveTip.waitForExistence(timeout: 10), "The tip card didn't show on Sleep Home")
        XCTAssertTrue(sounds.waitForExistence(timeout: 5), "No Sounds row")

        // A tip row's label is its name and price ("Small tip, $0.99").
        func tipRow(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        }
        let smallTip = tipRow("Small tip")
        // CI's simulators sometimes drop a synthesized tap: check the effect and go round again. The
        // effect is re-read before each tap, so a late one isn't doubled.
        for _ in 0..<3 where !smallTip.exists {
            if leaveTip.exists { leaveTip.tap() }
            if smallTip.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(smallTip.waitForExistence(timeout: 5), "\"Leave a tip\" didn't open the tips")
        XCTAssertTrue(tipRow("Kind tip").exists && tipRow("Generous tip").exists,
                      "The tip sheet doesn't offer all three tips")

        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "The tip sheet has no Close")
        for _ in 0..<3 where close.exists {
            close.tap()
            if close.waitForNonExistence(timeout: 3) { break }
        }
        XCTAssertTrue(smallTip.waitForNonExistence(timeout: 5), "Close didn't close the tip sheet")
        XCTAssertTrue(leaveTip.waitForNonExistence(timeout: 5),
                      "The tip card stayed in the hierarchy after its sheet closed")
        XCTAssertTrue(sounds.isHittable, "The Sounds row is covered after the sheet closed")
    }

    /// Sleep Home hides the mini-player (the Listening row stands in for it), and hidden must mean
    /// gone from the accessibility tree: faded to opacity 0 it stayed there on iOS 26, over Home's
    /// bottom row. And Home's controls must all take a tap: the night ring's accessibility shape
    /// once became Home's whole frame, and XCUITest called everything outside the ring unhittable.
    @MainActor
    func testSleepHomeAtRestHasNoMiniPlayer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Moving scenes off, for this launch only: like the Focus test, so the app idles between
        // taps on a loaded runner (Sleep Home's orb and scene otherwise redraw every frame).
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>"]
        app.launch()

        // Sleep from either start state. Checked and gone round like the Focus test's switches:
        // from Focus, a lost tap left the bar up and failed the tree check below.
        let modeMenu = app.buttons["modeMenu"]
        XCTAssertTrue(modeMenu.waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home to Sleep")

        // Tonight's three rows, by their identifiers (their labels are "Sounds", "Listening", "Ends").
        let rows = ["tonightSounds", "tonightListening", "tonightEnds"].map { app.buttons[$0] }
        let ends = rows[2]
        let miniPlayer = app.descendants(matching: .any)["miniPlayer"]
        XCTAssertTrue(ends.waitForExistence(timeout: 5), "No Ends row")
        // Coming from Focus, the bar fades out over ~1 s.
        XCTAssertTrue(miniPlayer.waitForNonExistence(timeout: 5),
                      "The hidden mini-player is still in the accessibility tree on Sleep Home")
        for row in rows {
            XCTAssertTrue(row.exists && row.isHittable, "\(row.identifier) is missing or covered")
        }
        XCTAssertTrue(modeMenu.isHittable, "The mode button is clipped out of Home's hit test")
        // In order, top to bottom, and above the tab bar.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(rows[0].frame.maxY <= rows[1].frame.minY + 1 && rows[1].frame.maxY <= rows[2].frame.minY + 1,
                      "The rows aren't stacked Sounds, Listening, Ends: \(rows.map(\.frame))")
        XCTAssertLessThanOrEqual(ends.frame.maxY, tabBar.frame.minY, "The Ends row runs under the tab bar")

        // Off Home it comes back: Podcasts always shows it.
        // A loaded simulator sometimes loses a synthesized tap on the tab bar: dead on target, the
        // bar shows the touch (its lens lifts, or slides to the tab and back) and the old tab stays
        // selected (5 failed runs' recordings, 2026-10-21). So each tab tap checks its tab took and
        // goes round again.
        let podcastsTab = app.tabBars.buttons["Podcasts"]
        for _ in 0..<3 where !podcastsTab.isSelected {
            podcastsTab.tap()
            _ = waitUntil(timeout: 3) { podcastsTab.isSelected }
        }
        XCTAssertTrue(podcastsTab.isSelected, "Couldn't open the Podcasts tab")
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5), "No mini-player on Podcasts")
        // Rendered where it floats, above the tab bar and uncovered: existence alone passes for a bar
        // inserted out of place or covered. (A real tap on the bar is the Focus test's check.)
        // Value: protects=on Podcasts the bar sits above the tab bar, uncovered at its hit point;
        // fails_when=the bar's wrapper or insertion misplaces it or something covers it;
        // why_new=only existence was checked; seam=none
        XCTAssertTrue(waitUntil(timeout: 5) { miniPlayer.frame.maxY <= tabBar.frame.minY },
                      "The mini-player isn't above the tab bar: bar \(miniPlayer.frame), tab bar \(tabBar.frame)")
        XCTAssertTrue(miniPlayer.isHittable, "The mini-player on Podcasts is covered at its hit point")

        // Back on Sleep Home it goes again. This time the bar was rendered and has to be taken out;
        // a fresh launch in Sleep never renders it, so the checks above can't see a removal.
        // Value: protects=a shown bar leaves the a11y tree when Sleep Home at rest returns;
        // fails_when=the hide fades the bar instead of removing it; why_new=the cold-launch check
        // above never sees a rendered bar taken out; seam=none
        let sleepTab = app.tabBars.buttons["Sleep"]
        for _ in 0..<3 where !sleepTab.isSelected {
            sleepTab.tap()
            _ = waitUntil(timeout: 3) { sleepTab.isSelected }
        }
        XCTAssertTrue(sleepTab.isSelected, "Couldn't go back to the Sleep tab")
        XCTAssertTrue(ends.waitForExistence(timeout: 5), "No Ends row back on Sleep Home")
        XCTAssertTrue(miniPlayer.waitForNonExistence(timeout: 5),
                      "The mini-player stayed in the accessibility tree after returning to Sleep Home")
        XCTAssertTrue(ends.isHittable, "The Ends row is covered after returning to Sleep Home")
    }

    /// The "keep sounds going" choice hid until an episode was loaded, so after every relaunch it
    /// looked removed. At rest, with nothing loaded and the ring on All night, it's there and says
    /// why it isn't doing anything.
    /// Value: protects=the tail choice staying in sight; fails_when=the page hides it again;
    /// why_new=its showing is view code, no pure rule; seam=none
    @MainActor
    func testEndsPageAlwaysOffersToKeepSoundsGoing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>",
                               "-nightLengthMinutes", "<real>0</real>"]
        app.launch()
        XCTAssertTrue(app.buttons["modeMenu"].waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home to Sleep")

        let ends = app.buttons["tonightEnds"]
        XCTAssertTrue(ends.waitForExistence(timeout: 5), "No Ends row")
        let off = app.buttons["Stop sounds with the podcast"]
        // CI drops synthesized taps: check the page opened, and go round again.
        for _ in 0..<3 where !off.exists {
            if ends.isHittable { ends.tap() }
            _ = off.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(off.exists, "The Ends page hides the keep-sounds-going choice")
        XCTAssertTrue(app.staticTexts["Applies when you pick a length."].exists, "It doesn't say why it does nothing")
    }

    /// The Listening row opens its page of the Tonight sheet over Home, loaded episode or not: it
    /// used to switch to the Podcasts tab with nothing loaded. The page always ends in a way to the
    /// Podcasts tab ("Browse podcasts", or "Add a podcast" with no shows), and the header turns to
    /// the other pages in the same sheet.
    /// Value: protects=the Listening row and header stay on Home's tab and reach a real page;
    /// fails_when=the row switches tabs, opens another sheet, or the page renders nothing to choose;
    /// why_new=the page is new and its wiring has no pure rule; seam=none; no_claim=playing a pick
    /// (it would persist a queue in the app the unit tests are hosted in; TESTING §AF)
    @MainActor
    func testListeningOpensItsPageWithoutLeavingHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ambientMotion", "<false/>", "-uiTestIsolated", "<true/>"]
        app.launch()
        let row = app.buttons["tonightListening"]
        XCTAssertTrue(app.buttons["modeMenu"].waitForExistence(timeout: 15), "No mode button on Home")
        XCTAssertTrue(app.pickMode("Sleep"), "Couldn't switch Home to Sleep")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No Listening row")

        // CI drops synthesized taps: each checks its effect and goes round again.
        let segment = app.buttons["tonightPageListening"]
        for _ in 0..<3 where !segment.exists {
            row.tap()
            _ = segment.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(waitUntil(timeout: 5) { segment.exists && segment.isSelected },
                      "The Listening row didn't open the Listening page")
        let way = app.buttons.matching(NSPredicate(format: "label IN %@", ["Browse podcasts", "Add a podcast"])).firstMatch
        XCTAssertTrue(way.waitForExistence(timeout: 5), "The Listening page has no way to more podcasts")
        XCTAssertFalse(app.tabBars.buttons["Podcasts"].isSelected, "The Listening row left Home for the Podcasts tab")

        let ends = app.buttons["tonightPageEnds"]
        for _ in 0..<3 where !ends.isSelected {
            ends.tap()
            _ = waitUntil(timeout: 3) { ends.isSelected }
        }
        XCTAssertTrue(ends.isSelected && !way.exists, "The header didn't turn from Listening to Ends")

        let close = app.buttons["Close"]
        for _ in 0..<3 where close.exists {
            close.tap()
            if close.waitForNonExistence(timeout: 3) { break }
        }
        XCTAssertTrue(waitUntil(timeout: 5) { !segment.exists && row.isHittable }, "Close didn't lead back to Home")
    }

    /// Puts the app back in Sleep for the tests that follow (the unit tests hosted in this app read
    /// its persisted mode), from wherever an assertion stopped the Focus test: Now Playing up, on
    /// Podcasts, the controls faded, a session running. Goes round again like the test's own taps,
    /// and answers the "Switch to Sleep?" confirm a running session raises.
    @MainActor
    private static func leaveInSleep(_ app: XCUIApplication) {
        guard app.state == .runningForeground else { return }
        let close = app.buttons["Close"]   // any sheet's xmark: Now Playing, Build mix, Tonight
        let homeTab = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["Focus", "Sleep"])).firstMatch
        let wake = app.buttons["Show controls"]
        let stop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Stop focus session")).firstMatch
        let confirm = app.alerts.buttons["Switch to Sleep"]
        for _ in 0..<3 where app.homeMode != "Sleep" {
            if confirm.exists { confirm.tap(); _ = confirm.waitForNonExistence(timeout: 3); continue }
            if close.exists { close.tap(); _ = close.waitForNonExistence(timeout: 3) }
            if homeTab.exists, !homeTab.isSelected { homeTab.tap() }
            if wake.exists { wake.tap() }
            if stop.exists { stop.tap() }
            app.pickMode("Sleep")
            _ = confirm.waitForExistence(timeout: 1)
        }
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
}

/// The corner mode button (`ModeCornerButton`): Home's mode, and picking one from its menu. Shared
/// by the UI test classes.
extension XCUIApplication {
    /// The mode Home is in, read off the first tab, which is named for it ("Sleep" or "Focus").
    var homeMode: String? {
        if tabBars.buttons["Sleep"].exists { return "Sleep" }
        if tabBars.buttons["Focus"].exists { return "Focus" }
        return nil
    }

    /// Picks `mode` ("Sleep" or "Focus") from the corner button's menu. CI drops synthesized taps,
    /// so each tap checks it took and goes round again. Stops at a confirm (a live session), for
    /// the caller to answer. True once Home is in `mode`.
    @MainActor @discardableResult
    func pickMode(_ mode: String) -> Bool {
        let corner = buttons["modeMenu"]
        // The other mode's name is the menu's alone: the first tab is named for the current one.
        let item = descendants(matching: .any).matching(NSPredicate(format: "label == %@", mode)).firstMatch
        for _ in 0..<3 where homeMode != mode {
            if alerts.firstMatch.exists { return false }
            if !item.exists {
                guard corner.waitForExistence(timeout: 5) else { return false }
                corner.tap()
                _ = item.waitForExistence(timeout: 3)
            }
            if item.exists { item.tap() }
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline, homeMode != mode, !alerts.firstMatch.exists {
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
        }
        return homeMode == mode
    }
}
