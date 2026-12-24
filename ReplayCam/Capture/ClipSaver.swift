import Foundation
import os

/// Saves buffered frames as a clip in the library. The camera hands over the
/// frames; everything about turning them into a file in the library is here.
nonisolated enum ClipSaver {
    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "camera")

    /// Writes `frames` to a video file and moves it into the clip library.
    /// Returns where the clip ended up. If anything fails, no file is left behind.
    static func writeClip(frames: [TimestampedFrame], fps: Int32, intrinsics: Data?) async throws -> URL {
        let tempURL = try await VideoExporter.export(frames: frames, fps: fps, intrinsics: intrinsics)
        do {
            return try ClipStore.moveIntoLibrary(tempURL, name: tempURL.deletingPathExtension().lastPathComponent)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    /// Saves in the background, then reports on the main thread: `nil` when the
    /// clip is in the library, otherwise why it failed. The library is refreshed
    /// before `completion` runs.
    @MainActor
    static func save(frames: [TimestampedFrame], fps: Int32, intrinsics: Data?,
                     completion: @escaping @MainActor (_ failure: String?) -> Void) {
        // Ask iOS for extra time so a save in progress can finish if the user
        // leaves the app or locks the screen.
        let backgroundTime = BackgroundTime(name: "ReplayCam.save")

        Task.detached(priority: .userInitiated) {
            let failure: String?
            do {
                _ = try await writeClip(frames: frames, fps: fps, intrinsics: intrinsics)
                failure = nil
            } catch {
                log.error("save failed: \(error.localizedDescription)")
                failure = error.localizedDescription
            }
            await MainActor.run {
                if failure == nil { ClipStore.shared.refresh() }
                completion(failure)
                backgroundTime.end()
            }
        }
    }
}
