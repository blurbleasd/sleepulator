import CoreGraphics

/// How much the ring and orb shrink, and how far they lift, to sit whole above the half-height
/// Tonight sheet (docs/designs/TONIGHT-ROWS-AND-SHEET.md, "The Tonight sheet"). Today's half
/// sheets cover the lower third of the orb. Pure, so the tests pin it.
nonisolated enum TonightHeroFit {
    struct Fit: Equatable {
        var scale: CGFloat
        var dy: CGFloat
        static let identity = Fit(scale: 1, dy: 0)
    }

    /// Clear space kept above the hero and between it and the sheet.
    static let gap: CGFloat = 12
    /// The half-height sheet's hero: small enough to leave sky around it, big enough that the orb
    /// is still an easy tap.
    static let preferredScale: CGFloat = 0.72
    /// Never smaller: below this the orb stops being a fair target.
    static let minScale: CGFloat = 0.45

    /// `hero` is the ring's frame at rest, `top` the lowest point of what sits above it (the
    /// corner button), `sheetTop` the sheet's top edge, all in one coordinate space. A sheet that
    /// leaves room for the hero leaves it where it is. One too tall to hold it even at `minScale`
    /// (the full-height sheet) covers it, and it isn't moved either: squeezed, it would land in
    /// the status bar.
    static func fit(hero: CGRect, top: CGFloat, sheetTop: CGFloat?) -> Fit {
        guard let sheetTop, hero.height > 0, sheetTop.isFinite else { return .identity }
        if hero.maxY <= sheetTop - gap { return .identity }
        let room = max(0, sheetTop - top - 2 * gap)
        guard room >= hero.height * minScale else { return .identity }
        let scale = min(preferredScale, max(minScale, room / hero.height))
        let half = hero.height * scale / 2
        // Centred in the room, and never above the gap under the corner button.
        let mid = max(top + gap + half, (top + sheetTop) / 2)
        return Fit(scale: scale, dy: mid - hero.midY)
    }
}
