import AVFoundation
import SwiftUI

/// The still picture that stands for a clip in lists: taken from the start of the video
/// once, then remembered while the app runs.
nonisolated enum ClipPictures {
    /// Longest side, in pixels.
    private static let size: CGFloat = 400
    private static let made: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    /// The picture if it has been made before.
    static func ready(for url: URL) -> UIImage? {
        made.object(forKey: url as NSURL)
    }

    /// The picture, made now if necessary (off the main thread). Nil if the file cannot be read.
    static func picture(for url: URL) async -> UIImage? {
        if let ready = ready(for: url) { return ready }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size, height: size)
        guard let frame = try? await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)) else { return nil }
        let picture = UIImage(cgImage: frame.image)
        made.setObject(picture, forKey: url as NSURL)
        return picture
    }
}

/// A clip's picture on black, whole (`.fit`) or filling the space it is given (`.fill`).
struct ClipPicture: View {
    let clip: SavedClip
    let contentMode: ContentMode
    @State private var picture: UIImage?
    @State private var isUnreadable = false

    init(clip: SavedClip, contentMode: ContentMode) {
        self.clip = clip
        self.contentMode = contentMode
        _picture = State(initialValue: ClipPictures.ready(for: clip.url))
    }

    var body: some View {
        Color.black
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: contentMode)
                } else if isUnreadable {
                    Image(systemName: "film").foregroundStyle(.white.opacity(0.4))
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: clip.id) {
                guard picture == nil else { return }
                picture = await ClipPictures.picture(for: clip.url)
                isUnreadable = picture == nil && !Task.isCancelled
            }
    }
}
