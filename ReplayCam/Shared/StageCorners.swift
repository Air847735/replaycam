import CoreGraphics

/// Where the round buttons of an upright video screen go. No UI.
///
/// A picture narrower than the screen leaves black on both sides. Where that is wide
/// enough for a button, the buttons go there, one above the other, and nothing lies on
/// the picture. Otherwise they go onto its upper corners, side by side — never half on,
/// half off.
nonisolated struct StageCorners: Equatable {
    /// Least room between a button and the edge of the picture or of the screen.
    static let gap: CGFloat = 8

    /// Width of the black on either side of the picture.
    let black: CGFloat
    let areBeside: Bool
    /// From the edge of the screen to the buttons that lie on the picture.
    let margin: CGFloat

    /// `aspect`: width of the picture divided by its height.
    init(stage: CGSize, aspect: CGFloat, buttonSize: CGFloat) {
        black = max(0, (stage.width - stage.height * aspect) / 2)
        areBeside = black >= buttonSize + 2 * Self.gap
        margin = max(2 * Self.gap, black + Self.gap)
    }
}

nonisolated extension CGSize {
    /// Width divided by height; for nothing at all that of an upright video.
    var aspect: CGFloat { width > 0 && height > 0 ? width / height : 9.0 / 16 }
}
