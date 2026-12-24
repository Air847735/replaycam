import SwiftUI

/// The analysis of one clip: the video with the skeleton over it and the angles and speeds the
/// user wants to see below, with the same strip and buttons as in the player.
///
/// The video plays at its normal speed while the analysis is still running ahead of it; what
/// has not been analysed yet is dark on the strip. The pictures being analysed are not shown
/// on purpose: they looked like the whole video being played too fast once.
struct PoseAnalysisResultView: View {
    let clip: SavedClip

    /// Not observed here, only by the pieces that show it: it changes with every picture.
    @State private var playback: ClipPlayer
    @StateObject private var analysis = PoseAnalysis()
    @StateObject private var export = SkeletonExport()
    @State private var controlsVisible = true
    /// Width of the video divided by its height.
    @State private var aspect: CGFloat
    /// What is shown below the video, if it was changed for this one; otherwise the usual.
    @State private var changedChoice: ReadingChoice?
    @AppStorage(AppSettings.Key.shownReadings) private var usualChoice = ReadingChoice.standard
    @State private var isChoosing = false
    /// The row shown with its curves; nil: the table.
    @State private var openedRow: ReadingRow?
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
        .onAppear {
            playback.ready = analysis.ready
            playback.start()
        }
        .onDisappear { playback.stop() }
        .onReceive(playback.$videoSize) { if let size = $0 { aspect = size.aspect } }
        .onReceive(analysis.$ready) { playback.ready = $0 }
        .task { await analysis.run(on: clip.url) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { playback.resumeAfterInterruption() }
        }
        .keepsScreenOn(while: !analysis.isFinished || export.isWriting)
        .sensoryFeedback(.success, trigger: export.state) { _, new in new == .saved }
        .sheet(isPresented: $isChoosing) {
            ReadingChooserSheet(choice: Binding(get: { choice }, set: { changedChoice = $0 }), usual: $usualChoice)
        }
    }

    private var choice: ReadingChoice { changedChoice ?? usualChoice }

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
                        PlaybackControls(playback: playback, timeText: TimeFormat.exact)
                            .padding(.horizontal, Theme.pageMargin)
                        strip
                        caption
                    }
                    panel
                        .frame(height: panelHeight(on: size))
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
                    SpeedPicker(playback: playback, isVertical: true)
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
                    PlaybackControls(playback: playback, showsSpeed: false, timeText: TimeFormat.exact)
                    panel
                        .frame(maxHeight: needsRoom ? 400 : ReadingTableLayout(choice.groups).height(rows: 100))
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
            SkeletonOfMoment(playback: playback, analysis: analysis, marked: openedRow)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(Theme.modeChange) { controlsVisible.toggle() }
        }
        .accessibilityElement()
        .accessibilityLabel("影片與骨架")
        .accessibilityHint(controlsVisible ? "點兩下隱藏控制列" : "點兩下顯示控制列")
    }

    private var panel: some View {
        ReadingPanel(playback: playback, analysis: analysis, groups: choice.groups, opened: $openedRow) { isChoosing = true }
    }

    /// Something else than the table is shown: one row with its curves, or that nobody was found.
    private var needsRoom: Bool { openedRow != nil || analysis.isFinished && !analysis.foundSomebody }

    private func panelHeight(on screen: CGSize) -> CGFloat {
        // Rows that are easy to touch, but lower on small phones, where the video would get too
        // little room otherwise.
        let usualRow: CGFloat = screen.height < 750 ? 40 : screen.height < 1000 ? 48 : 60
        let table = ReadingTableLayout(choice.groups).height(usualRow: usualRow, screen: screen.height)
        return needsRoom ? max(table, ReadingTableLayout.headerHeight + 4 * usualRow) : table
    }

    private var strip: some View {
        RangeStrip(playback: playback, readyUntil: analysis.ready?.until) { "第 \(TimeFormat.exact($0))" }
            .frame(height: 52)
            .padding(.horizontal, 4)
    }

    private var caption: some View {
        RangeCaption(playback: playback, tellsWhole: true,
                     note: analysis.isFinished ? nil : "分析中 \(Int(analysis.progress * 100))%", momentText: TimeFormat.exact)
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
    let marked: ReadingRow?

    var body: some View {
        PoseOverlayView(frame: analysis.frame(at: playback.position), marks: (marked?.readings ?? []).compactMap { reading in
            analysis.value(of: reading, at: playback.position).map { PoseOverlayView.Mark(reading: reading, value: $0) }
        })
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
            .allowsHitTesting(!export.isWriting)
            .disabled(!isPossible)
        }
    }
}
