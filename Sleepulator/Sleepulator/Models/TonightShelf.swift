import Foundation

/// What the Podcasts tab offers at the top: pick up the episode you drifted off in, and the next
/// one from that show. Built from the "Last Night" snapshot (`SavedMix.podcastId` +
/// `podcastPosition`), saved positions, and the library, so it needs no new tracking.
nonisolated struct TonightPlan: Equatable {
    struct Resume: Equatable {
        let episode: Episode
        let podcast: Podcast
        let position: TimeInterval
        let remaining: TimeInterval?
    }
    struct Next: Equatable {
        let episode: Episode
        let podcast: Podcast
    }
    var resume: Resume?
    var next: Next?
    var isEmpty: Bool { resume == nil && next == nil }
}

/// The Tonight sheet's Listening page, below the player: what there is to choose from besides the
/// queue (`TonightShelf.choices`).
nonisolated struct ListeningChoices: Equatable {
    /// "Carry on": last night's episode, where you left it. Nil when it's the one loaded.
    var carryOn: TonightPlan.Resume?
    /// The one after it, offered up here only while nothing is loaded.
    var next: TonightPlan.Next?
    /// The loaded episode's show, for the line under its title.
    var loadedShowName: String?
    /// "Recent from …": the show listed, and its latest episodes.
    var showId: String?
    var showName = ""
    var recent: [Episode] = []
    /// No shows at all: the page offers "Add a podcast".
    var libraryEmpty = false
}

/// The Listening page's one offer to take something back: a long scrub, a queue removal, or an
/// episode another one replaced while it played. The newest offer replaces the last.
nonisolated enum ListeningUndo: Equatable {
    /// A scrub of more than two minutes in this episode, from here.
    case seek(episodeId: String, seconds: Double)
    case removed(Episode, index: Int)
    /// `previous` was playing at `position` (nil: wherever its saved place is) when `newId`
    /// replaced it; `newIndex` is where the new one sat in the queue (nil: it wasn't queued).
    case replaced(previous: Episode, position: TimeInterval?, newId: String, newIndex: Int?)

    /// Whether the offer still means what it says with `loadedId` in the player. A seek belongs to
    /// its episode (on the next one, "Back to 58:00" ran past its end); a way back to the last
    /// episode ends when a third one loads; a removal is the queue's, whatever plays.
    func holds(loadedId: String?) -> Bool {
        switch self {
        case .seek(let id, _): return id == loadedId
        case .removed: return true
        case .replaced(_, _, let newId, _): return newId == loadedId
        }
    }

    /// What happened, and the button that takes it back.
    var message: String {
        switch self {
        case .seek: return "Moved in this episode"
        case .removed(let ep, _): return "Removed \u{201C}\(ep.title)\u{201D}"
        case .replaced(let ep, _, _, _): return "Stopped \u{201C}\(ep.title)\u{201D}"
        }
    }
    var action: String {
        switch self {
        case .seek(_, let seconds): return "Back to \(PlayerClock.string(seconds))"
        case .removed: return "Undo"
        case .replaced: return "Go back"
        }
    }

    /// Long enough to notice and reach for in the dark; the old player's offers held 5 and 8 s.
    static let seconds: Double = 8
}

