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

/// Clips on their way into the photo library, one or several.
///
/// Tried again (see `Saving`), it goes on with the ones that are missing, so that none of
/// them is in the album twice.
@MainActor
final class VideosForAlbum {
    private let count: Int
    private var missing: [URL]

    init(_ videos: [URL]) {
        count = videos.count
        missing = videos
    }

    /// One that cannot be saved does not keep the others from it.
    func save(one: (URL) async throws -> Void = { try await PhotoLibrarySaver.saveVideo(at: $0) }) async throws {
        var problem: Error?
        for video in missing {
            do {
                try await one(video)
                missing.removeAll { $0 == video }
            } catch PhotoLibrarySaver.SaveError.noPermission {
                throw PhotoLibrarySaver.SaveError.noPermission
            } catch {
                problem = error
            }
        }
        guard let problem else { return }
        if missing.count == count { throw problem }
        throw SomeMissing(count: missing.count, of: count, reason: problem.localizedDescription)
    }

    /// What the user reads when all of them are there.
    var savedText: String { count == 1 ? "已存到相簿" : "已把 \(count) 支影片存到相簿" }

    private struct SomeMissing: LocalizedError {
        let count: Int, of: Int
        let reason: String
        var errorDescription: String? { "\(of) 支裡還有 \(count) 支沒有存到。\(reason)" }
    }
}
