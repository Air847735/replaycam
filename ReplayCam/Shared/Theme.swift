import SwiftUI

/// Design constants shared by every screen: brand colours, gradients and the
/// "glass" surfaces. Screens refer to these instead of repeating the numbers.
enum Theme {

    // MARK: - Brand background

    static let brandTop    = Color(red: 0.04, green: 0.16, blue: 0.30)
    static let brandBottom = Color(red: 0.02, green: 0.22, blue: 0.22)

    static var brandGradient: LinearGradient {
        LinearGradient(colors: [brandTop, brandBottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Opacity of the tiled TISS pattern on page backgrounds.
    static let patternOpacity: Double = 0.13
    /// Opacity of the tiled TISS pattern on the large feature cards.
    static let cardPatternOpacity: Double = 0.12

    /// Navigation bar background (the top colour of the brand gradient).
    static let navigationBar = brandTop

    // MARK: - Feature cards

    static var captureGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.1, green: 0.45, blue: 0.8),
                                Color(red: 0.05, green: 0.6, blue: 0.5)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var poseGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.4, green: 0.15, blue: 0.7),
                                Color(red: 0.2, green: 0.1, blue: 0.5)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Dark panel behind the angle cards and charts on the pose result screen.
    static var posePanelGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.06, green: 0.04, blue: 0.14),
                                Color(red: 0.04, green: 0.08, blue: 0.18)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - Glass surfaces

    static let glassFill   = Color.white.opacity(0.08)
    static let glassStroke = Color.white.opacity(0.12)
    static let glassCornerRadius: CGFloat = 18

    // MARK: - List rows on the brand background

    static let rowFill       = Color.white.opacity(0.08)
    static let rowFillSubtle = Color.white.opacity(0.05)
    static let rowSeparator  = Color.white.opacity(0.15)
}

extension View {
    /// The translucent "glass" surface: faint white fill with a hairline border.
    func glassSurface(cornerRadius: CGFloat = Theme.glassCornerRadius) -> some View {
        self
            .background(Theme.glassFill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.glassStroke, lineWidth: 1))
    }
}
