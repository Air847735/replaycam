import SwiftUI

/// The big picture on the capture screen: the replay, the delayed picture, or — while
/// there is none — why.
struct BigPicture: View {
    @ObservedObject var camera: CameraManager
    @ObservedObject var delayed: CameraPicture
    let delay: Double
    let isMirrored: Bool
    let controlsVisible: Bool

    var body: some View {
        ZStack {
            Color.black
            // No cross-fade between the two: it would darken the picture for a moment.
            if let replay = camera.replay {
                ReplayPicture(player: replay, before: delayed.image, isMirrored: isMirrored)
                    .transition(.identity)
            } else if let image = delayed.image {
                WholePicture(image: image, isMirrored: isMirrored)
                    .transition(.identity)
            } else {
                FeedPlaceholder(status: status, live: camera.livePicture, isMirrored: isMirrored)
            }
        }
        .overlay(alignment: .bottom) {
            if !controlsVisible, camera.replay == nil, delayed.image != nil {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(Int(delay))").font(.timeFigures(24))
                    Text("秒前").font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 40)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 28)
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        // Without a picture there is a message instead, perhaps with a button.
        .accessibilityElement(children: hasPicture ? .ignore : .contain)
        .accessibilityLabel(camera.replay != nil ? "回放畫面" : hasPicture ? "延遲 \(Int(delay)) 秒的畫面" : "")
        .accessibilityHint(controlsVisible ? "點兩下隱藏控制列" : "點兩下顯示控制列")
    }

    private var hasPicture: Bool { camera.replay != nil || delayed.image != nil }

    private var status: DelayedFeedStatus {
        CaptureScreenMath.feedStatus(
            isRunning: camera.isRunning, isStalled: camera.isStalled,
            delay: delay, bufferDuration: camera.bufferDuration,
            errorMessage: camera.errorMessage, interruptionMessage: camera.interruptionMessage
        )
    }
}

/// A picture shown whole — exactly what a saved clip will contain, nothing cut off.
struct WholePicture: View {
    let image: UIImage
    let isMirrored: Bool

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// The picture of a running replay. Drives its playback.
struct ReplayPicture: View {
    @ObservedObject var player: ReplayPlayer
    /// Shown until the first replay picture has been decoded.
    let before: UIImage?
    let isMirrored: Bool

    var body: some View {
        ZStack {
            Color.clear
            if let image = player.picture ?? before {
                WholePicture(image: image, isMirrored: isMirrored)
            }
        }
        .onScreenRefresh { player.tick(elapsed: $0) }
    }
}

/// Shown while there is no delayed picture: the camera's live picture, dimmed, so the
/// phone can be set up meanwhile, and on top of it why there is nothing yet.
struct FeedPlaceholder: View {
    let status: DelayedFeedStatus
    @ObservedObject var live: CameraPicture
    let isMirrored: Bool

    var body: some View {
        ZStack {
            if let image = live.image, showsLivePicture {
                WholePicture(image: image, isMirrored: isMirrored)
                    .opacity(0.4)
            }
            message
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var showsLivePicture: Bool {
        switch status {
        case .countdown, .loading: return true
        case .starting, .stalled:  return false
        }
    }

    @ViewBuilder private var message: some View {
        switch status {
        case .starting(let error) where error.isEmpty:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large).tint(.white)
                Text("相機啟動中").font(.system(size: 17, weight: .semibold))
            }
        case .starting(let error):
            VStack(spacing: 12) {
                Image(systemName: "video.slash").font(.system(size: 40))
                Text("相機無法啟動").font(.system(size: 20, weight: .semibold))
                Text(error).font(.system(size: 15)).foregroundStyle(Theme.videoInkSoft)
                if CaptureMessages.isFixedInSettings(error), let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link("開啟設定", destination: settings)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 24).frame(height: 48)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.buttonRadius))
                        .padding(.top, 8)
                }
            }
        case .stalled(let reason):
            VStack(spacing: 12) {
                Image(systemName: "pause.circle").font(.system(size: 40))
                Text("相機暫停中").font(.system(size: 20, weight: .semibold))
                Text(reason).font(.system(size: 15)).foregroundStyle(Theme.videoInkSoft)
            }
        case .countdown(let seconds):
            VStack(spacing: 0) {
                Text("\(seconds)")
                    .font(.timeFigures(140, weight: .heavy))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeInOut(duration: 0.35), value: seconds)
                Text("秒後顯示延遲畫面").font(.system(size: 17, weight: .semibold))
            }
            .shadow(color: .black.opacity(0.6), radius: 8)
        case .loading:
            ProgressView().controlSize(.large).tint(.white)
        }
    }
}
