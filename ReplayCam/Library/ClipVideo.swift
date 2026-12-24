import SwiftUI

/// The picture of a clip that is being played: shown whole, with the same rounded corners
/// as on the capture screen. `overlay` is laid exactly over the video.
struct ClipVideo<Overlay: View>: View {
    @ObservedObject var playback: ClipPlayer
    @ViewBuilder var overlay: () -> Overlay

    var body: some View {
        ZStack {
            Color.clear
            if playback.isUnreadable {
                VStack(spacing: 12) {
                    Image(systemName: "film").font(.system(size: 40))
                    Text("這支影片無法播放").font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(Theme.videoInkSoft)
            } else if let size = playback.videoSize ?? still?.size {
                ZStack {
                    // Until the first picture of the video is there: the one from the library.
                    if let still { Image(uiImage: still).resizable() }
                    VideoLayer(player: playback.player)
                    overlay()
                }
                .aspectRatio(size, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var still: UIImage? { ClipPictures.ready(for: playback.url) }
}

extension ClipVideo where Overlay == EmptyView {
    init(playback: ClipPlayer) {
        self.init(playback: playback) { EmptyView() }
    }
}
