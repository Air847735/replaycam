import Combine
import UIKit

/// The small pictures on the film strip under the delayed picture, each with the
/// moment it was captured. New ones arrive from the frame processor about a dozen
/// times per buffer length; old ones go when they have left the strip.
@MainActor
final class LiveFilmstrip: ObservableObject {
    /// Oldest first.
    @Published private(set) var pictures: [(time: TimeInterval, image: UIImage)] = []
    /// Capture time of the oldest footage there still is; nil while there is none.
    /// Later than the first picture after a memory warning has cut the buffer short.
    @Published var footageStart: TimeInterval?
    /// When the camera stopped sending frames; nil while it runs. The strip then stands
    /// still at this moment: its right end is the end of the footage, not "now".
    @Published var stoppedAt: TimeInterval?

    /// Adds a picture and forgets those that ended more than `window` seconds before it.
    func add(_ image: UIImage, at time: TimeInterval, window: TimeInterval) {
        // A picture stands for the time until the next one, so the last picture taken
        // before the window began is still partly on the strip.
        let begin = time - window
        let firstNeeded = pictures.lastIndex { $0.time <= begin } ?? 0
        pictures.removeFirst(firstNeeded)
        pictures.append((time, image))
    }

    func clear() {
        if !pictures.isEmpty { pictures = [] }
        if footageStart != nil { footageStart = nil }
        if stoppedAt != nil { stoppedAt = nil }
    }
}
