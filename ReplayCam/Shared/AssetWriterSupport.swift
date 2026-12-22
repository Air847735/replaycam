import AVFoundation

// Helpers shared by everything that writes a video file with AVAssetWriter
// (clip export in Capture, skeleton export in Pose).

/// Resumes a continuation exactly once, from whichever thread gets there first.
nonisolated final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }

    var isDone: Bool { lock.withLock { continuation == nil } }

    func succeed() { take()?.resume() }
    func fail(_ error: Error) { take()?.resume(throwing: error) }

    private func take() -> CheckedContinuation<Void, Error>? {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }
    }
}

nonisolated enum AssetWriterWatchdog {
    /// Safety net for a writer failure that happens between callbacks: without it
    /// the export would wait forever for a callback that never comes.
    static func watch(_ writer: AVAssetWriter, _ finish: ResumeOnce) {
        nonisolated(unsafe) let writer = writer
        Task.detached(priority: .utility) {
            while !finish.isDone {
                try? await Task.sleep(for: .milliseconds(250))
                if writer.status == .failed || writer.status == .cancelled {
                    finish.fail(writer.error ?? AssetWriterError.stopped)
                }
            }
        }
    }
}

nonisolated enum AssetWriterError: LocalizedError {
    /// The writer stopped without saying why.
    case stopped
    var errorDescription: String? { "影片匯出失敗" }
}
