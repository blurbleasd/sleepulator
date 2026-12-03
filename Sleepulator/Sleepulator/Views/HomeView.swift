import SwiftUI

struct HomeView: View {
    @ObservedObject var audio: AudioEngine
    /// Held UNobserved (plain `let`), passed down to `MixDrawer` which observes it. HomeView's only
    /// reactive use of mix state is the "Resume · …" status (`lastMix`), and `lastMix` is written
    /// only in `saveLastMix()` (pauseAll/stopAll) — which always flips `audio` state HomeView
    /// already observes, so the status still refreshes via that re-render. Observing `mixStore`
    /// here would mean saving a *preset* (a `savedPresets` change) re-renders this whole body,
    /// including the live Metal backdrop — a main-thread/GPU burst that can starve the real-time
    /// audio render thread and make the bed stutter mid-save. The preset list re-renders inside
    /// `MixDrawer`, which is where it belongs.
    let mixStore: MixStore
    /// Drives the Podcasts-tab deep link when the user taps the (empty) podcast layer.
    @Binding var selectedTab: Int
    /// The mini-player's Now Playing sheet (owned by ContentView): a presentation over Home, so
    /// the screensaver must not fade Home, the tab bar and the mini-player behind it.
    var nowPlayingPresented: Bool = false
    /// Bumped by ContentView on every mini-player tap: Home interaction, pushes the countdown back.
    var miniPlayerTouches: Int = 0
    /// The night ring's centre (global), measured here and owned by ContentView: Breathe centres
    /// its glow on it, and the veil's glance draws the ember there.
    @Binding var orbCenter: CGPoint?
    /// The one-time tip card is due (ContentView's ask rules; design D3, D6, D10). It shows in
    /// the coachmark band, after any first-run or night-ring tip, never over a playing session.
    var tipCardDue: Bool = false
    /// The morning after a night that held, how it went (ContentView reads the night journal at the
    /// asks' moments; `MorningReadback`). Nil the rest of the time.
    var morningLine: MorningReadback.Line? = nil
    /// "Leave a tip" on the card: ContentView opens the tip sheet.
    var onLeaveTip: () -> Void = {}
    /// "No thanks" on the card: spent for good (design D6).
    var onTipCardDeclined: () -> Void = {}
    /// The Listening row with an episode loaded: ContentView opens today's Now Playing sheet.
    var openNowPlaying: () -> Void = {}
    /// The card actually rendered: the day it counts as shown (no rating ask that day).
    var onTipCardShown: () -> Void = {}
    /// Closing Build mix or the timer sheet is a natural break, where a rating may be asked
    /// (design D12).
    @Environment(\.naturalBreak) private var naturalBreak
    /// One-time first-run coachmark: points at "Build mix" so a new user discovers that the app
    /// layers noise + binaural + podcasts. Set once the user dismisses it (or builds a mix).
    @AppStorage("hasCompletedFirstRun") private var hasCompletedFirstRun = false
    /// The one-time "the sleep timer moved" note for people who used the app before the night ring.
    @AppStorage("hasSeenNightRingTip") private var hasSeenNightRingTip = false
    /// Set by the first session the orb starts; until then, the orb starts the layered first bed.
    @AppStorage("hasStartedFirstSession") private var hasStartedFirstSession = false
    @State private var showTimerActionSheet = false
    @State private var isPlayPressed = false
    @State private var showBreathing = false
    @State private var showMix = false
    /// The Tonight sheet (Sleep Home with `AppConfig.tonightHomeEnabled`), and the page it opens on.
    @State private var showTonight = false
    @State private var tonightPage: TonightPage = .sounds
    /// Where the Tonight sheet's top edge is: held, not observed, so only the hero's frame moves
    /// with the sheet (`TonightHeroFrame`), never Home or its Metal backdrop.
    @State private var tonightEdge = TonightSheetEdge()
    /// The ring's slot at rest (global), and the bottom of the corner row above it: what the hero
    /// fits between when the sheet is up.
    @State private var heroSlot: CGRect = .zero
    @State private var heroTop: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Opt-in ~1-minute breathing wind-down before a Sleep session starts.
    @AppStorage("breathingOnRamp") private var breathingOnRamp = false
    @State private var showOnRamp = false
    /// The deferred "begin playback" action, run after the on-ramp completes (or is skipped over).
    @State private var pendingStart: (() -> Void)?
    /// Run once the timer sheet has finished dismissing — the on-ramp cover can't present while
    /// the sheet is still on screen.
    @State private var afterTimerSheet: (() -> Void)?
    /// A mode switch waiting on its confirm (a live session would end or change; see SessionGuards).
    @State private var modeSwitchRequest: PendingModeSwitch?
    /// The night ring's remembered length in minutes (0 = All night). Play honours it in Sleep.
    /// Its own key, defaulting to All night, so nobody's Play quietly starts timing out on update.
    @AppStorage("nightLengthMinutes") private var nightLength: Double = 0
    /// A ring drag is live: the left/right scene swipe stands down for that touch.
    @State private var ringDragging = false
    /// Run once the Build-mix sheet has finished dismissing (it hands off to Breathing, the timer
    /// options, or a mode-switch confirm — none of which can present over the sheet).
    @State private var afterMixSheet: (() -> Void)?
    /// The confirm's title, held so it doesn't blank during the dismiss animation.
    @State private var modeSwitchTitle = ""
    /// Auto-dismisses a confirm left open (a 2am stray tap, then sleep): a lit dialog would sit
    /// above the night veil all night and hold the screensaver off.
    @State private var modeSwitchTimeout: DispatchWorkItem?
    /// The floating mini-player's top edge (global), when it shows on Home; set by ContentView.
    @Environment(\.miniPlayerTop) private var miniPlayerTop
    /// The screen's bottom edge (global), from the full-bleed backdrop: content-independent, so the
    /// mini-player clearance can't feed back into its own measurement when Home overflows.
    @State private var screenMaxY: CGFloat = 0
    // Ambient screensaver: while a session plays, the controls fade after a spell of no
    // interaction, leaving just the scene. A tap brings them back. The flag lives on
    // `audio` so ContentView's tab bar + mini-player can fade with the home chrome. When it may
    // engage is `HomeScreensaverPolicy`'s call.
    @State private var idleFade: DispatchWorkItem?
    /// Mirrors `audio.pomodoro.isRunning` — the Pomodoro isn't forwarded through `audio`, so
    /// HomeView would otherwise never re-render when a silent Focus session starts or stops.
    @State private var pomodoroRunning = false
    /// True while Home is the on-screen tab. Input changes fire onChange even when another tab is
    /// showing; a fade scheduled then would publish `ambientScreensaver` from off-screen.
    @State private var homeVisible = false
    /// Safe-area insets while the tab bar shows, and the live ones. The screensaver hides the tab
    /// bar, which shrinks the bottom inset; `chromeLift` pads that difference back so the controls
    /// hold their position instead of dropping onto the mini-player as they fade in and out.
    @State private var anchoredInsets = EdgeInsets()
    @State private var liveInsets = EdgeInsets()
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlOn
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// Reduce Transparency: the sheets go opaque instead of letting the scene show through.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// Shared gyro source for parallax scenes. Plain held instance (not observed); started only
    /// while a motion-using scene is on screen and not dimmed (see `reconcileMotion`).
    @State private var tiltSource = TiltSource()

