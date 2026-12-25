import SwiftUI
import UIKit
import ImageIO

// MARK: - Cached artwork

/// Decoded-thumbnail cache for list artwork. Plain `AsyncImage` re-fetches and re-decodes
/// per row, and a long episode list shares one podcast artwork URL — so the same image was
/// decoded dozens of times on the main actor while scrolling. This caches a downsampled,
/// already-decoded `UIImage` keyed by URL + target size, and decodes off the main actor.
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()
    private init() { cache.countLimit = 256 }
    func image(forKey key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func insert(_ image: UIImage, forKey key: String) { cache.setObject(image, forKey: key as NSString) }
}

/// Drop-in replacement for the small square `AsyncImage`s in the lists. Same visual (fill +
/// rounded corners, gray placeholder), but cached + downsampled so scrolling a long list
/// doesn't re-decode the same artwork on the main thread.
struct CachedAsyncImage: View {
    let url: URL?
    let size: CGFloat
    var cornerRadius: CGFloat = 8
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.gray.opacity(0.3)
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .cornerRadius(cornerRadius)
        .task(id: url) { await load(url: url, size: size) }
    }

    @MainActor private func load(url: URL?, size: CGFloat) async {
        guard let url else { image = nil; return }
        let key = "\(url.absoluteString)@\(Int(size))"
        if let cached = ThumbnailCache.shared.image(forKey: key) {
            image = cached
            return
        }
        // Cache miss on a (possibly recycled) row: clear first so we never flash the
        // previous episode's artwork while this one decodes.
        image = nil
        let maxPixels = size * UIScreen.main.scale
        let decoded = await Self.fetchAndDownsample(url: url, maxPixels: maxPixels)
        if Task.isCancelled { return }
        if let decoded {
            ThumbnailCache.shared.insert(decoded, forKey: key)
            image = decoded
        }
    }

    /// Fetch (file or network) then downsample, both off the main actor. `nonisolated` so the
    /// file/network read and decode don't run on the main actor (`View` is `@MainActor`, which
    /// would otherwise pin these static helpers to it — blocking the main thread on IO/decode).
    nonisolated private static func fetchAndDownsample(url: URL, maxPixels: CGFloat) async -> UIImage? {
        var data: Data?
        if url.isFileURL {
            data = try? Data(contentsOf: url)
        } else if let result = try? await URLSession.shared.data(from: url) {
            data = result.0
        }
        guard let data else { return nil }
        return await Task.detached(priority: .utility) {
            downsample(data: data, maxPixels: maxPixels)
        }.value
    }

    nonisolated private static func downsample(data: Data, maxPixels: CGFloat) -> UIImage? {
        let srcOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixels)
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Glass Panel Modifier

/// The app's single material choke point — every mixer row, Settings section, and diagnostics
/// card is a GlassPanel, so its treatment defines "how premium the app feels" in one place.
/// Depth comes from *darkness*, never added light (the 2am rule): a top-catches-light /
/// bottom-falls-to-shadow gradient hairline, a true-black drop shadow, and — for warm (Sleep)
/// palettes only — a barely-there warm wash so the cool system material stops fighting the dusk.
/// Pass `pal` from sound-carrying surfaces; the no-arg form stays neutral (Settings, utilities).
/// The bedtime true-OLED path is flat: 4% of the text colour, no shadow, pixels stay off. No plain
/// white anywhere: the hairlines and the bedtime fill take the mode's text colour.
struct GlassPanel: ViewModifier {
    var pal: Palette? = nil
    @AppStorage("bedtimeMode") private var bedtimeMode = false
    /// The mode, for a panel given no palette (AudioEngine writes the key).
    @AppStorage("focusMode") private var focusMode = false

