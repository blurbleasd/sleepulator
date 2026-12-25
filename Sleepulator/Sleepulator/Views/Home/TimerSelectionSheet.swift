import SwiftUI

/// The timer sheet's one line of consequence copy. Pure so the tests can pin it to the real fade
/// (AudioMath.getFadeMultiplier: the last 600 s, of the tail when there is one).
enum TimerCopy {
    static func consequence(minutes: Int, tailMinutes: Int) -> String {
        // Only the podcast fades at the timer's end; the sounds hold, then fade over the tail's
        // last ten minutes (SleepTimerService.bedFade).
        if tailMinutes > 0 {
            return "The podcast stops at \(minutes) min. Your sounds carry on for \(tailMinutes) more, fading at the end."
        }
        return minutes > 10 ? "Fades out over the last 10 min, then stops." : "Fades out gently, then stops."
    }

    /// All night is a choice in the sheet, not only a way to cancel: the ring's default, said so.
    static let allNight = "Plays until you stop it."

    /// One name (and glyph) for the end-of-episode timer wherever it's offered: this sheet and the
    /// Sleep player's chip.
    static let stopAfterEpisode = "Stop after this episode"
    static let stopAfterEpisodeSymbol = "text.append"

    /// The Ends page's choice for the same timer, beside All night and the lengths.
    static let afterThisEpisode = "After this episode"

    /// What the end-of-episode timer does, said once (its fade is the same last ten minutes).
    static func afterEpisode(tailMinutes: Int) -> String {
        tailMinutes > 0
            ? "The podcast stops at the episode's end. Your sounds carry on for \(tailMinutes) more, fading at the end."
            : "Fades out as the episode ends, then stops."
    }

    /// Under the Ends page's "Keep sounds going" choice: why it does nothing as things stand, or nil
    /// when it applies. The choice used to hide instead, and read as removed from the app.
    /// - `currentTimerSkipsIt`: the tail is already running, or it's the 15 more minutes.
    /// - `timerRunning`: a timer runs, even with the ring on All night (Siri's, or an episode's), so
    ///   the choice counts whatever the ring says.
    /// - `podcastAndSounds`: both are in tonight's mix (`SessionStart.hasPodcastAndSounds`).
    static func tailNote(currentTimerSkipsIt: Bool, timerRunning: Bool, allNight: Bool, podcastAndSounds: Bool) -> String? {
        if currentTimerSkipsIt { return "Counts from your next timer." }
        if allNight && !timerRunning { return "Applies when you pick a length." }
        return podcastAndSounds ? nil : "Applies when a podcast plays with your sounds."
    }
}

struct TimerSelectionSheet: View {
    @ObservedObject var audio: AudioEngine
    @Binding var isPresented: Bool
    let pal: Palette
    /// Begins the mix *and* the countdown when nothing is playing (`nil`: All night, no countdown).
    /// Home owns how a session begins (last mix, first-run bed, breathing on-ramp), so the sheet
    /// hands the choice back to it.
    let playAndStart: (_ minutes: Int?) -> Void
    /// The Tonight sheet's Ends page: no title, close or scroll of its own (the sheet has them),
    /// "15 min" chips, and "After this episode" as one of the choices instead of a button of its
    /// own (docs/designs/TONIGHT-ROWS-AND-SHEET.md, "Ends page").
    var embedded = false
    /// A choice was made (a chip, or the fader let go). The Ends page scrolls the commit into sight
    /// with it: at half height the commit sits below the fold, behind the pinned faders.
    var onChoice: () -> Void = {}
    /// The commit's scroll target, for `onChoice`.
    static let commitID = "timerCommit"
    @AppStorage("timerMinutes") private var timerMinutes = 30.0
    /// The Ends page's "After this episode" is picked (embedded only).
    @State private var afterEpisode = false
    /// All night is selected. It opens selected when the ring is on All night, so the sheet agrees
    /// with Home's "… · All night" line that opened it. It used to open on its own stored 30 min,
    /// and its commit then set the ring to 30 for later nights too.
    @State private var allNight = false
    /// Set by `AmbientTailChoice`; read here for the consequence line.
    @AppStorage("ambientTailMinutes") private var ambientTailMinutes = 0
    /// The Home night ring's length. Starting a timer here sets it; turning the timer off returns
    /// the ring to All night, so the ring and Play keep agreeing with what you last chose.
    @AppStorage("nightLengthMinutes") private var nightLength: Double = 0
    /// Hero number size — @ScaledMetric so it grows with Dynamic Type instead of a fixed 44pt.
    @ScaledMetric private var heroSize: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timerActive: Bool { audio.sleepTimer.timerRemaining > 0 }
    private var playing: Bool { audio.isAnythingPlaying }

