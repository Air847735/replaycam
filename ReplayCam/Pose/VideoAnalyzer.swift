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

    /// Takes the picture shown at a moment out of a video.
    typealias PictureReader = @Sendable (AVAssetImageGenerator, CMTime) throws -> CGImage

    private let modelPath: String?
    private let read: PictureReader
    private let waitIfAway: @Sendable () async -> Bool
    /// Created on first use, so the model is loaded here and not on the main thread.
    private lazy var detector = PoseDetector(modelPath: modelPath)

    /// Only the tests pass anything: they have no app bundle, and nobody who could leave
    /// the app in the middle of an analysis.
    init(modelPath: String? = PoseDetector.bundledModelPath,
         read: @escaping PictureReader = { try $0.copyCGImage(at: $1, actualTime: nil) },
         waitIfAway: @escaping @Sendable () async -> Bool = { await AppPresence.waitIfAway() }) {
        self.modelPath = modelPath
        self.read = read
        self.waitIfAway = waitIfAway
    }

    /// `analysed` gets every frame as soon as it is done, with the picture it was
    /// found in, so that the page can show the analysis at work.
    ///
    /// Stops early and returns nothing when the task it runs in is cancelled — the
    /// page that asked was closed, so nobody is waiting for the result.
    ///
    /// When the phone is locked or the app left meanwhile, it carries on where it was as
    /// soon as the user is back.
    func analyze(url: URL, progress: @escaping @Sendable (Double) -> Void,
                 analysed: (@Sendable (FrameAnalysis, CGImage) -> Void)? = nil) async -> [FrameAnalysis] {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return [] }
        let totalSeconds = duration.seconds
        guard totalSeconds > 0 else { return [] }

        var generator = Self.generator(for: asset)
        let frameCount = max(2, Int(totalSeconds * sampleFPS))
        var results: [FrameAnalysis] = []
        results.reserveCapacity(frameCount)

        for i in 0..<frameCount {
            if Task.isCancelled { return [] }
            let t = totalSeconds * Double(i) / Double(frameCount - 1)
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)

            progress(Double(i) / Double(frameCount))

            var picture = try? read(generator, cmTime)
            // In the background iOS takes the video decoder away: every picture asked for
            // then would be missing, and the analysis would rush through the rest of the
            // clip and end "finished", with nothing in it. So wait for the user, then ask
            // for the same picture again. If they were here all along it is asked for once
            // more and, if it really cannot be read, left out.
            while picture == nil {
                let hadLeft = await waitIfAway()
                if Task.isCancelled { return [] }
                generator = Self.generator(for: asset)
                picture = try? read(generator, cmTime)
                if !hadLeft { break }
            }
            guard let cgImage = picture else { continue }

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

    private static func generator(for asset: AVAsset) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPictureSide, height: maxPictureSide)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter  = CMTime(seconds: 0.05, preferredTimescale: 600)
        return generator
    }
}