    /// The hairline that catches the implied overhead light: the mode's text colour, never white.
    private var edge: Color { (pal ?? Palette(focusMode: focusMode)).text }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, UI.lg)
            .padding(.vertical, UI.md)
            .background {
                if bedtimeMode {
                    edge.opacity(0.04)
                } else {
                    ZStack {
                        // ultraThin (vs regular) reads as a lighter, less "boxy" card.
                        Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                        // Warm the glass toward the dusk — Sleep only. `glow` is a near-black warm
                        // tint (not a bright fill), so this deepens rather than lightens. Focus
                        // (warm == false) gets no overlay and stays cool.
                        if let pal, pal.warm {
                            pal.glow.opacity(0.5)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous)
                    .strokeBorder(
                        // Bedtime keeps a flat, thinner hairline — the top-lit gradient would
                        // emit more light on the top rim of every panel, defeating the pixels-off
                        // OLED intent of the bedtime path.
                        bedtimeMode
                            ? LinearGradient(colors: [edge.opacity(0.10), edge.opacity(0.10)],
                                             startPoint: .top, endPoint: .bottom)
                            : LinearGradient(colors: [edge.opacity(0.16), edge.opacity(0.02)],
                                             startPoint: .top, endPoint: .bottom),
                        lineWidth: bedtimeMode ? 0.5 : 1)
            )
            // Depth by darkness — a soft true-black drop, none on the OLED-off bedtime path.
            .shadow(color: .black.opacity(bedtimeMode ? 0 : 0.4), radius: 14, y: 6)
    }
}

extension View {
    /// `pal` warms the glass for sound-carrying surfaces; omit it for neutral chrome (Settings).
    func glassPanel(_ pal: Palette? = nil) -> some View {
        self.modifier(GlassPanel(pal: pal))
    }
}

// MARK: - Breathing Orb

// MARK: - Warm Custom Slider removed in favor of native Slider

// MARK: - VolumeBar (the instrument fader)

/// Gain-staging vocabulary — one glance tells you what kind of fader you're touching, the quiet
/// structural cue premium audio tools share. `.master` is the big fader (thicker, prouder),
/// `.channel` each per-layer volume, `.parameter` the slimmer Settings config lanes. Each carries
/// its idle + editing (grabbed) sizes; the control springs between them on grab.
enum VolumeBarStyle {
    case master, channel, parameter

    var track: (idle: CGFloat, editing: CGFloat) {
        switch self {
        case .master:    return (9, 12)
        case .channel:   return (6, 9)
        case .parameter: return (5, 7)
        }
    }
    var thumb: (idle: CGFloat, editing: CGFloat) {
        switch self {
        case .master:    return (18, 22)
        case .channel:   return (15, 19)
        case .parameter: return (13, 16)
        }
    }
}

// The most-touched control in the app (mixer rows, master, Settings stereo/EQ), so its feel sets
// the tone. Carved from darkness rather than painted on: an inset channel with a light-from-above
// top hairline, a warm cream thumb (not the old cold hard-white), and — the real prize — RELATIVE
// drag. The old code mapped absolute touch-x → value, so a 2am graze slammed a layer to full
// volume; now the value moves by the drag *delta* from the grab point (what every premium fader
// does), and drifting the finger vertically off the track scales the movement finer for one-handed
// trim in the dark. A pure tap changes nothing on the mixer — deliberate: it can't jolt the mix.
// Settings sliders opt into `tapToSet` (a tap jumps to that position), the expected feel on a
// config screen where the anti-jolt rationale doesn't apply.
struct VolumeBar: View {
    @Binding var value: Double
    let accent: Color
    var range: ClosedRange<Double> = 0...1
    /// Warm cream by default (Theme.text) so every slider loses the one cold hard-white element.
    var thumbColor: Color = Color(red: 0.95, green: 0.89, blue: 0.82)
    /// The unfilled channel. The default carved black reads on the mixer's glass; on a flat dark
    /// row (Settings) it measured 1.06:1 and the track vanished, so that caller passes a lighter one.
    var trackColor: Color = Color.black.opacity(0.25)
    /// Gain-staging tier — sets the track/thumb sizes (see `VolumeBarStyle`).
    var style: VolumeBarStyle = .channel
    /// When true a tap (no drag) jumps the value to the tapped position. Off for the mixer (a
    /// graze must not jolt the bed); on for Settings, where tap-to-set is expected.
    var tapToSet: Bool = false
    /// The caller supplies its own accessibility element (the podcast scrubber does: VoiceOver
    /// steps it by the skip interval, and a seek must commit on each step, which the stand-in
    /// Slider below can't do).
    var customAccessibility: Bool = false
    /// Snap to this increment (the sleep timer's 5-minute detents), with a selection tick per
    /// detent. Nil (the default) is the continuous fader.
    var step: Double? = nil
    var onEditingChanged: ((Bool) -> Void)? = nil
    @State private var editing = false
    /// True only while a finger is down. Unlike `editing` it resets by itself when the system
    /// cancels the gesture (the bar stops taking touches mid-drag), which never calls `onEnded`
    /// and used to leave `editing` stuck: the next drag then skipped its grab and jumped.
    @GestureState private var touching = false
    /// Last drag translation, for incremental (relative) movement — see the gesture.
    @State private var lastX: CGFloat = 0
    /// Whether this gesture has moved past the tap threshold (gates tap-to-set on release).
    @State private var moved = false
    /// A stepped bar's unsnapped drag position. Snapping `value` itself each frame would round a
    /// slow drag's small deltas straight back, so the thumb could never leave its detent.
    @State private var raw: Double = 0

