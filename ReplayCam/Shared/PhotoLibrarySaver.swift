import Photos

/// Saves a video file to the user's photo library (add-only access).
enum PhotoLibrarySaver {
    static func saveVideo(at url: URL) async throws {
        try await askForPermission()
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    /// iOS asks the user the first time. Throws if the answer is or was no.
    static func askForPermission() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.noPermission }
    }

    enum SaveError: LocalizedError {
        case noPermission
        var errorDescription: String? { "需要相簿權限才能儲存。請到「設定」裡的 ReplayCam 打開「照片」。" }
    }
}
