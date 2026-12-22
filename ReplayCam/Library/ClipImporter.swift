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
    static func importVideo(from source: URL,
                            into directory: URL = ClipStore.clipsDirectory,
                            now: Date = Date()) async throws -> SavedClip {
        let seconds = try await playableSeconds(of: source)
        // Whole seconds, rounded the way Photos shows a video's length: a clip
        // trimmed there to "1:00" is accepted even if it runs a few frames over.
        let length = Int(seconds.rounded())
        guard length <= Int(maxDurationSeconds) else { throw ImportError.tooLong(seconds: length) }

        let fm = FileManager.default
        let fileExtension = source.pathExtension.lowercased()
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw ImportError.copyFailed(reason: error.localizedDescription)
        }

        var destination = destinationURL(in: directory, fileExtension: fileExtension, now: now)
        while true {
            do {
                try fm.copyItem(at: source, to: destination)
                break
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                // Another import took this name in the meantime. That file is not
                // ours to touch: move on to the next name.
                destination = destinationURL(in: directory, fileExtension: fileExtension, now: now)
            } catch {
                try? fm.removeItem(at: destination)
                throw ImportError.copyFailed(reason: error.localizedDescription)
            }
        }

        do {
            try fm.setAttributes([.creationDate: now, .modificationDate: now], ofItemAtPath: destination.path)
        } catch {
            try? fm.removeItem(at: destination)
            throw ImportError.copyFailed(reason: error.localizedDescription)
        }
        return SavedClip(url: destination, date: now)
    }

    /// The same, for a temporary copy made by `stageTemporaryCopy(of:)`: that copy
    /// is deleted afterwards whether or not the import worked.
    static func importVideo(fromTemporaryCopy source: URL,
                            into directory: URL = ClipStore.clipsDirectory,
                            now: Date = Date()) async throws -> SavedClip {
        defer { try? FileManager.default.removeItem(at: source) }
        return try await importVideo(from: source, into: directory, now: now)
    }

    /// Copies a file that is about to disappear (the photo picker's own file is
    /// removed as soon as it has been handed over) to a temporary file that stays
    /// until `importVideo(fromTemporaryCopy:)` has dealt with it.
    static func stageTemporaryCopy(of file: URL) throws -> URL {
        let fm = FileManager.default
        let staged = fm.temporaryDirectory
            .appendingPathComponent("\(stagingPrefix)\(UUID().uuidString)")
            .appendingPathExtension(file.pathExtension.lowercased())
        do {
            try fm.copyItem(at: file, to: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw ImportError.photoLibraryFailed
        }
        return staged
    }

    /// Temporary copies waiting to be imported are named with this prefix.
    static let stagingPrefix = "import_staging_"

    // MARK: - Rules

    /// `import_<Unix seconds>.<ext>`; if that name is taken, `_2`, `_3`, … is added.
    static func destinationURL(in directory: URL, fileExtension: String, now: Date) -> URL {
        let base = "\(filePrefix)\(Int(now.timeIntervalSince1970))"
        var candidate = directory.appendingPathComponent("\(base).\(fileExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base)_\(number).\(fileExtension)")
            number += 1
        }
        return candidate
    }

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