    var body: some View {
        if customAccessibility {
            fader
        } else {
            // Hand VoiceOver a standard adjustable slider — the real value stays the source of truth.
            // A stepped bar adjusts one detent per swipe.
            fader.accessibilityRepresentation {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
        }
    }

    private var fader: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let span = max(range.upperBound - range.lowerBound, 0.0001)
            let frac = min(max((value - range.lowerBound) / span, 0), 1)
            let trackH: CGFloat = editing ? style.track.editing : style.track.idle
            let thumbD: CGFloat = editing ? style.thumb.editing : style.thumb.idle
            let fill = max(trackH, min(w, w * CGFloat(frac)))
            ZStack(alignment: .leading) {
                // Carved channel: a dark inset with a darker top hairline (lit from above).
                Capsule().fill(trackColor).frame(height: trackH)
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.black.opacity(0.35)).frame(height: 0.5)
                    }
                Capsule().fill(accent.opacity(0.9)).frame(width: fill, height: trackH)
                // Warm thumb with a subtle top-lit gradient and a hairline accent ring.
                Circle()
                    .fill(RadialGradient(colors: [thumbColor, thumbColor.opacity(0.85)],
                                         center: .init(x: 0.5, y: 0.32),
                                         startRadius: 0, endRadius: thumbD * 0.62))
                    .frame(width: thumbD, height: thumbD)
                    .overlay(Circle().stroke(accent.opacity(0.5), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(x: fill - thumbD / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.72), value: editing)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { g in
                        if !editing {
                            editing = true
                            lastX = g.translation.width   // establish the grab origin
                            raw = value
                            moved = false
                            onEditingChanged?(true)
                            return
                        }
                        if abs(g.translation.width) > 3 { moved = true }
                        let dx = g.translation.width - lastX
                        lastX = g.translation.width
                        guard dx != 0 else { return }   // pure vertical drift: no redundant write
                        // Fine-adjust: the farther the finger drifts above/below the track, the
                        // smaller each point of horizontal travel moves the value (DAW trim).
                        let center = geo.size.height / 2
                        let vDist = max(0, abs(g.location.y - center) - trackH / 2)
                        let fine = 1.0 / (1.0 + Double(vDist) / 30.0)
                        let dv = Double(dx / w) * span * fine
                        if let step {
                            raw = min(range.upperBound, max(range.lowerBound, raw + dv))
                            snap(raw, to: step)
                        } else {
                            value = min(range.upperBound, max(range.lowerBound, value + dv))
                        }
                    }
                    .onEnded { g in
                        // Settings-only: a tap (no meaningful drag) jumps to the tapped position.
                        if tapToSet && !moved {
                            let f = Double(min(max(g.location.x / w, 0), 1))
                            let target = range.lowerBound + f * span
                            if let step { snap(target, to: step) } else { value = target }
                        }
                        editing = false
                        onEditingChanged?(false)
                    }
            )
            .onChange(of: touching) { _, down in
                // A cancelled drag: no onEnded came, so close the edit here.
                if !down && editing {
                    editing = false
                    onEditingChanged?(false)
                }
            }
        }
        .frame(height: 28)
    }

    /// Writes `v` rounded to the nearest detent, ticking only when that crosses into a new one.
    private func snap(_ v: Double, to step: Double) {
        let snapped = min(range.upperBound,
                          max(range.lowerBound, range.lowerBound + ((v - range.lowerBound) / step).rounded() * step))
        guard snapped != value else { return }
        value = snapped
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

// MARK: - PaletteSwitch (the app's own switch)

/// Where a sideways drag across the switch leaves it. Pure, so the rule is unit-tested.
enum SwitchDrag {
    /// A shorter drag is a tap's wobble.
    static let minimum: CGFloat = 12

    /// On for a drag toward the on side, off for one away from it, nil for a drag that isn't
    /// clearly sideways: a scroll that began on the switch must not flip it.
    static func target(_ translation: CGSize, rightToLeft: Bool = false) -> Bool? {
        let dx = translation.width, dy = translation.height
        guard abs(dx) >= minimum, abs(dx) > 2 * abs(dy) else { return nil }
        return (dx > 0) != rightToLeft
    }
}

/// The system switch's own footprint, so no row changes height and the switch sits where it did:
/// 63 × 28 with a 37 × 24 pill knob from iOS 26 (measured off an iOS 26.5 simulator screenshot),
/// 51 × 31 with a round one before.
private struct SwitchMetrics {
    let width: CGFloat
    let height: CGFloat
    let knobWidth: CGFloat
    /// How far the system's switch sits past a list row's trailing edge. Matching it keeps each
    /// row's words wrapping where they did.
    let rowOutset: CGFloat
    /// The gap between the knob and the track's edge.
    let inset: CGFloat = 2

    static var current: SwitchMetrics {
        if #available(iOS 26, *) { return SwitchMetrics(width: 63, height: 28, knobWidth: 37, rowOutset: 2) }
        return SwitchMetrics(width: 51, height: 31, knobWidth: 27, rowOutset: 0)
    }
}

/// Every switch in the app. The system's knob is plain white (255 beside the palette's cream at
/// 228), the brightest thing on a 2am Settings list, and SwiftUI has no setting for it, so the app
/// draws its own, as it does its fader (`VolumeBar`). On: the knob in the mode's text colour on a
/// `controlTint` track (copper in Sleep, the accent in Focus). Off: a dim knob on a dim track, so
/// the two states differ by place, by track and by how bright the knob is. Disabled: dimmer still.
/// The system switch's size, place and tap; a sideways drag sets it too (`SwitchDrag`).
///
/// VoiceOver, Voice Control and XCUITest get a standard switch (`accessibilityRepresentation`), so
/// a caller's label, hint and value modifiers apply as they did to the system's.
struct PaletteSwitchStyle: ToggleStyle {
    let pal: Palette
    /// False for a switch with no words beside it (the mixer's rows): only the switch, hugging it.
    /// A custom style can't see `labelsHidden()`.
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        PaletteSwitch(configuration: configuration, pal: pal, showsLabel: showsLabel)
    }
}

