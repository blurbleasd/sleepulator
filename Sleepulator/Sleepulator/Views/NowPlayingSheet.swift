import SwiftUI

/// The full player. Sleep is its hard case: opened in a dark room to check the time left or step
/// back 15 seconds, then left alone. It speaks Home's night language (OrbButton, VolumeBar,
/// ChipRow): depth from darkness, accents as hairlines and glyphs, no solid fills, nothing
/// cold-white. In Sleep the artwork sits back a long way and the title is held to two lines;
/// Focus, a daytime mode, keeps the artwork full.
///
/// Built for a drowsy thumb: back · play · forward, symmetric, with play dead centre; nothing
/// moves under the finger (the status line has a fixed slot); big scrubs can be taken back; a
/// queue removal can be undone; and Next lives with the queue it acts on, not beside skip-15.
struct NowPlayingSheet: View {
    @ObservedObject var audio: AudioEngine
    /// Observed directly so the Up Next queue list refreshes after Phase 3 dropped the
    /// queueManager objectWillChange forward into AudioEngine.
    @ObservedObject var queue: PodcastQueueManager
    /// High-frequency playback position, observed directly (see PlaybackProgress).
    @ObservedObject var progress: PlaybackProgress
    @Binding var isPresented: Bool
    let pal: Palette
    /// Any touch in the sheet. The night veil counts its 60 s from the last interaction; without
    /// this, a sheet in use could be swept away when the veil drops (ContentView).
    var onInteraction: () -> Void = {}

    /// "Back to 3:20": offered for a few seconds after a scrub jumps more than two minutes.
    @State private var seekUndo: SeekUndo?
    /// The last queue removal, offered back for a few seconds.
    @State private var removed: RemovedEpisode?
    /// Home's Sleep timer sheet, opened from the night line.
    @State private var showTimerOptions = false
    @ScaledMetric(relativeTo: .largeTitle) private var playDisc: CGFloat = 76
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct RemovedEpisode: Equatable {
        let episode: Episode
        let index: Int
    }

    /// Tied to the episode it was made for: on its own it outlived an auto-advance, and on the next
    /// episode "Back to 58:00" seeked past the end, marking it played (and deleting its download
    /// with delete-on-completion on).
    private struct SeekUndo: Equatable {
        let episodeId: String
        let seconds: Double
    }

    private var phase: NowPlayingState.Phase { audio.playerPhase(progress) }
    /// The scrubber works only once the player knows where it is and how long the episode runs.
    private var canSeek: Bool { NowPlayingState.canSeek(phase, duration: progress.duration) }
    /// The relative skips need a position, not a length (live streams keep them).
    private var canSkip: Bool { NowPlayingState.canSkip(phase) }
    /// Sleep's dusk palette, the dark-room case.
    private var night: Bool { pal.warm }
    /// Wall-clock seconds to the episode's end at the current speed; nil when the length isn't known.
    private var episodeRemaining: Double? {
        guard canSeek else { return nil }
        return max(0, progress.duration - progress.elapsed) / max(0.1, audio.playbackSpeed)
    }

