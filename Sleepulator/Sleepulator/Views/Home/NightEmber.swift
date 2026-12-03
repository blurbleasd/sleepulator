import SwiftUI

/// Pure rules for the night ember (unit-tested).
enum NightEmberMath {
    /// Farthest the ember wanders from the ring's place, in points.
    static let driftRadius: CGFloat = 3

    /// A slow, aperiodic wander within `driftRadius`, so the one lit shape left on the screen never
    /// sits on the same pixels for long (OLED burn-in). Two primes of seconds per cycle (≈5 and
    /// ≈7 minutes): the path takes hours to repeat, and moves a few hundredths of a point a second.
    static func drift(at t: TimeInterval) -> CGSize {
        CGSize(width: driftRadius * CGFloat(sin(2 * .pi * t / 317)),
               height: driftRadius * CGFloat(sin(2 * .pi * t / 431)))
    }
}

/// The ember arc: amber clockwise from 12 o'clock to `fraction` of the dial, its leading end a
/// little brighter (the ember) with a soft dot at the tip. One drawing for the night ring on Home
/// and the ember on the veil's black screen, so the two are one object at two strengths. Draws
/// nothing at 0 (All night has no arc).
struct EmberArc: View {
    let fraction: Double
    let color: Color
    /// The arc's strength, and the ember's (its leading end and the dot).
    let arcOpacity: Double
    let emberOpacity: Double
    var size: CGFloat = NightRing.ringSize
    var line: CGFloat = NightRing.line

    /// How much of the dial the brighter leading end covers (about four minutes).
    static let emberSpan = 0.035
    static let dotSize: CGFloat = 6

    var body: some View {
        let f = max(0, min(1, fraction))
        let theta = f * 2 * .pi
        let radius = (size - line) / 2
        let style = StrokeStyle(lineWidth: line, lineCap: .round)
        ZStack {
            if f > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(f))
                    .stroke(color.opacity(arcOpacity), style: style)
                    .rotationEffect(.degrees(-90))
                Circle()
                    .trim(from: CGFloat(max(0, f - Self.emberSpan)), to: CGFloat(f))
                    .stroke(color.opacity(emberOpacity), style: style)
                    .rotationEffect(.degrees(-90))
                Circle()
                    .fill(color.opacity(emberOpacity))
                    .frame(width: Self.dotSize, height: Self.dotSize)
                    .blur(radius: 1.5)
                    .offset(x: radius * sin(theta), y: -radius * cos(theta))
            }
        }
        .frame(width: size, height: size)
    }
}

/// The night ring as the veil's glance shows it: the night still to run, as a faint ember arc in
/// the ring's own place on black, so a half-open eye can read "on, about this long left" without
/// waking the controls. ~8% amber, with a slightly brighter ember at its tip (`EmberArc`, the
/// ring's own drawing). Only over a countdown: "All night" has no time left to show. (It used to
/// stay over the Sleep screensaver too; the screensaver is now the scene alone.) Observes the timer
/// itself (like NightRing), so the 1 Hz countdown re-renders only this leaf.
struct NightEmber: View {
    @ObservedObject var sleepTimer: SleepTimerService
    let pal: Palette

    private var shown: Bool { sleepTimer.timerRemaining > 0 }

    var body: some View {
        EmberArc(fraction: NightRingMath.fraction(forMinutes: sleepTimer.timerRemaining / 60),
                 color: pal.accent, arcOpacity: 0.08, emberOpacity: 0.16)
            .offset(NightEmberMath.drift(at: Date().timeIntervalSinceReferenceDate))
            .opacity(shown ? 1 : 0)
            .animation(.easeInOut(duration: 0.9), value: shown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
