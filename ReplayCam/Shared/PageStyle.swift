import SwiftUI

/// The looks shared by the pages without video (library, folders, settings).
extension View {
    /// One plain band with the title, so that nothing shines through it.
    func pageNavigationBar() -> some View { modifier(PageNavigationBar()) }

    /// A card on a page.
    func pageCard(cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        self
            .background(Theme.card, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

private struct PageNavigationBar: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            // Not the large title: on iOS 26 the bar's background covers it.
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.page, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            // Said outright: iOS 26 otherwise turns the title white when dark pictures pass
            // under it, whatever the background.
            .toolbarColorScheme(colorScheme, for: .navigationBar)
    }
}

/// The institute's logo, at the end of a page. Its lettering is black and part of its blue
/// is nearly as dark as a dark page, so there the whole logo is white.
struct InstituteLogo: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("tiss_logo")
            .renderingMode(colorScheme == .dark ? .template : .original)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.white)
            .frame(height: 44)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("國家運動科學中心")
    }
}
