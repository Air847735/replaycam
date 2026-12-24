import SwiftUI

/// The analysis of one clip: the video with the skeleton over it and the angles of the
/// joints below. While the analysis runs, the page shows it at work — every picture with
/// the skeleton found in it, and the curves growing. Then the video plays, with the same
/// strip and buttons as in the player.
struct PoseAnalysisResultView: View {
    let clip: SavedClip

    /// Not observed here, only by the pieces that show it: it changes with every picture.
    @State private var playback: ClipPlayer
    @StateObject private var analysis = PoseAnalysis()
    @StateObject private var export = SkeletonExport()
    @State private var controlsVisible = true
    /// Width of the video divided by its height.
    @State private var aspect: CGFloat
    /// The joint shown with its curves; nil: the table of all joints.
    @State private var openedJoint: JointPair?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(clip: SavedClip) {
        self.clip = clip
        _playback = State(initialValue: ClipPlayer(url: clip.url))
        _aspect = State(initialValue: (ClipPictures.ready(for: clip.url)?.size ?? .zero).aspect)
    }

    var body: some View {
        VideoScreen(controlsVisible: controlsVisible) { isWide, size, insets in
            if isWide { wideLayout(size: size, insets: insets) } else { tallLayout(size: size, insets: insets) }
        }
        // The film strip is there from the beginning; the video waits for the analysis.
        .onAppear { playback.start(playing: false) }
        .onDisappear { playback.stop() }
        .onReceive(playback.$videoSize) { if let size = $0 { aspect = size.aspect } }
        .task {
            await analysis.run(on: clip.url)
            // Closed while the analysis ran: now nothing may start to play — an imported
            // video has sound, and there would be no page to stop it on.
            guard !Task.isCancelled else { return }
            playback.play()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { playback.resumeAfterInterruption() }
        }
        .sensoryFeedback(.success, trigger: export.state) { _, new in new == .saved }
        .alert("匯出失敗", isPresented: Binding(get: { export.failure != nil }, set: { if !$0 { export.failure = nil } })) {
            Button("確定", role: .cancel) {}
        } message: {
            Text(export.failure ?? "")
        }
    }

    // MARK: - Layouts

