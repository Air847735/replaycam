import SwiftUI

/// Plays one clip, to be looked at closely: slowly, picture by picture, or just a stretch
/// of it going round. That stretch can be saved as a clip of its own. Works with the same
/// strip and buttons as the replay on the capture screen.
struct PlayerView: View {
    let clip: SavedClip

    /// Not observed here, only by the pieces that show it: it changes with every picture,
    /// and a menu that is rebuilt while it is open does not react to touches.
    @State private var playback: ClipPlayer
    @ObservedObject private var store = ClipStore.shared
    @Environment(\.clipAnalysisPage) private var analysisPage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var controlsVisible = true
    /// Width of the video divided by its height.
    @State private var aspect: CGFloat
    @State private var saveState = SaveButtonState.ready
    @State private var saveError: String?
    @State private var showsAnalysis = false
    @State private var clipsToShare: ClipSelection?
    @State private var clipsToMove: ClipSelection?
    @State private var clipsToDelete: ClipSelection?

    init(clip: SavedClip) {
        self.clip = clip
        _playback = State(initialValue: ClipPlayer(url: clip.url))
        _aspect = State(initialValue: (ClipPictures.ready(for: clip.url)?.size ?? .zero).aspect)
    }

    var body: some View {
        VideoScreen(controlsVisible: controlsVisible) { isWide, _, insets in
            if isWide { wideLayout(insets: insets) } else { tallLayout(insets: insets) }
        }
        .onAppear { playback.start() }
        .onDisappear { playback.stop() }
        .onReceive(playback.$videoSize) { if let size = $0 { aspect = size.aspect } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { playback.resumeAfterInterruption() }
        }
        .sensoryFeedback(.success, trigger: saveState) { _, new in new == .saved }
        .fullScreenCover(isPresented: $showsAnalysis) { analysisPage?(clip) }
        .modifier(ClipDialogs(toShare: $clipsToShare, toMove: $clipsToMove, toDelete: $clipsToDelete) {
            // Deleted: there is nothing left to show.
            if !store.clips.contains(where: { $0.id == clip.id }) { dismiss() }
        })
        .alert("儲存失敗", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("確定", role: .cancel) {}
        } message: {
            Text("這一段沒有存成功，請再試一次。\n（\(saveError ?? "")）")
        }
    }

    // MARK: - Layouts

    private func tallLayout(insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            TallStage(insets: insets, controlsVisible: controlsVisible, aspect: aspect) {
                stage
            } left: { areBeside in
                closeButton
                ClipTitle(clip: clip, isUnderButton: areBeside)
            } right: { _ in
                starButton
                moreMenu
            }
            if controlsVisible {
                VStack(spacing: 10) {
                    VStack(spacing: 6) {
                        PlaybackControls(playback: playback, timeText: TimeFormat.exact)
                            .padding(.horizontal, Theme.pageMargin)
                        strip
                        RangeCaption(playback: playback, tellsWhole: true, momentText: TimeFormat.exact)
                            .padding(.horizontal, 20)
                            .frame(height: 18)
                    }
                    actions(isWide: false)
                        .padding(.horizontal, Theme.pageMargin)
                }
                .padding(.top, 10)
                .padding(.bottom, max(insets.bottom, 14) + 2)
                .frame(maxWidth: 700)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func wideLayout(insets: EdgeInsets) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if controlsVisible {
                    VStack(spacing: 8) {
                        closeButton
                        starButton
                        moreMenu
                        Spacer(minLength: 0)
                        SpeedPicker(playback: playback, isVertical: true)
                    }
                    .frame(width: 64)
                    .transition(.opacity)
                }
                stage
                if controlsVisible {
                    VStack(spacing: 8) {
                        FrameStepButtons(playback: playback, isVertical: true)
                        Spacer(minLength: 0)
                        actions(isWide: true)
                    }
                    .frame(width: 96)
                    .transition(.opacity)
                }
            }
            if controlsVisible {
                strip
                    .timeScale {
                        RangeEdgeText(playback: playback, edge: .start, momentText: TimeFormat.exact)
                    } end: {
                        RangeEdgeText(playback: playback, edge: .end, momentText: TimeFormat.exact)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .wideScreenPadding(insets, controlsVisible: controlsVisible)
    }

    // MARK: - Pieces

    private var stage: some View {
        ClipVideo(playback: playback)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(Theme.modeChange) { controlsVisible.toggle() }
            }
            .accessibilityElement()
            .accessibilityLabel("影片，\(name)")
            .accessibilityHint(controlsVisible ? "點兩下隱藏控制列" : "點兩下顯示控制列")
    }

    private var strip: some View {
        RangeStrip(playback: playback) { "第 \(TimeFormat.exact($0))" }
            .frame(height: 52)
            .padding(.horizontal, 4)
    }

    private var name: String {
        "\(ClipGrouping.dayTitle(clip.date)) \(clip.date.formatted(.dateTime.hour().minute()))"
    }

    private var closeButton: some View {
        RoundIconButton(icon: "xmark", label: "關閉") { dismiss() }
    }

    private var starButton: some View {
        let isFavourite = store.isFavorite(clip)
        return RoundIconButton(icon: isFavourite ? "star.fill" : "star", label: isFavourite ? "取消最愛" : "加入最愛",
                               color: isFavourite ? Theme.favourite : Theme.videoInk) { store.toggleFavorite(clip) }
    }

    private var moreMenu: some View {
        Menu {
            Button { open { clipsToMove = ClipSelection([clip]) } } label: { Label("移至資料夾", systemImage: "folder") }
            Button(role: .destructive) { open { clipsToDelete = ClipSelection([clip]) } } label: { Label("刪除", systemImage: "trash") }
                .tint(Theme.danger)
        } label: {
            RoundIcon(icon: "ellipsis")
        }
        .accessibilityLabel("更多")
    }

    private func actions(isWide: Bool) -> some View {
        PlayerActions(playback: playback, saveState: saveState, isWide: isWide,
                      share: { open { clipsToShare = ClipSelection([clip]) } },
                      analyse: analysisPage == nil ? nil : { open { showsAnalysis = true } },
                      saveStretch: saveStretch)
    }

    // MARK: - Doing things

    /// Whatever opens on top of the player, the video waits meanwhile.
    private func open(_ something: () -> Void) {
        playback.pause()
        something()
    }

    private func saveStretch() {
        let stretch = playback.range
        saveState = .saving
        // Goes on even if the player is closed, or the app left for a moment.
        let extraTime = BackgroundTime(name: "ReplayCam.trim")
        Task {
            do {
                let part = try await ClipTrimmer.save(stretch, of: clip)
                store.add(part, nextTo: clip)
                saveState = .saved
                try? await Task.sleep(for: .seconds(SaveButtonState.savedNoticeSeconds))
                if saveState == .saved { saveState = .ready }
            } catch {
                saveError = error.localizedDescription
                saveState = .ready
            }
            extraTime.end()
        }
    }
}

/// Which clip this is, beside or below the close button. Two short lines, so that the
/// middle of the picture stays free: that is where the head of a person standing upright is.
private struct ClipTitle: View {
    let clip: SavedClip
    let isUnderButton: Bool

