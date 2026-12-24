import AVFoundation
import SwiftUI

/// The capture screen: the camera as it was a few seconds ago, with the footage of
/// the last half minute on a strip below. Touching the strip (or 回放) replays it at
/// once, while the camera goes on recording. Owns the camera while it is on screen.
///
/// The big picture is always shown whole and never covered by the controls. Tapping
/// it hides them, and it grows into the space.
struct CaptureView: View {
    @StateObject private var camera = CameraManager()
    @AppStorage(AppSettings.Key.defaultDelay) private var defaultDelay: Double = AppSettings.defaultDelay
    @AppStorage(AppSettings.Key.recordingFPS) private var recordingFPS: Int = AppSettings.defaultRecordingFPS
    @AppStorage(AppSettings.Key.defaultCamera) private var defaultCamera: String = AppSettings.defaultCamera
    @AppStorage(AppSettings.Key.quickSaveSeconds) private var quickSaveSeconds: Double = AppSettings.quickSaveSeconds
    /// The delay on this visit. Changing it here does not change the setting.
    @State private var delay: Double = AppSettings.defaultDelay
    @State private var isMirrored = false
    @State private var controlsVisible = true
    /// When the replay was last opened or closed (see `isSettled`).
    @State private var modeChangedAt = Date.distantPast
    /// Where the user left the live window, and how large.
    @State private var livePlace = LivePreviewWindow.Place()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VideoScreen(controlsVisible: controlsVisible) { isWide, size, insets in
            if isWide { wideLayout(insets: insets) } else { tallLayout(width: size.width, insets: insets) }
            if camera.replay == nil {
                LivePreviewWindow(live: camera.livePicture, isMirrored: isMirrored, screen: size, insets: insets, place: $livePlace)
                    .transition(.opacity)
            }
        }
        .onAppear(perform: start)
        .onDisappear { camera.stop() }
        // The phone usually sits on a tripod, untouched.
        .keepsScreenOn(while: true)
        .onChange(of: delay) { _, new in camera.setDelay(new) }
        .onChange(of: camera.currentPosition) { _, _ in isMirrored = false }
        .onChange(of: camera.replay == nil) { _, _ in modeChangedAt = .now }
        .onChange(of: camera.activeFPS) { _, _ in
            // The buffer is shorter at high frame rates; keep the delay inside it.
            delay = min(delay, delayLimits.upperBound)
            camera.setDelay(delay)
        }
        .task(id: camera.showSuccess) {
            // "已存到片段庫" on the save button, for a moment.
            guard camera.showSuccess else { return }
            try? await Task.sleep(for: .seconds(SaveButtonState.savedNoticeSeconds))
            if !Task.isCancelled { camera.showSuccess = false }
        }
        .sensoryFeedback(.success, trigger: camera.showSuccess) { _, new in new }
        .alert("儲存失敗", isPresented: Binding(
            get: { camera.saveError != nil },
            set: { if !$0 { camera.saveError = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text("影片沒有存成功，請再按一次儲存。\n（\(camera.saveError ?? "")）")
        }
    }

    private func start() {
        delay = defaultDelay
        camera.setDelay(delay)
        camera.applyFPSSetting(recordingFPS)
        camera.currentPosition = (defaultCamera == AppSettings.Camera.front) ? .front : .back
        isMirrored = false
        camera.checkPermissions()
    }

    // MARK: - Upright layout

    private func tallLayout(width: CGFloat, insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            TallStage(insets: insets, controlsVisible: controlsVisible, aspect: 9 / 16) {
                stage
            } left: { _ in
                backButton
            } right: { areBeside in
                if camera.replay == nil {
                    mirrorButton
                    cameraButton
                } else {
                    CameraMeanwhile(isPaused: camera.isStalled, isNarrow: areBeside)
                }
            }
            .overlay(alignment: .top) {
                fpsNotice.padding(.top, insets.top + Theme.touchSize + 20)
            }

            if controlsVisible {
                VStack(spacing: 10) {
                    // The marker (live) and the playback buttons (replay) are equally
                    // high, so the picture does not change size between the two.
                    VStack(spacing: 6) {
                        if let replay = camera.replay {
                            PlaybackControls(playback: replay) { ReplayText.ago(replay.duration - $0) }
                                .padding(.horizontal, Theme.pageMargin)
                        }
                        timeline(isWide: false)
                    }
                    HStack(spacing: 10) {
                        if let replay = camera.replay {
                            Button("回到延遲畫面") { closeReplay() }
                                .buttonStyle(WideButtonStyle(kind: .quiet))
                            SaveRangeButton(state: saveState, player: replay, isWide: false) { camera.saveReplayRange() }
                        } else {
                            ReplayButton(isEnabled: camera.canReplay, isWide: false, action: openReplay)
                                .frame(maxWidth: width * 0.34)
                            quickSaveButton(isWide: false)
                        }
                    }
                    .padding(.horizontal, Theme.pageMargin)
                }
                .padding(.top, 10)
                .padding(.bottom, max(insets.bottom, 14) + 2)
                .frame(maxWidth: 700)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Wide layout

    /// The buttons go beside the picture, where there is room anyway; only the strip
    /// takes away some of its height.
    private func wideLayout(insets: EdgeInsets) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if controlsVisible {
                    VStack(spacing: 12) {
                        backButton
                        Spacer(minLength: 0)
                        if let replay = camera.replay {
                            SpeedPicker(playback: replay, isVertical: true)
                        } else {
                            mirrorButton
                            cameraButton
                        }
                    }
                    .frame(width: 64)
                    .transition(.opacity)
                }

                stage
                    // On the left: the live window is at the upper right.
                    .overlay(alignment: .topLeading) { fpsNotice.padding(8) }

                if controlsVisible {
                    VStack(spacing: 10) {
                        if let replay = camera.replay {
                            FrameStepButtons(playback: replay, isVertical: true)
                            Spacer(minLength: 0)
                            SaveRangeButton(state: saveState, player: replay, isWide: true) { camera.saveReplayRange() }
                        } else {
                            Spacer(minLength: 0)
                            ReplayButton(isEnabled: camera.canReplay, isWide: true, action: openReplay)
                            quickSaveButton(isWide: true)
                        }
                    }
                    .frame(width: 96)
                    .transition(.opacity)
                }
            }
            if controlsVisible {
                timeline(isWide: true)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .wideScreenPadding(insets, controlsVisible: controlsVisible)
    }

    // MARK: - The picture

    private var stage: some View {
        BigPicture(camera: camera, delayed: camera.delayedPicture, delay: delay,
                   isMirrored: isMirrored, controlsVisible: controlsVisible)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(Theme.modeChange) { controlsVisible.toggle() }
            }
    }

    // MARK: - Controls shared by both layouts

    /// One level up: from the replay to the delayed picture, from there to the page before.
    private var backButton: some View {
        RoundIconButton(icon: camera.replay == nil ? "chevron.left" : "xmark",
                        label: camera.replay == nil ? "返回" : "回到延遲畫面") {
            if camera.replay != nil { closeReplay() } else if isSettled { dismiss() }
        }
    }

    private var mirrorButton: some View {
        RoundIconButton(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                        label: "左右翻轉", isOn: isMirrored) { isMirrored.toggle() }
    }

    private var cameraButton: some View {
        RoundIconButton(icon: "arrow.triangle.2.circlepath.camera", label: "切換鏡頭") { camera.switchCamera() }
    }

    private func timeline(isWide: Bool) -> some View {
        CaptureTimeline(camera: camera, delay: $delay, delayLimits: delayLimits, saveSpan: saveSpan,
                        isMirrored: isMirrored, isWide: isWide)
    }

    private func quickSaveButton(isWide: Bool) -> some View {
        QuickSaveButton(state: saveState, seconds: $quickSaveSeconds, window: camera.bufferSeconds, isWide: isWide) {
            camera.saveJustSeen(seconds: min(quickSaveSeconds, camera.bufferSeconds))
        }
    }

    /// Says that the chosen frame rate is not available, for five seconds.
    @ViewBuilder private var fpsNotice: some View {
        if let notice = camera.fpsNotice {
            Text(notice)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.navy)
                .padding(.horizontal, 14).frame(minHeight: 34)
                .background(Theme.favourite, in: Capsule())
                .transition(.opacity)
                .task {
                    try? await Task.sleep(for: .seconds(5))
                    // Cancelled when the phone is turned: the notice goes on in the other layout.
                    if !Task.isCancelled { withAnimation { camera.fpsNotice = nil } }
                }
        }
    }

    private func openReplay() {
        guard isSettled else { return }
        withAnimation(Theme.modeChange) { camera.startReplay() }
    }

    private func closeReplay() {
        guard isSettled else { return }
        withAnimation(Theme.modeChange) { camera.endReplay() }
    }

    /// False for a moment after the replay was opened or closed. Another button lies under
    /// the finger then. The second tap of a double tap on ✕ would hit 返回, and leaving the
    /// page throws away everything collected so far.
    private var isSettled: Bool { Date.now.timeIntervalSince(modeChangedAt) > 0.5 }

    // MARK: - Rules (see CaptureScreenMath)

    private var delayLimits: ClosedRange<Double> {
        CaptureScreenMath.delayRange(maxDelay: camera.maxDelay)
    }

    private var saveSpan: ClosedRange<Double> {
        CaptureScreenMath.quickSaveSpan(length: min(quickSaveSeconds, camera.bufferSeconds), delay: delay,
                                        buffered: min(camera.bufferDuration, camera.bufferSeconds))
    }

    private var saveState: SaveButtonState {
        // What a replay shows stays available even when the camera has stopped.
        CaptureScreenMath.saveButtonState(bufferFrameCount: camera.replay?.frames.count ?? camera.bufferFrameCount,
                                          isSaving: camera.isSaving, justSaved: camera.showSuccess)
    }
}

/// Shown during a replay: the camera goes on recording. Unless it is paused.
private struct CameraMeanwhile: View {
    let isPaused: Bool
    let isNarrow: Bool

    var body: some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Circle().fill(isPaused ? Theme.videoInkSoft : Theme.live).frame(width: 8, height: 8)
            if isPaused {
                Text(isNarrow ? "相機\n暫停中" : "相機暫停中")
            } else {
                Text(isNarrow ? "仍在\n錄影" : "仍在錄影")
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, isNarrow ? 0 : 12)
        .frame(minHeight: isNarrow ? nil : Theme.touchSize)
        .background { if !isNarrow { Capsule().fill(.ultraThinMaterial).frame(height: 32) } }
        .padding(.top, isNarrow ? 10 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPaused ? "相機暫停中" : "相機仍在錄影")
        .transition(.opacity)
    }
}
