import Combine
import SwiftUI

/// The Tonight sheet's pages (docs/designs/TONIGHT-ROWS-AND-SHEET.md).
enum TonightPage: Hashable { case sounds, listening, ends }

/// One opening of the Tonight sheet (ContentView's `.sheet(item:)`): the height it opens at.
struct TonightOpening: Identifiable {
    let id = UUID()
    /// From the mini-player, at full height, as the player it replaces; from Home's rows, half.
    let full: Bool
}

/// Where the Tonight sheet's top edge is on screen, so Home can sit the ring and orb whole above
/// it. Home holds it without observing it; only the hero's frame does (`TonightHeroFrame`), so a
/// sheet moving between its heights never re-renders Home or its Metal backdrop.
final class TonightSheetEdge: ObservableObject {
    /// The sheet's top in global coordinates; nil while it's closed.
    @Published var top: CGFloat?
    nonisolated deinit {}
}

/// The ring and orb's frame: observes the sheet's edge, so only it moves when the sheet does.
struct TonightHeroFrame<Content: View>: View {
    @ObservedObject var edge: TonightSheetEdge
    /// The hero's slot at rest (global), and the bottom of what sits above it.
    let slot: CGRect
    let top: CGFloat
    /// The content's scale at rest: the slot is the ring's size times this (smaller at the
    /// accessibility text sizes, so the rows keep their room).
    var baseScale: CGFloat = 1
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fit = TonightHeroFit.fit(hero: slot, top: top, sheetTop: edge.top)
        content()
            .scaleEffect(baseScale * fit.scale)
            .offset(y: fit.dy)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fit)
    }
}

/// One sheet for tonight: a three-part header, the page, and the two faders people move most
/// nights pinned under it. The header and faders hold still; the page scrolls between them.
struct TonightSheet: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var mixStore: MixStore
    @Binding var page: TonightPage
    @Binding var isPresented: Bool
    let pal: Palette
    let edge: TonightSheetEdge
    /// Begins the mix and the countdown from rest (ContentView: `SessionStart`, the on-ramp).
    let playAndStart: (_ minutes: Int?) -> Void
    /// Closes the sheet and goes to the Podcasts tab: as it is, to a show's page, or to Add.
    let openLibrary: (LibraryRequest?) -> Void
    /// Restarts the veil's minute (see `TonightListeningPage.onInteraction`).
    let onInteraction: () -> Void
    @State private var detent: PresentationDetent
    /// The shows, read when the Listening page first needs them (nil until then), and kept for as
    /// long as the sheet is up.
    @State private var shows: [Podcast]?
    /// The Listening page's offer to take something back: pinned over the scroll, so it shows
    /// wherever in the list the tap was.
    @State private var undo: ListeningUndo?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let pageTop = "pageTop"

    init(audio: AudioEngine, mixStore: MixStore, page: Binding<TonightPage>, isPresented: Binding<Bool>,
         pal: Palette, edge: TonightSheetEdge, playAndStart: @escaping (_ minutes: Int?) -> Void,
         openLibrary: @escaping (LibraryRequest?) -> Void, onInteraction: @escaping () -> Void,
         startsFull: Bool) {
        self.audio = audio
        self.mixStore = mixStore
        _page = page
        _isPresented = isPresented
        self.pal = pal
        self.edge = edge
        self.playAndStart = playAndStart
        self.openLibrary = openLibrary
        self.onInteraction = onInteraction
        _detent = State(initialValue: startsFull ? .large : .medium)
    }

    var body: some View {
        VStack(spacing: 0) {
            TonightHeader(page: $page, pal: pal,
                          close: { isPresented = false })
                .padding(.horizontal, UI.lg)
                .padding(.top, UI.xl)
                .padding(.bottom, UI.sm)

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        switch page {
                        case .sounds:
                            TonightSoundsPage(audio: audio, mixStore: mixStore, pal: pal)
                        case .listening:
                            TonightListeningPage(audio: audio, queue: audio.queueManager, mixStore: mixStore,
                                                 shows: $shows, undo: $undo, pal: pal,
                                                 openEnds: { page = .ends }, openLibrary: openLibrary,
                                                 onChoice: { showPlayer(proxy) }, onInteraction: onInteraction)
                        case .ends:
                            TonightEndsPage(audio: audio, sleepTimer: audio.sleepTimer, isPresented: $isPresented,
                                            pal: pal, playAndStart: playAndStart,
                                            onChoice: { revealCommit(proxy) })
                        }
                    }
                    .padding(.vertical, UI.md)
                    .id(Self.pageTop)   // outside the padding, so going back up keeps it
                }
                .scrollBounceBehavior(.basedOnSize)
                // Each page starts at its top: Listening is long, and its offset carried over.
                .id(page)
            }
            .overlay(alignment: .bottom) {
                if let undo, page == .listening {
                    ListeningUndoBar(undo: undo, pal: pal) { takeBack(undo) }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: undo)

            Rectangle()
                .fill(pal.text.opacity(0.10))
                .frame(height: 0.5)
                .accessibilityHidden(true)
            TonightFaders(audio: audio, pal: pal)
                .padding(.horizontal, UI.xl)
                .padding(.vertical, UI.sm)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large], selection: $detent)
        // The offer expires on its own; SwiftUI cancels a pending expiry when it changes.
        .task(id: undo) {
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(ListeningUndo.seconds))
            if !Task.isCancelled { undo = nil }
        }
        .onChange(of: page) { _, _ in onInteraction() }
        .onChange(of: audio.loadedEpisode?.id) { _, loaded in
            if let offer = undo, !offer.holds(loadedId: loaded) { undo = nil }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { edge.top = $0 }
        .onDisappear { edge.top = nil }
    }

    /// An episode was picked, perhaps from far down the list: back to the top, where the player now
    /// shows it.
    private func showPlayer(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                proxy.scrollTo(Self.pageTop, anchor: .top)
            }
        }
    }

    private func takeBack(_ offer: ListeningUndo) {
        undo = nil
        onInteraction()
        let queue = audio.queueManager
        switch offer {
        case .seek(_, let seconds):
            let duration = audio.playbackProgress.duration
            guard duration > 0 else { return }
            audio.seekPodcast(to: seconds / duration)
        case .removed(let ep, let index):
            queue.restore(ep, at: index)
        case .replaced(let previous, let position, let newId, let newIndex):
            // The last episode back where it was, first in the queue; then the new one back to its
            // own place there, or out of it if it wasn't queued.
            audio.resumeEpisode(previous, at: position)
            queue.putBack(newId, to: newIndex)
        }
    }

    /// At half height the Ends page's commit sits below the fold, behind the pinned faders, so a
    /// pick showed no button to press. After a pick the page scrolls it into sight, on the next
    /// pass: the pick may be what brings the commit into the tree.
    private func revealCommit(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                proxy.scrollTo(TimerSelectionSheet.commitID, anchor: .bottom)
            }
        }
    }
}

