import AVFoundation
import Foundation

/// Saves a stretch of a clip as a clip of its own. The original is not touched.
///
/// The pictures are encoded again at the best quality. Copying them as they are would be
/// quicker, but a copy can only begin at one of the video's key frames: the ones before
/// the chosen moment would be in the file, hidden, and turn up again elsewhere.
nonisolated enum ClipTrimmer {

    enum TrimError: LocalizedError {
        case unreadable
        case stopped

        var errorDescription: String? {
            switch self {
            case .unreadable: return "這支影片無法讀取"
            case .stopped:    return "影片寫入中斷"
            }
        }
    }

    /// Writes the pictures (and the sound, if any) between `stretch`'s ends, in seconds,
    /// to a new clip in `directory`.
    ///
    /// The new clip is listed right next to the original: same day, one second later.
    /// It counts as imported if the original does. If anything fails, no file is left.
    @concurrent
    static func save(_ stretch: ClosedRange<Double>, of clip: SavedClip,
                     into directory: URL = ClipStore.clipsDirectory, now: Date = Date()) async throws -> SavedClip {
        let asset = AVURLAsset(url: clip.url)
        guard (try? await asset.load(.isPlayable)) == true,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw TrimError.unreadable
        }
        // Written outside the library and moved in when it is finished, so a save that is
        // cut short cannot leave half a clip there.
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("trim_\(UUID().uuidString).mp4")
        session.outputURL = staged
        session.outputFileType = .mp4
        session.timeRange = CMTimeRange(start: CMTime(seconds: stretch.lowerBound, preferredTimescale: 600),
                                        end: CMTime(seconds: stretch.upperBound, preferredTimescale: 600))
        // The numbers in the description are the original's; say that this is a part of it.
        if let description = await ClipMetadata.read(from: clip.url) {
            let part = String(format: "%.2f-%.2f", stretch.lowerBound, stretch.upperBound)
            session.metadata = [ClipMetadata.item(description: "\(description) trim=\(part)")]
        }
        do {
            await session.export()
            guard session.status == .completed else { throw session.error ?? TrimError.stopped }
            let date = clip.date.addingTimeInterval(1)
            try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: staged.path)
            let prefix = clip.isImported ? ClipImporter.filePrefix : "replay_"
            let url = try ClipStore.moveIntoLibrary(staged, directory: directory,
                                                    name: "\(prefix)\(Int(now.timeIntervalSince1970))")
            return SavedClip(url: url, date: date)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }
}
