import AVFoundation
import Foundation

/// Brings a video from outside the app (Photos, Files) into the clip library, so
/// it can be played and analysed like a clip recorded here. No UI in this file.
///
/// The video is copied exactly as it is — nothing is re-encoded — and named
/// `import_<Unix seconds>.<extension>`. That name is the only thing marking a clip
/// as imported; nothing else is stored. The original is never changed or removed.
nonisolated enum ClipImporter {

    /// The longest video that can be imported, in seconds.
    static let maxDurationSeconds: Double = 60

    /// File names of imported clips start with this.
    static let filePrefix = "import_"

    static func isImportedFileName(_ name: String) -> Bool { name.hasPrefix(filePrefix) }

    enum ImportError: LocalizedError, Equatable {
        /// Not a video, no picture track, or the system cannot play it.
        case unreadable
        case tooLong(seconds: Int)
        /// Photos could not hand the video over (for example an iCloud download failed).
        case photoLibraryFailed
        case copyFailed(reason: String)

        var errorDescription: String? {
            switch self {
            case .unreadable:
                return "這個影片格式無法讀取"
            case .tooLong(let seconds):
                return "影片長度 \(seconds) 秒，超過 \(Int(ClipImporter.maxDurationSeconds)) 秒的上限。請先在相簿把影片剪短再匯入。"
            case .photoLibraryFailed:
                return "無法從相簿取得這支影片，請確認網路後再試一次"
            case .copyFailed(let reason):
                return "無法複製影片（\(reason)）"
            }
        }
    }

    // MARK: - Import

    /// Checks the video at `source` and copies it into the library.
    ///
    /// The copy's creation date is set to `now`, so the clip is listed under today
    /// whenever the video was actually shot. Throws `ImportError`; when it throws,
    /// nothing has been added to `directory`.
    ///
    /// The video is first copied to a holding place outside the library, and only
    /// moved in — in one step — once the copy is complete. Copying from a USB drive
    /// or a network share takes time; if the app is closed in the middle of it, the
    /// library must not be left with half a video that shows as a broken clip.
    ///
    /// `copy` is only passed by the tests, to look at the library half-way through
    /// a copy and to make a copy fail.
    static func importVideo(from source: URL,
                            into directory: URL = ClipStore.clipsDirectory,
                            now: Date = Date(),
                            copy: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }
    ) async throws -> SavedClip {
        let seconds = try await playableSeconds(of: source)
        // Whole seconds, rounded the way Photos shows a video's length: a clip
        // trimmed there to "1:00" is accepted even if it runs a few frames over.
        let length = Int(seconds.rounded())
        guard length <= Int(maxDurationSeconds) else { throw ImportError.tooLong(seconds: length) }

        let fm = FileManager.default
        let fileExtension = source.pathExtension.lowercased()
        let staged = stagingDirectory.appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
        do {
            // One import runs at a time (the page is blocked while it does), so
            // anything in the holding place was left by an import that was cut short.
            try? fm.removeItem(at: stagingDirectory)
            try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)

            try copy(source, staged)
            try fm.setAttributes([.creationDate: now, .modificationDate: now], ofItemAtPath: staged.path)
            let destination = try moveIntoLibrary(staged, directory: directory, fileExtension: fileExtension, now: now)
            return SavedClip(url: destination, date: now)
        } catch {
            try? fm.removeItem(at: staged)
            throw ImportError.copyFailed(reason: error.localizedDescription)
        }
    }

    /// Where a video is copied to before it is moved into the library. It is in the
    /// app's temporary folder, on the same disk as the library, so the move is a
    /// rename and cannot be caught half-done.
    static var stagingDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ImportInProgress", isDirectory: true)
    }

    /// Moves the finished copy into the library as `import_<Unix seconds>.<ext>`; if
    /// that name is taken, as `…_2`, `…_3`, and so on. The move itself finds out
    /// whether a name is free, so two imports can never end up with the same one,
    /// and a file that is already there is never touched.
    private static func moveIntoLibrary(_ staged: URL, directory: URL, fileExtension: String, now: Date) throws -> URL {
        let base = "\(filePrefix)\(Int(now.timeIntervalSince1970))"
        var taken: Error = CocoaError(.fileWriteFileExists)
        for number in 1...999 {
            let name = number == 1 ? base : "\(base)_\(number)"
            let destination = directory.appendingPathComponent("\(name).\(fileExtension)")
            do {
                try FileManager.default.moveItem(at: staged, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                taken = error
            }
        }
        throw taken
    }

    /// `importVideo(from:)` with the outcome as a value instead of a thrown error —
    /// for the pickers, which pass the outcome on from a background task.
    static func result(importingFrom source: URL,
                       into directory: URL = ClipStore.clipsDirectory) async -> Result<SavedClip, ImportError> {
        do {
            return .success(try await importVideo(from: source, into: directory))
        } catch let error as ImportError {
            return .failure(error)
        } catch {
            return .failure(.copyFailed(reason: error.localizedDescription))
        }
    }

    // MARK: - Rules

    /// The video's length in seconds, if it is something the library can hold and
    /// the system can play: a known file type with a picture track.
    private static func playableSeconds(of url: URL) async throws -> Double {
        guard ClipStore.isClipFile(url) else { throw ImportError.unreadable }
        let asset = AVURLAsset(url: url)
        guard let (playable, duration) = try? await asset.load(.isPlayable, .duration),
              let pictureTracks = try? await asset.loadTracks(withMediaType: .video),
              playable, !pictureTracks.isEmpty, duration.isNumeric, duration.seconds > 0 else {
            throw ImportError.unreadable
        }
        return duration.seconds
    }
}
