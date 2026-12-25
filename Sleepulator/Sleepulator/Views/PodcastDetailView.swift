import SwiftUI
import os

struct PodcastDetailView: View {
    @State var podcast: Podcast
    @ObservedObject var audio: AudioEngine
    @ObservedObject var connectivity: Connectivity
    @Binding var libraryPodcasts: [Podcast]
    
    @State private var opmlExporting = false
    @State private var exportedOPMLUrl: URL?
    
    /// Mode-aware like Home: Focus is cool everywhere, not just on Home. Read from the persisted
    /// "focusMode" key (AudioEngine writes it) so this view needn't observe the whole engine.
    @AppStorage("focusMode") private var focusMode = false
    var pal: Palette { Palette(focusMode: focusMode) }
    /// At accessibility text sizes the pinned header took half the screen and left ~1.5 episodes
    /// visible; there it keeps only the actions (the show's name is already in the nav bar).
    @Environment(\.dynamicTypeSize) private var typeSize
    
    @State private var isLoading = false
    @State private var errorMessage: String? = nil
    @State private var episodeSearch = ""
    // Read once here (from the player's saved positions) instead of decoding positions.json in
    // every EpisodeRowView.onAppear, which janked the main thread while scrolling a long list.
    @State private var episodePositions: [String: Double] = [:]
    // Which episodes are downloaded — computed once on appear / after a feed load, so the rows
    // don't each do a synchronous disk stat + MD5 hash in onAppear while scrolling.
    @State private var downloadedUrls: Set<String> = []
    /// The night ring's length (0 = All night), for the Resume line's "runs past your night" note.
    @AppStorage("nightLengthMinutes") private var nightLength: Double = 0
    /// Episodes waiting on "Replace your queue?" (Play All / Shuffle over a non-empty queue).
    @State private var pendingPlayAll: [Episode]? = nil

    /// The episode Resume would continue, if any: last night's from this show, else the newest
    /// one you're partway through.
    private var resumeTarget: (episode: Episode, position: TimeInterval)? {
        TonightShelf.showResumeTarget(podcast: podcast,
                                      lastEpisodeId: audio.lastMix?.podcastId,
                                      lastPosition: audio.lastMix?.podcastPosition,
                                      savedPositions: episodePositions,
                                      finished: audio.finishedEpisodes)
    }

    private func playPrimary(_ target: (episode: Episode, position: TimeInterval)?) {
        if let target {
            audio.resumeEpisode(target.episode, at: target.position)
        } else if let latest = TonightShelf.latestUnplayed(in: podcast, finished: audio.finishedEpisodes, excluding: nil)
                    ?? podcast.episodes.first {
            // From its saved spot. (Not restarted when the spot is near the feed's stated end: ad
            // insertion often makes the real file longer, so that would lose someone's place.)
            audio.resumeEpisode(latest, at: nil)
        }
    }

    /// Play All / Shuffle replace the queue; ask first when there's something in it to lose.
    private func requestPlayAll(_ episodes: [Episode]) {
        if audio.queueManager.queue.isEmpty {
            audio.playAll(episodes)
        } else {
            pendingPlayAll = episodes
        }
    }

    private func progress(for ep: Episode) -> Double {
        guard let pos = episodePositions[ep.id], let dur = ep.duration, dur > 0 else { return 0 }
        return min(1.0, pos / dur)
    }

    /// The player's state, for the one row whose episode is loaded (now playing is
    /// `loadedEpisode`, never the queue head).
    private func nowPlayingMark(for ep: Episode) -> EpisodeRowView.NowPlayingMark? {
        guard audio.loadedEpisode?.id == ep.id else { return nil }
        if audio.podcastFailed { return .failed }
        if audio.episodeLoading { return .loading }
        return audio.isPodPlaying ? .playing : .paused
    }

    private var visibleEpisodes: [Episode] {
        podcast.episodes.filter { ep in
            let notHidden = !audio.hideFinishedEpisodes || !audio.finishedEpisodes.contains(ep.id)
            let matchesSearch = episodeSearch.isEmpty || ep.title.localizedCaseInsensitiveContains(episodeSearch)
            return notHidden && matchesSearch
        }
    }

    private func refreshDownloaded() {
        downloadedUrls = AudioDownloader.shared.downloadedUrlStrings(among: podcast.episodes.map { $0.audioUrl })
    }
    
