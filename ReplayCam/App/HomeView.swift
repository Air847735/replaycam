import SwiftUI

/// The first page: start recording at the top, clips and analysis below.
struct HomeView: View {
    @AppStorage(AppSettings.Key.defaultDelay) private var defaultDelay: Double = AppSettings.defaultDelay
    @AppStorage(AppSettings.Key.recordingFPS) private var recordingFPS: Int = AppSettings.defaultRecordingFPS
    @ObservedObject private var store = ClipStore.shared
    @State private var showCamera = false
    @State private var playedClip: SavedClip?
    /// False while another page lies over this one.
    @State private var isOnTop = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width > geo.size.height {
                    wideLayout(geo.size)
                } else {
                    tallLayout(geo.size)
                }
            }
            // Nothing bright under the navigation bar: its buttons are see-through.
            .background(Theme.page.ignoresSafeArea(edges: [.horizontal, .bottom]))
            .background(Theme.navy.ignoresSafeArea())
            .navigationTitle("ReplayCam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("ReplayCam").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(destination: SettingsView()) {
                        Image(systemName: "gearshape.fill").foregroundStyle(.white)
                    }
                    .accessibilityLabel("設定")
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Theme.navy, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .onAppear { isOnTop = true }
            .onDisappear { isOnTop = false }
        }
        .tint(Theme.tint)
        .fullScreenCover(isPresented: $showCamera) { CaptureView() }
        .fullScreenCover(item: $playedClip) { clip in PlayerView(clip: clip) }
        // The library and the player offer the analysis without knowing about it.
        // Last, so that the covers above get it too.
        .environment(\.clipAnalysisPage) { AnyView(PoseAnalysisResultView(clip: $0)) }
    }

    /// The delay the capture screen will open with.
    private var startingDelay: Int {
        Int(min(defaultDelay, CaptureFormatPicker.longestDelay(for: recordingFPS)))
    }

    /// The camera and the player need the phone's attention for themselves.
    private var isMoving: Bool {
        isOnTop && !showCamera && playedClip == nil && scenePhase == .active && !reduceMotion
    }

    // MARK: - Layouts

    private func tallLayout(_ size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                HomeHero(delay: startingDelay, isMoving: isMoving,
                         pictureHeight: (size.height * 0.29).clamped(to: 170...330)) { showCamera = true }
                    .background(HeroBackground())
                cards
            }
        }
        // Pulled down, the hero's colour goes on above it.
        .background(alignment: .top) { Theme.navy.frame(height: 400).ignoresSafeArea() }
    }

    private func wideLayout(_ size: CGSize) -> some View {
        HStack(spacing: 0) {
            HomeHero(delay: startingDelay, isMoving: isMoving,
                     pictureHeight: nil, isCompact: size.height < 400) { showCamera = true }
                .frame(width: size.width * 0.52, height: size.height)
                .background(HeroBackground().ignoresSafeArea(edges: [.leading, .bottom]))
            ScrollView { cards }
                .padding(.top, 1)   // keeps it from going on under the navigation bar
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 24) {
            HomeLibrarySection(clips: store.clips, isLoaded: store.hasLoaded) { playedClip = $0 }
            HomeAnalysisCard()
            InstituteLogo()
        }
        .padding(.top, 14)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(Theme.page)
    }
}