extension ToggleStyle where Self == PaletteSwitchStyle {
    /// The app's own switch (`PaletteSwitchStyle`).
    static func palette(_ pal: Palette, showsLabel: Bool = true) -> PaletteSwitchStyle {
        PaletteSwitchStyle(pal: pal, showsLabel: showsLabel)
    }
}

private struct PaletteSwitch: View {
    let configuration: ToggleStyleConfiguration
    let pal: Palette
    let showsLabel: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    /// The least height a thumb gets, whatever the switch's own.
    private static let touchHeight: CGFloat = 44

    var body: some View {
        Group {
            if showsLabel {
                // The system's row: words leading, the switch trailing, centred on them.
                HStack(spacing: UI.sm) {
                    configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                    control.padding(.trailing, -SwitchMetrics.current.rowOutset)
                }
            } else {
                control
            }
        }
        // A real switch for assistive tech, bound to the same value. Its style is named so it
        // doesn't pick this one up from the environment and recurse.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }

    private var control: some View {
        let m = SwitchMetrics.current
        let on = configuration.isOn
        // Reach past the drawn switch to a full 44 pt of height without growing the row: the
        // padding widens the touch shape, the matching negative padding gives the layout back.
        let reach = max(0, (Self.touchHeight - m.height) / 2)
        return ZStack {
            // The track: carved like the fader's channel, a darker hairline along its top edge.
            Capsule()
                .fill(on ? pal.controlTint : pal.text.opacity(0.16))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.black.opacity(0.3), .black.opacity(0)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1))
            // The knob: top-lit like the fader's thumb, never brighter than the mode's text.
            let knob = on ? pal.text : pal.dim
            Capsule()
                .fill(LinearGradient(colors: [knob, knob.opacity(0.86)], startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().strokeBorder(.black.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                .frame(width: m.knobWidth, height: m.height - 2 * m.inset)
                .frame(maxWidth: .infinity, alignment: on ? .trailing : .leading)
                .padding(m.inset)
        }
        .frame(width: m.width, height: m.height)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.82),
                   value: on)
        .padding(.vertical, reach)
        .contentShape(Rectangle())
        .onTapGesture { set(!on) }
        // Simultaneous, so a scroll that starts on the switch still scrolls the list.
        .simultaneousGesture(
            DragGesture(minimumDistance: SwitchDrag.minimum)
                .onEnded { drag in
                    if let target = SwitchDrag.target(drag.translation,
                                                      rightToLeft: layoutDirection == .rightToLeft),
                       target != on {
                        set(target)
                    }
                })
        .padding(.vertical, -reach)
    }