/// Pure rules behind the Tonight shelf and the show page's Resume button. Unit-tested in
/// `TonightShelfTests`.
nonisolated enum TonightShelf {
    /// Below this the episode was cued, not listened to (the queue advanced overnight), so it's
    /// offered as "next", not "resume".
    static let minimumResumePosition: TimeInterval = 30
    /// Within this of the end, an episode is done in all but name (an end-of-episode timer can
    /// stop it a moment short of being marked finished): neither resumed nor offered next.
    static let nearEndMargin: TimeInterval = 30
    /// "Back 5 min": where you last remember it, not where you fell asleep.
    static let backUpInterval: TimeInterval = 300
    static var backUpLabel: String { "Back \(Int(backUpInterval / 60)) min" }
    static var backUpSpokenLabel: String { "Resume \(Int(backUpInterval / 60)) minutes earlier" }

    static func plan(library: [Podcast], lastEpisodeId: String?, lastPosition: TimeInterval?,
                     savedPositions: [String: Double], finished: Set<String>) -> TonightPlan {
        guard let id = lastEpisodeId,
              let podcast = library.first(where: { show in show.episodes.contains(where: { $0.id == id }) }),
              let episode = podcast.episodes.first(where: { $0.id == id }) else { return TonightPlan() }

        var plan = TonightPlan()
        var spent = finished.contains(id)
        if !spent {
            let position = resumePosition(savedPositions[id], snapshot: lastPosition)
            if isResumable(position: position, duration: episode.duration) {
                plan.resume = .init(episode: episode, podcast: podcast, position: position,
                                    remaining: remaining(duration: episode.duration, position: position))
            } else if position < minimumResumePosition {
                plan.next = .init(episode: episode, podcast: podcast)
            } else {
                spent = true   // stopped within seconds of the end
            }
        }
        if plan.next == nil,
           let next = latestUnplayed(in: podcast, finished: finished, excluding: plan.resume?.episode.id ?? (spent ? id : nil)) {
            plan.next = .init(episode: next, podcast: podcast)
        }
        return plan
    }

    /// Under way, and not so close to the end that resuming would play a few seconds and stop.
    static func isResumable(position: TimeInterval, duration: TimeInterval?) -> Bool {
        guard position >= minimumResumePosition else { return false }
        if let duration, duration > 0, position >= duration - nearEndMargin { return false }
        return true
    }

    static func remaining(duration: TimeInterval?, position: TimeInterval) -> TimeInterval? {
        guard let duration, duration > 0 else { return nil }
        return max(0, duration - position)
    }

    /// The show page's Resume target: last night's episode when it's from this show and under
    /// way, else the newest episode you're partway through.
    static func showResumeTarget(podcast: Podcast, lastEpisodeId: String?, lastPosition: TimeInterval?,
                                 savedPositions: [String: Double],
                                 finished: Set<String>) -> (episode: Episode, position: TimeInterval)? {
        if let id = lastEpisodeId, !finished.contains(id),
           let episode = podcast.episodes.first(where: { $0.id == id }) {
            let position = resumePosition(savedPositions[id], snapshot: lastPosition)
            if isResumable(position: position, duration: episode.duration) { return (episode, position) }
        }
        let inProgress = podcast.episodes.filter { ep in
            guard !finished.contains(ep.id), let position = savedPositions[ep.id] else { return false }
            return isResumable(position: position, duration: ep.duration)
        }
        guard let target = newest(inProgress), let position = savedPositions[target.id] else { return nil }
        return (target, position)
    }

    /// The newest episode you haven't finished, other than `excluding`.
    static func latestUnplayed(in podcast: Podcast, finished: Set<String>, excluding: String?) -> Episode? {
        newest(podcast.episodes.filter { !finished.contains($0.id) && $0.id != excluding })
    }

    // MARK: - The Listening page

    /// The latest episodes of a show, newest first (undated ones after the dated, in feed order).
    static func recent(in podcast: Podcast, limit: Int = listLimit) -> [Episode] {
        let ranked = podcast.episodes.enumerated().sorted { a, b in
            switch (a.element.pubDate, b.element.pubDate) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.offset < b.offset
            }
        }
        return ranked.prefix(max(0, limit)).map(\.element)
    }

    /// How many rows the Listening page lists of a show's episodes, and of a long queue before
    /// "Show all": the list is for picking tonight's episode, not for browsing.
    static let listLimit = 5

    /// The show the page lists: the loaded episode's, else last night's, else the one next in the
    /// queue; and with none of them in the library, the show with the newest episode, so a library
    /// always offers something to play.
    static func listedShow(library: [Podcast], loadedId: String?, lastEpisodeId: String?,
                           queueHeadId: String?) -> Podcast? {
        for id in [loadedId, lastEpisodeId, queueHeadId].compactMap({ $0 }) {
            if let show = show(of: id, in: library) { return show }
        }
        var best: (show: Podcast, date: Date)?
        for show in library {
            guard let date = show.episodes.compactMap(\.pubDate).max() else { continue }
            if let b = best, b.date >= date { continue }
            best = (show, date)
        }
        return best?.show ?? library.first { !$0.episodes.isEmpty }
    }

    static func show(of episodeId: String, in library: [Podcast]) -> Podcast? {
        library.first { show in show.episodes.contains { $0.id == episodeId } }
    }

    /// Everything the page offers besides the queue.
    static func choices(library: [Podcast], loadedId: String?, queueHeadId: String?,
                        lastEpisodeId: String?, lastPosition: TimeInterval?,
                        savedPositions: [String: Double], finished: Set<String>) -> ListeningChoices {
        let plan = plan(library: library, lastEpisodeId: lastEpisodeId, lastPosition: lastPosition,
                        savedPositions: savedPositions, finished: finished)
        let listed = listedShow(library: library, loadedId: loadedId, lastEpisodeId: lastEpisodeId,
                                queueHeadId: queueHeadId)
        return ListeningChoices(
            // Last night's episode, unless it's the one already in the player above.
            carryOn: plan.resume.flatMap { $0.episode.id == loadedId ? nil : $0 },
            // Only with nothing loaded: with a player up, Next is the queue's.
            next: loadedId == nil ? plan.next : nil,
            loadedShowName: loadedId.flatMap { show(of: $0, in: library)?.name },
            showId: listed?.id, showName: listed?.name ?? "",
            recent: listed.map { recent(in: $0) } ?? [],
            libraryEmpty: library.isEmpty)
    }

    // MARK: - Helpers

    /// The saved-positions map wins: it's written on every pause and every 30 s of play. The
    /// Last Night snapshot is only rewritten on pause-all, stop and backgrounding, so after a
    /// podcast-only pause (mini-player, lock screen, AirPods) it can be hours behind.
    private static func resumePosition(_ saved: Double?, snapshot: TimeInterval?) -> TimeInterval {
        if let saved, saved > 0 { return saved }
        return snapshot ?? 0
    }

    /// Newest by publish date in one pass; undated episodes rank after dated ones and feed order
    /// breaks ties (feeds list newest first).
    private static func newest(_ episodes: [Episode]) -> Episode? {
        var best: Episode? = nil
        for ep in episodes {
            guard let current = best else { best = ep; continue }
            switch (ep.pubDate, current.pubDate) {
            case let (a?, b?) where a > b: best = ep
            case (.some, nil): best = ep
            default: break
            }
        }
        return best
    }
}