    var body: some View {
        ZStack {
            pal.bg.ignoresSafeArea()

            // Offline wins over loading: the feed session waits for connectivity, so a fetch started
            // offline would otherwise show a spinner for minutes.
            if !connectivity.isOnline && podcast.episodes.isEmpty {
                unavailable("You're offline", systemImage: "wifi.slash",
                            detail: "Connect to load this show's episodes.")
            } else if isLoading && podcast.episodes.isEmpty {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: pal.accent))
            } else if let err = errorMessage, podcast.episodes.isEmpty {
                unavailable("Couldn't load episodes", systemImage: "exclamationmark.triangle", detail: err)
            } else if podcast.episodes.isEmpty {
                unavailable("No episodes yet", systemImage: "dot.radiowaves.left.and.right",
                            detail: "This feed doesn't have any episodes to play.")
            } else {
                // Header is PINNED above the List (not the first scrolling row). When it lived
                // inside the List, an inline title + always-on search drawer + the async feed
                // load left the List anchored partway down — the detail view "opened from the
                // middle." A fixed header guarantees the episode list always starts at its top.
                VStack(spacing: 0) {
                    compactHeader

                    // A failed refresh with saved episodes still on screen used to say nothing.
                    if let err = errorMessage {
                        staleNotice(err)
                    }

                    // List (not ScrollView + LazyVStack) so rows recycle: a long feed no longer
                    // keeps every scrolled-past row realized — that retention, hit by the audio
                    // re-render storm, was the scroll overload + slow recovery.
                    List {
                        Section {
                            if visibleEpisodes.isEmpty {
                                Text(episodeSearch.isEmpty
                                     ? "You've finished every episode. Turn off Hide Finished Episodes in Settings to see them again."
                                     : "No episodes match \u{201C}\(episodeSearch)\u{201D}")
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(pal.dim)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding()
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            } else {
                                ForEach(visibleEpisodes) { ep in
                                    EpisodeRowView(ep: ep,
                                                   queueManager: audio.queueManager,
                                                   savedProgress: progress(for: ep),
                                                   initiallyDownloaded: downloadedUrls.contains(ep.audioUrl),
                                                   initiallyPlayed: audio.finishedEpisodes.contains(ep.id),
                                                   nowPlaying: nowPlayingMark(for: ep))
                                        .listRowBackground(pal.text.opacity(0.05))
                                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                        .listRowSeparator(.hidden)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .miniPlayerClearance()   // clear the floating mini-player, measured
                }
            }
        }
        .barTitle(podcast.name, pal: pal)
        .searchable(text: $episodeSearch, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search episodes")
        // An alert, not a confirmation dialog: iOS 26 draws that as a popover with no Cancel, so
        // the way back was a tap outside it. Home's confirms are alerts for the same reason.
        .alert("Replace your queue?",
               isPresented: Binding(get: { pendingPlayAll != nil }, set: { if !$0 { pendingPlayAll = nil } }),
               presenting: pendingPlayAll) { episodes in
            Button("Replace Queue") { audio.playAll(episodes) }
            Button("Add to End") { _ = audio.queueManager.addAllToQueue(episodes) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your queue has \(PodcastText.episodeCount(audio.queueManager.queue.count)) in it.")
        }
        .onAppear {
            episodePositions = audio.savedEpisodePositions
            refreshDownloaded()
            loadFeed()
        }
    }

    /// Empty, offline and error states, with a way to try again. These were bare lines of
    /// system-red text, one of them the raw system error.
    private func unavailable(_ title: String, systemImage: String, detail: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
                .foregroundStyle(pal.text)
        } description: {
            Text(detail)
                .foregroundStyle(pal.dim)
        } actions: {
            Button("Try Again") { loadFeed() }
                .buttonStyle(.bordered)
                .tint(pal.accent)
        }
    }

    /// "Resume" or "Play Latest". In Sleep it's the night surfaces' ember button: the solid amber
    /// capsule was the brightest surface the palette owns. Focus keeps the solid fill.
    @ViewBuilder private func primaryButton(_ target: (episode: Episode, position: TimeInterval)?) -> some View {
        let label = HStack(spacing: UI.sm) {
            Image(systemName: "play.fill")
            Text(target == nil ? "Play Latest" : "Resume")
        }
        if pal.warm {
            Button { playPrimary(target) } label: { label }
                .buttonStyle(EmberButtonStyle(pal: pal))
        } else {
            Button { playPrimary(target) } label: {
                label
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(pal.bg)   // on pal.accent = 8.85:1 (white was 2.18:1, fails AA)
                    .padding(.horizontal, UI.xl)
                    .frame(minHeight: 44)
                    .background(pal.accent, in: Capsule())
            }
        }
    }

    /// One quiet line between the header and a list of saved episodes when the refresh failed.
    private func staleNotice(_ err: String) -> some View {
        HStack(spacing: UI.sm) {
            Label(err, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundColor(pal.accent)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: UI.sm)
            Button("Try Again") { loadFeed() }
                .font(.footnote.weight(.semibold))
                .foregroundColor(pal.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .padding(.horizontal, UI.lg)
    }

    // Compact, fixed header: artwork + name, then Resume / Play Latest and a "…" menu (Play All,
    // Shuffle, Add to Queue). Kept deliberately short so a pinned header doesn't eat the episode
    // list; at accessibility text sizes the artwork and name drop (the nav bar has the name). The
    // artwork frame is reserved (88×88) so an async image load can't shift layout.
    @ViewBuilder private var compactHeader: some View {
        // Once per render: this view observes the engine, so the header re-renders often.
        let target = resumeTarget
        VStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 14) {
                    if let artStr = podcast.artworkUrl, let url = URL(string: artStr) {
                        // Dimmed in Sleep, as in the library: this page follows the 2am rules too.
                        CachedAsyncImage(url: url, size: 88, cornerRadius: 14)
                            .opacity(pal.artOpacity)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 34))
                            .foregroundColor(pal.accent)
                            .frame(width: 88, height: 88)
                            .background(pal.text.opacity(0.08))
                            .cornerRadius(14)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(podcast.name)
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundColor(pal.text)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                        if !podcast.episodes.isEmpty {
                            Text(PodcastText.episodeCount(podcast.episodes.count))
                                .font(.system(.caption, design: .rounded))
                                .foregroundColor(pal.dim)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            // One clear next step: pick up the episode you're partway through, else the newest.
            // Play All (every episode, replacing your queue) used to be the loudest button here.
            VStack(alignment: .leading, spacing: UI.xs) {
                HStack(spacing: UI.sm) {
                    primaryButton(target)
                        .disabled(podcast.episodes.isEmpty)

                    Menu {
                        Button { requestPlayAll(podcast.episodes) } label: {
                            Label("Play All", systemImage: "play.square.stack")
                        }
                        Button { requestPlayAll(podcast.episodes.shuffled()) } label: {
                            Label("Shuffle", systemImage: "shuffle")
                        }
                        // Append the currently-shown (filtered) episodes to the queue — respects Hide
                        // Finished + the search filter, unlike Play All / Shuffle which take every episode.
                        Button {
                            _ = audio.queueManager.addAllToQueue(visibleEpisodes)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Label("Add \(PodcastText.episodeCount(visibleEpisodes.count)) to Queue", systemImage: "text.badge.plus")
                        }
                        .disabled(visibleEpisodes.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(pal.accent)
                            .frame(width: 44, height: 44)
                            .background(pal.text.opacity(0.08), in: Capsule())
                    }
                    .disabled(podcast.episodes.isEmpty)
                    .accessibilityLabel("More actions")

                    Spacer(minLength: 0)
                }

                if let target {
                    let remaining = TonightShelf.remaining(duration: target.episode.duration, position: target.position)
                    let cue = PodcastText.nightCue(remaining: remaining,
                                                   nightMinutes: audio.sleepTimer.lengthOnPlay(ring: nightLength), focusMode: focusMode)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.episode.title)
                            .foregroundColor(pal.dim)
                            .lineLimit(1)
                        Text([PodcastText.timeLeft(remaining), cue].compactMap { $0 }.joined(separator: " · "))
                            .foregroundColor(cue == nil ? pal.dim : pal.accent)
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }
    
    func loadFeed() {
        guard let url = URL(string: podcast.url), !isLoading else { return }
        isLoading = true
        errorMessage = nil
        
        Task {
            let parser = PodcastParser()
            do {
                let feed = try await parser.parseFeed(url: url)
                DispatchQueue.main.async {
                    let hadEpisodes = !self.podcast.episodes.isEmpty
                    if !self.podcast.merge(title: feed.title, artworkUrl: feed.artworkUrl, episodes: feed.episodes), hadEpisodes {
                        // The feed came back empty: keep the saved episodes and say so.
                        self.errorMessage = "Couldn't refresh. Showing saved episodes."
                    }
                    // Update in library
                    if let idx = libraryPodcasts.firstIndex(where: { $0.id == podcast.id }) {
                        libraryPodcasts[idx] = self.podcast
                        self.savePodcasts()
                    }
                    self.isLoading = false
                    // Episodes just arrived — recompute which are downloaded (one listing, off
                    // the scroll path) so rows get the right badge without per-row disk stats.
                    self.refreshDownloaded()
                }
            } catch {
                Log.network.error("Show feed load failed: \(error.localizedDescription, privacy: .public)")
                // Plain recovery copy instead of the raw system error (logged above).
                let offline = PodcastText.isOffline(error)
                DispatchQueue.main.async {
                    if self.podcast.episodes.isEmpty {
                        self.errorMessage = offline
                            ? "You're offline. Connect and try again."
                            : "The show's feed didn't load. Check your connection and try again."
                    } else {
                        self.errorMessage = offline
                            ? "You're offline. Showing saved episodes."
                            : "Couldn't refresh. Showing saved episodes."
                    }
                    self.isLoading = false
                }
            }
        }
    }
    
    private func savePodcasts() {
        // Write the canonical library.json (the same store LibraryView uses). Writing the
        // legacy "savedPodcasts" UserDefaults key here re-armed the launch-time migration,
        // which then clobbered newer library edits on the next cold launch.
        StorageManager.shared.save(libraryPodcasts, to: "library.json")
    }
}
