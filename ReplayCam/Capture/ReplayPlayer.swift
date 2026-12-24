import Combine
import UIKit

/// Plays footage that is still in memory: the instant replay on the capture screen.
///
/// It works on its own copy of the buffer's list of frames, taken when the replay was
/// opened. The camera goes on recording into the buffer meanwhile, so nothing is
/// missed and the delayed picture is there again the moment the replay is closed.
/// The two lists share the frames they have in common; only what the camera records
/// during the replay is extra, so at worst (a replay left open for longer than the
/// buffer lasts) the frames in memory take up twice their usual space.
///
/// It has no clock of its own: the screen calls `tick(elapsed:)` for every refresh.
@MainActor
final class ReplayPlayer: RangePlayback {
    /// The footage, oldest frame first.
    let frames: [TimestampedFrame]
    let duration: Double
    let limits: ClosedRange<Double>
    let stripPictures: [StripPicture]

    /// The frame at `position`, decoded.
    @Published private(set) var picture: UIImage?
    @Published private(set) var position: Double
    @Published private(set) var range: ClosedRange<Double>
    @Published private(set) var isPlaying = false
    @Published var speed: PlaybackSpeed = .normal

    /// Capture time of the strip's left end.
    private let origin: TimeInterval
    private var playsAfterDrag = false

    // Decoding: one frame at a time, always ending with the one asked for last.
    private let decodeQueue = DispatchQueue(label: "com.replaycam.replay", qos: .userInitiated)
    private var isDecoding = false
    private var wantedIndex: Int?
    private(set) var shownIndex: Int?
    /// Long side of the decoded picture, in pixels.
    nonisolated private static let pictureSize: CGFloat = 1920

    /// - Parameters:
    ///   - frames: the buffered frames, oldest first. Only the newest `window` seconds are used.
    ///   - window: how many seconds the buffer can hold; the length of the strip.
    ///   - delay: how far behind the delayed picture was running.
    ///   - strip: the pictures on the live film strip, with their capture times.
    /// Nil when there is too little footage to replay.
    init?(frames all: [TimestampedFrame], window: Double, delay: Double,
          strip: [(time: TimeInterval, image: UIImage)] = []) {
        guard let newest = all.last?.timestamp, window > 0 else { return nil }
        let origin = newest - window
        let first = all.firstIndex { $0.timestamp >= origin } ?? 0
        frames = Array(all[first...])
        let footage = newest - (frames.first?.timestamp ?? newest)
        guard footage >= ReplayMath.minimumSeconds else { return nil }

        self.origin = origin
        duration = window
        limits = ReplayMath.limits(window: window, footage: footage)
        let suggested = ReplayMath.suggestedRange(limits: limits, delay: delay)
        range = suggested
        position = suggested.lowerBound
        // Every picture stands for the time until the next one, as far as there still is
        // footage of it (after a memory warning the buffer reaches back less far).
        let limits = limits
        stripPictures = strip.indices.compactMap { i in
            let next = i + 1 < strip.count ? strip[i + 1].time : newest
            let start = max(strip[i].time - origin, limits.lowerBound), end = min(next - origin, limits.upperBound)
            return end > start ? StripPicture(id: i, start: start, end: end, image: strip[i].image) : nil
        }
    }

    // MARK: - Playing

    func play() {
        isPlaying = true
        showCurrentFrame()
    }

    func pause() {
        isPlaying = false
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    /// Moves playback on by `elapsed` real seconds.
    func tick(elapsed: Double) {
        guard isPlaying else { return }
        let time = elapsed > ReplayMath.longestTick ? 1.0 / 30 : elapsed
        position = RangeRules.advanced(position, by: time, rate: speed.rate, in: range)
        showCurrentFrame()
    }

    func step(by count: Int) {
        pause()
        guard let current = frameIndex(at: position),
              let first = frameIndex(at: range.lowerBound), let last = frameIndex(at: range.upperBound) else { return }
        let index = (current + count).clamped(to: first...last)
        position = (frames[index].timestamp - origin).clamped(to: range)
        show(index)
    }

    // MARK: - Choosing a stretch

    /// Makes the stretch begin at `time` and last the usual length.
    func select(from time: Double) {
        range = RangeRules.starting(at: time, length: ReplayMath.suggestedSeconds,
                                    limits: limits, minimum: ReplayMath.minimumSeconds)
        position = range.lowerBound
        showCurrentFrame()
    }

    func beginDrag(_ part: RangeStripPart) {
        playsAfterDrag = isPlaying
        pause()
    }

    func drag(_ part: RangeStripPart, to time: Double) {
        range = RangeRules.moving(part, of: range, to: time, limits: limits, minimum: ReplayMath.minimumSeconds)
        // The picture shows what the finger is on.
        switch part {
        case .start:    position = range.lowerBound
        case .end:      position = range.upperBound
        case .playhead: position = time.clamped(to: range)
        }
        showCurrentFrame()
    }

    func endDrag(_ part: RangeStripPart) {
        guard playsAfterDrag else { return }
        if part == .end { position = RangeRules.positionToCheckEnd(of: range) }
        play()
    }

    /// The frames of the chosen stretch — what "儲存" saves.
    var chosenFrames: [TimestampedFrame] {
        guard let first = frameIndex(at: range.lowerBound),
              let last = frameIndex(at: range.upperBound), first <= last else { return [] }
        return Array(frames[first...last])
    }

    // MARK: - Showing frames

    private func frameIndex(at time: Double) -> Int? {
        ReplayMath.frameIndex(nearest: origin + time, in: frames)
    }

    private func showCurrentFrame() {
        if let index = frameIndex(at: position) { show(index) }
    }

    /// Decodes a frame off the main thread and puts it on screen. If frames are asked
    /// for faster than they can be decoded, the ones in between are skipped.
    private func show(_ index: Int) {
        wantedIndex = index
        guard !isDecoding, index != shownIndex else { return }
        isDecoding = true
        let jpeg = frames[index].jpegData
        decodeQueue.async { [weak self] in
            let decoded = autoreleasepool {
                UIImage(data: jpeg)?.decodedForDisplay(maxDimension: Self.pictureSize)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishedDecoding(index, decoded) }
            }
        }
    }

    private func finishedDecoding(_ index: Int, _ decoded: UIImage?) {
        isDecoding = false
        shownIndex = index
        if let decoded { picture = decoded }
        if let wanted = wantedIndex, wanted != index { show(wanted) }
    }
}
