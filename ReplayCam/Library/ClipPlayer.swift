import AVFoundation
import Combine
import UIKit

/// Plays a clip from its file, round and round inside the chosen stretch — the whole
/// clip, until the user chooses one. Used by the player and by the skeleton analysis.
@MainActor
final class ClipPlayer: RangePlayback {
    /// The shortest stretch that can be chosen, in seconds.
    nonisolated static let minimumSeconds = 0.5
    /// How many pictures the film strip has.
    nonisolated static let stripCount = 12

    let url: URL
    private(set) lazy var player = AVPlayer()

    /// 0 until the file has been looked at.
    @Published private(set) var duration = 0.0
    /// Width and height as the video is shown (turned upright).
    @Published private(set) var videoSize: CGSize?
    @Published private(set) var range = 0.0...0.0
    @Published private(set) var position = 0.0
    @Published private(set) var isPlaying = false
    @Published private(set) var isWaiting = false
    @Published private(set) var stripPictures: [StripPicture] = []
    /// The file cannot be played.
    @Published private(set) var isUnreadable = false
    @Published var speed: PlaybackSpeed = .normal {
        didSet { run() }
    }
    /// How much of the video can be played already, while the skeleton analysis is still
    /// going through it; nil: all of it. Where there is nothing yet, playback waits.
    var ready: ReadyFootage? {
        didSet { if isWaiting { run() } }
    }

    var limits: ClosedRange<Double> { 0...duration }
    /// Everything is chosen, so there is nothing to cut out.
    var isWholeClip: Bool { range == limits }

    /// How long one picture of the video lasts.
    private var frameSeconds = 1.0 / 30
    private var playsAfterDrag = false
    private var loading: Task<Void, Never>?
    private var timeObserver: Any?
    private var observers: [NSObjectProtocol] = []

    // One search in the file at a time, always ending with the moment asked for last.
    private var isSeeking = false
    private var wantedTime: Double?

    init(url: URL) {
        self.url = url
    }

    // MARK: - Beginning and end

