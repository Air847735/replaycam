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
    /// Share sheet for a single video: no "Copy", and the system "Save Video"
    /// action is replaced by one titled in Chinese ("儲存影片").
    static func video(_ url: URL) -> ShareSheet {
        ShareSheet(items: [url],
                   applicationActivities: [SaveVideoActivity()],
                   excludedActivityTypes: [.copyToPasteboard, .saveToCameraRoll])
    }
}

// MARK: - "儲存影片" action

private final class SaveVideoActivity: UIActivity {
    private var url: URL?

    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? {
        UIActivity.ActivityType("com.replaycam.saveVideo")
    }
    override var activityTitle: String? { "儲存影片" }
    override var activityImage: UIImage? { UIImage(systemName: "square.and.arrow.down") }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        activityItems.contains { $0 is URL }
    }

    override func prepare(withActivityItems activityItems: [Any]) {
        url = activityItems.compactMap { $0 as? URL }.first
    }

    override func perform() {
        guard let url else { activityDidFinish(false); return }
        UISaveVideoAtPathToSavedPhotosAlbum(url.path, self, #selector(didFinish(_:error:context:)), nil)
    }

    @objc private func didFinish(_ path: String, error: Error?, context: UnsafeMutableRawPointer?) {
        activityDidFinish(error == nil)
    }
}
