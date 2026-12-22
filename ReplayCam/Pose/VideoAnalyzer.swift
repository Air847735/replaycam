import AVFoundation
import UIKit

// MARK: - Analyzer

actor VideoAnalyzer {
    private let detector = PoseDetector()
    private let sampleFPS: Double = 10   // analyze 10 frames per second

    func analyze(url: URL, progress: @escaping @Sendable (Double) -> Void) async -> [FrameAnalysis] {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return [] }
        let totalSeconds = duration.seconds
        guard totalSeconds > 0 else { return [] }

        // Read camera intrinsics embedded by VideoExporter (ReplayCam recordings only)
        let embeddedIntrinsics = await loadIntrinsics(from: asset)

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter  = CMTime(seconds: 0.05, preferredTimescale: 600)

        let frameCount = max(2, Int(totalSeconds * sampleFPS))
        var results: [FrameAnalysis] = []
        results.reserveCapacity(frameCount)

        for i in 0..<frameCount {
            let t = totalSeconds * Double(i) / Double(frameCount - 1)
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)

            await progress(Double(i) / Double(frameCount))

            guard let cgImage = try? gen.copyCGImage(at: cmTime, actualTime: nil) else { continue }
            let uiImage = UIImage(cgImage: cgImage)
            guard let pb = uiImage.toPixelBuffer() else { continue }

            let frameSize = CGSize(width: CVPixelBufferGetWidth(pb),
                                   height: CVPixelBufferGetHeight(pb))
            let poses = detector.detect(pixelBuffer: pb, intrinsics: embeddedIntrinsics)
            let angles = poses.first.map { JointAngles.compute(for: $0) } ?? []
            results.append(FrameAnalysis(time: t, poses: poses, angles: angles, imageSize: frameSize))
        }

        await progress(1.0)
        return results.sorted { $0.time < $1.time }
    }

    // MARK: - Intrinsics from metadata

    // NOTE: this has always returned nil. MP4 files drop custom metadata keys when
    // written, so the intrinsics were never stored and analysis has always used the
    // approximation in PoseDetector. New clips do carry the intrinsics (see
    // ClipMetadata in VideoExporter.swift); switching analysis over to them changes
    // the 3D results and should be validated on a real device first.
    private static let legacyIntrinsicsKey = "com.replaycam.cameraIntrinsics"

    private func loadIntrinsics(from asset: AVURLAsset) async -> Data? {
        guard let items = try? await asset.load(.metadata) else { return nil }
        let key = Self.legacyIntrinsicsKey
        guard let item = items.first(where: { ($0.key as? String) == key }),
              let base64 = try? await item.load(.stringValue) else { return nil }
        return Data(base64Encoded: base64)
    }
}
