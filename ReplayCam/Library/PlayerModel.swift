import AVFoundation
import Combine
import UIKit

// MARK: - Player model

@MainActor
final class PlayerModel: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration:    Double = 1
    @Published var isPlaying:   Bool   = true
    @Published var speed:       Float  = 1.0
    @Published var thumbnails:  [UIImage] = []
    @Published var isScrubbing: Bool   = false

    let player: AVPlayer
    private var timeObserverToken: Any?
    private var endObserverToken:  NSObjectProtocol?
    private var isSetup = false

    private static let thumbnailCount = 30

    init(url: URL) {
        player = AVPlayer(url: url)
    }

    // MARK: - Lifecycle

    func setup(url: URL) {
        guard !isSetup else { return }
        isSetup = true

        // Load duration
        Task { [weak self, url] in
            let asset = AVURLAsset(url: url)
            if let d = try? await asset.load(.duration) {
                self?.duration = max(1, d.seconds)
            }
        }

        // Generate thumbnails — capture count as value so Task.detached
        // doesn't need to hop back to MainActor just to read thumbnailCount.
        let count = Self.thumbnailCount
        Task.detached(priority: .userInitiated) { [weak self, url, count] in
            let images = await PlayerModel.generateThumbnails(url: url, count: count)
            await MainActor.run { [weak self] in self?.thumbnails = images }
        }

        // Periodic time observer
        let interval = CMTime(value: 1, timescale: 30)
        timeObserverToken = player.addPeriodicTimeObserver(
            forInterval: interval, queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isScrubbing else { return }
                self.currentTime = time.seconds
            }
        }

        // Loop: seek to zero and resume when clip ends
        endObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.player.seek(to: .zero) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isPlaying else { return }
                        self.player.rate = self.speed
                    }
                }
            }
        }

        player.play()
    }

    func teardown() {
        player.pause()
        if let t = timeObserverToken { player.removeTimeObserver(t); timeObserverToken = nil }
        if let t = endObserverToken  { NotificationCenter.default.removeObserver(t); endObserverToken = nil }
        isSetup = false
    }

    // MARK: - Controls

    func togglePlayPause() {
        if isPlaying { player.pause() } else { player.rate = speed }
        isPlaying.toggle()
    }

    func seek(to time: Double) {
        player.currentItem?.cancelPendingSeeks()
        let tol = CMTime(value: 1, timescale: 30)
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                    toleranceBefore: tol, toleranceAfter: tol)
    }

    // MARK: - Thumbnail generation (nonisolated static — safe to call from detached task)

    private static func generateThumbnails(url: URL, count: Int) async -> [UIImage] {
        let asset = AVURLAsset(url: url)
        guard let dur = try? await asset.load(.duration), dur.seconds > 0, count > 1 else { return [] }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 80, height: 144)
        let tol = CMTime(value: 1, timescale: 10)
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter  = tol

        var images: [UIImage] = []
        images.reserveCapacity(count)
        for t in ScrubberMath.thumbnailTimes(duration: dur.seconds, count: count) {
            if let cg = try? gen.copyCGImage(
                at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil
            ) { images.append(UIImage(cgImage: cg)) }
        }
        return images
    }
}
