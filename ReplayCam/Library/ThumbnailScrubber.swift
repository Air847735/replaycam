import AVFoundation
import SwiftUI

// MARK: - Thumbnail scrubber

struct ThumbnailScrubber: View {
    @ObservedObject var model: PlayerModel
    @State private var isDragging = false
    @State private var dragX: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {

                // Frame preview popup
                if isDragging, let preview = previewImage {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 96)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.4), lineWidth: 1))
                        .shadow(color: .black.opacity(0.6), radius: 8)
                        .offset(x: previewOffsetX(in: geo.size.width))
                        .offset(y: -80)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }

                // Film strip
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(model.thumbnails.indices, id: \.self) { i in
                            Image(uiImage: model.thumbnails[i])
                                .resizable().scaledToFill()
                                .frame(width:  geo.size.width / CGFloat(model.thumbnails.count),
                                       height: geo.size.height)
                                .clipped()
                        }
                    }
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.2), lineWidth: 1))
                    // Dim unplayed portion
                    .overlay(
                        GeometryReader { g in
                            let p = ScrubberMath.progress(time: model.currentTime, duration: model.duration)
                            Rectangle()
                                .fill(Color.black.opacity(0.35))
                                .frame(width: g.size.width * CGFloat(1 - p))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .cornerRadius(8)
                                .animation(.linear(duration: 0.05), value: model.currentTime)
                        }
                    )

                    // Playhead indicator
                    let progress = ScrubberMath.progress(time: model.currentTime, duration: model.duration)
                    let xPos = ScrubberMath.playheadX(progress: progress, width: geo.size.width)

                    ZStack {
                        Capsule()
                            .fill(Color.white.opacity(isDragging ? 0.5 : 0.2))
                            .frame(width: isDragging ? 11 : 7,
                                   height: geo.size.height + (isDragging ? 20 : 12))
                            .blur(radius: 4)
                        Capsule()
                            .fill(Color.white)
                            .frame(width: isDragging ? 4 : 3,
                                   height: geo.size.height + (isDragging ? 16 : 10))
                            .shadow(color: .black.opacity(0.5), radius: 2)
                    }
                    .offset(x: xPos - 2)
                    .animation(isDragging ? .none : .linear(duration: 0.05), value: model.currentTime)
                    .animation(.spring(response: 0.2), value: isDragging)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { @MainActor value in
                            if !isDragging {
                                withAnimation(.spring(response: 0.2)) { isDragging = true }
                                model.isScrubbing = true
                                model.player.pause()
                            }
                            dragX = value.location.x
                            let time = ScrubberMath.time(atX: value.location.x, width: geo.size.width,
                                                         duration: model.duration)
                            model.currentTime = time
                            model.seek(to: time)
                        }
                        .onEnded { @MainActor _ in
                            withAnimation(.spring(response: 0.2)) { isDragging = false }
                            model.isScrubbing = false
                            if model.isPlaying { model.player.rate = model.speed }
                        }
                )
            }
        }
    }

    private var previewImage: UIImage? {
        ScrubberMath.thumbnailIndex(time: model.currentTime, duration: model.duration,
                                    count: model.thumbnails.count)
            .map { model.thumbnails[$0] }
    }

    private func previewOffsetX(in width: CGFloat) -> CGFloat {
        ScrubberMath.previewOffsetX(dragX: dragX, width: width)
    }
}
