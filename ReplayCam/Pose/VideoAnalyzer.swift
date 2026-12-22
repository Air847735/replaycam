import AVFoundation
import CoreGraphics

// MARK: - Analyzer

/// Goes through a clip and measures the pose in sampled pictures.
actor VideoAnalyzer {
    /// Pictures analysed per second of video.
    private let sampleFPS: Double = 10

    private let modelPath: String?
    /// Created on first use, so the model is loaded here and not on the main thread.
    private lazy var detector = PoseDetector(modelPath: modelPath)

    /// `modelPath` is only passed by the tests, which have no app bundle.
    init(modelPath: String? = PoseDetector.bundledModelPath) {
        self.modelPath = modelPath
    }

    func analyze(url: URL, progress: @escaping @Sendable (Double) -> Void) async -> [FrameAnalysis] {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return [] }
        let totalSeconds = duration.seconds
        guard totalSeconds > 0 else { return [] }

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

            progress(Double(i) / Double(frameCount))

            guard let cgImage = try? gen.copyCGImage(at: cmTime, actualTime: nil) else { continue }

            let frameSize = CGSize(width: cgImage.width, height: cgImage.height)
            let poses = detector.detect(in: cgImage)
            let angles = poses.first.map { JointAngles.compute(for: $0) } ?? []
            results.append(FrameAnalysis(time: t, poses: poses, angles: angles, imageSize: frameSize))
        }

        progress(1.0)
        return results.sorted { $0.time < $1.time }
    }
}