    /// CoreMotion runs only when the visible scene actually reads tilt and the screen isn't
    /// occluded — honors the "costs nothing on the all-night dimmed screen" invariant. Reduce
    /// Motion disables parallax entirely.
    private func reconcileMotion() {
        // Stop the gyro whenever the scene is frozen for any reason (dimmed, backgrounded, or
        // low-luminance/Always-On), not just the night-dim veil.
        tiltSource.setActive(currentScene.usesMotion && !scenesFrozen && !reduceMotion)
        SceneDiagnostics.shared.activeScene = currentScene.id   // tag F3 render samples with the visible scene
        SceneDiagnostics.shared.frozen = scenesFrozen
        SceneDiagnostics.shared.reduceMotion = reduceMotion
    }

    /// Scenes (and CoreMotion) settle to a static frame whenever the screen is occluded by the
    /// night-dim veil, the app isn't active (backgrounded / app-switcher), or the display is in a
    /// low-luminance / Always-On state — or the user turned off the app-level "Moving scenes"
    /// setting. Previously freezing was gated on the sleep-timer veil alone, so a no-timer session
    /// animated at full rate all night. This is purely additive — it only adds reasons to freeze,
    /// never removes the veil case.
    private var scenesFrozen: Bool { screenOutOfSight || !ambientMotion }

    /// The screen itself is out of sight: the veil, backgrounded, or low luminance (Always-On).
    private var screenOutOfSight: Bool {
        audio.screenDimmed || scenePhase != .active || isLuminanceReduced
    }

    // Selected backdrop scene per mode (persisted). Changing it re-renders the home; the
    // Build-mix drawer writes these via SceneSelector.
    @AppStorage("sceneSleep") private var sleepSceneId = "night-sky"
    @AppStorage("sceneFocus") private var focusSceneId = "current"
    /// App-level "Moving scenes" override (Settings ▸ Display). ON by default = the current behavior;
    /// OFF stills the backdrop to a static frame. An explicit control on top of system Reduce Motion,
    /// which by convention only gates parallax (SCREENSAVER-LIBRARY-SPEC §5) — the app toggle is the
    /// home for the user who wants the scene itself to hold still.
    @AppStorage("ambientMotion") private var ambientMotion = true

    private var currentScene: any AmbientScene {
        let mood: SceneMood = audio.focusMode ? .focus : .sleep
        return SceneRegistry.scene(id: audio.focusMode ? focusSceneId : sleepSceneId, mood: mood)
    }

    // Swipe-to-change-backdrop: a left/right swipe anywhere on the home cycles the scene for the
    // current mood and briefly flashes its name. Far cheaper to reach than the buried Backdrop
    // chips in the Build-mix drawer (you can even swipe through scenes from the screensaver).
    @State private var sceneTitleVisible = false
    @State private var sceneTitleHide: DispatchWorkItem?

    private func cycleScene(_ dir: Int) {
        let mood: SceneMood = audio.focusMode ? .focus : .sleep
        let list = SceneRegistry.swipeLoop(for: mood)
        guard list.count > 1 else { return }
        let curId = audio.focusMode ? focusSceneId : sleepSceneId
        let idx = list.firstIndex { $0.id == curId } ?? 0
        let next = list[((idx + dir) % list.count + list.count) % list.count]
        if audio.focusMode { focusSceneId = next.id } else { sleepSceneId = next.id }
        UISelectionFeedbackGenerator().selectionChanged()
        flashSceneTitle()
    }