    /// Reads the file and begins to play.
    /// Call `stop()` when the page is closed; after that nothing plays any more.
    func start() {
        guard timeObserver == nil else { return }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.playerReached(time.seconds) }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                if let self, item === self.player.currentItem { self.cameToEnd() }
            }
        })
        // Headphones unplugged: iOS stops a video with sound by itself, so that it does not
        // go on out loud. The play button has to know.
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.pause() }
        })
        loading = Task { [weak self] in await self?.load() }
    }

    func stop() {
        loading?.cancel()
        pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        observers.forEach(NotificationCenter.default.removeObserver)
        timeObserver = nil
        observers = []
    }

    private func load() async {
        let asset = AVURLAsset(url: url)
        if duration == 0 {
            guard let facts = await VideoFacts.read(asset) else {
                if !Task.isCancelled { isUnreadable = true }
                return
            }
            guard !Task.isCancelled else { return }
            duration = facts.duration
            videoSize = facts.size
            frameSeconds = facts.frameSeconds
            range = limits
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        }
        play()
        if stripPictures.count < Self.stripCount { await makeStrip(from: asset) }
    }

    /// The strip's pictures appear one after the other, from the left.
    private func makeStrip(from asset: AVAsset) async {
        stripPictures = []
        let length = duration / Double(Self.stripCount)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        // Any picture of the time it stands for will do.
        generator.requestedTimeToleranceBefore = CMTime(seconds: length / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        for index in 0..<Self.stripCount {
            let start = Double(index) * length
            let picture = try? await generator.image(at: CMTime(seconds: start + length / 2, preferredTimescale: 600)).image
            guard !Task.isCancelled else { return }
            if let picture {
                stripPictures.append(StripPicture(id: index, start: start, end: start + length, image: UIImage(cgImage: picture)))
            }
        }
    }

    // MARK: - Playing

    func play() {
        // Not loaded yet: it begins by itself then. Page closed: not at all.
        guard duration > 0, timeObserver != nil else { return }
        isPlaying = true
        // Playback ends by itself at the end of the stretch; then `cameToEnd` goes round.
        player.currentItem?.forwardPlaybackEndTime =
            range.upperBound < duration ? CMTime(seconds: range.upperBound, preferredTimescale: 600) : .invalid
        if position < range.lowerBound || position >= range.upperBound - frameSeconds / 2 {
            position = range.lowerBound
            show(position)
        } else {
            run()
        }
    }

    /// If the video is meant to be playing, lets it run — or wait, if it is not ready far enough.
    private func run() {
        guard isPlaying, !isSeeking else { return }
        isWaiting = ready?.lasts(from: position, to: range.upperBound, at: speed.rate) == false
        player.rate = isWaiting ? 0 : Float(speed.rate)
    }

    func pause() {
        player.pause()
        if isPlaying { position = shownTime }
        isPlaying = false
        isWaiting = false
    }

    /// The moment whose picture is on screen. `position` can be a picture or two behind:
    /// while the video plays it is only told every so often how far it has got, and the
    /// player stops a little after it was asked to.
    private var shownTime: Double {
        let time = player.currentTime().seconds
        return isSeeking || !time.isFinite ? position : time.clamped(to: range)
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    /// iOS stops the video when the app is left. Goes on when the user comes back.
    func resumeAfterInterruption() {
        run()
    }

    func step(by count: Int) {
        pause()
        // Aims at the middle of a picture's time, so rounding cannot end up one beside it.
        let index = (shownTime / frameSeconds + 0.001).rounded(.down) + Double(count)
        let target = (index + 0.5) * frameSeconds
        guard target > range.lowerBound - frameSeconds / 2, target < range.upperBound + frameSeconds / 2 else { return }
        position = target.clamped(to: range)
        show(position)
    }

    /// Stops at a moment inside the chosen stretch.
    func jump(to time: Double) {
        pause()
        position = time.clamped(to: range)
        show(position)
    }

    private func playerReached(_ time: Double) {
        guard isPlaying, !isSeeking else { return }
        position = time.clamped(to: range)
        if !isWaiting, let ready, position >= ready.until, ready.until < range.upperBound { run() }
    }

    private func cameToEnd() {
        guard isPlaying else { return }
        position = range.lowerBound
        show(position)
    }

    // MARK: - Choosing a stretch

    func chooseAll() {
        range = limits
        if isPlaying { play() }
    }

    func beginDrag(_ part: RangeStripPart) {
        playsAfterDrag = isPlaying
        pause()
        player.currentItem?.forwardPlaybackEndTime = .invalid
    }

    func drag(_ part: RangeStripPart, to time: Double) {
        range = RangeRules.moving(part, of: range, to: time, limits: limits, minimum: Self.minimumSeconds)
        // The picture shows what the finger is on.
        switch part {
        case .start:    position = range.lowerBound
        case .end:      position = range.upperBound
        case .playhead: position = time.clamped(to: range)
        }
        show(position)
    }

    func endDrag(_ part: RangeStripPart) {
        guard playsAfterDrag else { return }
        if part == .end {
            position = RangeRules.positionToCheckEnd(of: range)
            show(position)
        }
        play()
    }

    // MARK: - Showing a moment

    /// Puts the picture at `time` on screen. If moments are asked for faster than they
    /// can be found, the ones in between are skipped.
    private func show(_ time: Double) {
        wantedTime = time
        guard !isSeeking, duration > 0 else { return }
        isSeeking = true
        // The very end of the video has no picture of its own.
        let target = min(time, max(0, duration - frameSeconds / 2))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 6000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in self?.finishedSeeking(to: time) }
        }
    }

    private func finishedSeeking(to time: Double) {
        isSeeking = false
        if let wantedTime, wantedTime != time { show(wantedTime) }
        else { run() }
    }
}

/// What has to be known about a video before it can be played.
nonisolated struct VideoFacts {
    let duration: Double
    /// Width and height as it is shown (turned upright).
    let size: CGSize
    /// How long one picture lasts, on average.
    let frameSeconds: Double

    /// Nil if it is not a video the system can play.
    static func read(_ asset: AVAsset) async -> VideoFacts? {
        guard let (isPlayable, duration) = try? await asset.load(.isPlayable, .duration),
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform, rate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate),
              isPlayable, duration.isNumeric, duration.seconds > 0 else { return nil }
        return VideoFacts(duration: duration.seconds,
                          size: CGRect(origin: .zero, size: size).applying(transform).size,
                          frameSeconds: rate > 0 ? 1 / Double(rate) : 1.0 / 30)
    }
}
