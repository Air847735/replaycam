import Combine
import Foundation

/// Writes the skeleton video of a clip and puts it into the photo library.
@MainActor
final class SkeletonExport: ObservableObject {
    enum State: Equatable {
        case ready
        /// How much is written, 0…1.
        case writing(Double)
        /// Just now. Can already be used again.
        case saved
    }

    @Published private(set) var state = State.ready
    var isWriting: Bool {
        if case .writing = state { return true }
        return false
    }
    /// Why it did not work.
    @Published var failure: String?

    /// `stretch`: only that part of the clip; nil: all of it. Goes on even if the page
    /// is closed meanwhile.
    func start(_ clip: SavedClip, frames: [FrameAnalysis], stretch: ClosedRange<Double>?) {
        if isWriting { return }
        state = .writing(0)
        let extraTime = BackgroundTime(name: "ReplayCam.skeleton")
        Task {
            do {
                let video = try await SkeletonVideoExporter.export(url: clip.url, analyses: frames, stretch: stretch) { [weak self] part in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { if let self, self.isWriting { self.state = .writing(part) } }
                    }
                }
                // Photos keeps its own copy. The file in the temporary folder is not needed
                // after this, whether saving worked or not — and it can be tens of MB.
                defer { try? FileManager.default.removeItem(at: video) }
                try await PhotoLibrarySaver.saveVideo(at: video)
                state = .saved
            } catch {
                failure = error.localizedDescription
                state = .ready
            }
            extraTime.end()
            try? await Task.sleep(for: .seconds(SaveButtonState.savedNoticeSeconds))
            if state == .saved { state = .ready }
        }
    }
}