    private func flashSceneTitle() {
        sceneTitleHide?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { sceneTitleVisible = true }
        let work = DispatchWorkItem {
            withAnimation(.easeIn(duration: 0.6)) { sceneTitleVisible = false }
        }
        sceneTitleHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private var sessionActive: Bool {
        HomeScreensaverPolicy.sessionActive(audioPlaying: audio.isAnythingPlaying,
                                            appleMusicOn: audio.appleMusicOn,
                                            pomodoroRunning: pomodoroRunning)
    }
    private var assistiveTechRunning: Bool { voiceOverOn || switchControlOn }
    private var presentingFromHome: Bool {
        showMix || showTonight || showTimerActionSheet || showBreathing || showOnRamp || nowPlayingPresented
            || modeSwitchRequest != nil
            // A ring drag is interaction too: the 3 s Sleep fade must never pull the chrome (and
            // its hit testing) out from under a finger that's still setting the night.
            || ringDragging
    }

    /// Room kept above the floating mini-player when it shows on Home. The safe bottom comes from
    /// the anchored insets, so it holds still while the screensaver hides the tab bar.
    private var homeClearance: CGFloat {
        MiniPlayerClearanceMath.clearance(safeBottom: screenMaxY - anchoredInsets.bottom,
                                          miniTop: miniPlayerTop)
    }
    private var mayFade: Bool {
        HomeScreensaverPolicy.mayFade(sessionActive: sessionActive,
                                      assistiveTechRunning: assistiveTechRunning,
                                      presenting: presentingFromHome)
    }

    /// A card is up in the coachmark band (first-run, "the timer moved" or the tip card): the
    /// fade waits longer, so it can be read.
    private var tipShowing: Bool {
        currentTip != nil
    }

    /// The tip in the coachmark band, if any: one rule for the band and the fade delay above.
    private var currentTip: CoachmarkContent? {
        CoachmarkContent.current(focusMode: audio.focusMode, hasCompletedFirstRun: hasCompletedFirstRun,
                                 hasSeenNightRingTip: hasSeenNightRingTip,
                                 tipCardDue: tipCardDue, sessionActive: sessionActive,
                                 tonight: tonight)
    }

    private var chromeLift: EdgeInsets {
        HomeScreensaverPolicy.chromeLift(anchored: anchoredInsets, live: liveInsets)
    }

    private func scheduleIdleFade() {
        idleFade?.cancel()
        guard homeVisible, mayFade else { return }
        // Both modes settle to the bare backdrop after a spell of no interaction (delays in
        // HomeScreensaverPolicy). Any change to a mayFade input cancels or reschedules this item,
        // so it can't fire on stale conditions.
        let delay = HomeScreensaverPolicy.idleDelay(focusMode: audio.focusMode, tipShowing: tipShowing)
        let work = DispatchWorkItem {
            guard self.homeVisible else { return }   // @State: reads the live value, not the copy's
            withAnimation(.easeInOut(duration: 0.9)) { self.audio.ambientScreensaver = true }
        }
        idleFade = work
        // Any touch reschedules it (see the simultaneousGesture in body), so it only runs once
        // you've stopped touching the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func wakeChrome() {
        idleFade?.cancel()
        if audio.ambientScreensaver {
            // Sleep eyes are dark-adapted: bring the controls up slowly rather than snapping them
            // on. They take taps immediately; only the light ramps.
            withAnimation(.easeOut(duration: audio.focusMode ? 0.4 : 1.0)) { audio.ambientScreensaver = false }
        }
        scheduleIdleFade()
    }

    var pal: Palette { Palette(focusMode: audio.focusMode) }

    /// Sleep Home is the Tonight one: three rows, the corner switch and the Tonight sheet
    /// (docs/designs/TONIGHT-ROWS-AND-SHEET.md). Focus keeps its own Home.
    private var tonight: Bool { AppConfig.tonightHomeEnabled && !audio.focusMode }

    /// The ring and orb's size at rest: smaller at the accessibility text sizes, so the rows keep
    /// their room on a small phone.
    private var heroBase: CGFloat { typeSize.isAccessibilitySize ? 0.7 : 1 }

    /// What the Sounds row names: the sounds playing, or at rest the ones Play would start
    /// (`resolveBegin`: the last mix, else the first bed, else the noise bed).
    private var tonightSoundNames: [String] {
        if audio.isAnythingPlaying {
            let layers = audio.extraLayers.filter { !($0.muted ?? false) }.map { SoundNames.noise($0.type) }
            return TonightWords.soundNames(noiseOn: audio.noiseOn, noise: SoundNames.noise(audio.noiseType),
                                           layers: layers, binauralOn: audio.binauralOn,
                                           binaural: SoundNames.binaural(audio.binauralPreset))
        }
        if let mix = mixStore.lastMix, mix.noiseOn || mix.binauralOn || mix.podcastUrl != nil {
            let layers = (mix.extraLayers ?? []).filter { !($0.muted ?? false) }
                .map { resumeDisplayName(noise: $0.type) }
            return TonightWords.soundNames(noiseOn: mix.noiseOn, noise: resumeDisplayName(noise: mix.noiseType),
                                           layers: layers, binauralOn: mix.binauralOn,
                                           binaural: resumeDisplayName(binaural: mix.binauralPreset))
        }
        return TonightWords.soundNames(noiseOn: true, noise: SoundNames.noise(audio.noiseType), layers: [],
                                       binauralOn: !hasStartedFirstSession,
                                       binaural: SoundNames.binaural(audio.binauralPreset))
    }

    /// A row tapped: Sounds and Ends open their page of the Tonight sheet; Listening opens the
    /// player, or the Podcasts tab with nothing loaded (its own page is step 2).
    private func openRow(_ row: TonightRowKind) {
        switch row {
        case .sounds: openTonight(.sounds)
        case .ends: openTonight(.ends)
        case .listening:
            retireFirstRunTip()   // the card's ask was "tap a line"
            openListening()
        }
    }

    private func openTonight(_ page: TonightPage) {
        retireFirstRunTip()   // the card's ask was "tap a line"
        tonightPage = page
        showTonight = true
    }

    /// The Listening row, or the sheet's "Listening": today's Now Playing sheet with an episode
    /// loaded, else the Podcasts tab. From the sheet it waits for the sheet to close (ContentView's
    /// sheet can't present over Home's, and a tab switch under it would leave it up).
    private func openListening() {
        let open: () -> Void = audio.loadedEpisode != nil ? openNowPlaying : { selectedTab = 1 }
        if showTonight {
            afterMixSheet = open
            showTonight = false
        } else {
            open()
        }
    }

    private var tonightRows: some View {
        TonightRows(audio: audio, soundNames: tonightSoundNames, playing: audio.isAnythingPlaying,
                    lengthMinutes: NightRingMath.sanitized(nightLength), pal: pal, open: openRow)
    }

    /// The corner row, top left: the mode button and nothing else. Always 44 pt tall, so the ring
    /// sits in the same place whether or not Focus is offered.
    private var cornerRow: some View {
        HStack(spacing: 0) {
            if AppConfig.focusModeEnabled {
                ModeCornerButton(focusMode: audio.focusMode, pal: pal, onSelect: requestMode)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 44)
        .padding(.leading, UI.md)
        .padding(.top, 6)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { heroTop = $0 }
    }

    /// Spacing in the orb's stack (orb, night line, pills). The veil's glance places its line from it.
    static let heroSpacing: CGFloat = 20

    // The currently-playing layers, shown as pills under the orb.
    private var activeLayers: [String] {
        var p: [String] = []
        if audio.noiseOn { p.append(SoundNames.noise(audio.noiseType)) }
        if audio.binauralOn { p.append(SoundNames.binaural(audio.binauralPreset)) }
        if audio.isPodPlaying { p.append("Podcast") }
        return p
    }

    // The mode-aware bottom session control is now the `SessionButton` leaf (below), which
    // observes the timers directly so its countdown stays live without re-rendering HomeView.

    private func statusText() -> String {
        var parts: [String] = []
        if audio.noiseOn { parts.append(SoundNames.noise(audio.noiseType)) }
        if audio.binauralOn { parts.append(SoundNames.binaural(audio.binauralPreset)) }
        if audio.isPodPlaying { parts.append("Podcast") }
        
        let layers = parts.isEmpty ? "All paused" : parts.joined(separator: " + ")
        
        if audio.isAnythingPlaying {
            // The live countdown lives in NightLine / NightRing (which observe the timer), so
            // statusText stays timer-free and doesn't re-render HomeView each second.
            return layers
        } else {
            if let mix = mixStore.lastMix, (mix.noiseOn || mix.binauralOn || mix.podcastUrl != nil) {
                var p: [String] = []
                if mix.noiseOn { p.append(resumeDisplayName(noise: mix.noiseType)) }
                if mix.binauralOn { p.append(resumeDisplayName(binaural: mix.binauralPreset)) }
                if mix.podcastUrl != nil { p.append("Podcast") }
                return "Resume · \(p.joined(separator: " + "))"
            }
            return "Tap to begin"
        }
    }

    // R2 (FOCUS-MODE-SPEC): the label must show what tapping will *actually* resume.
    // `resumeMix` snaps cross-mode sounds into the current palette (reconcileSoundsToMode: a
    // sound that belongs stays, anything else lands on the palette's first), so mirror that snap
    // here instead of echoing a stale Sleep mix's sound names in Focus.
    private func resumeDisplayName(noise: String) -> String {
        let palette = audio.focusMode ? AudioEngine.focusNoises : AudioEngine.sleepNoises
        return SoundNames.noise(palette.contains(noise) ? noise : (palette.first ?? noise))
    }
    private func resumeDisplayName(binaural: String) -> String {
        let palette = audio.focusMode ? AudioEngine.focusBinaurals : AudioEngine.sleepBinaurals
        return SoundNames.binaural(palette.contains(binaural) ? binaural : (palette.first ?? binaural))
    }

    /// How beginning playback from rest would go: resume the last mix, the first-run layered bed,
    /// or the transport's own resume (which always lands on at least the noise bed). Decided now,
    /// run later (the breathing on-ramp holds it), and only then counted as the first session.
    private func resolveBegin() -> () -> Void {
        let mix = mixStore.lastMix.flatMap { $0.noiseOn || $0.binauralOn || $0.podcastUrl != nil ? $0 : nil }
        let begin = SessionGuards.begin(hasResumableMix: mix != nil, firstSessionStarted: hasStartedFirstSession)
        return {
            hasStartedFirstSession = true
            switch begin {
            case .resume: if let mix { audio.resumeMix(mix) }
            case .firstBed: audio.startDefaultMix()
            case .transport: audio.toggleMasterTransport()
            }
        }
    }

    /// The first-run card asked for this start ("Tap the orb to begin"): retire it, as Got it does.
    private func retireFirstRunOnStart(beginsFromRest: Bool) {
        guard CoachmarkContent.startRetiresFirstRun(showing: currentTip, beginsFromRest: beginsFromRest) else { return }
        withAnimation(.easeInOut(duration: 0.3)) { retireFirstRunTip() }
    }

    private func heroTap() {
        // A tap that begins retires the first-run card at the tap, before the breathing on-ramp
        // (if it's on) holds the start: the card's one ask was this tap. A pause leaves it.
        retireFirstRunOnStart(beginsFromRest: !audio.isAnythingPlaying)
        // Already playing → just toggle (pause). The on-ramp is only for *beginning* a session.
        if audio.isAnythingPlaying {
            audio.toggleMasterTransport()
            return
        }

        // The night ring's timer starts with the session itself (AudioEngine.noteSessionEdge).
        let begin = resolveBegin()
        // Optional breathing wind-down before Sleep playback (never in Focus — Pomodoro starts now).
        if breathingOnRamp && !audio.focusMode {
            pendingStart = begin
            // The orb stays tappable above the half-height mixer, but a cover can't present over
            // the sheet: close it first.
            presentAfterMix { showOnRamp = true }
        } else {
            begin()
        }
    }

    /// "Play & start timer" from the timer sheet: begin the mix (through the breathing on-ramp
    /// when it's on), then the countdown — so a sleep timer never runs over silence. With the
    /// on-ramp, the countdown starts when the mix does, not while you're still breathing.
    private func playAndStartTimer(minutes: Int?) {
        // The sheet only offers this with nothing playing; a Play that leaves the ring where it was
        // (All night again) doesn't reach the ring's own retire, so this start does it.
        retireFirstRunOnStart(beginsFromRest: !audio.isAnythingPlaying)
        let begin = resolveBegin()
        let session = {
            // The sheet has already set the ring to `minutes` (or All night when nil), so the
            // engine's session-start rule times the night as the mix begins; start it here only if
            // that didn't (no churn). All night starts no timer.
            begin()
            if let minutes, audio.sleepTimer.timerRemaining <= 0 { audio.sleepTimer.startSleepTimer(minutes: minutes) }
        }
        if breathingOnRamp && !audio.focusMode {
            pendingStart = session
            afterTimerSheet = { showOnRamp = true }
        } else {
            session()
        }
    }

    /// Present something from Home, closing the half-height mixer first when it's up: the mixer
    /// leaves Home tappable, but another sheet, cover or confirm can't present over it (it fails
    /// silently and leaves its flag stuck, which also holds the screensaver off).
    private func presentAfterMix(_ present: @escaping () -> Void) {
        if showMix {
            afterMixSheet = present
            showMix = false
        } else if showTonight {
            afterMixSheet = present
            showTonight = false
        } else {
            present()
        }
    }

    /// The timer options sheet, from the night line, the ring's VoiceOver action or the orb's menu.
    private func openTimerOptions() {
        if !hasSeenNightRingTip { hasSeenNightRingTip = true }   // they found the timer
        if tonight {
            // The Ends page: the timer sheet lives there now.
            if showTonight { tonightPage = .ends } else { openTonight(.ends) }
            return
        }
        presentAfterMix { showTimerActionSheet = true }
    }

    /// Retiring the first-run card retires the "timer moved" note too: a new user's first-run copy
    /// already covers the ring, so they should never see a note about it having moved.
    private func retireFirstRunTip() {
        if !hasCompletedFirstRun { hasCompletedFirstRun = true }
        if !hasSeenNightRingTip { hasSeenNightRingTip = true }
    }

    /// The mode switcher asks; a live session gets a confirm first (SessionGuards).
    private func requestMode(_ focus: Bool) {
        // One question at a time: a second tap while a confirm is up or queued is ignored.
        guard modeSwitchRequest == nil, afterMixSheet == nil else { return }
        let warning = SessionGuards.modeSwitchWarning(
            toFocus: focus,
            sleepTimerActive: audio.sleepTimer.timerRemaining > 0,
            sleepSoundsPlaying: !audio.focusMode && audio.isAnythingPlaying,
            pomodoroRunning: pomodoroRunning)
        guard let warning else { applyMode(focus); return }
        let request = PendingModeSwitch(toFocus: focus, warning: warning)
        presentAfterMix { askModeSwitch(request) }
    }

    private func askModeSwitch(_ request: PendingModeSwitch) {
        modeSwitchTitle = request.warning.title
        modeSwitchRequest = request
        modeSwitchTimeout?.cancel()
        let work = DispatchWorkItem { modeSwitchRequest = nil }   // as if "Stay"
        modeSwitchTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }

    /// The ring's length, sanitized on read (a restored backup could hold anything).
    private var nightLengthBinding: Binding<Double> {
        Binding(get: { NightRingMath.sanitized(nightLength) }, set: { nightLength = $0 })
    }

    private func applyMode(_ focus: Bool) {
        if reduceMotion { audio.focusMode = focus }
        else { withAnimation(.easeInOut(duration: 0.2)) { audio.focusMode = focus } }
    }

    private var buildMixButton: some View {
        Button(action: {
            retireFirstRunTip()
            showMix = true
        }) {
            HStack(spacing: 7) {
                Image(systemName: "slider.horizontal.3")
                Text("Build mix").font(.subheadline.weight(.semibold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundColor(pal.text)
            .padding(.horizontal, 22).padding(.vertical, 13)
            .background(Capsule().fill(pal.text.opacity(0.10)))
            .overlay(Capsule().stroke(pal.accent.opacity(0.28), lineWidth: 0.5))
        }
        .frame(minHeight: 44)
        .accessibilityShowsLargeContentViewer()
    }

    private var focusSessionButton: some View {
        SessionButton(pomodoro: audio.pomodoro, pal: pal)
    }

    var body: some View {
        ZStack {
            RadialGradient(
                gradient: Gradient(colors: [pal.glow, pal.bg]),
                center: UnitPoint(x: 0.5, y: 0.82),
                startRadius: 5,
                endRadius: 620
            )
            // Measured INSIDE `.ignoresSafeArea()`, where the gradient is laid out full-bleed.
            // Measured after it, the reading is the un-expanded frame: the tab bar's top edge
            // (791 pt on an iPhone 17 Pro), so `homeClearance` took the tab bar off twice and
            // left Focus's Build mix / Focus session row under the mini-player.
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { screenMaxY = $0 }
            .ignoresSafeArea()

            // Backdrop is the selected AmbientScene for the current mode (Phase 1 of
            // SCREENSAVER-LIBRARY-SPEC): scenes live behind a protocol + registry, so adding
            // one is "conform + register," not editing this branch. Picked in the Build-mix
            // drawer; selection persists per mode.
            currentScene.makeBackdrop(SceneContext(
                palette: pal,
                reduceMotion: reduceMotion,
                paused: scenesFrozen,
                occluded: screenOutOfSight,
                screensaver: audio.ambientScreensaver,
                sleepTimer: audio.sleepTimer,
                pomodoro: audio.pomodoro,
                audioLevel: { [weak audio] in audio?.audioLevel ?? 0 },
                tilt: { tiltSource.tilt },
                focalPoint: audio.focusMode ? nil : orbCenter
            ))
            // Focus scenes step back while the controls show and take the stage once the
            // screensaver hands them the screen. Full strength under live controls, Tide's crest
            // ran near-white through "Focus session" and Sandfall's bulb washed out the mode
            // switcher. Sleep scenes are already dim enough to sit under the controls.
            .opacity(audio.focusMode && !audio.ambientScreensaver ? 0.55 : 1)
            .animation(.easeInOut(duration: 0.9), value: audio.ambientScreensaver)
            .onAppear { reconcileMotion() }
            .onDisappear { tiltSource.stop() }
            .onChange(of: audio.screenDimmed) { _, _ in reconcileMotion() }
            .onChange(of: scenePhase) { _, _ in reconcileMotion() }
            .onChange(of: isLuminanceReduced) { _, _ in reconcileMotion() }
            .onChange(of: currentScene.id) { _, _ in reconcileMotion() }
            .onChange(of: ambientMotion) { _, _ in reconcileMotion() }   // stop CoreMotion when motion is off
            
            // Ambient-minimal foreground: the night sky is the screen. A mode toggle up top,
            // a single central orb (play/pause) with the active sounds as pills, and one
            // "Build mix" control that opens the full mixer in a drawer. Everything detailed
            // is deliberately tucked away.
            VStack(spacing: 0) {
                // The corner mode button (both modes) on the Tonight Home; the old switcher without
                // it. No switcher while Focus is hidden (AppConfig.focusModeEnabled): Home is
                // Sleep's alone.
                Group {
                    if AppConfig.tonightHomeEnabled {
                        cornerRow
                    } else if AppConfig.focusModeEnabled {
                        ModeSwitcher(focusMode: audio.focusMode, pal: pal,
                                     quiet: !audio.focusMode && (sessionActive || audio.sleepTimer.timerRemaining > 0),
                                     onSelect: requestMode)
                            .padding(.horizontal, 40)
                            .padding(.top, 6)
                    }
                }
                // An alert, not a confirmation dialog: iOS 26 draws that as a popover and drops
                // its cancel button, which left one red "Switch to Focus" on a dark screen. An
                // alert always shows the way back ("Stay in Sleep"), and nothing here is red:
                // the switch is reversible, and red is the loudest light in the room at 2am.
                .alert(modeSwitchTitle,
                       isPresented: Binding(get: { modeSwitchRequest != nil },
                                            set: { if !$0 { modeSwitchRequest = nil } }),
                       presenting: modeSwitchRequest) { request in
                    Button(request.warning.confirm) { applyMode(request.toFocus) }
                    Button(request.warning.cancel, role: .cancel) {}
                } message: { request in
                    Text(request.warning.message)
                }

                if let note = audio.playbackNote {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(note).font(.caption).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .foregroundColor(pal.accent)
                    .padding(10)
                    .background(pal.text.opacity(0.05))
                    .cornerRadius(12)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                }

                Spacer()

                VStack(spacing: Self.heroSpacing) {
                    if audio.focusMode {
                        // Focus: the depleting Pomodoro ring is the hero. The orb still
                        // play/pauses audio; the ring + readout report the session. Freeze the
                        // ring/orb redraw whenever they aren't visibly animating, as the Sleep orb
                        // does: the chrome has faded to the screensaver (Focus fades too, mid-
                        // session), or the scenes are frozen (backgrounded, low-luminance, Moving
                        // scenes off; Focus never engages the sleep veil). The paused ring still
                        // steps with the Pomodoro's tick, so it wakes at the true time left.
                        FocusHero(audio: audio, pomodoro: audio.pomodoro, pal: pal, tap: heroTap,
                                  paused: audio.ambientScreensaver || scenesFrozen)

                        FocusSessionReadout(pomodoro: audio.pomodoro,
                                            pal: pal,
                                            idleStatus: statusText(),
                                            layers: activeLayers)
                    } else if tonight {
                        // The ring and orb in a fixed slot: measured at rest, so when the Tonight
                        // sheet is up the frame inside can shrink and lift them whole above it
                        // (TonightHeroFit) without the slot, or Home, moving. No long-press menu:
                        // the Ends row is the way to the timer's options.
                        Color.clear
                            .frame(width: NightRing.frameSize * heroBase, height: NightRing.frameSize * heroBase)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                                heroSlot = rect
                                orbCenter = CGPoint(x: rect.midX, y: rect.midY)
                            }
                            .overlay {
                                TonightHeroFrame(edge: tonightEdge, slot: heroSlot, top: heroTop, baseScale: heroBase) {
                                    ZStack {
                                        OrbButton(audio: audio, pal: pal, tap: heroTap,
                                                  paused: audio.ambientScreensaver || scenesFrozen,
                                                  idleStatus: statusText())
                                            .anchorPreference(key: CoachmarkAnchorKey.self, value: .bounds) { [.orb: $0] }
                                        // Shrunk over the sheet, it shows the length and can't be
                                        // dragged: the Ends page sets it then.
                                        NightRing(sleepTimer: audio.sleepTimer, pal: pal,
                                                  playing: audio.isAnythingPlaying,
                                                  lengthMinutes: nightLengthBinding,
                                                  dragging: $ringDragging,
                                                  openOptions: openTimerOptions,
                                                  adjustable: !showTonight)
                                    }
                                    .frame(width: NightRing.frameSize, height: NightRing.frameSize)
                                }
                            }

                        // The morning line keeps its rule (at rest, mornings only), between the ring
                        // and the rows; a card in the band takes the morning instead.
                        if activeLayers.isEmpty, let morningLine, currentTip == nil {
                            MorningReadbackLine(line: morningLine, pal: pal)
                                .opacity(ringDragging ? 0 : 1)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: ringDragging)
                                .transition(.opacity)
                        }

                        // "+15m" as the fade is about to cut the night off, until the glance has its
                        // own (TONIGHT-ROWS-AND-SHEET.md, step 1).
                        BumpTimerButton(sleepTimer: audio.sleepTimer, pal: pal)
                    } else {
                        // Freeze the orb's breath whenever it isn't visible: the chrome has
                        // faded to the screensaver (opacity 0 below) OR the screen is occluded/
                        // backgrounded/low-luminance. Stops the all-night invisible blur composite.
                        // The orb inside the night ring: tap the disc to play, drag the ring's
                        // handle to set how long the night runs (Play honours it).
                        ZStack {
                            OrbButton(audio: audio, pal: pal, tap: heroTap,
                                      paused: audio.ambientScreensaver || scenesFrozen,
                                      idleStatus: statusText())
                                .anchorPreference(key: CoachmarkAnchorKey.self, value: .bounds) { [.orb: $0] }
                                // Long-press: the full timer options (ambient tail, end of episode).
                                .contextMenu {
                                    Button { openTimerOptions() } label: {
                                        Label("Timer options", systemImage: "moon.zzz")
                                    }
                                }
                            NightRing(sleepTimer: audio.sleepTimer, pal: pal,
                                      playing: audio.isAnythingPlaying,
                                      lengthMinutes: nightLengthBinding,
                                      dragging: $ringDragging,
                                      openOptions: openTimerOptions)
                        }
                        .onGeometryChange(for: CGPoint.self) { proxy in
                            let f = proxy.frame(in: .global)
                            return CGPoint(x: f.midX, y: f.midY)
                        } action: { orbCenter = $0 }

                        NightLine(resumeText: statusText(),
                                  playing: audio.isAnythingPlaying,
                                  lengthMinutes: NightRingMath.sanitized(nightLength),
                                  sleepTimer: audio.sleepTimer,
                                  pal: pal,
                                  openOptions: openTimerOptions)
                            .anchorPreference(key: CoachmarkAnchorKey.self, value: .bounds) { [.nightLine: $0] }
                            // Mid-drag the orb shows the length being set, large; the line under it
                            // still showed the old one. Step it out of the way until the drag ends.
                            .opacity(ringDragging ? 0 : 1)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: ringDragging)

                        if !activeLayers.isEmpty {
                            LayerPills(layers: activeLayers, pal: pal)
                        } else if let morningLine, currentTip == nil {
                            // At rest the pills' slot is free: the morning after a night that held, it
                            // says how the night went. Play swaps it for the pills, so the orb
                            // barely moves; a card in the band below takes the morning instead.
                            MorningReadbackLine(line: morningLine, pal: pal)
                                .opacity(ringDragging ? 0 : 1)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: ringDragging)
                                .transition(.opacity)
                        }

                        // Rescued from the old HeroTransport: as the fade is about to cut the
                        // night off, offer a half-asleep one-tap "+15m". Now a leaf observing the
                        // timer directly so its show/hide threshold tracks the live countdown
                        // without re-rendering HomeView each second.
                        BumpTimerButton(sleepTimer: audio.sleepTimer, pal: pal)
                    }
                }

                Spacer()

                if tonight {
                    // Tonight's three rows, anchored to the bottom about 24 pt above the tab bar
                    // (Sleep Home has no mini-player now). Never capped: at large text the ring
                    // shrinks first (`heroBase`), then the rows scroll. Laid out ahead of the
                    // spacers, so they're offered all the room left before they scroll.
                    ViewThatFits(in: .vertical) {
                        tonightRows
                        ScrollView { tonightRows }
                            .scrollBounceBehavior(.basedOnSize)
                    }
                    .layoutPriority(1)
                    .anchorPreference(key: CoachmarkAnchorKey.self, value: .bounds) { [.mixRow: $0] }
                    .padding(.bottom, 24 + homeClearance)
                } else {
                VStack(spacing: 6) {
                    if audio.focusMode {
                        // Side by side when they fit; stacked at large text sizes, where the row
                        // used to wrap "Build / mix" and run off the screen edge.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { buildMixButton; focusSessionButton }
                            VStack(spacing: 6) { buildMixButton; focusSessionButton }
                        }
                    } else {
                        // Sleep's timer lives on the orb's ring, so Build mix stands alone.
                        buildMixButton
                    }
                }
                // Capped like the mini-player it sits above: past accessibility size 2 the stacked
                // pair outgrew a small phone (iPhone SE) and pushed the orb's line into "Build mix".
                // The buttons adopt the Large Content Viewer, so a long press still shows them large.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(maxWidth: .infinity)
                .anchorPreference(key: CoachmarkAnchorKey.self, value: .bounds) { [.mixRow: $0] }
                // Clear of the floating mini-player by its measured height, when it shows on Home
                // (Focus, or an episode loaded). Measured from the screen edge and the anchored
                // insets, so it holds through the screensaver and can't feed back into itself.
                .padding(.bottom, 16 + homeClearance)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: homeClearance)
                }
            }
            // First-run coachmark: a single dismissible card pointing down at "Build mix" so a new
            // user discovers the layering. It fills the band between the orb's disc and the Build
            // mix row, measured from both (a fixed offset can't fit every phone and text size),
            // and picks a layout that fits it — so it never covers the orb its copy says to tap,
            // nor the row it points at. Inside the chrome stack, so it rides the chrome's fade.
            .overlayPreferenceValue(CoachmarkAnchorKey.self) { anchors in
                if let tip = currentTip,
                   let orb = anchors[.orb], let mixRow = anchors[.mixRow] {
                    GeometryReader { proxy in
                        // Below the night line: the tip talks about the ring and its line, so both
                        // stay visible (falling back to clearing the ring if the line isn't measured).
                        let room = anchors[.nightLine].map {
                            CoachmarkLayout.room(belowY: proxy[$0].maxY, mixRowTop: proxy[mixRow].minY)
                        } ?? CoachmarkLayout.room(orb: proxy[orb], mixRowTop: proxy[mixRow].minY,
                                                  clearRadius: NightRing.ringSize / 2 * heroBase + 4)
                        FirstRunCoachmark(pal: pal, content: tip, dismiss: {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                // Each tip retires its own way: the tip card's "No thanks" spends
                                // the card, never the night-ring note (eng run 2, Scope #1).
                                if tip == .firstRun || tip == .tonight { retireFirstRunTip() }
                                else if tip == .nightRing { hasSeenNightRingTip = true }
                                else { onTipCardDeclined() }
                            }
                        }, leaveTip: onLeaveTip,
                           onShown: { if tip == .tip { onTipCardShown() } })
                        .padding(.horizontal, 28)
                        .frame(width: proxy.size.width, height: room.height, alignment: .bottom)
                        .offset(y: room.top)
                    }
                    .transition(.opacity)
                }
            }
            // Hold position while the screensaver has the tab bar hidden (see `chromeLift`).
            .padding(.top, chromeLift.top)
            .padding(.bottom, chromeLift.bottom)
            // All of it fades, the ring too: the screensaver is the scene alone. The night's time
            // left is a tap on the veil away (its glance), not a mark left over the scene.
            .opacity(audio.ambientScreensaver ? 0 : 1)
            .allowsHitTesting(!audio.ambientScreensaver)
            .animation(.easeInOut(duration: 0.9), value: audio.ambientScreensaver)
            // Any touch on the live controls is interaction — push the idle countdown back
            // (simultaneous so it doesn't steal taps from the buttons underneath).
            .simultaneousGesture(
                TapGesture().onEnded {
                    if !audio.ambientScreensaver { scheduleIdleFade() }
                }
            )

