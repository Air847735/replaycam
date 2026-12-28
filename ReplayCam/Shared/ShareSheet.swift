import SwiftUI
import UIKit

/// The system share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var applicationActivities: [UIActivity]? = nil
    var excludedActivityTypes: [UIActivity.ActivityType]? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items,
                                          applicationActivities: applicationActivities)
        vc.excludedActivityTypes = excludedActivityTypes
        return vc
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

extension ShareSheet {
    /// Share sheet for clips. The system's action for saving them is replaced by one of our
    /// own, which says when they are in the album and asks what to do if they are not.
    /// For a single clip there is no "Copy".
    static func videos(_ urls: [URL]) -> ShareSheet {
        ShareSheet(items: urls,
                   applicationActivities: [SaveVideosActivity(urls)],
                   excludedActivityTypes: urls.count == 1 ? [.copyToPasteboard, .saveToCameraRoll] : [.saveToCameraRoll])
    }
}

// MARK: - "儲存影片" action

private final class SaveVideosActivity: UIActivity {
    private let videos: [URL]

    init(_ videos: [URL]) { self.videos = videos }

    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? {
        UIActivity.ActivityType("com.replaycam.saveVideo")
    }
    override var activityTitle: String? { videos.count == 1 ? "儲存影片" : "儲存 \(videos.count) 支影片" }
    override var activityImage: UIImage? { UIImage(systemName: "square.and.arrow.down") }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }

    override func perform() {
        // Closes the share sheet. Saving goes on without it.
        activityDidFinish(true)
        let forAlbum = VideosForAlbum(videos)
        Task {
            guard await Saving.run("影片沒有存到相簿", work: { try await forAlbum.save() }) else { return }
            await SavedNotice.show(forAlbum.savedText)
        }
    }
}
