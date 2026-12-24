import SwiftUI

/// How fast footage is played back.
nonisolated enum PlaybackSpeed: Double, CaseIterable, Identifiable {
    case quarter = 0.25
    case half    = 0.5
    case normal  = 1

    var id: Double { rawValue }
    var rate: Double { rawValue }

    var title: String {
        switch self {
        case .quarter: return "¼×"
        case .half:    return "½×"
        case .normal:  return "1×"
        }
    }

    /// Read out by VoiceOver, which cannot read "¼×" well.
    var spokenTitle: String {
        switch self {
        case .quarter: return "四分之一速"
        case .half:    return "二分之一速"
        case .normal:  return "正常速度"
        }
    }
}

/// One picture on a film strip and the time it stands for, in seconds from the
/// strip's left end.
nonisolated struct StripPicture: Identifiable, Equatable {
    let id: Int
    let start: Double
    let end: Double
    let image: UIImage

    static func == (a: StripPicture, b: StripPicture) -> Bool {
        a.id == b.id && a.start == b.start && a.end == b.end && a.image === b.image
    }
}

/// Footage that can be played, scrubbed, and cut down to a stretch of it.
///
/// The instant replay (frames in memory) and the clip player (a file) both provide
/// this, so they share one film strip and one row of playback buttons and behave
/// the same. Times are seconds from the strip's left end.
@MainActor
protocol RangePlayback: ObservableObject {
    /// Length of time the strip stands for.
    var duration: Double { get }
    /// The part of the strip there is footage for.
    var limits: ClosedRange<Double> { get }
    /// The chosen stretch. Playback goes round inside it.
    var range: ClosedRange<Double> { get }
    /// The moment on screen.
    var position: Double { get }
    var isPlaying: Bool { get }
    /// Meant to be playing, but the footage is not ready that far.
    var isWaiting: Bool { get }
    var speed: PlaybackSpeed { get set }
    var stripPictures: [StripPicture] { get }

    func togglePlayback()
    /// Pauses and goes `frames` pictures forward (or back, if negative).
    func step(by frames: Int)

    /// A finger took hold of `part`: playback waits until it lets go.
    func beginDrag(_ part: RangeStripPart)
    func drag(_ part: RangeStripPart, to time: Double)
    func endDrag(_ part: RangeStripPart)
}

extension RangePlayback {
    var isWaiting: Bool { false }
}