            // Once the controls have faded, a transparent layer catches the next tap to
            // bring them back. The scene stays visible underneath — the screensaver.
            if audio.ambientScreensaver {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { wakeChrome() }
                    .accessibilityLabel("Show controls")
                    // Voice Control can't be detected (no public API), so the fade can't stand down
                    // for it as it does for VoiceOver. This full-screen button is its way back:
                    // "Tap Show controls", "Tap Wake" or "Tap Controls".
                    .accessibilityInputLabels(["Show controls", "Wake", "Controls"])
                    .accessibilityAddTraits(.isButton)
                    // Under the night veil only the veil should answer "Wake". Hidden here as well
                    // as on the TabView; XCUITest can't see either, so it's device-checked (§Q.5).
                    .accessibilityHidden(audio.screenDimmed)
            }

            // Transient backdrop name, shown for ~1.6s after a swipe changes the scene.
            if sceneTitleVisible {
                VStack {
                    Text(currentScene.title)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .tracking(1.0)
                        .foregroundColor(pal.text)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(pal.text.opacity(0.10)))
                        .overlay(Capsule().stroke(pal.accent.opacity(0.25), lineWidth: 0.5))
                        .padding(.top, 70)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        // Home's own accessibility shape. Without it SwiftUI gives this container the night ring's
        // (NightRing's `.contentShape(.accessibility, RingBand…)`): a 250 pt square around the
        // orb, which clipped every other control on Sleep Home out of the accessibility hit test
        // (XCUITest called the mode switcher and Build mix unhittable).
        .contentShape(.accessibility, Rectangle())
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets in
            liveInsets = insets
            // Anchor only while the tab bar shows, so the lift is exactly what hiding it took away.
            if !audio.ambientScreensaver { anchoredInsets = insets }
        }
        // A small home-screen gesture vocabulary, simultaneous so it coexists with the orb press
        // and the idle-fade tap:
        //   • swipe left/right  → cycle the backdrop for the current mood,
        //   • swipe up          → open the Build-mix sheet (the full mixer, one gesture away).
        // Both count as interaction (wake chrome / reset the idle countdown).
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { v in
                    guard !ringDragging else { return }   // that touch was setting the night
                    let dx = v.translation.width, dy = v.translation.height
                    if abs(dx) > abs(dy) * 1.3 && abs(dx) > 48 {
                        if audio.ambientScreensaver { wakeChrome() } else { scheduleIdleFade() }
                        cycleScene(dx < 0 ? 1 : -1)               // swipe left → next scene
                    } else if dy < -60 && abs(dy) > abs(dx) * 1.3 {
                        if audio.ambientScreensaver { wakeChrome() }
                        if tonight {
                            openTonight(.sounds)                  // swipe up → tonight's sounds
                        } else {
                            retireFirstRunTip()
                            showMix = true                        // swipe up → open the mixer
                        }
                    }
                }
        )
        .onAppear {
            homeVisible = true
            scheduleIdleFade()
        }
        // Leaving Home (tab switch, sheet, etc.): kill the pending idle-fade so the screensaver
        // can't engage while another tab is showing and hide its tab bar (the "stuck off Home" bug).
        .onDisappear {
            homeVisible = false
            idleFade?.cancel()
        }
        // Every mayFade input cancels or reschedules on change — the pending fade never outlives
        // the conditions it was scheduled under.
        .onReceive(audio.pomodoro.$isRunning) { pomodoroRunning = $0 }
        .onChange(of: sessionActive) { _, active in
            // A session ending on its own (sleep timer, AirPods out, an interruption) must not
            // light the room: if the screen has already faded it stays dark until a tap, and
            // visible controls simply stay put. Only the pending fade is dropped.
            if active { scheduleIdleFade() } else { idleFade?.cancel() }
        }
        // A mini-player tap is interaction with the Home screen too.
        .onChange(of: miniPlayerTouches) { _, _ in
            if !audio.ambientScreensaver { scheduleIdleFade() }
        }
        // The controls woken from outside (the veil's second tap): restart the countdown.
        .onChange(of: audio.ambientScreensaver) { _, on in if !on { scheduleIdleFade() } }
        // VoiceOver / Switch Control turned on mid-screensaver: bring every control back now.
        .onChange(of: assistiveTechRunning) { _, _ in wakeChrome() }
        // A sheet opening cancels the countdown; closing one wakes the chrome and restarts it.
        .onChange(of: presentingFromHome) { _, _ in wakeChrome() }
        // A tip dismissed (or shown) changes the delay: restart the countdown at the new length.
        .onChange(of: tipShowing) { _, _ in if !audio.ambientScreensaver { scheduleIdleFade() } }
        // Using the ring counts as finding it: retire both tips.
        .onChange(of: nightLength) { _, _ in
            retireFirstRunTip()
            if !hasSeenNightRingTip { hasSeenNightRingTip = true }
        }
        // A confirm answered (or timed out) needs no pending auto-dismiss.
        .onChange(of: modeSwitchRequest == nil) { _, cleared in
            if cleared { modeSwitchTimeout?.cancel(); modeSwitchTimeout = nil }
        }
        .onChange(of: audio.focusMode) { _, _ in
            // Switching mood counts as interaction: bring the chrome back and restart the idle
            // countdown so the new mood's screensaver timing (Sleep fast / Focus longer) applies.
            wakeChrome()
        }
        .fullScreenCover(isPresented: $showBreathing) {
            BreathingView(isPresented: $showBreathing)
        }
        .fullScreenCover(isPresented: $showOnRamp) {
            BreathingOnRampView(
                onBegin: {
                    showOnRamp = false
                    let start = pendingStart
                    pendingStart = nil
                    start?()
                },
                onCancel: {
                    showOnRamp = false
                    pendingStart = nil
                }
            )
        }
        .sheet(isPresented: $showTimerActionSheet, onDismiss: {
            let next = afterTimerSheet
            afterTimerSheet = nil
            // A follow-up (a cover, a confirm, Play) is the person carrying on, not a break.
            if let next { next() } else { naturalBreak() }
        }) {
            TimerSelectionSheet(audio: audio, isPresented: $showTimerActionSheet, pal: pal,
                                playAndStart: playAndStartTimer)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                // Let the home scene drift dimly behind the sheet so the glass panels have real
                // moving content to refract — the difference between a flat box and real glass.
                .presentationBackground(pal.bg.opacity(reduceTransparency ? 1 : 0.72))
        }
        .sheet(isPresented: $showTonight, onDismiss: {
            // The Ends page's Play hands the on-ramp over as the timer sheet's did; the rest
            // (the player, a cover, a confirm) as the mixer's did.
            let next = afterMixSheet ?? afterTimerSheet
            afterMixSheet = nil
            afterTimerSheet = nil
            if let next { next() } else { naturalBreak() }
        }) {
            TonightSheet(audio: audio, mixStore: mixStore, page: $tonightPage, isPresented: $showTonight,
                         pal: pal, edge: tonightEdge, playAndStart: playAndStartTimer,
                         openListening: openListening)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(pal.bg.opacity(reduceTransparency ? 1 : 0.72))
                // At half height the scene stays live and the orb tappable, as the mixer's did.
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .sheet(isPresented: $showMix, onDismiss: {
            let next = afterMixSheet
            afterMixSheet = nil
            if let next { next() } else { naturalBreak() }
        }) {
            MixDrawer(audio: audio, mixStore: mixStore, pal: pal, onPickEpisode: {
                showMix = false
                selectedTab = 1   // jump to the Podcasts tab to choose an episode
            }, onBreathing: {
                // Breathing is a full-screen cover; it can only present once the sheet is gone.
                afterMixSheet = { showBreathing = true }
                showMix = false
            })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(pal.bg.opacity(reduceTransparency ? 1 : 0.72))
                // Scene-visible half-sheet (the "easy + pleasant" mixer ask): at .medium the home
                // scene above stays BRIGHT and LIVE — no dimming scrim, still tappable — so you can
                // hear-and-see the mix while you adjust it. Dragging up to .large re-dims so the full
                // editor (saved mixes, scene picker) has the screen. iOS 16.4+ / target is iOS 17.
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }
}

/// A mode switch held for its confirm.
struct PendingModeSwitch {
    let toFocus: Bool
    let warning: SessionGuards.ModeSwitchWarning
}
