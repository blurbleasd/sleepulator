import SwiftUI

/// Which of Tonight's rows was tapped.
enum TonightRowKind { case sounds, listening, ends }

/// Tonight's three rows under the Sleep orb (docs/designs/TONIGHT-ROWS-AND-SHEET.md): the night in
/// three lines, each opening the place that sets it. Plain rows on hairlines, a dim label and the
/// value in cream; no cards, no capsules. At rest they say what Play would start.
///
/// The rows that change by the second are leaves that observe their own source (the Ends row the
/// sleep timer, the Listening row the podcast's clock), so the countdown never re-renders HomeView
/// or its Metal backdrop.
struct TonightRows: View {
    let audio: AudioEngine
    /// The sounds the Sounds row names (`TonightWords.soundNames`), worked out by Home.
    let soundNames: [String]
    let playing: Bool
    /// The ring's remembered length (0 = All night).
    let lengthMinutes: Double
    let pal: Palette
    let open: (TonightRowKind) -> Void

    var body: some View {
        VStack(spacing: 0) {
            TonightHairline(pal: pal)
            TonightRow(label: "Sounds", spokenValue: TonightWords.soundsSpoken(soundNames),
                       hint: "Opens tonight's sounds.", identifier: "tonightSounds", pal: pal,
                       action: { open(.sounds) }) {
                Text(TonightWords.sounds(soundNames))
            }
            TonightHairline(pal: pal)
            ListeningRow(audio: audio, progress: audio.playbackProgress, queue: audio.queueManager,
                         pal: pal, action: { open(.listening) })
            TonightHairline(pal: pal)
            EndsRow(sleepTimer: audio.sleepTimer, playing: playing, lengthMinutes: lengthMinutes,
                    pal: pal, action: { open(.ends) })
        }
    }
}

/// The rule between rows: the faintest line that still reads on the night sky.
struct TonightHairline: View {
    let pal: Palette
    var body: some View {
        Rectangle()
            .fill(pal.text.opacity(0.10))
            .frame(height: 0.5)
            .padding(.horizontal, TonightRowMetrics.inset)
            .accessibilityHidden(true)
    }
}

/// The rows' measures: the side margin (shared by their hairlines) and the least height.
enum TonightRowMetrics {
    static let inset: CGFloat = 24
    static let minHeight: CGFloat = 48
}

/// One of Tonight's rows: a full-width button, 48 pt or taller, its label dim at the left and its
/// value in cream at the right. At the accessibility text sizes the label stacks over the value
/// instead of squeezing it. VoiceOver hears one button: "Sounds, Brown and Deep. Opens tonight's
/// sounds."
struct TonightRow<Value: View>: View {
    let label: String
    let spokenValue: String
    let hint: String
    let identifier: String
    let pal: Palette
    let action: () -> Void
    @ViewBuilder let value: () -> Value
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: UI.xs) {
                        labelText
                        HStack(spacing: UI.sm) {
                            valueView
                            Spacer(minLength: 0)
                            chevron
                        }
                    }
                } else {
                    HStack(spacing: UI.md) {
                        labelText.fixedSize()
                        Spacer(minLength: UI.sm)
                        valueView
                        chevron
                    }
                }
            }
            .padding(.horizontal, TonightRowMetrics.inset)
            .padding(.vertical, UI.md)
            .frame(maxWidth: .infinity, minHeight: TonightRowMetrics.minHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(TonightRowStyle(pal: pal))
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }

    private var labelText: some View {
        Text(label)
            .font(.app(.subheadline, weight: .medium))
            .foregroundColor(pal.dim)
    }

    private var valueView: some View {
        value()
            .font(.app(.body))
            .foregroundColor(pal.text)
            .lineLimit(1)
    }

    /// Dim: a chevron says "opens", it isn't something on.
    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.app(.footnote, weight: .semibold))
            .foregroundColor(pal.dim.opacity(0.7))
            .accessibilityHidden(true)
    }
}

/// A row pressed: the faintest wash behind it, never a lit slab.
private struct TonightRowStyle: ButtonStyle {
    let pal: Palette
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(pal.text.opacity(configuration.isPressed ? 0.05 : 0))
    }
}

