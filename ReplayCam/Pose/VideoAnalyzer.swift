import AVFoundation
import CoreGraphics

// MARK: - Analyzer

/// Goes through a clip and measures the pose in sampled pictures.
actor VideoAnalyzer {
    /// Pictures analysed per second of video.
    private let sampleFPS: Double = 10

    /// Pictures are scaled down, if needed, so that their longer side is at most
    /// this many pixels before they are analysed. The app's own clips (1080×1920)
    /// are within it and are analysed as they are; a 4K video is analysed much
    /// faster. Joint positions are fractions of the picture, so they do not change.
    static let maxPictureSide: CGFloat = 1920

    private let modelPath: String?
    /// Created on first use, so the model is loaded here and not on the main thread.
    private lazy var detector = PoseDetector(modelPath: modelPath)

    /// `modelPath` is only passed by the tests, which have no app bundle.
    init(modelPath: String? = PoseDetector.bundledModelPath) {
        self.modelPath = modelPath
    }

    /// `analysed` gets every frame as soon as it is done, with the picture it was
    /// found in, so that the page can show the analysis at work.
    ///
    /// Stops early and returns nothing when the task it runs in is cancelled — the
    /// page that asked was closed, so nobody is waiting for the result.
    func analyze(url: URL, progress: @escaping @Sendable (Double) -> Void,
                 analysed: (@Sendable (FrameAnalysis, CGImage) -> Void)? = nil) async -> [FrameAnalysis] {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return [] }
        let totalSeconds = duration.seconds
        guard totalSeconds > 0 else { return [] }

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: Self.maxPictureSide, height: Self.maxPictureSide)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter  = CMTime(seconds: 0.05, preferredTimescale: 600)

        let frameCount = max(2, Int(totalSeconds * sampleFPS))
        var results: [FrameAnalysis] = []
        results.reserveCapacity(frameCount)

        for i in 0..<frameCount {
            if Task.isCancelled { return [] }
            let t = totalSeconds * Double(i) / Double(frameCount - 1)
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)

            progress(Double(i) / Double(frameCount))

            guard let cgImage = try? gen.copyCGImage(at: cmTime, actualTime: nil) else { continue }

            let frameSize = CGSize(width: cgImage.width, height: cgImage.height)
            let poses = detector.detect(in: cgImage)
            let angles = poses.first.map { JointAngles.compute(for: $0) } ?? []
            let frame = FrameAnalysis(time: t, poses: poses, angles: angles, imageSize: frameSize)
            results.append(frame)
            analysed?(frame, cgImage)
        }

        progress(1.0)
        return results.sorted { $0.time < $1.time }
    }
}
