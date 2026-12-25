import SwiftUI

/// The Tonight sheet's Listening page (docs/designs/TONIGHT-ROWS-AND-SHEET.md, step 2): the player,
/// and under it the ways to choose an episode, so neither needs the Podcasts tab. With nothing
/// loaded, choosing is the page. The podcast's volume is the sheet's pinned fader.
///
/// The parts that change by the second are leaves with their own source (`ListeningPlayer` the
/// podcast's clock, `EndsJump` the sleep timer); the lists never re-render with them. What there is
/// to choose is worked out when something it depends on changes, not on every engine publish (a
/// volume drag is one per frame, and a library can hold thousands of episodes).
struct TonightListeningPage: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var queue: PodcastQueueManager
    @ObservedObject var mixStore: MixStore
    /// The library, read by this page (never written: the Podcasts tab owns it); nil until read.
    @Binding var shows: [Podcast]?
    @Binding var undo: ListeningUndo?
    let pal: Palette
    let openEnds: () -> Void
    let openLibrary: (LibraryRequest?) -> Void
    /// An episode was picked: the sheet scrolls back up to the player.
    let onChoice: () -> Void
    /// Something was done here. The veil's minute restarts on any touch by itself; Voice Control and
    /// Full Keyboard Access act without one, and an idle sheet closes (`SessionGuards.veilTimeout`).
    let onInteraction: () -> Void

    @State private var choices = ListeningChoices()
    /// "Show all" on a long queue.
    @State private var wholeQueue = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the choices are worked out from, besides the shows.
    private struct Inputs: Equatable {
        var loadedId: String?
        var headId: String?
        var lastId: String?
        var lastPosition: TimeInterval?
        var finished: Set<String>
    }
    private var inputs: Inputs {
        Inputs(loadedId: audio.loadedEpisode?.id, headId: queue.queue.first?.id,
               lastId: mixStore.lastMix?.podcastId, lastPosition: mixStore.lastMix?.podcastPosition,
               finished: queue.finishedEpisodes)
    }

    var body: some View {
        let loaded = audio.loadedEpisode
        // The queue as the player lists it. With nothing loaded its head is a choice like the rest.
        let upNext = loaded == nil ? queue.queue : NowPlayingState(loaded: loaded, queue: queue.queue).upNext
        VStack(alignment: .leading, spacing: UI.xl) {
            if let loaded {
                ListeningPlayer(audio: audio, progress: audio.playbackProgress, episode: loaded,
                                showName: choices.loadedShowName,
                                artworkUrl: loaded.artworkUrl ?? listedEpisode(loaded.id)?.artworkUrl,
                                hasNext: !upNext.isEmpty, pal: pal, undo: $undo,
                                openEnds: openEnds, playNext: playNext, onInteraction: onInteraction)
            }
            if shows != nil {
                carryOnSection
            }
            if !upNext.isEmpty {
                upNextSection(upNext, loaded: loaded)
            }
            if shows != nil {
                recentSection
                libraryWay
            }
        }
        .padding(.horizontal, UI.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { if shows == nil { await readLibrary() } }
        .onChange(of: inputs, initial: true) { _, _ in workOut() }
        // Re-read after a Backup restore, as the Podcasts tab does.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SleepulatorLibraryReload"))) { _ in
            Task { await readLibrary() }
        }
    }

    // MARK: Data

    /// Read and decoded off the main thread: the file can run to megabytes, and the sheet is on its
    /// way up. An unreadable library shows as none, as on the Podcasts tab.
    private func readLibrary() async {
        shows = await Task.detached(priority: .userInitiated) { () -> [Podcast] in
            guard let data = StorageManager.shared.rawData(for: "library.json") else { return [] }
            return (try? JSONDecoder().decode([Podcast].self, from: data)) ?? []
        }.value
        workOut()
    }

    private func workOut() {
        guard let shows else { return }
        let i = inputs
        choices = TonightShelf.choices(library: shows, loadedId: i.loadedId, queueHeadId: i.headId,
                                       lastEpisodeId: i.lastId, lastPosition: i.lastPosition,
                                       savedPositions: audio.savedEpisodePositions, finished: i.finished)
    }

    /// The library's or the queue's copy of an episode. The player's can be a title-only stand-in
    /// (last night's episode, no longer queued), with no artwork and not fit to queue.
    private func listedEpisode(_ id: String) -> Episode? {
        queue.queue.first { $0.id == id }
            ?? shows.flatMap { TonightShelf.show(of: id, in: $0)?.episodes.first { $0.id == id } }
    }

    // MARK: Choosing

    /// Every way to start another episode goes through here: it plays now, and when that took the
    /// place of one that was playing, the way back is offered.
    private func start(_ play: () -> Void) {
        onInteraction()
        let previous = audio.loadedEpisode
        let wasPlaying = audio.podcastIsPlayingOrStarting
        // Mid-load the clock still belongs to nothing: its saved place is the truth.
        let position = audio.episodeLoading || audio.playbackProgress.elapsed <= 0
            ? nil : audio.playbackProgress.elapsed
        let before = queue.queue
        let back = previous.flatMap { listedEpisode($0.id) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        play()
        onChoice()
        guard wasPlaying, let back, let newId = audio.loadedEpisode?.id, newId != back.id else { return }
        undo = .replaced(previous: back, position: position, newId: newId,
                         newIndex: before.firstIndex { $0.id == newId })
    }

    /// A row's tap. The episode already in the player carries on from where it is; another plays
    /// from its saved place, as a row on its show's page does.
    private func pick(_ ep: Episode) {
        start {
            if ep.id == audio.loadedEpisode?.id { audio.resumeEpisode(ep, at: nil) } else { queue.playEpisode(ep) }
        }
    }

    /// The player's Next: a skip, not a finish.
    private func playNext() { start { audio.skipToNextEpisode() } }

    @ViewBuilder private var carryOnSection: some View {
        if let resume = choices.carryOn {
            VStack(alignment: .leading, spacing: UI.sm) {
                sectionTitle("Carry on")
                VStack(alignment: .leading, spacing: 2) {
                    Text(resume.episode.title)
                        .font(.app(.body))
                        .foregroundColor(pal.text)
                        .lineLimit(2)
                    if let left = PodcastText.timeLeft(resume.remaining) {
                        Text(left).font(.app(.footnote)).foregroundColor(pal.dim)
                    }
                }
                .accessibilityElement(children: .combine)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: UI.sm) { carryOnButtons(resume) }
                    VStack(spacing: UI.sm) { carryOnButtons(resume) }
                }
            }
        }
        if let next = choices.next {
            VStack(alignment: .leading, spacing: UI.sm) {
                sectionTitle("Next from \(next.podcast.name)")
                card {
                    EpisodeChoiceRow(episode: next.episode, played: false, current: false, pal: pal) {
                        start { audio.resumeEpisode(next.episode, at: nil) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func carryOnButtons(_ r: TonightPlan.Resume) -> some View {
        Button {
            start { audio.resumeEpisode(r.episode, at: r.position) }
        } label: {
            Text("Resume").lineLimit(1).frame(maxWidth: .infinity)
        }
        // With a player above, its disc is the page's one lit control.
        .buttonStyle(EmberButtonStyle(pal: pal, quiet: audio.loadedEpisode != nil))
        .accessibilityIdentifier("listeningResume")
        Button {
            start {
                audio.resumeEpisode(r.episode, at: r.position, backUp: TonightShelf.backUpInterval)
            }
        } label: {
            Text(TonightShelf.backUpLabel).lineLimit(1).frame(maxWidth: .infinity)
        }
        .buttonStyle(EmberButtonStyle(pal: pal, quiet: true))
        .accessibilityLabel(TonightShelf.backUpSpokenLabel)
    }

    private func upNextSection(_ upNext: [Episode], loaded: Episode?) -> some View {
        let shown = wholeQueue ? upNext : Array(upNext.prefix(TonightShelf.listLimit))
        let seconds = upNext.reduce(0.0) { $0 + max(0, $1.duration ?? 0) }
        // With nothing loaded the head is what plays next, and stays put (`moveInUpNext`).
        let firstMovable = loaded == nil ? 1 : 0
        return VStack(alignment: .leading, spacing: UI.sm) {
            HStack(spacing: UI.xs) {
                VStack(alignment: .leading, spacing: 1) {
                    sectionTitle("Up next")
                    // Handy when picking the night's length. Unknown lengths aren't counted.
                    Text(PodcastText.episodeCount(upNext.count)
                         + (seconds > 60 ? " · \(PlayerClock.short(seconds))" : ""))
                        .font(.app(.footnote))
                        .foregroundColor(pal.dim)
                }
                Spacer(minLength: UI.sm)
                headerButton("shuffle", label: "Shuffle up next", enabled: upNext.count - firstMovable > 1) {
                    withMotion { queue.shuffleRemainingQueue(nowPlayingId: loaded?.id) }
                }
                // Off mid-load, so a second tap can't drop the episode that's only just starting.
                if loaded != nil {
                    headerButton("forward.end", label: "Play next episode", enabled: !audio.episodeLoading,
                                 action: playNext)
                }
            }
            card {
                // Lazy: a queue can hold hundreds, once all of it is asked for.
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, ep in
                        if i > 0 { rule }
                        EpisodeChoiceRow(
                            episode: ep, played: queue.finishedEpisodes.contains(ep.id), current: false, pal: pal,
                            moveUp: i > firstMovable ? { move(ep, by: -1, loaded: loaded) } : nil,
                            moveDown: i >= firstMovable && i < upNext.count - 1 ? { move(ep, by: 1, loaded: loaded) } : nil,
                            remove: { remove(ep) }) { pick(ep) }
                    }
                    if shown.count < upNext.count {
                        rule
                        wayRow("Show all \(upNext.count)", symbol: "chevron.down") { withMotion { wholeQueue = true } }
                    }
                }
            }
        }
    }

    private func move(_ ep: Episode, by step: Int, loaded: Episode?) {
        onInteraction()
        withMotion { queue.moveInUpNext(ep, by: step, nowPlayingId: loaded?.id) }
    }

    private func remove(_ ep: Episode) {
        onInteraction()
        withMotion {
            // The queue's own copy goes back on Undo, where it was.
            if let i = queue.remove(ep) { undo = .removed(ep, index: i) }
        }
    }

    @ViewBuilder private var recentSection: some View {
        if let id = choices.showId, !choices.recent.isEmpty {
            VStack(alignment: .leading, spacing: UI.sm) {
                sectionTitle("Recent from \(choices.showName)")
                card {
                    VStack(spacing: 0) {
                        ForEach(Array(choices.recent.enumerated()), id: \.element.id) { i, ep in
                            if i > 0 { rule }
                            EpisodeChoiceRow(episode: ep, played: queue.finishedEpisodes.contains(ep.id),
                                             current: ep.id == audio.loadedEpisode?.id, pal: pal) { pick(ep) }
                        }
                        rule
                        wayRow("All episodes", symbol: "chevron.right") { openLibrary(.show(id)) }
                            .accessibilityHint("Opens the show in Podcasts.")
                    }
                }
            }
        }
    }

    /// The way to the rest: the Podcasts tab, or with no shows at all, its Add sheet.
    @ViewBuilder private var libraryWay: some View {
        if choices.libraryEmpty {
            VStack(alignment: .leading, spacing: UI.md) {
                if audio.loadedEpisode == nil && queue.queue.isEmpty {
                    Text("Find a show by name, or bring your subscriptions over from another podcast app.")
                        .font(.app(.subheadline))
                        .foregroundColor(pal.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { openLibrary(.add) } label: {
                    Text("Add a podcast").frame(maxWidth: .infinity)
                }
                .buttonStyle(EmberButtonStyle(pal: pal, quiet: audio.loadedEpisode != nil))
                .accessibilityIdentifier("listeningAdd")
            }
        } else {
            card { wayRow("Browse podcasts", symbol: "chevron.right") { openLibrary(nil) } }
                .accessibilityIdentifier("listeningBrowse")
        }
    }

    // MARK: Pieces

    private func withMotion(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation(.easeOut(duration: 0.25)) { change() } }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.app(.subheadline, weight: .semibold))
            .foregroundColor(pal.dim)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .background(RoundedRectangle(cornerRadius: UI.cardRadius).fill(pal.text.opacity(0.05)))
    }

    private var rule: some View {
        Rectangle()
            .fill(pal.text.opacity(0.08))
            .frame(height: 0.5)
            .padding(.leading, UI.lg)
            .accessibilityHidden(true)
    }

    /// A row that leads somewhere rather than plays: cream, with a dim mark at its end.
    private func wayRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: UI.sm) {
                Text(title).font(.app(.body)).foregroundColor(pal.text)
                Spacer(minLength: UI.sm)
                Image(systemName: symbol)
                    .font(.app(.footnote, weight: .semibold))
                    .foregroundColor(pal.dim.opacity(0.7))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, UI.lg)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func headerButton(_ symbol: String, label: String, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.app(.body, weight: .semibold))
                .foregroundColor(pal.text.opacity(enabled ? 0.85 : 0.3))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// One episode to choose: a dot while it's unplayed, the title on one line, its length. Played ones
/// are dim. In the queue it ends in a quiet menu (move up, move down, remove) instead of the three
/// lit buttons a row had in the old player, which left a one-line title no room.
struct EpisodeChoiceRow: View {
    let episode: Episode
    let played: Bool
    /// The one in the player: marked, in the ember.
    let current: Bool
    let pal: Palette
    var moveUp: (() -> Void)?
    var moveDown: (() -> Void)?
    var remove: (() -> Void)?
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var length: String? { PodcastText.duration(episode.duration) }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: play) {
                HStack(spacing: UI.sm) {
                    mark
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(spacing: UI.sm))
                    layout {
                        Text(episode.title)
                            .font(.app(.body))
                            .foregroundColor(pal.text.opacity(played && !current ? 0.5 : 1))
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            .truncationMode(.tail)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let length {
                            Text(length)
                                .font(.app(.subheadline))
                                .foregroundColor(pal.dim.opacity(played && !current ? 0.7 : 1))
                                .fixedSize()
                        }
                    }
                }
                .padding(.leading, UI.md)
                .padding(.trailing, remove == nil ? UI.lg : 0)
                .padding(.vertical, UI.sm)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(episode.title)
            .accessibilityValue([current ? "In the player" : played ? "Played" : "Unplayed", length]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Plays now")
            .accessibilityIdentifier("episodeChoice")

            if let remove {
                Menu {
                    if let moveUp { Button(action: moveUp) { Label("Move up", systemImage: "chevron.up") } }
                    if let moveDown { Button(action: moveDown) { Label("Move down", systemImage: "chevron.down") } }
                    Button(action: remove) { Label("Remove from Up next", systemImage: "xmark") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.app(.footnote, weight: .semibold))
                        .foregroundColor(pal.dim)
                        .frame(minWidth: 44, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .menuIndicator(.hidden)
                .accessibilityLabel("Options for \(episode.title)")
            }
        }
    }

    private var mark: some View {
        ZStack {
            if current {
                Image(systemName: "waveform")
                    .font(.app(.footnote, weight: .semibold))
                    .foregroundColor(pal.accent)
            } else if !played {
                Circle().fill(pal.text.opacity(0.7)).frame(width: 6, height: 6)
            }
        }
        .frame(width: 16)
        .accessibilityHidden(true)
    }
}

/// The episode in the player: a small cover beside its title at both heights (the old sheet's 150 pt
/// one pushed the list off the page), the scrubber, then the transport on a row of its own at the
/// size it always had. Nothing here moves under a thumb: the line under the title and the scrubber's
/// row keep their height whatever they hold. Observes the podcast's clock itself.
struct ListeningPlayer: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var progress: PlaybackProgress
    let episode: Episode
    let showName: String?
    let artworkUrl: String?
    let hasNext: Bool
    let pal: Palette
    @Binding var undo: ListeningUndo?
    let openEnds: () -> Void
    let playNext: () -> Void
    let onInteraction: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var playDisc: CGFloat = 76

    private var phase: NowPlayingState.Phase { audio.playerPhase(progress) }
    private var canSeek: Bool { NowPlayingState.canSeek(phase, duration: progress.duration) }
    private var canSkip: Bool { NowPlayingState.canSkip(phase) }

    /// The show, unless the player has something to say (loading, a stream that dropped).
    private var secondLine: String {
        switch phase {
        case .failed: return NowPlayingState.failedCopy
        case .loading: return "Loading…"
        default: return audio.playbackNote ?? showName ?? " "
        }
    }

    var body: some View {
        VStack(spacing: UI.md) {
            HStack(spacing: UI.md) {
                EpisodeArtwork(url: artworkUrl, pal: pal, size: 56, dim: 0.5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(episode.title)
                        .font(.app(.headline))
                        .foregroundColor(pal.text)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    Text(secondLine)
                        .font(.app(.subheadline))
                        .foregroundColor(pal.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("listeningTitle")
            }

            ZStack {
                Color.clear.frame(height: 48)
                position
            }

            HStack(spacing: UI.xxl) {
                skipButton(forward: false)
                playButton
                skipButton(forward: true)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: UI.md) {
                EndsJump(sleepTimer: audio.sleepTimer, playing: audio.isAnythingPlaying, pal: pal, open: openEnds)
                Spacer(minLength: UI.sm)
                speedMenu
            }

            // The one quiet word on the limiter, under everything a thumb reaches for.
            if audio.limiterOffForStream && phase != .failed {
                Text("Can't soften loud moments on this stream")
                    .font(.app(.footnote))
                    .foregroundColor(pal.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The scrubber; a stream's clock; or, after a failure, the ways out in its place.
    @ViewBuilder private var position: some View {
        if phase == .failed {
            HStack(spacing: UI.sm) {
                Button { onInteraction(); audio.retryLoadedEpisode() } label: { Text("Try again").frame(maxWidth: .infinity) }
                if hasNext {
                    Button(action: playNext) { Text("Play next").frame(maxWidth: .infinity) }
                }
            }
            .buttonStyle(EmberButtonStyle(pal: pal, quiet: true))
        } else if phase == .live {
            Text("Live · \(PlayerClock.string(progress.elapsed))")
                .font(.app(.footnote)).foregroundColor(pal.dim).monospacedDigit()
        } else {
            PlayerScrubber(audio: audio, progress: progress, canSeek: canSeek,
                           fallbackDuration: episode.duration ?? 0, pal: pal,
                           onInteraction: onInteraction, onLongJump: { from in
                               guard let id = audio.loadedEpisode?.id else { return }
                               undo = .seek(episodeId: id, seconds: from)
                           }, labelFont: .app(.footnote), inset: 0)
        }
    }

    @ViewBuilder private var playButton: some View {
        let d = min(playDisc, 92)
        switch phase {
        case .loading:
            // Still a pause while it plays (a stall before the first position report); only a load
            // in flight disables it.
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
            .accessibilityLabel(audio.isPodPlaying ? "Pause podcast" : "Play podcast")
        }
    }

    /// Cream: something to tap, not something on.
    private func skipButton(forward: Bool) -> some View {
        Button {
            onInteraction()
            audio.seekPodcast(seconds: forward ? audio.skipInterval : -audio.skipInterval)
        } label: {
            Image(systemName: forward ? audio.skipForwardSymbol : audio.skipBackSymbol)
                .font(.title2)
                .foregroundColor(pal.text.opacity(canSkip ? 0.85 : 0.3))
                .frame(minWidth: 56, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSkip)
        .accessibilityLabel("Skip \(forward ? "forward" : "back") \(Int(audio.skipInterval)) seconds")
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { audio.playbackSpeed }, set: { onInteraction(); audio.playbackSpeed = $0 })) {
                ForEach([0.8, 1.0, 1.2, 1.5, 2.0], id: \.self) { speed in
                    Text(PlayerClock.speedLabel(speed)).tag(speed)
                }
            }
        } label: {
            Text(PlayerClock.speedLabel(audio.playbackSpeed))
                .font(.app(.subheadline, weight: .medium))
                .monospacedDigit()
                .foregroundColor(pal.dim)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("Playback speed")
        .accessibilityValue(String(format: "%.1f times", audio.playbackSpeed))
    }
}

/// How tonight ends, in the Ends row's own words, as the way to that page. It replaces the old
/// player's timer line and the sheet it opened over itself. Observes the sleep timer, so its
/// countdown re-renders only this.
private struct EndsJump: View {
    @ObservedObject var sleepTimer: SleepTimerService
    let playing: Bool
    let pal: Palette
    let open: () -> Void
    @AppStorage("nightLengthMinutes") private var nightLength: Double = 0

    var body: some View {
        Button(action: open) {
            HStack(spacing: UI.sm) {
                Image(systemName: "moon.zzz").accessibilityHidden(true)
                Text(TonightWords.ends(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                                       endOfEpisode: sleepTimer.isEndOfEpisode, playing: playing,
                                       lengthMinutes: sleepTimer.lengthOnPlay(ring: nightLength)))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .font(.app(.subheadline, weight: .medium))
            .foregroundColor(pal.dim)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ends")
        .accessibilityValue(TonightWords.endsSpoken(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                                                    endOfEpisode: sleepTimer.isEndOfEpisode, playing: playing,
                                                    lengthMinutes: sleepTimer.lengthOnPlay(ring: nightLength)))
        .accessibilityHint("Opens when tonight ends.")
        .accessibilityIdentifier("listeningEnds")
    }
}

/// The Listening page's offer to take something back, above the pinned faders for a few seconds.
struct ListeningUndoBar: View {
    let undo: ListeningUndo
    let pal: Palette
    let action: () -> Void

    var body: some View {
        HStack(spacing: UI.md) {
            Text(undo.message)
                .font(.app(.subheadline))
                .foregroundColor(pal.dim)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: UI.sm)
            Button(action: action) {
                Text(undo.action)
                    .font(.app(.subheadline, weight: .semibold))
                    .foregroundColor(pal.text)
                    .fixedSize()
                    .padding(.horizontal, UI.lg)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listeningUndo")
        }
        .padding(.leading, UI.lg)
        // The whole bar takes its touches: it lies over the page's own controls (the speed menu, a
        // row), and one just off the words mustn't reach them.
        .contentShape(Capsule())
        .onTapGesture {}
        // Solid: the rows scroll right under it.
        .background(Capsule().fill(pal.bg).overlay(Capsule().fill(pal.text.opacity(0.10))))
        .overlay(Capsule().strokeBorder(pal.text.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, UI.lg)
        .padding(.bottom, UI.sm)
    }
}