/// Sounds, Listening, Ends: the app's own page control, built like `ModeSwitcher` (the system's
/// selected segment is a light slab, the brightest thing in a dark sheet). The current page wears
/// the ember tint with a cream label; the others are dim.
struct TonightHeader: View {
    @Binding var page: TonightPage
    let pal: Palette
    let close: () -> Void

    var body: some View {
        HStack(spacing: UI.sm) {
            HStack(spacing: 0) {
                segment("Sounds", current: page == .sounds) { select(.sounds) }
                segment("Listening", current: page == .listening) { select(.listening) }
                segment("Ends", current: page == .ends) { select(.ends) }
            }
            .padding(UI.xs)
            .background(Capsule().fill(pal.text.opacity(0.06)))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)

            SheetCloseButton(pal: pal, action: close)
                .padding(.trailing, -UI.sm)   // the disc, not its tap frame, on the margin
        }
    }

    private func select(_ p: TonightPage) {
        guard p != page else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        page = p
    }

    private func segment(_ title: String, current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(.subheadline, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundColor(current ? pal.text : pal.dim)
                .padding(.horizontal, UI.sm)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if current { EmberCapsule(pal: pal) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(title)
        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("tonightPage\(title)")
    }
}

/// The two faders pinned under every page: "Podcast volume" (with an episode loaded) above
/// "Overall volume" (Home's old unlabelled master, with its mute). One line each, the label at the
/// left; at the accessibility sizes the label goes above its track.
struct TonightFaders: View {
    @ObservedObject var audio: AudioEngine
    let pal: Palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            if audio.loadedEpisode != nil {
                line("Podcast volume") {
                    VolumeBar(value: $audio.podVolume, accent: pal.accent, thumbColor: pal.text,
                              trackColor: pal.text.opacity(0.10))
                        .accessibilityLabel("Podcast volume")
                } trailing: { Color.clear.frame(width: 44, height: 44) }
            }
            line("Overall volume") {
                VolumeBar(value: $audio.masterVolume, accent: pal.accent, thumbColor: pal.text,
                          trackColor: pal.text.opacity(0.10))
                    .accessibilityLabel("Overall volume")
            } trailing: {
                Button(action: { audio.toggleMute() }) {
                    // Dim either way: the struck speaker says muted; amber would say "on" for a
                    // button that is only a button.
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.app(.subheadline, weight: .semibold))
                        .foregroundColor(pal.dim)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(audio.isMuted ? "Unmute" : "Mute")
            }
        }
    }

    @ViewBuilder
    private func line<Fader: View, Trailing: View>(_ label: String, @ViewBuilder fader: () -> Fader,
                                                   @ViewBuilder trailing: () -> Trailing) -> some View {
        let text = Text(label)
            .font(.app(.subheadline, weight: .medium))
            .foregroundColor(pal.dim)
            .accessibilityHidden(true)   // the fader carries the same words
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: UI.xs) {
                text
                HStack(spacing: UI.sm) { fader(); trailing() }
            }
            .padding(.vertical, UI.xs)
        } else {
            HStack(spacing: UI.md) {
                text.frame(width: 124, alignment: .leading)
                fader()
                trailing()
            }
            .frame(minHeight: 44)
        }
    }
}

