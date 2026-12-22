import Photos

/// Saves a video file to the user's photo library (asks for add-only access).
enum PhotoLibrarySaver {
    static func saveVideo(at url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SaveError.noPermission
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    enum SaveError: LocalizedError {
        case noPermission
        var errorDescription: String? { "需要相簿權限才能儲存" }
    }
}