    /// The end-of-episode timer may be offered: an episode with a known, finite length, playing
    /// (it ticks off the playback clock, so set on a paused episode it never ran out).
    private var episodeOffered: Bool {
        audio.hasLoadedEpisode && audio.isPodPlaying && audio.podcastDuration.isFinite && audio.podcastDuration > 5
    }
    /// The Ends page has "After this episode" picked.
    private var episodeChosen: Bool { embedded && afterEpisode && episodeOffered }
    /// The tail only runs with a podcast loaded AND a sound bed on. At rest that is what Play would
    /// start: after a relaunch the line said "then stops" for a night with a tail.
    private var tailMinutes: Int { SessionStart.hasPodcastAndSounds(audio) ? ambientTailMinutes : 0 }

    /// The commit's words, or nil when it has nothing to change (no button then, never "Done").
    private var commitTitle: String? {
        if episodeChosen {
            return audio.sleepTimer.isEndOfEpisode && timerActive ? nil : TimerCopy.stopAfterEpisode
        }
        return SessionGuards.timerCommitTitle(playing: playing, timerActive: timerActive, allNight: allNight)
    }

    var body: some View {
        Group {
            if embedded {
                stack
            } else {
                // Scrolls, top-aligned. At the .medium detent the sheet is often taller than the
                // detent (a podcast's tail row and episode button, a running timer's "Play all
                // night", large text), and the old centred VStack pushed the title up under the
                // drag indicator. Dragging up still grows the sheet to .large before the content
                // scrolls.
                ScrollView { stack.padding(.top, UI.xxl) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        // Open on what the ring shows: its length, or All night (0). The Ends page opens on a
        // running end-of-episode timer as that.
        .onAppear {
            if nightLength >= 5 { timerMinutes = nightLength }
            allNight = nightLength < 5
            afterEpisode = embedded && audio.sleepTimer.isEndOfEpisode && timerActive
        }
        // Moving the slider picks a length. (It drops "After this episode" from the fader's own
        // touch, below: this also fires for the length set on appear.)
        .onChange(of: timerMinutes) { _, _ in allNight = false }
        // Translucent sheet backdrop (see the presentationBackground at the call site) — the scene
        // drifts behind rather than a flat fill.
    }

    private var stack: some View {
            VStack(spacing: UI.xl) {
                if !embedded {
                Text("Sleep timer")
                    .font(.title2.bold())
                    .foregroundColor(pal.text)
                    .multilineTextAlignment(.center)
                    // Swipe-only before. The close every sheet has: it keeps nothing picked here,
                    // which only the commit below does (why it isn't a "Done"). The title keeps
                    // clear of it on both sides, so at large text it wraps, centred, under neither.
                    .padding(.horizontal, 44 + UI.md)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        SheetCloseButton(pal: pal) { isPresented = false }
                            .padding(.trailing, UI.md)
                    }
                }

                // One confident value — the slider and the presets both drive this number. Replaces a
                // "Fade out smoothly over…" caption *and* a separate "N minutes" line saying it twice.
                HStack(alignment: .firstTextBaseline, spacing: UI.xs) {
                    if allNight || episodeChosen {
                        Text(episodeChosen ? TimerCopy.afterThisEpisode : "All night")
                            .font(.system(size: heroSize, weight: .semibold, design: .rounded))
                            .foregroundColor(pal.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    } else {
                        Text("\(Int(timerMinutes))")
                            .font(.system(size: heroSize, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(pal.text)
                            .contentTransition(.numericText())
                        Text("min")
                            .font(.system(.title3, design: .rounded))
                            .foregroundColor(pal.dim)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(episodeChosen ? TimerCopy.afterThisEpisode
                                    : allNight ? "All night" : "\(Int(timerMinutes)) minutes")

                // What actually happens at the end, said once. The Live Activity already promised
                // "Audio fades out, then stops"; the sheet where you commit said nothing.
                // A tail only runs with a podcast loaded AND a sound bed on (SleepTimerService's
                // tailEligibleFn); say so only when it will.
                Text(episodeChosen ? TimerCopy.afterEpisode(tailMinutes: tailMinutes)
                     : allNight ? TimerCopy.allNight
                     : TimerCopy.consequence(minutes: Int(timerMinutes), tailMinutes: tailMinutes))
                    .font(.app(.footnote))
                    .foregroundColor(pal.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, UI.xxl)
                    .padding(.top, -UI.md)

                // Presets *select* a choice (they no longer fire-and-dismiss); nudging the slider
                // after is one coherent flow ending in a single commit. All night sits on its own
                // above the lengths: it's the other kind of choice, no countdown at all. On the Ends
                // page "After this episode" sits on its own below them, when it's offered.
                VStack(spacing: UI.md) {
                    chip("All night", selected: allNight && !episodeChosen, accessibilityLabel: "All night, no timer") {
                        allNight = true
                        afterEpisode = false
                    }
                    FoldingChipRow(values: [15, 30, 45, 60], spacing: UI.md) { mins in
                        chip(embedded ? "\(mins) min" : "\(mins)m",
                             selected: !allNight && !episodeChosen && Int(timerMinutes) == mins,
                             accessibilityLabel: "\(mins) minutes") {
                            timerMinutes = Double(mins)
                            allNight = false
                            afterEpisode = false
                        }
                    }
                    if embedded && episodeOffered {
                        chip(TimerCopy.afterThisEpisode, selected: episodeChosen,
                             accessibilityLabel: TimerCopy.afterThisEpisode) {
                            afterEpisode = true
                        }
                    }
                }

                // The app's own fader, not the system slider: iOS 26's pure-white thumb was the
                // brightest object on the 2am screen. Tap-to-set suits a settings-style length,
                // and the 5-minute detents tick under the finger. Dimmed under All night (and
                // "After this episode"); moving it picks a length again.
                VolumeBar(value: $timerMinutes, accent: pal.accent, range: 5...120, thumbColor: pal.text,
                          tapToSet: true, step: 5, onEditingChanged: { editing in
                              if editing { afterEpisode = false } else { onChoice() }
                          })
                    .padding(.horizontal, 40)
                    .opacity(allNight || episodeChosen ? 0.4 : 1)
                    .accessibilityLabel("Timer length")
                    .accessibilityValue(allNight ? "Off, all night" : "\(Int(timerMinutes)) minutes")

                // Ambient tail — only meaningful when a podcast is in the mix: at expiry (or the
                // episode's end) the podcast stops and the noise bed keeps fading for this span.
                // The Ends page always shows it, with a line for when it doesn't apply: hidden, it
                // looked gone after every relaunch (nothing loaded yet). The old sheet still hides it.
                if embedded || (audio.hasLoadedEpisode && !allNight) {
                    AmbientTailChoice(audio: audio, sleepTimer: audio.sleepTimer, pal: pal,
                                      allNight: allNight && !episodeChosen, embedded: embedded)
                }

                // Single commit. With nothing playing it starts the mix too: a countdown over
                // silence did nothing but arm the night veil over a quiet room. All night sets the
                // ring back to All night (the ring is the setting) and turns a running timer off;
                // it replaces the separate "Play all night" button that showed only mid-timer.
                // Nothing to change (already playing all night, or the episode's timer already
                // set): no button. It never reads "Done".
                if let commitTitle {
                    Button(action: {
                        audio.sleepTimer.forgetRunOut()   // a length just picked beats 15 more minutes
                        if episodeChosen {
                            audio.startEndOfEpisodeTimer()
                        } else if allNight {
                            nightLength = 0
                            if timerActive { audio.sleepTimer.cancelTimer() }
                            if !playing { playAndStart(nil) }
                        } else {
                            let minutes = Int(timerMinutes)
                            nightLength = Double(minutes)
                            if playing { audio.sleepTimer.startSleepTimer(minutes: minutes) } else { playAndStart(minutes) }
                        }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        isPresented = false
                    }) {
                        Text(commitTitle)
                            .font(.app(.headline, weight: .bold))
                            .multilineTextAlignment(.center)
                            // Ember, like BumpTimerButton, not a solid amber slab (the brightest
                            // surface on the 2am screen). A step stronger than a selected chip's
                            // tint, and the only full-width fill here, so it still reads as the one
                            // commit.
                            .foregroundColor(pal.text)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding()
                            .background(Capsule().fill(pal.accent.opacity(0.22)))
                            .overlay(Capsule().strokeBorder(
                                LinearGradient(colors: [pal.accent.opacity(0.75), pal.accent.opacity(0.2)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 1))
                    }
                    .accessibilityHint(playing ? "" : allNight ? "Starts your mix with no timer" : "Starts your mix, then the timer")
                    .padding(.horizontal, 40)
                    .id(Self.commitID)
                }

                // "End of episode" — only when a podcast with a known, finite length is loaded (so
                // the button can't silently no-op before the duration is known, or on a live stream).
                // A genuinely different timer kind, so it stays its own one-tap action.
                // Only while it plays: the end-of-episode timer ticks off the playback clock, so set
                // on a paused episode it replaced the night's timer with one that never ran out.
                // The Ends page offers it as a choice instead (above).
                if !embedded && episodeOffered {
                    Button(action: {
                        audio.startEndOfEpisodeTimer()
                        isPresented = false
                    }) {
                        Label {
                            // Large text wraps it to two lines; centre the second under the first.
                            // Set on the Text itself: the Label's title ignores it from outside.
                            // One name for this action wherever it's offered (the player's chip too).
                            Text(TimerCopy.stopAfterEpisode).multilineTextAlignment(.center)
                        } icon: {
                            Image(systemName: TimerCopy.stopAfterEpisodeSymbol)
                        }
                            .font(.subheadline.weight(.semibold))
                            // Dim, not full accent: amber text read as bright as the cream commit
                            // above it. The accent hairline still marks it as a button.
                            .foregroundColor(pal.dim)
                            .padding(.horizontal, UI.xl)
                            .padding(.vertical, UI.md)
                            .frame(minHeight: 44)
                            .overlay(Capsule().strokeBorder(pal.accent.opacity(0.5), lineWidth: 1))
                    }
                }

            }
            .padding(.bottom, UI.lg)
            .frame(maxWidth: .infinity)
    }

    /// One chip style for both kinds of choice. Selected: a lit gradient border. Unselected: a
    /// faint hairline so the chip still reads as a button on a dimmed screen (the 6% fill alone
    /// was near-invisible).
    private func chip(_ title: String, selected: Bool, accessibilityLabel: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: {
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { action() }
            UISelectionFeedbackGenerator().selectionChanged()
            onChoice()
        }) {
            Text(title)
                .font(.app(.headline))
                .padding(.horizontal, UI.lg)
                .padding(.vertical, 10)
                .foregroundColor(selected ? pal.text : pal.dim)
                .background(Capsule().fill(selected ? pal.accent.opacity(0.18) : pal.text.opacity(0.06)))
                .overlay {
                    Capsule().strokeBorder(
                        selected
                            ? LinearGradient(colors: [pal.accent.opacity(0.7), pal.accent.opacity(0.15)],
                                             startPoint: .top, endPoint: .bottom)
                            : LinearGradient(colors: [pal.text.opacity(0.12), pal.text.opacity(0.12)],
                                             startPoint: .top, endPoint: .bottom),
                        lineWidth: selected ? 1 : 0.5)
                }
        }
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// "Keep sounds going after the podcast stops": off, or how long. On the Ends page it stays in the
/// last ten minutes too, when the length is locked: SleepTimerService reads it live when the timer
/// ends, so a change then still counts.
struct AmbientTailChoice: View {
    @ObservedObject var audio: AudioEngine
    @ObservedObject var sleepTimer: SleepTimerService
    let pal: Palette
    let allNight: Bool
    let embedded: Bool
    /// Ambient-only span appended after the podcast stops at expiry (0 = off).
    @AppStorage("ambientTailMinutes") private var ambientTailMinutes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var note: String? {
        guard embedded else { return nil }
        return TimerCopy.tailNote(currentTimerSkipsIt: sleepTimer.skipsTail,
                                  timerRunning: sleepTimer.timerRemaining > 0, allNight: allNight,
                                  podcastAndSounds: SessionStart.hasPodcastAndSounds(audio))
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("Keep sounds going after the podcast stops")
                .font(.app(.footnote))
                .foregroundColor(pal.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, UI.xxl)
            FoldingChipRow(values: [0, 15, 30, 60], spacing: UI.sm) { mins in
                let selected = ambientTailMinutes == mins
                Button(action: {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { ambientTailMinutes = mins }
                    UISelectionFeedbackGenerator().selectionChanged()
                }) {
                    Text(mins == 0 ? "Off" : embedded ? "+\(mins) min" : "+\(mins)m")
                        .font(.app(.subheadline, weight: .semibold))
                        .padding(.horizontal, UI.md)
                        .padding(.vertical, UI.sm)
                        .foregroundColor(selected ? pal.text : pal.dim)
                        .background(Capsule().fill(selected ? pal.accent.opacity(0.18) : pal.text.opacity(0.06)))
                        .overlay {
                            Capsule().strokeBorder(
                                selected
                                    ? LinearGradient(colors: [pal.accent.opacity(0.7), pal.accent.opacity(0.15)],
                                                     startPoint: .top, endPoint: .bottom)
                                    : LinearGradient(colors: [pal.text.opacity(0.12), pal.text.opacity(0.12)],
                                                     startPoint: .top, endPoint: .bottom),
                                lineWidth: selected ? 1 : 0.5)
                        }
                }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(mins == 0 ? "Stop sounds with the podcast" : "Sounds continue \(mins) minutes after the podcast stops")
                .accessibilityHint(note ?? "")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
            if let note {
                Text(note)
                    .font(.app(.footnote))
                    .foregroundColor(pal.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, UI.xxl)
            }
        }
    }
}

/// Four chips across, folding into two rows of two when they won't fit (large text truncated the
/// single row to "1…", "3…"). ViewThatFits keeps the one-row layout wherever it fits.
private struct FoldingChipRow<Chip: View>: View {
    let values: [Int]
    let spacing: CGFloat
    @ViewBuilder let chip: (Int) -> Chip

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { ForEach(values, id: \.self, content: chip) }
            VStack(spacing: spacing) {
                HStack(spacing: spacing) { ForEach(values.prefix(2), id: \.self, content: chip) }
                HStack(spacing: spacing) { ForEach(values.dropFirst(2), id: \.self, content: chip) }
            }
        }
    }
}