// MARK: - Sounds

/// Tonight's sounds: saved mixes first (the user's most-nights tap), then the noise row, its
/// layers and the binaural row. Nothing that isn't a sound or a level: Breathing and Backdrop live
/// in Settings now, and the podcast is the Listening row's.
struct TonightSoundsPage: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var mixStore: MixStore
    let pal: Palette
    @State private var showNameDialog = false
    @State private var draftName = ""
    @State private var showOverwriteConfirm = false
    @State private var pendingPresetName = ""

    private var presets: [SoundPreset] { mixStore.savedPresets.filter { $0.mode == "sleep" } }
    private var canSaveMix: Bool { audio.noiseOn || audio.binauralOn }

    var body: some View {
        VStack(spacing: UI.lg) {
            if !presets.isEmpty || canSaveMix {
                SavedMixChips(audio: audio, presets: presets, pal: pal, canSave: canSaveMix) {
                    draftName = audio.defaultPresetName()
                    showNameDialog = true
                }
            }
            MixPanel(audio: audio, pal: pal, tonight: true)
        }
        // At rest, show the sounds Play would resume, as the mix drawer does.
        .onAppear { if let last = mixStore.lastMix { audio.stageForEditing(last) } }
        .alert("Name your mix", isPresented: $showNameDialog) {
            TextField("Mix name", text: $draftName)
            Button("Save") {
                let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolved = trimmed.isEmpty ? audio.defaultPresetName() : trimmed
                if audio.presetWouldOverwrite(named: resolved) {
                    pendingPresetName = resolved
                    DispatchQueue.main.async { showOverwriteConfirm = true }
                } else {
                    audio.savePreset(named: resolved)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
            }
            Button("Cancel", role: .cancel) { }
        }
        // No red: a night confirm (CLAUDE.md). The question and Cancel carry the caution.
        .alert("Replace this mix?", isPresented: $showOverwriteConfirm) {
            Button("Replace") {
                audio.savePreset(named: pendingPresetName)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("“\(pendingPresetName)” already exists in this mode. Replacing it overwrites the saved sounds.")
        }
    }
}

/// Saved mixes as one scrolling row of chips, "Save mix" at its end while a sound is on. The mix
/// that's playing wears the ember (amber means on); the rest are faint capsules with dim labels.
/// Long-press renames or deletes, as in the mix drawer.
struct SavedMixChips: View {
    @ObservedObject var audio: AudioEngine
    let presets: [SoundPreset]
    let pal: Palette
    let canSave: Bool
    let onSave: () -> Void
    @State private var renaming: SoundPreset?
    @State private var draftName = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UI.sm) {
                ForEach(presets, id: \.id) { (mix: SoundPreset) in
                    let active = SavedMixesList.isActive(mix, audio: audio)
                    Button(action: {
                        audio.applyPreset(mix)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }) {
                        Text(mix.name)
                            .font(.app(.subheadline, weight: .semibold))
                            .lineLimit(1)
                            .foregroundColor(active ? pal.text : pal.dim)
                            .padding(.horizontal, UI.lg)
                            .frame(minHeight: 44)
                            .background(EmberCapsule(pal: pal, lit: active))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { draftName = mix.name; renaming = mix } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive) { audio.deletePreset(mix) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .accessibilityLabel(mix.name)
                    .accessibilityValue(active ? "Playing" : "")
                    .accessibilityHint("Plays this mix. Long press to rename or delete.")
                    .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                }
                if canSave {
                    // Only tappable, so cream on a faint capsule, never amber.
                    Button(action: onSave) {
                        HStack(spacing: UI.xs) {
                            Image(systemName: "plus")
                            Text("Save mix")
                        }
                        .font(.app(.subheadline, weight: .semibold))
                        .foregroundColor(pal.text)
                        .padding(.horizontal, UI.lg)
                        .frame(minHeight: 44)
                        .background(Capsule().strokeBorder(pal.text.opacity(0.18), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Saves the sounds that are on as a mix.")
                }
            }
            .padding(.horizontal, UI.xl)
        }
        .alert("Rename mix", isPresented: Binding(get: { renaming != nil },
                                                  set: { if !$0 { renaming = nil } })) {
            TextField("Mix name", text: $draftName)
            Button("Save") {
                if let m = renaming { audio.renamePreset(m, to: draftName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }
}

// MARK: - Ends

/// When tonight ends: today's timer sheet without its title, plus the timer that's running and
/// "+15 min" whenever a length runs. During the last ten minutes' fade, and in the sounds' tail,
/// the length can't change (the sound would jump back up), and this page says so.
struct TonightEndsPage: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var sleepTimer: SleepTimerService
    @Binding var isPresented: Bool
    let pal: Palette
    let playAndStart: (_ minutes: Int?) -> Void
    /// A choice was made: the sheet scrolls the commit into sight (`TimerSelectionSheet.onChoice`).
    var onChoice: () -> Void = {}

    private var running: Bool { sleepTimer.timerRemaining > 0 || sleepTimer.inTail }
    private var locked: Bool {
        NightRingMath.locked(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                             endOfEpisode: sleepTimer.isEndOfEpisode)
    }
    @AppStorage("ambientTailMinutes") private var ambientTailMinutes = 0
    private var tailFollows: Bool {
        ambientTailMinutes > 0 && !sleepTimer.skipsTail && SessionStart.hasPodcastAndSounds(audio)
    }
    private var canBump: Bool {
        sleepTimer.timerRemaining > 0 && !sleepTimer.isEndOfEpisode && !sleepTimer.inTail
    }

    var body: some View {
        VStack(spacing: UI.lg) {
            if running {
                HStack(spacing: UI.md) {
                    Text(TonightWords.ends(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                                           endOfEpisode: sleepTimer.isEndOfEpisode, playing: true,
                                           lengthMinutes: 0))
                        .font(.app(.body, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(pal.text)
                        .accessibilityLabel(TonightWords.endsSpoken(remaining: sleepTimer.timerRemaining,
                                                                    inTail: sleepTimer.inTail,
                                                                    endOfEpisode: sleepTimer.isEndOfEpisode,
                                                                    playing: true, lengthMinutes: 0))
                    if canBump {
                        // Only tappable: cream on the quiet capsule. Shown whenever a length runs,
                        // not only in its last two minutes.
                        Button("+15 min") {
                            sleepTimer.bumpTimer()
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        }
                        .buttonStyle(EmberButtonStyle(pal: pal, quiet: true))
                        .accessibilityLabel("Add 15 minutes")
                    }
                }
                .frame(maxWidth: .infinity)
            }

            if locked {
                Text(sleepTimer.inTail
                     ? "The podcast has stopped. Your sounds carry on, then fade out at the end."
                     : tailFollows ? "The podcast is fading out now. Your sounds carry on after it."
                     : "Tonight is fading out now. Its length stays put so the sound doesn't jump back up.")
                    .font(.app(.footnote))
                    .foregroundColor(pal.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, UI.xxl)
                // Not the length: this can still change without a jump in the sound.
                AmbientTailChoice(audio: audio, sleepTimer: sleepTimer, pal: pal, allNight: false, embedded: true)
                    .padding(.bottom, UI.lg)
            } else {
                TimerSelectionSheet(audio: audio, isPresented: $isPresented, pal: pal,
                                    playAndStart: playAndStart, embedded: true, onChoice: onChoice)
            }
        }
    }
}