/// The Listening row: the episode by its title, cut at its end so the time left always shows.
/// Observes the podcast's clock and the queue itself, so its minute count never re-renders Home.
struct ListeningRow: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var progress: PlaybackProgress
    @ObservedObject var queue: PodcastQueueManager
    let pal: Palette
    let action: () -> Void
    /// No shows in the library: read only when nothing is loaded or queued, the one time it
    /// matters (library.json belongs to the Podcasts tab, which reads it once).
    @State private var libraryEmpty = false

    private var nothingToName: Bool { audio.loadedEpisode == nil && queue.queue.isEmpty }

    private var state: TonightWords.Listening {
        TonightWords.listening(loadedTitle: audio.loadedEpisode.map { audio.podTitle.isEmpty ? $0.title : audio.podTitle },
                               phase: audio.playerPhase(progress), elapsed: progress.elapsed,
                               duration: progress.duration, speed: audio.playbackSpeed,
                               nextTitle: queue.queue.first?.title, libraryEmpty: libraryEmpty)
    }

    var body: some View {
        let s = state
        let value = TonightWords.listening(s)
        TonightRow(label: "Listening", spokenValue: TonightWords.listeningSpoken(s),
                   hint: audio.loadedEpisode != nil ? "Opens the player." : "Opens tonight's listening.",
                   identifier: "tonightListening", pal: pal, action: action) {
            HStack(spacing: 0) {
                if let title = value.title {
                    Text(title).truncationMode(.tail)
                }
                if let detail = value.detail {
                    Text(value.title == nil ? detail : " · " + detail)
                        .monospacedDigit()
                        .fixedSize()
                }
            }
        }
        .onAppear(perform: readLibrary)
        .onChange(of: nothingToName) { _, _ in readLibrary() }
    }

    private func readLibrary() {
        guard nothingToName else { return }
        let shows: [Podcast] = StorageManager.shared.load(from: "library.json") ?? []
        libraryEmpty = shows.isEmpty
    }
}

/// The Ends row: how tonight ends. Observes the sleep timer itself, so the countdown re-renders
/// only this row.
struct EndsRow: View {
    @ObservedObject var sleepTimer: SleepTimerService
    let playing: Bool
    let lengthMinutes: Double
    let pal: Palette
    let action: () -> Void

    var body: some View {
        TonightRow(label: "Ends",
                   spokenValue: TonightWords.endsSpoken(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                                                        endOfEpisode: sleepTimer.isEndOfEpisode, playing: playing,
                                                        lengthMinutes: sleepTimer.lengthOnPlay(ring: lengthMinutes)),
                   hint: "Opens when tonight ends.", identifier: "tonightEnds", pal: pal, action: action) {
            Text(TonightWords.ends(remaining: sleepTimer.timerRemaining, inTail: sleepTimer.inTail,
                                   endOfEpisode: sleepTimer.isEndOfEpisode, playing: playing,
                                   lengthMinutes: sleepTimer.lengthOnPlay(ring: lengthMinutes)))
                .monospacedDigit()
        }
    }
}

/// Sleep or Focus, from the top-left corner of Home (both modes): as quiet as a sheet's close
/// mark, a dim glyph on a faint disc. It opens a two-item menu with the current mode ticked (a
/// lone moon can't say whether it means "you're in Sleep" or "go to Sleep"), and only asks: Home
/// decides whether the switch needs its confirm first (`SessionGuards.modeSwitchWarning`).
struct ModeCornerButton: View {
    let focusMode: Bool
    let pal: Palette
    let onSelect: (_ focus: Bool) -> Void

    var body: some View {
        Menu {
            Picker("Mode", selection: Binding(get: { focusMode }, set: { focus in
                guard focus != focusMode else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                onSelect(focus)
            })) {
                Label("Sleep", systemImage: "moon.stars").tag(false)
                Label("Focus", systemImage: "bolt").tag(true)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: focusMode ? "bolt.fill" : "moon.fill")
                .font(.footnote.weight(.bold))
                .foregroundColor(pal.dim)
                .padding(UI.sm)
                .background(Circle().fill(pal.text.opacity(0.08)))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .tint(pal.dim)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityLabel("Mode")
        .accessibilityValue(focusMode ? "Focus" : "Sleep")
        .accessibilityHint("Switch between Sleep and Focus.")
        .accessibilityIdentifier("modeMenu")
    }
}