    var body: some View {
        VStack(alignment: isUnderButton ? .center : .leading, spacing: 1) {
            Text(ClipGrouping.dayTitle(clip.date)).font(.system(size: 11, weight: .medium)).opacity(0.8)
            Text(clip.date, format: .dateTime.hour().minute()).font(.system(size: 14, weight: .semibold))
        }
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, isUnderButton ? 4 : 10)
        .frame(height: isUnderButton ? nil : Theme.touchSize)
        .background { if !isUnderButton { Capsule().fill(.ultraThinMaterial) } }
        .accessibilityElement(children: .combine)
    }
}

/// What can be done with the whole clip — or, once a stretch of it is chosen, with that.
private struct PlayerActions: View {
    @ObservedObject var playback: ClipPlayer
    let saveState: SaveButtonState
    let isWide: Bool
    let share: () -> Void
    /// Nil where there is no analysis to open.
    let analyse: (() -> Void)?
    let saveStretch: () -> Void

    var body: some View {
        let layout = isWide ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if playback.isWholeClip, saveState == .ready {
                Button(action: share) {
                    WideButtonLabel(title: "匯出影片", icon: "square.and.arrow.up", isStacked: isWide)
                }
                .buttonStyle(WideButtonStyle(kind: .quiet, height: isWide ? 60 : 52))
                if let analyse {
                    Button(action: analyse) {
                        WideButtonLabel(title: "骨架分析", icon: "figure.run", isStacked: isWide)
                    }
                    .buttonStyle(WideButtonStyle(kind: .quiet, height: isWide ? 60 : 52))
                }
            } else {
                let length = TimeFormat.exact(playback.range.upperBound - playback.range.lowerBound)
                Button("看全部") { playback.chooseAll() }
                    .buttonStyle(WideButtonStyle(kind: .quiet, height: isWide ? Theme.touchSize : 52))
                    .frame(maxWidth: 120)
                Button(action: saveStretch) {
                    // Upright, the length is written under the strip.
                    SaveLabel(state: saveState, action: "另存這一段", isStacked: isWide, length: isWide ? length : nil)
                }
                .buttonStyle(WideButtonStyle(kind: .main, height: isWide ? 92 : 52))
                .allowsHitTesting(saveState.isEnabled && !playback.isWholeClip)
                .accessibilityValue(length)
            }
        }
    }
}
