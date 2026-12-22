import AVFoundation
import SwiftUI

// MARK: - Player view

struct PlayerView: View {
    let url: URL
    @StateObject private var model: PlayerModel
    @ObservedObject private var store = ClipStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showShareSheet = false

    init(url: URL) {
        self.url = url
        self._model = StateObject(wrappedValue: PlayerModel(url: url))
    }

    private var clipForFav: SavedClip { SavedClip(url: url, date: Date()) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlainVideoPlayer(player: model.player)
                .ignoresSafeArea()
                .onTapGesture { model.togglePlayPause() }
            overlayControls
        }
        .onAppear   { model.setup(url: url) }
        .onDisappear { model.teardown() }
    }

    // MARK: - Overlay

    private var overlayControls: some View {
        VStack {
            topBar
            Spacer()
            bottomControls
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            // Close
            Button { model.player.pause(); dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white, Color.black.opacity(0.4))
                    .shadow(color: .black.opacity(0.4), radius: 4)
            }

            Spacer()

            // Favourite
            let fav = store.isFavorite(clipForFav)
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
                    store.toggleFavorite(clipForFav)
                }
            } label: {
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(fav ? .yellow : .white)
                    .scaleEffect(fav ? 1.15 : 1.0)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.3), radius: 4)
            }
            .buttonStyle(.plain)

            // Export
            Button {
                showShareSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .semibold))
                    Text("匯出影片").font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.3), radius: 4)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showShareSheet) {
                ShareSheet.video(url)
                    .ignoresSafeArea()
            }
        }
        .padding(.horizontal, 16).padding(.top, 56)
    }

    private var bottomControls: some View {
        VStack(spacing: 14) {
            // Time labels
            HStack {
                Text(TimeFormat.clock(model.currentTime))
                Spacer()
                Text(TimeFormat.clock(model.duration))
            }
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundColor(.white.opacity(0.75))
            .padding(.horizontal, 4)

            // Scrubber
            Group {
                if model.thumbnails.isEmpty {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.08))
                        .overlay(ProgressView().tint(.white).scaleEffect(0.8))
                } else {
                    ThumbnailScrubber(model: model)
                }
            }
            .frame(height: 64)

            // Play/pause + speed
            HStack {
                Button { model.togglePlayPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                        .background(.ultraThinMaterial, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                Spacer()
                speedPicker
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 52)
    }

    private var speedPicker: some View {
        HStack(spacing: 6) {
            ForEach([("¼×", Float(0.25)), ("½×", Float(0.5)), ("1×", Float(1.0))], id: \.1) { label, value in
                let selected = model.speed == value
                Button {
                    model.speed = value
                    if model.isPlaying { model.player.rate = value }
                } label: {
                    Text(label)
                        .font(.system(size: 14, weight: selected ? .bold : .regular))
                        .foregroundColor(selected ? .black : .white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.2)))
                        .animation(.easeInOut(duration: 0.15), value: selected)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }
}
