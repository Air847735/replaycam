import AVFoundation
import SwiftUI

/// The capture screen: the delayed picture full-screen, the live window on top,
/// and the control bar. Owns the camera for as long as it is on screen.
struct ContentView: View {
    @StateObject private var camera = CameraManager()
    @AppStorage(AppSettings.Key.defaultDelay) private var defaultDelay: Double = AppSettings.defaultDelay
    @AppStorage(AppSettings.Key.recordingFPS) private var recordingFPS: Int = AppSettings.defaultRecordingFPS
    @AppStorage(AppSettings.Key.defaultCamera) private var defaultCamera: String = AppSettings.defaultCamera
    @State private var selectedDelay: Double = AppSettings.defaultDelay   // local copy, does not write back to AppStorage
    @State private var saveDuration: Double = 10.0
    @State private var isMirrored: Bool = false

    @State private var controlsVisible = true
    @Environment(\.dismiss) private var dismiss

    /// Limits follow the frame rate the camera is really running at.
    private var saveRange: ClosedRange<Double> {
        CaptureScreenMath.saveRange(fps: camera.activeFPS)
    }

    private var delayRange: ClosedRange<Double> {
        CaptureScreenMath.delayRange(maxDelay: camera.maxDelay)
    }

    /// What to show while there is no delayed picture.
    private var feedStatus: DelayedFeedStatus {
        CaptureScreenMath.feedStatus(
            isRunning: camera.isRunning, isStalled: camera.isStalled,
            delay: selectedDelay, bufferDuration: camera.bufferDuration,
            errorMessage: camera.errorMessage, interruptionMessage: camera.interruptionMessage
        )
    }

    var body: some View {
        ZStack {
            // Full-bleed layer: video, control panel, live preview.
            GeometryReader { geo in
                let insets = geo.safeAreaInsets
                ZStack {
                    // ── Delayed feed ────────────────────────────────────────────
                    DelayedFeedView(image: camera.delayedImage, isMirrored: isMirrored,
                                    status: feedStatus, size: geo.size)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                controlsVisible.toggle()
                            }
                        }

                    // ── Collapsed hint ──────────────────────────────────────────
                    if !controlsVisible {
                        VStack {
                            Spacer()
                            Text("⏱ \(Int(selectedDelay))s")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(.ultraThinMaterial, in: Capsule())
                                .padding(.bottom, 20)
                        }
                        .transition(.opacity)
                    }

                    // ── Control panel ───────────────────────────────────────────
                    if controlsVisible {
                        VStack {
                            Spacer()
                            CaptureControlPanel(
                                delay: $selectedDelay,
                                saveDuration: $saveDuration,
                                isMirrored: $isMirrored,
                                delayRange: delayRange,
                                saveRange: saveRange,
                                saveState: CaptureScreenMath.saveButtonState(
                                    bufferFrameCount: camera.bufferFrameCount, isSaving: camera.isSaving),
                                safeAreaInsets: insets,
                                onSwitchCamera: { camera.switchCamera() },
                                onSave: {
                                    camera.saveRecentFrames(duration: CaptureScreenMath.saveLength(
                                        requested: saveDuration, bufferDuration: camera.bufferDuration))
                                }
                            )
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // ── Draggable realtime preview ──────────────────────────────
                    LivePreviewWindow(image: camera.realtimeImage, isMirrored: isMirrored,
                                      containerSize: geo.size)
                }
            }
            .ignoresSafeArea()

            // Safe-area layer: stays clear of the status bar / Dynamic Island.
            topChrome
        }
        .onAppear {
            selectedDelay = defaultDelay
            camera.setDelay(selectedDelay)
            camera.applyFPSSetting(recordingFPS)
            camera.cameraPosition = (defaultCamera == AppSettings.Camera.front) ? .front : .back
            isMirrored = false
            camera.checkPermissions()
            saveDuration = min(saveDuration, saveRange.upperBound)
            // Keep the screen on: the phone usually sits on a tripod, untouched.
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            camera.stop()
        }
        .onChange(of: selectedDelay) { _, newVal in camera.setDelay(newVal) }
        .onChange(of: camera.currentPosition) { _, _ in
            isMirrored = false
        }
        .onChange(of: camera.activeFPS) { _, _ in
            // The buffer is shorter at high frame rates; keep the sliders inside it.
            selectedDelay = min(selectedDelay, delayRange.upperBound)
            saveDuration  = min(saveDuration, saveRange.upperBound)
            camera.setDelay(selectedDelay)
        }
        .alert("儲存成功", isPresented: $camera.showSuccess) {
            Button("確定", role: .cancel) {}
        } message: {
            Text("影片已儲存到 App 內的「日期記錄」")
        }
        .alert("儲存失敗", isPresented: Binding(
            get: { camera.saveError != nil },
            set: { if !$0 { camera.saveError = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text("影片沒有存成功，請再按一次儲存。\n（\(camera.saveError ?? "")）")
        }
    }

    // MARK: - Top chrome (kept inside the safe area)

    /// Back button and notices. Unlike the full-bleed video behind it, this layer
    /// respects the safe area, so it always sits below the status bar / Dynamic
    /// Island (and beside it in landscape) on every device. Empty areas of the
    /// stack let touches through to the layer below.
    private var topChrome: some View {
        VStack(spacing: 10) {
            HStack {
                if controlsVisible {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 48, height: 48)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.3), radius: 4)
                    }
                    .accessibilityLabel("返回")
                }
                Spacer()
            }
            .frame(height: 48)

            if let notice = camera.fpsNotice {
                Text(notice)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.orange.opacity(0.9), in: Capsule())
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(5))
                        withAnimation { camera.fpsNotice = nil }
                    }
            }

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}