    private func withMotion(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation(.easeOut(duration: 0.25)) { change() } }
    }

    // MARK: Up Next rows

    @ViewBuilder
    private func queueRow(ep: Episode, isFirst: Bool, isLast: Bool) -> some View {
        // The title plays the episode now (it couldn't be reached from the queue before).
        let title = Button(action: { onInteraction(); queue.playEpisode(ep) }) {
            Text(ep.title)
                .font(.system(.headline, design: .rounded))
                .foregroundColor(pal.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Plays now")
        .layoutPriority(1)

        let nowPlayingId = audio.loadedEpisode?.id
        // Fixed slots: up, down and remove keep their places on every row (a missing "up" on the
        // first row used to slide the others over, so the same spot did different things).
        let controls = HStack(spacing: UI.xs) {
            rowButton("chevron.up.circle", label: "Move \(ep.title) up", hidden: isFirst) {
                withMotion { queue.moveInUpNext(ep, by: -1, nowPlayingId: nowPlayingId) }
            }
            rowButton("chevron.down.circle", label: "Move \(ep.title) down", hidden: isLast) {
                withMotion { queue.moveInUpNext(ep, by: 1, nowPlayingId: nowPlayingId) }
            }
            rowButton("xmark.circle", label: "Remove \(ep.title) from queue", hidden: false) {
                withMotion {
                    if let i = queue.remove(ep) { removed = RemovedEpisode(episode: ep, index: i) }
                }
            }
        }

        // At accessibility sizes the title can't share a row with three buttons — stack them.
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: UI.sm) {
                    title
                    HStack { Spacer(); controls }
                }
            } else {
                HStack(spacing: UI.md) {
                    title
                    controls
                }
            }
        }
        .padding(.vertical, UI.xs)
        .padding(.horizontal, UI.lg)
        .background(RoundedRectangle(cornerRadius: UI.cardRadius).fill(pal.text.opacity(0.05)))
        .padding(.horizontal, UI.xxl)
    }

    /// An outlined row glyph in the dim tone (the filled discs read as lit buttons). A hidden one
    /// keeps its slot.
    private func rowButton(_ symbol: String, label: String, hidden: Bool,
                           action: @escaping () -> Void) -> some View {
        // Each action counts as interaction itself: Voice Control and Full Keyboard Access never
        // fire the sheet-wide tap gesture.
        Button(action: { onInteraction(); action() }) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundColor(pal.dim)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(hidden ? 0 : 1)
        .disabled(hidden)
        .accessibilityHidden(hidden)
        .accessibilityLabel(label)
    }

    // MARK: Status

    /// Under the title, in a slot of fixed height, so a note arriving after Play (buffering, the
    /// limiter) no longer pushes the transport down under the thumb that just pressed it. A
    /// failure gets its way out right here, not a raw system error. Notes are information, not
    /// alarms: dim, not amber.
    private func statusSlot(_ state: NowPlayingState) -> some View {
        // A clear 44 pt base holds the slot open when it's empty (a frame on an empty Group
        // collapses), so the chip, a note or nothing all leave the scrubber where it was.
        ZStack {
            Color.clear.frame(height: 44)
            statusContent(state)
        }
        .padding(.horizontal, UI.xxl)
    }

    @ViewBuilder
    private func statusContent(_ state: NowPlayingState) -> some View {
        if phase == .failed {
            VStack(spacing: UI.sm) {
                Text(NowPlayingState.failedCopy)
                    .font(.subheadline)
                    .foregroundColor(pal.accent)
                HStack(spacing: UI.md) {
                    Button("Try again") { onInteraction(); audio.retryLoadedEpisode() }
                    if !state.upNext.isEmpty {
                        Button("Play next") { onInteraction(); audio.skipToNextEpisode() }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(pal.text)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(pal.text)
            }
        } else if let undo = seekUndo, undo.episodeId == audio.loadedEpisode?.id, canSeek {
            Button(action: {
                onInteraction()
                audio.seekPodcast(to: undo.seconds / progress.duration)
                withMotion { seekUndo = nil }
            }) {
                Label("Back to \(PlayerClock.string(undo.seconds))", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(pal.text)
                    .padding(.horizontal, UI.lg)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(pal.text.opacity(0.10)))
                    .overlay(Capsule().stroke(pal.accent.opacity(0.28), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to \(PlayerClock.spoken(undo.seconds))")
        } else if phase == .loading {
            Text("Loading…").font(.subheadline).foregroundColor(pal.dim)
        } else if phase == .ready {
            Text(readyLine(state)).font(.subheadline).foregroundColor(pal.dim)
        } else if let note = audio.playbackNote {
            Text(note)
                .font(.subheadline)
                .foregroundColor(pal.dim)
                .multilineTextAlignment(.center)
        } else if audio.limiterOffForStream {
            // The one quiet word on the limiter: here, in dim, where the podcast is. It used
            // to be an amber ⚠ banner on Home and replaced "Playing" in the mini-player.
            Text("Can't soften loud moments on this stream")
                .font(.caption)
                .foregroundColor(pal.dim)
                .multilineTextAlignment(.center)
        }
    }

    /// "Up next · 1 hr 16 min" for an episode waiting at the head of the queue.
    private func readyLine(_ state: NowPlayingState) -> String {
        guard let d = state.hero?.duration, d > 0 else { return "Up next" }
        return "Up next · \(PlayerClock.short(d))"
    }

    // MARK: Transport

    @ViewBuilder
    private var playButton: some View {
        let d = min(playDisc, 92)
        switch phase {
        case .loading:
            // A spinner, but still a pause while it plays (a stall before the first position
            // report); only a load in flight disables it.
            PlayerDiscButton(systemImage: nil, diameter: d, pal: pal) { onInteraction(); audio.togglePodcast() }
                .disabled(audio.episodeLoading)
                .accessibilityLabel(audio.episodeLoading ? "Loading episode" : "Pause podcast")
        case .failed:
            PlayerDiscButton(systemImage: "arrow.clockwise", diameter: d, pal: pal) {
                onInteraction(); audio.retryLoadedEpisode()
            }
            .accessibilityLabel("Try again")
        default:
            PlayerDiscButton(systemImage: audio.isPodPlaying ? "pause.fill" : "play.fill", diameter: d, pal: pal) {
                onInteraction(); audio.togglePodcast()
            }
            // The same names as the mini-player's button (the orb's are "Pause all audio" / "Play").
            .accessibilityLabel(audio.isPodPlaying ? "Pause podcast" : "Play podcast")
        }
    }

    private func skipButton(forward: Bool) -> some View {
        Button(action: {
            onInteraction()
            audio.seekPodcast(seconds: forward ? audio.skipInterval : -audio.skipInterval)
        }) {
            Image(systemName: forward ? audio.skipForwardSymbol : audio.skipBackSymbol)
                .font(.title2)
                .foregroundColor(pal.accent.opacity(canSkip ? 1 : 0.35))
                .frame(minWidth: 56, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSkip)
        .accessibilityLabel("Skip \(forward ? "forward" : "back") \(Int(audio.skipInterval)) seconds")
    }

    // MARK: Body

    var body: some View {
        // Resolved once per render; every section below reads this one value.
        let state = NowPlayingState(loaded: audio.loadedEpisode, queue: queue.queue)
        // At accessibility text sizes the cover gives way, so the transport stays on the first
        // screen.
        let artSize: CGFloat = (night ? 150 : 250) * (typeSize.isAccessibilitySize ? 0.6 : 1)
        ScrollView {
            VStack(spacing: UI.xxl) {
                // The system's drag indicator (ContentView) replaces a hand-drawn one; the close at
                // the top right is the way out for anyone who doesn't swipe, as on every sheet.
                HStack {
                    Spacer()
                    SheetCloseButton(pal: pal) { onInteraction(); isPresented = false }
                }
                .padding(.horizontal, UI.md)

                // Sleep: a smaller, desaturated cover under a dark scrim, so the show's (often
                // near-white) art no longer outshines everything else at 2am. Focus keeps it full.
                EpisodeArtwork(url: state.hero?.artworkUrl, pal: pal, size: artSize,
                               dim: night ? 0.5 : 0)
                    .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)

                VStack(spacing: UI.sm) {
                    Text(state.hero?.title ?? "Nothing queued")
                        .font(night ? .headline : .title3.weight(.semibold))
                        .foregroundColor(pal.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(night ? 2 : 3)
                        .truncationMode(.tail)
                        .padding(.horizontal, UI.xxl)

                    if state.hero == nil {
                        Text("Add episodes from a show's page.")
                            .font(.subheadline)
                            .foregroundColor(pal.dim)
                    } else {
                        statusSlot(state)
                    }
                }

                if state.hero != nil {
                    VStack(spacing: UI.sm) {
                        if phase == .live {
                            Text("Live · \(PlayerClock.string(progress.elapsed))")
                                .font(.caption).foregroundColor(pal.dim).monospacedDigit()
                                .padding(.horizontal, UI.xxl)
                        } else {
                            PlayerScrubber(audio: audio, progress: progress, canSeek: canSeek,
                                           fallbackDuration: state.hero?.duration ?? 0,
                                           pal: pal, onInteraction: onInteraction) { from in
                                guard let id = audio.loadedEpisode?.id else { return }
                                withMotion { seekUndo = SeekUndo(episodeId: id, seconds: from) }
                            }
                        }
                        // How tonight ends for this episode: Sleep only (Focus's timer is the
                        // Pomodoro), once the player knows where it is.
                        if night && state.isLoaded && [.playing, .paused, .finished, .live].contains(phase) {
                            PlayerNightLine(sleepTimer: audio.sleepTimer,
                                            episodeRemaining: episodeRemaining,
                                            // Only while it plays: the end-of-episode timer ticks off
                                            // the playback clock (AudioEngine.startEndOfEpisodeTimer).
                                            canStopAfter: phase == .playing && progress.duration > 5,
                                            pal: pal,
                                            openTimerOptions: { onInteraction(); showTimerOptions = true },
                                            stopAfterEpisode: { onInteraction(); audio.startEndOfEpisodeTimer() })
                        }
                    }

                    // Back · play · forward: symmetric, play centred under the thumb.
                    HStack(spacing: UI.xxl) {
                        skipButton(forward: false)
                        playButton
                        skipButton(forward: true)
                    }

                    // The podcast's level, the setting reached for most at night. It lived only in
                    // Build mix on Home, so changing it meant leaving the player. The same setting
                    // as the mixer's podcast row (podVolume); the phone's buttons still move
                    // everything at once, so this is how the voice sits against the sounds.
                    HStack(spacing: UI.md) {
                        Image(systemName: "speaker.fill")
                            .font(.caption)
                            .foregroundColor(pal.dim)
                            .accessibilityHidden(true)
                        VolumeBar(value: $audio.podVolume,
                                  accent: pal.warm ? pal.accent.opacity(0.75) : pal.accent,
                                  thumbColor: pal.warm ? pal.dim : pal.text,
                                  style: .parameter,
                                  onEditingChanged: { _ in onInteraction() })
                            .accessibilityLabel("Podcast volume")
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.caption)
                            .foregroundColor(pal.dim)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, UI.xxl)
                }

                // Speed: a Picker inside the menu, so the current speed carries a checkmark.
                HStack(spacing: UI.sm) {
                    Text("Speed")
                        .font(.subheadline)
                        .foregroundColor(pal.dim)

                    Menu {
                        Picker("Speed", selection: Binding(get: { audio.playbackSpeed },
                                                           set: { onInteraction(); audio.playbackSpeed = $0 })) {
                            ForEach([0.8, 1.0, 1.2, 1.5, 2.0], id: \.self) { speed in
                                Text(PlayerClock.speedLabel(speed)).tag(speed)
                            }
                        }
                    } label: {
                        Text(PlayerClock.speedLabel(audio.playbackSpeed))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundColor(pal.accent)
                            .padding(.horizontal, UI.lg)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(pal.text.opacity(0.08)))
                    }
                    .accessibilityLabel("Playback speed")
                    .accessibilityValue(String(format: "%.1f times", audio.playbackSpeed))
                }

                // Up Next: everything after the hero, wherever the playing episode sits.
                if !state.upNext.isEmpty {
                    upNextSection(state)
                }

                Spacer().frame(height: UI.xxl)
            }
            // Clear of the system grabber.
            .padding(.top, UI.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.bg.ignoresSafeArea())
        // Taps anywhere count as interaction for the night veil (simultaneous: never steals one).
        .simultaneousGesture(TapGesture().onEnded { onInteraction() })
        .overlay(alignment: .bottom) {
            if let removed {
                undoToast(removed)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Offers expire on their own; SwiftUI cancels a pending expiry when the offer changes or
        // the sheet goes away (closures queued with asyncAfter outlived the sheet).
        .task(id: removed) {
            guard removed != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { withMotion { removed = nil } }
        }
        .task(id: seekUndo) {
            guard seekUndo != nil else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { withMotion { seekUndo = nil } }
        }
        .onChange(of: audio.loadedEpisode?.id) { _, _ in seekUndo = nil }
        .sheet(isPresented: $showTimerOptions) {
            // Home's own timer sheet. From here something is loaded, so "Play & start timer" (shown
            // when paused) resumes the episode; the timer starts first, so the session-start rule
            // keeps the length chosen here rather than the ring's.
            TimerSelectionSheet(audio: audio, isPresented: $showTimerOptions, pal: pal,
                                playAndStart: { minutes in
                                    if let minutes { audio.sleepTimer.startSleepTimer(minutes: minutes) }
                                    audio.resumePodcast()
                                })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(pal.bg)
                // Touches up here are interaction too: they don't reach the sheet underneath.
                .simultaneousGesture(TapGesture().onEnded { onInteraction() })
        }
    }

    private func upNextSection(_ state: NowPlayingState) -> some View {
        VStack(alignment: .leading, spacing: UI.md) {
            HStack(spacing: UI.xs) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Up Next")
                        .font(.system(.title3, design: .rounded).bold())
                        .foregroundColor(pal.text)
                    // Total remaining time — handy when picking a sleep-timer length.
                    // Durations of 0 (unknown/live) are simply not counted.
                    let secs = state.upNext.reduce(0.0) { $0 + max(0, $1.duration ?? 0) }
                    let count = state.upNext.count
                    Text("\(count) episode\(count == 1 ? "" : "s")" + (secs > 60 ? " · \(PlayerClock.short(secs))" : ""))
                        .font(.caption)
                        .foregroundColor(pal.dim)
                }
                Spacer()
                headerButton("shuffle", label: "Shuffle up next", enabled: true) {
                    withMotion { queue.shuffleRemainingQueue(nowPlayingId: audio.loadedEpisode?.id) }
                }
                // Next lives with the queue it acts on. Beside skip-15, at the same weight, it was
                // a 2am mis-tap away from dropping the episode. Off mid-load, so a second tap can't
                // drop the episode that's only just starting.
                if state.isLoaded {
                    headerButton("forward.end", label: "Play next episode", enabled: phase != .loading) {
                        audio.skipToNextEpisode()
                    }
                }
            }
            .padding(.horizontal, UI.xxl)

            let upNext = state.upNext
            ForEach(Array(upNext.enumerated()), id: \.element.id) { i, ep in
                queueRow(ep: ep, isFirst: i == 0, isLast: i == upNext.count - 1)
            }
        }
        .padding(.top, UI.xl)
    }

    private func headerButton(_ symbol: String, label: String, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: { onInteraction(); action() }) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundColor(pal.accent.opacity(enabled ? 1 : 0.35))
                .frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(pal.text.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func undoToast(_ r: RemovedEpisode) -> some View {
        HStack(spacing: UI.md) {
            Text("Removed \u{201C}\(r.episode.title)\u{201D}")
                .font(.subheadline)
                .foregroundColor(pal.text)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: UI.sm)
            Button("Undo") {
                onInteraction()
                withMotion {
                    queue.restore(r.episode, at: r.index)
                    removed = nil
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(pal.accent)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, UI.lg)
        .background(Capsule().fill(.ultraThinMaterial).overlay(Capsule().fill(pal.bg.opacity(0.7))))
        .overlay(Capsule().stroke(pal.text.opacity(0.1), lineWidth: 1))
        .padding(.horizontal, UI.lg)
        .padding(.bottom, UI.lg)
        .accessibilityElement(children: .combine)
    }
}

/// What the player views show for where playback stands: one reading of the engine for both the
/// mini-player and the full player (they used to build it separately).
extension AudioEngine {
    func playerPhase(_ progress: PlaybackProgress) -> NowPlayingState.Phase {
        NowPlayingState.phase(isLoaded: loadedEpisode != nil, failed: podcastFailed,
                              loading: episodeLoading, isPlaying: isPodPlaying,
                              elapsed: progress.elapsed, duration: progress.duration)
    }
}

/// The position fader: Home's VolumeBar, not the system Slider, whose iOS 26 thumb was a
/// pure-white capsule, the brightest object on the Sleep sheet. Relative drag, so a graze can't
/// throw you 50 minutes, with fine trim when the finger drifts off the track. In Sleep the thumb
/// is the dim tone, not cream.
///
/// Its own view, holding its own drag state: as the sheet's @State, every drag frame re-rendered
/// the whole sheet (artwork, Up Next rows) at touch rate.
struct PlayerScrubber: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var progress: PlaybackProgress
    let canSeek: Bool
    /// The episode's length from its feed, shown before the player reports one (not "-0:01").
    let fallbackDuration: Double
    let pal: Palette
    let onInteraction: () -> Void
    /// A scrub that landed more than two minutes away, with where it started.
    let onLongJump: (_ fromSeconds: Double) -> Void
    /// The time labels' size, and the side margin: the Tonight sheet's page has its own.
    var labelFont: Font = .caption2
    var inset: CGFloat = UI.xxl

    @State private var dragging = false
    @State private var scrubProgress: Double = 0
    @State private var startProgress: Double = 0

    var body: some View {
        let duration = canSeek ? progress.duration : fallbackDuration
        let elapsed = canSeek ? (dragging ? scrubProgress * duration : progress.elapsed) : 0
        let skip = audio.skipInterval
        VStack(spacing: UI.xs) {
            VolumeBar(
                value: Binding(
                    get: { canSeek ? (dragging ? scrubProgress : progress.progress) : 0 },
                    set: { scrubProgress = $0 }
                ),
                accent: pal.warm ? pal.accent.opacity(0.75) : pal.accent,
                thumbColor: pal.warm ? pal.dim : pal.text,
                style: .channel,
                customAccessibility: true,
                onEditingChanged: { editing in
                    onInteraction()
                    if editing {
                        startProgress = progress.progress
                        scrubProgress = progress.progress
                        dragging = true
                    } else {
                        // A drag already called off (the bar stopped taking touches, the episode
                        // changed) ends here: its start belongs to what was playing then.
                        let wasDragging = dragging
                        dragging = false
                        guard wasDragging else { return }
                        // A touch that didn't move the thumb is not a seek: seeking in place still
                        // reset the player's resume state (its adaptive rewind and its finished flag).
                        let moved = abs(scrubProgress - startProgress) * progress.duration
                        guard moved >= 1 else { return }
                        audio.seekPodcast(to: scrubProgress)
                        if moved > 120 { onLongJump(startProgress * progress.duration) }
                    }
                }
            )
            .allowsHitTesting(canSeek)
            .opacity(canSeek ? 1 : 0.4)
            // VoiceOver steps by the skip interval, committing each step. (A stand-in Slider moved
            // in ~10% jumps, about 8 minutes of a long episode.)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue(duration > 0
                                ? "\(PlayerClock.spoken(elapsed)) of \(PlayerClock.spoken(duration))"
                                : "Not started")
            .accessibilityAdjustableAction { direction in
                guard canSeek else { return }
                onInteraction()
                switch direction {
                case .increment: audio.seekPodcast(seconds: skip)
                case .decrement: audio.seekPodcast(seconds: -skip)
                @unknown default: break
                }
            }

            HStack {
                Text(duration > 0 ? PlayerClock.string(elapsed) : "--:--")
                Spacer()
                Text(duration > 0 ? "-" + PlayerClock.string(duration - elapsed) : "--:--")
            }
            .font(labelFont).foregroundColor(pal.dim).monospacedDigit().lineLimit(1)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, inset)
        // A drag the system cancelled (the bar stopped taking touches, the episode changed) never
        // reports its end; don't leave the labels frozen on its last frame.
        .onChange(of: canSeek) { _, can in if !can { dragging = false } }
        .onChange(of: audio.loadedEpisode?.id) { _, _ in dragging = false }
    }
}

/// The Sleep player's night line: how tonight ends for this episode (NightLineCopy), opening the
/// timer options, with a one-tap "Stop after this episode" beneath it. Observes the timer itself,
/// so its 1 Hz countdown re-renders only this.
struct PlayerNightLine: View {
    @ObservedObject var sleepTimer: SleepTimerService
    let episodeRemaining: Double?
    /// A finite-length episode is loaded, so a stop-with-episode timer can be set.
    let canStopAfter: Bool
    let pal: Palette
    let openTimerOptions: () -> Void
    let stopAfterEpisode: () -> Void
    @AppStorage("ambientTailMinutes") private var tailMinutes = 0

    var body: some View {
        let line = NightLineCopy.line(timerRemaining: sleepTimer.timerRemaining,
                                      endOfEpisode: sleepTimer.isEndOfEpisode,
                                      inTail: sleepTimer.inTail,
                                      episodeRemaining: episodeRemaining,
                                      tailMinutes: tailMinutes)
        VStack(spacing: UI.xs) {
            Button(action: openTimerOptions) {
                Label(line, systemImage: "moon.zzz")
                    .font(.caption)
                    .foregroundColor(pal.dim)
                    .multilineTextAlignment(.center)
                    // Two lines held open: the countdown's wording changes length as the minutes
                    // pass, and the transport below mustn't move with it.
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sleep timer: \(line)")
            .accessibilityHint("Opens the timer options")

            // Held open when the chip isn't offered, so setting it doesn't pull the transport up.
            ZStack {
                Color.clear.frame(height: 44)
                if canStopAfter && !sleepTimer.isEndOfEpisode && !sleepTimer.inTail {
                    Button(action: stopAfterEpisode) {
                        Label(TimerCopy.stopAfterEpisode, systemImage: TimerCopy.stopAfterEpisodeSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(pal.text)
                            .padding(.horizontal, UI.lg)
                            .frame(minHeight: 44)
                            .overlay(Capsule().strokeBorder(pal.accent.opacity(0.35), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Sets the sleep timer to end with this episode")
                }
            }
        }
        .padding(.horizontal, UI.xxl)
    }
}

/// Play/pause in the orb's language (OrbButton): a dark disc, an accent hairline, an accent
/// glyph. Press tightens, never brightens. It replaces the solid accent `play.circle.fill`, the
/// loudest control on the 2am screen (and on Sleep Home, louder than the orb beside it).
/// `systemImage` nil shows a spinner (loading).
struct PlayerDiscButton: View {
    let systemImage: String?
    let diameter: CGFloat
    let pal: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color(white: 0.09).opacity(0.85))
                Circle().stroke(pal.accent.opacity(0.35), lineWidth: 1)
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: diameter * 0.36, weight: .medium, design: .rounded))
                        .foregroundColor(pal.accent)
                } else {
                    ProgressView().tint(pal.accent)
                }
            }
            .frame(width: diameter, height: diameter)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Circle())
        }
        .buttonStyle(PressTightens())
    }
}

private struct PressTightens: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.9), value: configuration.isPressed)
    }
}

/// An episode's artwork, with a quiet placeholder while it loads, when it fails, or when the feed
/// has none. (The old fallback looked for an "AppIcon" / "icon-512" image that doesn't resolve at
/// runtime, leaving an empty grey slab.)
struct EpisodeArtwork: View {
    let url: String?
    let pal: Palette
    let size: CGFloat
    /// 0…1: how far the art sits back, as darkness laid over it (and half its colour drained at
    /// full). Darkness, not transparency: the app's depth comes from dark, and `.opacity` on the
    /// image didn't hold once a colour filter joined it (white still measured 255 on screen).
    var dim: Double = 0

    var body: some View {
        Group {
            if let url, let u = URL(string: url) {
                AsyncImage(url: u) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                            .saturation(1 - dim)
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .overlay(Color.black.opacity(dim))
        .clipShape(RoundedRectangle(cornerRadius: UI.cardRadius))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: UI.cardRadius)
            .fill(pal.text.opacity(0.06))
            .overlay(
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.28, weight: .light))
                    .foregroundColor(pal.dim.opacity(0.6))
            )
    }
}