    /// One write per touch (the mixer's bindings toggle whatever they're handed), with the light
    /// tap the system switch gives.
    private func set(_ on: Bool) {
        guard isEnabled else { return }
        configuration.isOn = on
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

/// Segmented chip selector (noise type, binaural preset). The selected chip used to be a solid
/// full-saturation accent fill — literally the brightest surface on the 2am screen. Inverted to an
/// *ember*: a dim accent-tint fill, accent text, and a top-lit gradient hairline — lit from within,
/// dimmer than before yet unmistakably more crafted. Selection slides on a spring (a
/// matchedGeometryEffect pill), honors Reduce Motion, and gives the same selection tick the timer
/// chips already fire.
struct ChipRow: View {
    let options: [String]
    let labels: [String: String]?
    @Binding var selection: String
    let palette: Palette
    /// The Tonight sheet's chips are 15 pt (`Font.app(.subheadline)`); the mixer drawer's keep
    /// today's caption size.
    var font: Font = .system(.caption, design: .rounded).bold()
    /// Whether the picked chip wears the ember. Amber means on: a row that's off shows its pick in
    /// cream on the faint capsule instead (the Tonight sheet keeps an off row's choices open).
    var selectionLit = true
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UI.sm) {
                ForEach(options, id: \.self) { key in
                    let isSel = selection == key
                    Button(action: {
                        if reduceMotion { selection = key }
                        else { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { selection = key } }
                        UISelectionFeedbackGenerator().selectionChanged()
                    }) {
                        Text((labels?[key] ?? key).capitalized)
                            .font(font)
                            .padding(.horizontal, UI.lg).padding(.vertical, 10)
                            // Selected label is bright cream (legible over its own dim tint —
                            // accent-on-accent tint fell below AA); the lit gradient border + tint
                            // carry the ember look, the text just has to be readable at 2am.
                            .foregroundColor(isSel ? palette.text : palette.dim)
                            .background {
                                if isSel {
                                    EmberCapsule(pal: palette, lit: selectionLit)
                                        .matchedGeometryEffect(id: "chippill", in: pill)
                                } else {
                                    EmberCapsule(pal: palette, lit: false)
                                }
                            }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(Text((labels?[key] ?? key)))
                    .accessibilityAddTraits(isSel ? .isSelected : [])
                }
            }
            .padding(.leading, UI.xs)
            // Room past the last chip, so it can scroll fully clear of the fade below.
            .padding(.trailing, Self.fade)
        }
        // Chips that run off the edge fade out instead of being cut mid-word ("Gree"), which
        // also says the row scrolls.
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fade)
            }
        }
    }

    private static let fade: CGFloat = 28
}

/// The *ember* capsule: a dim accent tint with a top-lit accent hairline, lit from within. ChipRow's
/// selected chip and EmberButtonStyle share it; `lit: false` is the faint neutral capsule beside it.
struct EmberCapsule: View {
    let pal: Palette
    var lit = true

    var body: some View {
        if lit {
            Capsule().fill(pal.accent.opacity(0.18))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [pal.accent.opacity(0.7), pal.accent.opacity(0.15)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1))
        } else {
            Capsule().fill(pal.text.opacity(0.08))
        }
    }
}

/// The night surfaces' button: an ember capsule (see `EmberCapsule`) with a cream label, the same
/// treatment ChipRow uses for selection. A solid full-saturation accent
/// slab is the brightest thing on a 2am screen; this reads as the primary action without the
/// glare. `quiet` is the secondary companion: a faint neutral capsule with a dim label.
struct EmberButtonStyle: ButtonStyle {
    let pal: Palette
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundColor(quiet ? pal.dim : pal.text)
            .padding(.horizontal, UI.lg)
            .frame(minHeight: 44)
            .background { EmberCapsule(pal: pal, lit: !quiet) }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Bar titles

/// A navigation bar's title, drawn by the app in the mode's text colour. The system draws its own
/// in plain white: 255 beside the palette's cream at 228, the brightest words on a night page
/// (the 2026-11-29 critique measured them).
private struct BarTitleText: View {
    let title: String
    let pal: Palette
    var large = false