    private func tallLayout(size: CGSize, insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            TallStage(insets: insets, controlsVisible: controlsVisible, aspect: aspect) {
                stage
            } left: { _ in
                closeButton
            } right: { _ in
                EmptyView()
            }
            if controlsVisible {
                VStack(spacing: 10) {
                    VStack(spacing: 6) {
                        Group {
                            if analysis.isFinished {
                                PlaybackControls(playback: playback, timeText: TimeFormat.exact)
                            } else {
                                AnalysisProgress(progress: analysis.progress)
                            }
                        }
                        .padding(.horizontal, Theme.pageMargin)
                        strip
                        caption
                    }
                    // Rows that are easy to touch, but lower on small phones, where the
                    // video would get too little room otherwise.
                    AnglePanel(playback: playback, analysis: analysis, opened: $openedJoint)
                        .frame(height: AnglePanel.height(rows: size.height < 750 ? 40 : size.height < 1000 ? 48 : 60))
                        .padding(.horizontal, Theme.pageMargin)
                    exportButtons
                        .padding(.horizontal, Theme.pageMargin)
                }
                .padding(.top, 10)
                .padding(.bottom, max(insets.bottom, 14) + 2)
                .frame(maxWidth: 700)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// The angles go beside the video, so that both are large.
    private func wideLayout(size: CGSize, insets: EdgeInsets) -> some View {
        HStack(spacing: 12) {
            if controlsVisible {
                VStack(spacing: 8) {
                    closeButton
                    Spacer(minLength: 0)
                    if analysis.isFinished { SpeedPicker(playback: playback, isVertical: true) }
                }
                .frame(width: 64)
                .transition(.opacity)
            }
            VStack(spacing: 8) {
                stage
                if controlsVisible {
                    VStack(spacing: 6) { strip; caption }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            if controlsVisible {
                VStack(spacing: 8) {
                    if analysis.isFinished {
                        PlaybackControls(playback: playback, showsSpeed: false, timeText: TimeFormat.exact)
                    } else {
                        AnalysisProgress(progress: analysis.progress)
                    }
                    AnglePanel(playback: playback, analysis: analysis, opened: $openedJoint)
                        .frame(maxHeight: AnglePanel.height(rows: 100))
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    exportButtons
                }
                .frame(width: (size.width * 0.34).clamped(to: 240...420))
                .transition(.opacity)
            }
        }
        .wideScreenPadding(insets, controlsVisible: controlsVisible)
    }

    // MARK: - Pieces

    private var stage: some View {
        ClipVideo(playback: playback) {
            if let picture = analysis.picture { Image(uiImage: picture).resizable() }
            SkeletonOfMoment(playback: playback, analysis: analysis, marked: openedJoint)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(Theme.modeChange) { controlsVisible.toggle() }
        }
        .accessibilityElement()
        .accessibilityLabel("影片與骨架")
        .accessibilityHint(controlsVisible ? "點兩下隱藏控制列" : "點兩下顯示控制列")
    }

    private var strip: some View {
        Group {
            if analysis.isFinished {
                RangeStrip(playback: playback) { "第 \(TimeFormat.exact($0))" }
            } else {
                AnalysisStrip(playback: playback, progress: analysis.progress)
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 4)
    }

    private var caption: some View {
        Group {
            if analysis.isFinished {
                RangeCaption(playback: playback, tellsWhole: true, momentText: TimeFormat.exact)
            } else {
                Text("每秒分析 10 張畫面，全部在這台裝置上進行").timeScaleStyle()
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 18)
    }

    private var closeButton: some View {
        RoundIconButton(icon: "xmark", label: "關閉") { dismiss() }
    }

    private var exportButtons: some View {
        SkeletonExportButtons(playback: playback, export: export, isPossible: analysis.isFinished && analysis.foundSomebody) {
            export.start(clip, frames: analysis.frames, stretch: playback.isWholeClip ? nil : playback.range)
        }
    }
}

/// The skeleton that belongs to the moment on screen.
private struct SkeletonOfMoment: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let marked: JointPair?

    var body: some View {
        PoseOverlayView(frame: analysis.frame(at: playback.position), marked: marked)
    }
}

// MARK: - While the analysis runs

private struct AnalysisProgress: View {
    let progress: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("分析中").font(.system(size: 17, weight: .semibold))
            Text("\(Int(progress * 100))%").font(.timeFigures(20))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.videoInk)
        .frame(height: Theme.touchSize)
        .accessibilityElement(children: .combine)
    }
}

/// The film strip, bright as far as the analysis has got.
private struct AnalysisStrip: View {
    @ObservedObject var playback: ClipPlayer
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            let layout = RangeStripLayout(width: geo.size.width, duration: playback.duration)
            let reached = layout.handleWidth + layout.trackWidth * progress
            ZStack(alignment: .topLeading) {
                FilmPictures(pictures: playback.stripPictures, layout: layout, height: geo.size.height)
                Color.black.opacity(0.62)
                    .frame(width: max(0, layout.width - layout.handleWidth - reached))
                    .offset(x: reached)
                Capsule()
                    .fill(.white)
                    .frame(width: 4, height: geo.size.height + 8)
                    .offset(x: reached - 2, y: -4)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Export

/// Saves the video with the skeleton to the photo library — all of it, or the chosen stretch.
private struct SkeletonExportButtons: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var export: SkeletonExport
    /// There is a skeleton to draw.
    let isPossible: Bool
    let start: () -> Void

    var body: some View {
        let isWhole = playback.isWholeClip
        HStack(spacing: 10) {
            if !isWhole {
                Button("看全部") { playback.chooseAll() }
                    .buttonStyle(WideButtonStyle(kind: .quiet))
                    .frame(maxWidth: 90)
            }
            Button(action: start) {
                Group {
                    switch export.state {
                    case .ready:
                        WideButtonLabel(title: isWhole ? "匯出骨架影片" : "匯出這一段骨架影片", icon: "square.and.arrow.down", isStacked: false)
                    case .writing(let part):
                        Text("匯出中 \(Int(part * 100))%").monospacedDigit()
                    case .saved:
                        WideButtonLabel(title: "已存到相簿", icon: "checkmark", isStacked: false)
                    }
                }
                // Otherwise the old and the new text lie over each other for a moment.
                .transition(.identity)
                .animation(nil, value: export.state)
            }
            .buttonStyle(WideButtonStyle(kind: isWhole ? .quiet : .main))
            .overlay(alignment: .leading) {
                if case .writing(let part) = export.state {
                    GeometryReader { geo in
                        Color.white.opacity(0.22).frame(width: geo.size.width * part)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
                    .allowsHitTesting(false)
                }
            }
            .allowsHitTesting(!isWriting)
            .disabled(!isPossible)
        }
    }

    private var isWriting: Bool {
        if case .writing = export.state { return true }
        return false
    }
}
