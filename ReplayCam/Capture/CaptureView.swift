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
    /// Where the user left the live window, and how large.
    @State private var livePlace = LivePreviewWindow.Place()
    @Environment(\.dismiss) private var dismiss

    private static let modeChange = Animation.easeInOut(duration: 0.25)

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                              height: geo.size.height + insets.top + insets.bottom)
            ZStack {
                Color.black
                if full.width > full.height {
                    wideLayout(insets: insets)
                } else {
                    tallLayout(insets: insets)
                }
                if camera.replay == nil {
                    LivePreviewWindow(live: camera.livePicture, isMirrored: isMirrored, containerSize: full, place: $livePlace)
                        .transition(.opacity)
                }
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .onAppear(perform: start)
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            camera.stop()
        }
        .onChange(of: delay) { _, new in camera.setDelay(new) }
        .onChange(of: camera.currentPosition) { _, _ in isMirrored = false }
        .onChange(of: camera.activeFPS) { _, _ in
            // The buffer is shorter at high frame rates; keep the delay inside it.
            delay = min(delay, delayLimits.upperBound)
            camera.setDelay(delay)
        }
        .task(id: camera.showSuccess) {
            // "已存到片段庫" on the save button, for a moment.
            guard camera.showSuccess else { return }
            try? await Task.sleep(for: .seconds(CaptureScreenMath.savedNoticeSeconds))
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
        camera.cameraPosition = (defaultCamera == AppSettings.Camera.front) ? .front : .back
        isMirrored = false
        camera.checkPermissions()
        // Keep the screen on: the phone usually sits on a tripod, untouched.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    // MARK: - Upright layout

    private func tallLayout(insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            stage
                .overlay(alignment: .top) {
                    VStack(spacing: 10) {
                        if controlsVisible { topBar }
                        fpsNotice
                    }
                    .padding(.top, insets.top + 8)
                    .padding(.horizontal, 28)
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
                                .frame(maxWidth: 140)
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
                            WideSpeedPicker(player: replay)
                        } else {
                            mirrorButton
                            cameraButton
                        }
                    }
                    .frame(width: 64)
                    .transition(.opacity)
                }

                stage
                    .overlay(alignment: .top) { fpsNotice.padding(.top, 8) }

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
        .padding(.top, controlsVisible ? max(insets.top, 10) : 0)
        .padding(.bottom, controlsVisible ? max(insets.bottom, 10) : 0)
        .padding(.leading, controlsVisible ? max(insets.leading, 12) : 0)
        .padding(.trailing, controlsVisible ? max(insets.trailing, 12) : 0)
    }

    // MARK: - The picture

    private var stage: some View {
        BigPicture(camera: camera, delayed: camera.delayedPicture, delay: delay,
                   isMirrored: isMirrored, controlsVisible: controlsVisible)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(Self.modeChange) { controlsVisible.toggle() }
            }
    }

    // MARK: - Controls shared by both layouts

    private var topBar: some View {
        HStack(spacing: 10) {
            backButton
            Spacer()
            if camera.replay == nil {
                mirrorButton
                cameraButton
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Theme.live).frame(width: 8, height: 8)
                    Text("相機持續錄影中")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).frame(height: 32)
                .background(.ultraThinMaterial, in: Capsule())
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: Theme.touchSize)
        .transition(.opacity)
    }

    /// One level up: from the replay to the delayed picture, from there to the page before.
    private var backButton: some View {
        RoundIconButton(icon: camera.replay == nil ? "chevron.left" : "xmark",
                        label: camera.replay == nil ? "返回" : "回到延遲畫面") {
            if camera.replay == nil { dismiss() } else { closeReplay() }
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
                    withAnimation { camera.fpsNotice = nil }
                }
        }
    }

    private func openReplay() {
        withAnimation(Self.modeChange) { camera.startReplay() }
    }

    private func closeReplay() {
        withAnimation(Self.modeChange) { camera.endReplay() }
    }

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

/// The three speeds one above the other, for the wide layout.
private struct WideSpeedPicker: View {
    @ObservedObject var player: ReplayPlayer

    var body: some View {
        VStack(spacing: 0) {
            ForEach(PlaybackSpeed.allCases) { choice in
                let isChosen = choice == player.speed
                Button { player.speed = choice } label: {
                    Text(choice.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isChosen ? Theme.navy : Theme.videoInkSoft)
                        .frame(width: 44, height: 34)
                        .background(isChosen ? Color.white : .clear, in: Capsule())
                        .frame(width: 52, height: Theme.touchSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel(choice.spokenTitle)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .background(Theme.videoFill, in: RoundedRectangle(cornerRadius: 24))
    }
}
