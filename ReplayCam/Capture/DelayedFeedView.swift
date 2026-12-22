import SwiftUI

/// The main picture of the capture screen: the camera as it was a few seconds
/// ago, or a message saying why there is nothing to show yet.
struct DelayedFeedView: View {
    let image: UIImage?
    let isMirrored: Bool
    /// Shown while `image` is nil.
    let status: DelayedFeedStatus
    let size: CGSize

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
            } else {
                placeholder
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .ignoresSafeArea()
    }

    private var placeholder: some View {
        Color.black.overlay(
            VStack(spacing: 16) {
                switch status {
                case .starting(let error):
                    ProgressView().scaleEffect(2).tint(.white)
                    Text("相機啟動中...").foregroundColor(.white)
                    if !error.isEmpty {
                        Text(error)
                            .foregroundColor(.red).font(.caption)
                            .multilineTextAlignment(.center).padding(.horizontal)
                    }
                case .stalled(let message):
                    Image(systemName: "pause.circle")
                        .font(.system(size: 56))
                        .foregroundColor(.white.opacity(0.8))
                    Text("相機暫停中")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                        .multilineTextAlignment(.center).padding(.horizontal)
                case .countdown(let seconds):
                    Text("\(seconds)")
                        .font(.system(size: 96, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.easeInOut(duration: 0.35), value: seconds)
                    Text("秒後顯示延遲畫面")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                case .loading:
                    ProgressView().scaleEffect(1.5).tint(.white)
                }
            }
        )
    }
}
