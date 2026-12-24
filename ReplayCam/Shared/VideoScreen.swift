import AVFoundation
import SwiftUI

/// The frame of every screen with video on it: black up to the edges of the display, the
/// content laid out over all of it, and nothing but the picture while the controls are hidden.
///
/// `content` is told whether the screen is wider than high, how large it is, and how much
/// room to leave for the notch, the home indicator and the window buttons of an iPad.
struct VideoScreen<Content: View>: View {
    let controlsVisible: Bool
    @ViewBuilder let content: (_ isWide: Bool, _ size: CGSize, _ insets: EdgeInsets) -> Content

    /// Nil until the window has been asked.
    @State private var windowInsets: EdgeInsets?

    var body: some View {
        GeometryReader { geo in
            let kept = geo.safeAreaInsets
            let size = CGSize(width: geo.size.width + kept.leading + kept.trailing,
                              height: geo.size.height + kept.top + kept.bottom)
            let insets = windowInsets ?? kept
            ZStack {
                Color.black
                content(size.width > size.height, size, insets)
                if controlsVisible {
                    // The clock and the battery stay readable on a bright picture.
                    LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: insets.top)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .background(WindowInsetsReader(insets: $windowInsets).ignoresSafeArea())
        .background(.black)
        // Also makes the clock and the battery white, which iOS 17 and 18 do not do by themselves.
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
    }
}

extension View {
    /// Room round the wide layout of a video screen: the picture goes to the edges once
    /// the controls are hidden.
    func wideScreenPadding(_ insets: EdgeInsets, controlsVisible: Bool) -> some View {
        self
            .padding(.top, controlsVisible ? max(insets.top, 10) : 0)
            .padding(.bottom, controlsVisible ? max(insets.bottom, 10) : 0)
            .padding(.leading, controlsVisible ? max(insets.leading, 12) : 0)
            .padding(.trailing, controlsVisible ? max(insets.trailing, 12) : 0)
    }
}

/// Tells how much room the notch, the status bar and the home indicator take, and the
/// close, minimise and full-screen buttons of a window on an iPad (iPadOS 26).
///
/// The window is asked, not SwiftUI: a page that opens while a system picker is still
/// closing (a video has just been imported) is told "none" by SwiftUI, and the close
/// button ends up under the clock (seen on iOS 26.4).
private struct WindowInsetsReader: UIViewRepresentable {
    @Binding var insets: EdgeInsets?

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.report = { found in
            let found = EdgeInsets(top: found.top, leading: found.left, bottom: found.bottom, trailing: found.right)
            // Not in the middle of a layout pass.
            DispatchQueue.main.async { if insets != found { insets = found } }
        }
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        var report: ((UIEdgeInsets) -> Void)?

        override func didMoveToWindow() { super.didMoveToWindow(); tell() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); tell() }
        override func layoutSubviews() { super.layoutSubviews(); tell() }

        private func tell() {
            guard let window else { return }
            if #available(iOS 26, *), traitCollection.userInterfaceIdiom == .pad {
                // The safe area alone leaves out the window buttons, which would then
                // lie on the page's own button in that corner.
                report?(window.edgeInsets(for: .safeArea(cornerAdaptation: .vertical)))
            } else {
                report?(window.safeAreaInsets)
            }
        }
    }
}

/// Shows what an `AVPlayer` plays and nothing else: no system controls, no buttons that
/// iOS adds when the video is paused.
struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