    var body: some View {
        Text(title)
            .font(large ? .largeTitle.bold() : .headline)
            .foregroundStyle(pal.text)
            .lineLimit(1)
            .frame(maxWidth: large ? .infinity : nil, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            // The bar doesn't grow with the text size, so the title stops where it still fits.
            .dynamicTypeSize(...(large ? DynamicTypeSize.accessibility1 : DynamicTypeSize.xxxLarge))
    }
}

extension View {
    /// The inline title of a pushed page or a sheet, in the mode's text colour. It sets the
    /// page's `navigationTitle` as well: VoiceOver and the back button read that, and the bar's
    /// title slot (`.title`, which is `.principal` before iOS 26) draws over it.
    func barTitle(_ title: String, pal: Palette) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .title) { BarTitleText(title: title, pal: pal) }
            }
    }

    /// A tab root's large title ("Podcasts", "Settings") in the mode's text colour (`LargeBarTitle`).
    func largeBarTitle(_ title: String, pal: Palette) -> some View {
        modifier(LargeBarTitle(title: title, pal: pal))
    }
}

/// The large title of a tab root, in the mode's text colour, from iOS 26. The system's is plain
/// white. The app's own words go in the bar's two slots: the large-title slot while the title sits
/// out of line, and the title slot once it has collapsed into the bar. Earlier systems have no
/// large-title slot and keep their white title.
///
/// The title slot's view shows the whole time (it is the bar's title view), so it stays clear
/// until the large title is under the bar. The cue is the scroll view itself: while the large
/// title collapses, the top inset shrinks in step with the offset, and the offset passes the
/// inset only once the collapse is done (seen on an iOS 26.5 simulator, 2026-12-01).
///
/// It stays on `.large` (`.inlineLarge` with a custom large title is reported to lose the
/// collapsed title on iOS 26.5) and keeps `navigationTitle`, which the slot needs and which
/// VoiceOver and the tab's back button read.
private struct LargeBarTitle: ViewModifier {
    let title: String
    let pal: Palette
    /// The large title has scrolled under the bar.
    @State private var collapsed = false

    /// What the system's large-title area is taller by than a line of large-title text. Without
    /// it the title and the whole page under it sat 11.5 pt higher than they did.
    private static let topRoom: CGFloat = 11.5

    func body(content: Content) -> some View {
        let page = content.navigationTitle(title).navigationBarTitleDisplayMode(.large)
        if #available(iOS 26, *) {
            page
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > 1
                } action: { _, isCollapsed in
                    collapsed = isCollapsed
                }
                .toolbar {
                    ToolbarItem(placement: .largeTitle) {
                        BarTitleText(title: title, pal: pal, large: true)
                            .padding(.top, Self.topRoom)
                    }
                    ToolbarItem(placement: .title) {
                        BarTitleText(title: title, pal: pal)
                            .opacity(collapsed ? 1 : 0)
                            .animation(.easeOut(duration: 0.18), value: collapsed)
                            // One title for VoiceOver at a time: the large one until it collapses.
                            .accessibilityHidden(!collapsed)
                    }
                }
        } else {
            page
        }
    }
}

// MARK: - Sheet close

/// How every sheet closes, besides a swipe down: an xmark at the top right in a faint disc, dim,
/// never a word in the accent. The 2026-11-07 critique found four ways (swipe only, Cancel on the
/// left, Done on the right, Close). It means close and nothing more, which suits every sheet: the
/// timer sheet's picked length is kept only by its commit, and a "Done" there would have promised
/// otherwise. Breathing's full-screen covers already closed with an xmark at the top right.
struct SheetCloseButton: View {
    let pal: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .foregroundColor(pal.dim)
                .padding(UI.sm)
                .background(Circle().fill(pal.text.opacity(0.08)))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel("Close")
    }
}

/// The same close in a sheet with a navigation bar. The bare glyph: iOS 26 draws its own glass disc
/// around a bar button, and the disc above would sit inside it. At the top right, like the rest;
/// only a sheet whose commit sits in the bar (Import Shows) puts it at the top left, the
/// cancellation side, so the two don't share a corner.
struct SheetCloseToolbarItem: ToolbarContent {
    let pal: Palette
    var placement: ToolbarItemPlacement = .topBarTrailing
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            Button(action: action) {
                Image(systemName: "xmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(pal.dim)
            }
            .accessibilityLabel("Close")
        }
    }
}
