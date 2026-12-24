import SwiftUI

// The lower part of the home page.

/// 片段庫: the way into the library, and the latest clips to open directly.
struct HomeLibrarySection: View {
    let clips: [SavedClip]
    /// False for the moment after the start in which the clips are being looked up.
    let isLoaded: Bool
    let onPlay: (SavedClip) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(destination: LibraryView()) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("片段庫").font(.title2.bold()).foregroundStyle(Theme.ink)
                    Spacer()
                    if !clips.isEmpty {
                        Text("\(clips.count) 個片段").font(.subheadline).foregroundStyle(Theme.inkSoft)
                    }
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkSoft)
                }
                .frame(minHeight: Theme.touchSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressedStyle())
            .padding(.horizontal, Theme.pageMargin)

            if !isLoaded {
                Color.clear.frame(height: 140)
            } else if clips.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "film.stack").font(.title2).foregroundStyle(Theme.tint)
                    Text("還沒有片段。拍攝時按「儲存」，影片就會出現在這裡。")
                        .font(.subheadline).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(18)
                .pageCard()
                .padding(.horizontal, Theme.pageMargin)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(clips.prefix(12)) { clip in
                            Button { onPlay(clip) } label: { RecentClip(clip: clip) }
                                .buttonStyle(PressedStyle())
                        }
                    }
                    .padding(.horizontal, Theme.pageMargin)
                }
                .frame(height: 140)
            }
        }
    }
}

private struct RecentClip: View {
    let clip: SavedClip

    var body: some View {
        ClipPicture(clip: clip, contentMode: .fill)
            .frame(width: 105, height: 140)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(ClipGrouping.dayTitle(clip.date)).font(.system(size: 11, weight: .medium))
                    Text(clip.date.formatted(.dateTime.hour().minute())).font(.system(size: 14, weight: .bold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.thumbRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("片段，\(ClipGrouping.dayTitle(clip.date)) \(clip.date.formatted(.dateTime.hour().minute()))")
    }
}

/// 骨架分析: opens the clip picker for the analysis.
struct HomeAnalysisCard: View {
    var body: some View {
        NavigationLink(destination: PoseAnalysisView()) {
            HStack(spacing: 16) {
                RunnerSkeleton()
                    .frame(width: 84, height: 96)
                    .background(Theme.navy, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("骨架分析").font(.title3.bold()).foregroundStyle(Theme.ink)
                    Text("選一支影片，看手肘、膝蓋、髖部和肩膀的角度怎麼變化。")
                        .font(.subheadline).foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkSoft)
            }
            .padding(12)
            .pageCard()
        }
        .buttonStyle(PressedStyle())
        .padding(.horizontal, Theme.pageMargin)
    }
}

/// The runner as the analysis sees them, in its colours for left and right.
struct RunnerSkeleton: View {
    var phase = 0.86

    var body: some View {
        Canvas { context, size in
            let pose = RunnerPose(phase: phase)
            let height = min(size.height * 0.88, size.width * 1.05)
            let foot = CGPoint(x: size.width * 0.5, y: size.height / 2 + height * 0.5)
            func point(_ p: CGPoint) -> CGPoint { CGPoint(x: foot.x + p.x * height, y: foot.y + p.y * height) }

            for (side, joints) in pose.bones {
                let color: Color = switch side {
                case .left: Theme.leftSide
                case .right: Theme.rightSide
                case .middle: Theme.midline
                }
                var line = Path()
                line.addLines(joints.map(point))
                context.stroke(line, with: .color(color.opacity(side == .left ? 0.75 : 1)),
                               style: StrokeStyle(lineWidth: height * 0.032, lineCap: .round, lineJoin: .round))
            }
            for joint in pose.bones.flatMap(\.1) {
                let p = point(joint), r = height * 0.026
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The institute's logo. Its lettering is black, so in dark mode it is set on white.
struct InstituteLogo: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("tiss_logo")
            .resizable()
            .scaledToFit()
            .frame(height: 44)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(colorScheme == .dark ? Color.white.opacity(0.94) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: .infinity)
            .accessibilityLabel("國家運動科學中心")
    }
}
