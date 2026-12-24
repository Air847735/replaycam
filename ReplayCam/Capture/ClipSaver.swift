import Foundation

/// Turns buffered frames into a clip in the library.
nonisolated enum ClipSaver {
    /// Writes `frames` to a video file and moves it into the clip library.
    /// Returns where the clip ended up. If anything fails, no file is left behind.
    @concurrent
    static func writeClip(frames: [TimestampedFrame], fps: Int32, intrinsics: Data?) async throws -> URL {
        let tempURL = try await VideoExporter.export(frames: frames, fps: fps, intrinsics: intrinsics)
        do {
            return try ClipStore.moveIntoLibrary(tempURL, name: tempURL.deletingPathExtension().lastPathComponent)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }
}
