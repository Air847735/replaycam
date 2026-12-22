import SwiftUI

/// The page background used by Home, Settings and the clip library:
/// brand gradient with the tiled TISS pattern on top. Fills the whole screen.
struct BrandBackground: View {
    var body: some View {
        ZStack {
            Theme.brandGradient
            Image("tiss_pattern")
                .resizable(resizingMode: .tile)
                .opacity(Theme.patternOpacity)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Navigation bar for pages on the brand background: inline title on a
    /// solid brand-coloured bar with light text.
    func brandNavigationBar() -> some View {
        self
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Theme.navigationBar, for: .navigationBar)
    }
}
