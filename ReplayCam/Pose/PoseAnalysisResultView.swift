import AVFoundation
import SwiftUI

private struct AngleSelection: Identifiable {
    let name: String
    var id: String { name }
}

// MARK: - Analysis result page

struct PoseAnalysisResultView: View {
    let clip: SavedClip

    @Environment(\.dismiss) private var dismiss
    @State private var analyses: [FrameAnalysis] = []
    @State private var progress: Double = 0
    @State private var isAnalyzing = true
    @State private var currentTime: Double = 0
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var selectedAngleName: String?
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportResult: ExportResultAlert?

    private struct ExportResultAlert: Identifiable {
        let id = UUID()
        let message: String
        let isError: Bool
    }

    private var currentAnalysis: FrameAnalysis? { analyses.nearest(to: currentTime) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            if isAnalyzing {
                analyzeProgress
            } else {
                resultContent
            }

            // Back button + export button
            GeometryReader { geo in
                let isPortrait = geo.size.width < geo.size.height
                let topY = geo.safeAreaInsets.top + (isPortrait ? 52 : 30)

                Button {
                    // Quiet at once. The player is let go of when the page has gone
                    // (`onDisappear`), so the picture stays put while the page slides away.
                    player?.pause()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .position(x: geo.safeAreaInsets.leading + 38, y: topY)

                if !isAnalyzing {
                    Button {
                        Task { await exportWithSkeleton() }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .disabled(isExporting)
                    .position(x: geo.size.width - geo.safeAreaInsets.trailing - 38, y: topY)
                }
            }

            // Export progress overlay
            if isExporting {
                VStack(spacing: 12) {
                    ProgressView(value: exportProgress)
                        .tint(.purple)
                        .frame(width: 200)
                    Text("匯出骨架影片… \(Int(exportProgress * 100))%")
                        .font(.caption)
                        .foregroundColor(.white)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .ignoresSafeArea()
        .alert(item: $exportResult) { result in
            Alert(
                title: Text(result.isError ? "匯出失敗" : "已儲存到相簿"),
                message: Text(result.message),
                dismissButton: .default(Text("好"))
            )
        }
        .task { await runAnalysis() }
        .onDisappear { stopPlayback() }
    }

    // MARK: - Progress view

    private var analyzeProgress: some View {
        VStack(spacing: 24) {
            RunningFigureView()
                .frame(width: 120, height: 120)

            Text("分析中...")
                .font(.title2.bold())
                .foregroundColor(.white)

            ProgressView(value: progress)
                .tint(.purple)
                .frame(width: 240)

            Text("\(Int(progress * 100))%")
                .font(.caption)
                .foregroundColor(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Results

    private var resultContent: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                // Landscape: video left, right panel switches between grid and chart
                HStack(spacing: 0) {
                    if let player {
                        PlainVideoPlayer(player: player)
                            .overlay(skeletonOverlay, alignment: .center)
                            .frame(width: geo.size.width * 0.58)
                    }
                    ZStack(alignment: .top) {
                        landscapeGradient
                        // Grid always underneath
                        AngleGrid(angles: currentAnalysis?.angles ?? [], columns: 4) { selectedAngleName = $0 }
                            .padding(12)

                        // Chart panel slides over the grid; drag down reveals grid behind
                        if let name = selectedAngleName {
                            LandscapeChartPanel(
                                name: name,
                                onDismiss: {
                                    withAnimation(.easeInOut(duration: 0.2)) { selectedAngleName = nil }
                                }
                            ) {
                                AngleChartContent(
                                    angleName: name,
                                    analyses: analyses,
                                    currentTime: currentTime,
                                    onSeek: seek(to:)
                                )
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                }
            } else {
                // Portrait: video top, grid fills remaining space; chart via sheet
                VStack(spacing: 0) {
                    if let player {
                        PlainVideoPlayer(player: player)
                            .aspectRatio(9/16, contentMode: .fit)
                            .overlay(skeletonOverlay, alignment: .center)
                    }
                    AngleGrid(angles: currentAnalysis?.angles ?? [], columns: 2) { selectedAngleName = $0 }
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(landscapeGradient)
                }
                .sheet(item: Binding(
                    get: { selectedAngleName.map { AngleSelection(name: $0) } },
                    set: { selectedAngleName = $0?.name }
                )) { selection in
                    AngleChartSheet(
                        angleName: selection.name,
                        analyses: analyses,
                        currentTime: currentTime,
                        onSeek: seek(to:)
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
        }
    }

    private var landscapeGradient: some View {
        Theme.posePanelGradient
            .ignoresSafeArea()
    }

    // MARK: - Skeleton overlay

    @ViewBuilder
    private var skeletonOverlay: some View {
        if let frame = currentAnalysis,
           let pose = frame.poses.first {
            PoseOverlayView(poses: [pose], imageSize: frame.imageSize)
                .allowsHitTesting(false)
        }
    }

    /// Pauses and jumps to an exact time (from the chart).
    private func seek(to time: Double) {
        player?.pause()
        player?.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: - Export with skeleton

    private func exportWithSkeleton() async {
        guard !analyses.isEmpty else { return }
        isExporting = true
        exportProgress = 0
        do {
            let outURL = try await SkeletonVideoExporter.export(url: clip.url, analyses: analyses) { p in
                Task { @MainActor in exportProgress = p }
            }
            // Photos keeps its own copy. The file in the temporary folder is not needed
            // after this, whether saving worked or not — and it can be tens of MB.
            defer { try? FileManager.default.removeItem(at: outURL) }
            try await PhotoLibrarySaver.saveVideo(at: outURL)
            exportResult = ExportResultAlert(message: "含骨架的影片已儲存到相簿", isError: false)
        } catch {
            exportResult = ExportResultAlert(message: error.localizedDescription, isError: true)
        }
        isExporting = false
    }

    // MARK: - Leaving the page

    /// Stops the clip and lets go of the player once the page has gone, so nothing
    /// keeps playing — or keeps the player alive — after that.
    private func stopPlayback() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player = nil
    }

    // MARK: - Analysis task

    private func runAnalysis() async {
        let analyzer = VideoAnalyzer()
        let found = await analyzer.analyze(url: clip.url) { p in
            Task { @MainActor in progress = p }
        }
        // The page was closed while the analysis ran. Starting the player now would
        // play the clip — and its sound, for an imported video — with no page to
        // show it on and nothing to stop it.
        guard !Task.isCancelled else { return }
        analyses = found

        let p = AVPlayer(url: clip.url)
        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        let obs = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak p] time in
            guard p != nil else { return }
            currentTime = time.seconds
        }
        timeObserver = obs
        player = p
        isAnalyzing = false
        p.play()
    }
}
