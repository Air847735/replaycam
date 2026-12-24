import Combine
import UIKit

/// The analysis of one clip, while it runs and once it is finished: everything the
/// analysis page shows that does not depend on the moment of the video.
@MainActor
final class PoseAnalysis: ObservableObject {
    /// The frames analysed so far, in time order.
    @Published private(set) var frames: [FrameAnalysis] = []
    @Published private(set) var curves = AngleCurves()
    /// 0…1
    @Published private(set) var progress = 0.0
    @Published private(set) var isFinished = false
    /// While the analysis runs: the picture on screen, and what was found in it.
    @Published private(set) var picture: UIImage?
    private var pictureFrame: FrameAnalysis?

    var foundSomebody: Bool { frames.contains { !$0.poses.isEmpty } }

    /// What belongs to a moment of the video — while the analysis runs, to `picture`.
    func frame(at time: Double) -> FrameAnalysis? {
        isFinished ? frames.nearest(to: time) : pictureFrame
    }

    /// Ends early and without a result when the task it runs in is cancelled, which
    /// happens when the page is closed.
    func run(on url: URL, with analyzer: VideoAnalyzer = VideoAnalyzer()) async {
        guard !isFinished else { return }
        frames = []
        curves = AngleCurves()
        // One picture at a time on its way to the screen: if the screen cannot keep up,
        // the ones in between are left out instead of piling up in memory.
        let gate = Gate()
        let found = await analyzer.analyze(url: url, progress: { [weak self] value in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.progress = value } }
        }, analysed: { [weak self] frame, picture in
            let shown = gate.enter() ? UIImage(cgImage: picture) : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.add(frame, shown) }
                if shown != nil { gate.leave() }
            }
        })
        guard !Task.isCancelled else { return }
        frames = found
        curves = AngleCurves(found)
        progress = 1
        picture = nil
        isFinished = true
    }

    private func add(_ frame: FrameAnalysis, _ shown: UIImage?) {
        guard !isFinished else { return }
        frames.append(frame)
        curves.add(frame)
        if let shown {
            pictureFrame = frame
            picture = shown
        }
    }

    /// Lets one in, and nobody else until that one has left.
    nonisolated private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var isTaken = false

        func enter() -> Bool {
            lock.lock(); defer { lock.unlock() }
            defer { isTaken = true }
            return !isTaken
        }

        func leave() {
            lock.lock(); defer { lock.unlock() }
            isTaken = false
        }
    }
}
