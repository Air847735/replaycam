import SwiftUI

struct HomeView: View {
    @ObservedObject private var store = ClipStore.shared
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            ZStack {
                BrandBackground()

                GeometryReader { geo in
                    if geo.size.width > geo.size.height {
                        landscapeLayout
                    } else {
                        portraitLayout
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CaptureView()
        }
    }

    // MARK: - Portrait

    private var portraitLayout: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(size: 28)
                .padding(.top, 8)

            captureCard(.large)
            poseCard(.large)

            secondaryCards(spacing: 14)
                .frame(height: 100)

            Spacer(minLength: 0)

            logo(height: 44, horizontal: 20, vertical: 12, cornerRadius: 16, fillsWidth: true)
                .padding(.bottom, 4)
        }
        .padding(.horizontal, 20)
        .safeAreaPadding(.all)
    }

    // MARK: - Landscape

    private var landscapeLayout: some View {
        VStack(spacing: 12) {
            HStack {
                title(size: 22)
                Spacer()
                logo(height: 26, horizontal: 12, vertical: 6, cornerRadius: 9, fillsWidth: false)
            }

            // Capture on the left at full height; pose above library + settings on the right.
            HStack(spacing: 12) {
                captureCard(.fluid)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 12) {
                    poseCard(.fluid)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    secondaryCards(spacing: 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .safeAreaPadding(.all)
    }

    // MARK: - Pieces shared by both layouts

    private func title(size: CGFloat) -> some View {
        Text("ReplayCam")
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundColor(.white)
    }

    private func logo(height: CGFloat, horizontal: CGFloat, vertical: CGFloat,
                      cornerRadius: CGFloat, fillsWidth: Bool) -> some View {
        Image("tiss_logo")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .background(Color.white.opacity(0.94), in: RoundedRectangle(cornerRadius: cornerRadius))
    }

    /// 延遲錄影: opens the capture screen.
    private func captureCard(_ size: FeatureCard.Size) -> some View {
        Button { showCamera = true } label: {
            FeatureCard(icon: "camera.fill",
                        title: "延遲錄影",
                        subtitle: "設定延遲秒數，即時觀看動作回放",
                        gradient: Theme.captureGradient,
                        size: size)
        }
        .buttonStyle(.plain)
    }

    /// 骨架分析: opens the clip picker for pose analysis.
    private func poseCard(_ size: FeatureCard.Size) -> some View {
        NavigationLink(destination: PoseAnalysisView()) {
            FeatureCard(icon: "figure.run",
                        title: "骨架分析",
                        subtitle: size == .large ? "選取影片，分析關節角度與動作數據" : "分析關節角度與動作數據",
                        gradient: Theme.poseGradient,
                        size: size)
        }
        .buttonStyle(.plain)
    }

    /// 日期記錄 and 設定, side by side.
    private func secondaryCards(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            NavigationLink(destination: DateLibraryView()) {
                GlassCard(icon: "calendar",
                          title: "日期記錄",
                          subtitle: store.clips.isEmpty ? "尚無片段" : "\(store.clips.count) 個片段")
            }.buttonStyle(.plain)

            NavigationLink(destination: SettingsView()) {
                GlassCard(icon: "gearshape.fill", title: "設定", subtitle: "延遲與偏好")
            }.buttonStyle(.plain)
        }
    }
}
