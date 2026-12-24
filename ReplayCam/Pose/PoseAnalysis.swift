import Combine
import Foundation

/// The analysis of one clip, while it runs and once it is finished: everything the
/// analysis page shows that does not depend on the moment of the video.
@MainActor
final class PoseAnalysis: ObservableObject {
    /// The frames analysed so far, in time order.
    @Published private(set) var frames: [FrameAnalysis] = []
    @Published private(set) var curves = ReadingCurves()
    /// 0…1
    @Published private(set) var progress = 0.0
    @Published private(set) var isFinished = false
    /// How much of the video has its skeleton already; nil once all of it has.
    @Published private(set) var ready: ReadyFootage? = ReadyFootage()

    var foundSomebody: Bool { frames.contains { !$0.poses.isEmpty } }

    /// What belongs to a moment of the video; nothing where the analysis has not been yet.
    func frame(at time: Double) -> FrameAnalysis? { frames.nearest(to: time) }

    /// What was measured at a moment of the video; nil where it is not known.
    func value(of reading: Reading, at time: Double) -> Double? {
        frame(at: time).flatMap { curves[reading].value(at: $0.time) }
    }

    /// Ends early and without a result when the task it runs in is cancelled, which
    /// happens when the page is closed.
    func run(on url: URL, with analyzer: VideoAnalyzer = VideoAnalyzer()) async {
        guard !isFinished else { return }
        frames = []
        curves = ReadingCurves()
        ready = ReadyFootage()
        let found = await analyzer.analyze(url: url, progress: { [weak self] value in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.progress = value } }
        }, analysed: { [weak self] frame in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.add(frame) } }
        })
        guard !Task.isCancelled else { return }
        frames = found
        curves = ReadingCurves(found)
        progress = 1
        ready = nil
        isFinished = true
    }

    private func add(_ frame: FrameAnalysis) {
        guard !isFinished else { return }
        frames.append(frame)
        curves.add(frame)
        ready?.reach(frame.time, at: ProcessInfo.processInfo.systemUptime)
    }
}
