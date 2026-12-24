import AVFoundation
import SwiftUI

/// The frame of every screen with video on it: black up to the edges of the display, the
/// content laid out over all of it, and nothing but the picture while the controls are hidden.
///
/// `content` is told whether the screen is wider than high, how large it is, and how much
/// room to leave for the notch and the home indicator.
struct VideoScreen<Content: View>: View {
    let controlsVisible: Bool
    @ViewBuilder let content: (_ isWide: Bool, _ size: CGSize, _ insets: EdgeInsets) -> Content

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let size = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                              height: geo.size.height + insets.top + insets.bottom)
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
