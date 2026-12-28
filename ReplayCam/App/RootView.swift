import SwiftUI

struct RootView: View {
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppSettings.appearance

    var body: some View {
        HomeView().background(WindowStyle(style: appearance.interfaceStyle))
    }
}

/// Makes the window light or dark, whatever the phone is set to.
///
/// The whole window, so that what the system shows in it follows too: alerts, menus, the
/// share sheet, the pickers.
private struct WindowStyle: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> StyleView { StyleView() }
    func updateUIView(_ view: StyleView, context: Context) { view.style = style }

    final class StyleView: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { apply() } }

        override func didMoveToWindow() { super.didMoveToWindow(); apply() }

        private func apply() { window?.overrideUserInterfaceStyle = style }
    }
}
