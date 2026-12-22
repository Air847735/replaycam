import AVKit
import SwiftUI

/// Shows an `AVPlayer` with no system playback controls (the app draws its own).
/// The video is letterboxed, never cropped.
struct PlainVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = false
        vc.videoGravity = .resizeAspect
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
}
