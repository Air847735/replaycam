import SwiftUI

/// The design in one place: colours, type and sizes. Screens refer to these instead
/// of repeating the numbers.
///
/// Two kinds of screen:
/// - Pages (home, library, settings) are bright, so they can be read in a sports hall
///   or outdoors, and follow the phone's light/dark setting.
/// - Screens with video on them (capture, player, analysis) are always black.
///
/// Two colours always mean the same thing on every time strip: the **white line** is
/// the moment on the big picture, **`accent`** is the stretch that will be saved.
enum Theme {

    // MARK: - TISS brand colours

    static let navy  = Color(hex: 0x06264A)
    static let blue  = Color(hex: 0x0A57A4)
    static let sky   = Color(hex: 0x74CCF2)
    static let green = Color(hex: 0x00A988)

    // MARK: - Pages (follow light/dark)

    static let page     = Color(light: 0xF1F5F9, dark: 0x071526)
    static let card     = Color(light: 0xFFFFFF, dark: 0x0F2440)
    static let hairline = Color(light: 0xD9E3ED, dark: 0x1F3A5A)
    static let ink      = Color(light: 0x0B1F3A, dark: 0xF2F7FC)
    static let inkSoft  = Color(light: 0x56677C, dark: 0x9FB3C8)
    /// Links, icons and selected things.
    static let tint     = Color(light: 0x0A57A4, dark: 0x74CCF2)
    static let danger   = Color(light: 0xC22F2F, dark: 0xFF7A70)

    // MARK: - On video (always the same)

    /// The one strong colour on black: main buttons and the stretch to be saved.
    static let accent      = Color(hex: 0x1FD6A8)
    static let onAccent    = navy
    static let videoInk    = Color.white
    static let videoInkSoft = Color.white.opacity(0.68)
    /// Buttons and tracks on black.
    static let videoFill   = Color.white.opacity(0.14)
    static let live        = Color(hex: 0xFF453A)

    static let favourite   = Color(hex: 0xFFC53D)

    // MARK: - The skeleton

    /// The runner's own left and right, everywhere the skeleton or its angles are
    /// shown — on screen and in exported videos, which are drawn in the background.
    nonisolated static let leftSide  = Color(hex: 0x33CCFF)
    nonisolated static let rightSide = Color(hex: 0xFF801A)
    nonisolated static let midline   = Color(hex: 0xFFCC00)

    // MARK: - Sizes

    static let cardRadius: CGFloat   = 20
    static let buttonRadius: CGFloat = 16
    static let thumbRadius: CGFloat  = 10
    static let pageMargin: CGFloat   = 20
    /// Nothing that can be tapped is smaller than this.
    static let touchSize: CGFloat    = 44

    /// How controls come and go, and how one mode of a screen turns into another.
    static let modeChange = Animation.easeInOut(duration: 0.25)
}

extension Font {
    /// Figures that stand for time — the app's own voice: narrow, bold, like a
    /// scoreboard. Digits keep the same width, so a running time does not wobble.
    static func timeFigures(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed).monospacedDigit()
    }
}

extension View {
    /// A card on a page.
    func pageCard(cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        self
            .background(Theme.card, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

nonisolated extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// A colour with one value for light and one for dark appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

nonisolated private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - The old look (screens that have not been redone yet)

extension Theme {
    static let brandTop    = Color(red: 0.04, green: 0.16, blue: 0.30)
    static let brandBottom = Color(red: 0.02, green: 0.22, blue: 0.22)
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [brandTop, brandBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let patternOpacity: Double = 0.13
    static let cardPatternOpacity: Double = 0.12
    static let navigationBar = brandTop
    static var captureGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.1, green: 0.45, blue: 0.8), Color(red: 0.05, green: 0.6, blue: 0.5)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var poseGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.4, green: 0.15, blue: 0.7), Color(red: 0.2, green: 0.1, blue: 0.5)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var posePanelGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.06, green: 0.04, blue: 0.14), Color(red: 0.04, green: 0.08, blue: 0.18)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let glassFill   = Color.white.opacity(0.08)
    static let glassStroke = Color.white.opacity(0.12)
    static let glassCornerRadius: CGFloat = 18
    static let rowFill       = Color.white.opacity(0.08)
    static let rowFillSubtle = Color.white.opacity(0.05)
    static let rowSeparator  = Color.white.opacity(0.15)
}

extension View {
    func glassSurface(cornerRadius: CGFloat = Theme.glassCornerRadius) -> some View {
        self
            .background(Theme.glassFill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.glassStroke, lineWidth: 1))
    }
}
