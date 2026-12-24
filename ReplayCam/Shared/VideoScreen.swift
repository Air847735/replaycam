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

/// The picture of an upright video screen with the page's buttons at its upper corners,
/// or beside it where there is room (see `StageCorners`).
///
/// It begins below the notch or the island: just there is the head of somebody who fills
/// the picture. Once the controls are hidden, the picture has the whole screen.
struct TallStage<Picture: View, Left: View, Right: View>: View {
    let insets: EdgeInsets
    let controlsVisible: Bool
    /// Width of the picture divided by its height.
    let aspect: CGFloat
    @ViewBuilder let picture: Picture
    /// The buttons are told whether they stand one above the other, beside the picture.
    @ViewBuilder let left: (_ areBeside: Bool) -> Left
    @ViewBuilder let right: (_ areBeside: Bool) -> Right

    var body: some View {
        picture
            .overlay {
                if controlsVisible {
                    GeometryReader { geo in
                        buttons(StageCorners(stage: geo.size, aspect: aspect, buttonSize: Theme.touchSize))
                    }
                    .transition(.opacity)
                }
            }
            .padding(.top, controlsVisible ? insets.top : 0)
    }

    private func buttons(_ corners: StageCorners) -> some View {
        let layout = corners.areBeside ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        let width = corners.areBeside ? corners.black : nil
        return HStack(alignment: .top, spacing: 0) {
            layout { left(corners.areBeside) }.frame(width: width)
            Spacer(minLength: 0)
            layout { right(corners.areBeside) }.frame(width: width)
        }
        .padding(.top, StageCorners.gap)
        .padding(.horizontal, corners.areBeside ? 0 : corners.margin)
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
            DispatchQueue.main.async {
                if insets == nil { insets = found }
                // The status bar of a phone without a notch comes and goes with the controls.
                else if insets != found { withAnimation(Theme.modeChange) { insets = found } }
            }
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
