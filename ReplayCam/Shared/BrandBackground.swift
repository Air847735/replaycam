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
