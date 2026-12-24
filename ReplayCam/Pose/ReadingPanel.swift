import SwiftUI

/// The angles and speeds the user wants to see, at the moment on screen: a table — or, after
/// tapping a row, one joint with its curves. Fills the height it is given.
struct ReadingPanel: View {
    let playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let groups: [ReadingGroup]
    /// The row shown large; nil: the table.
    @Binding var opened: ReadingRow?
    /// Opens the choice of what is shown.
    let choose: () -> Void

    var body: some View {
        ZStack {
            if analysis.isFinished, !analysis.foundSomebody {
                NobodyFound()
            } else if let opened {
                ReadingDetail(playback: playback, analysis: analysis, row: opened) { show(nil) }
                    .transition(.opacity)
            } else {
                ReadingTable(playback: playback, analysis: analysis, groups: groups, choose: choose) { show($0) }
                    .transition(.opacity)
            }
        }
    }

    private func show(_ row: ReadingRow?) {
        withAnimation(.easeOut(duration: 0.18)) { opened = row }
    }
}

private struct NobodyFound: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.stand").font(.system(size: 34)).foregroundStyle(Theme.videoInkSoft)
            Text("沒有辨識到人").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.videoInk)
            Text("請選一支光線足夠、全身都在畫面裡的影片。")
                .font(.system(size: 14)).foregroundStyle(Theme.videoInkSoft)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The table

/// A group of rows for the angles and one for the speeds. The heading of the group being
/// looked at stays at the top while the table scrolls.
private struct ReadingTable: View {
    /// Not observed here, only by the pieces that change with every picture.
    let playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let groups: [ReadingGroup]
    let choose: () -> Void
    let open: (ReadingRow) -> Void

    private static let nameWidth: CGFloat = 50
    private static let arrowWidth: CGFloat = 12
    /// At the lower edge, when there is more below it.
    private static let fade: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let rows = ReadingTableLayout(groups).rows(in: geo.size.height)
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.rows) { row in
                                rowButton(row, sides: group.sides).frame(height: rows.height)
                            }
                        } header: {
                            heading(of: group)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            // It would lie over the arrows; the row cut in half shows well enough that there is more.
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, rows.scrolls ? Self.fade : 0, for: .scrollContent)
            .overlay(alignment: .bottom) {
                if rows.scrolls {
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.fade)
                        .allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .top) {
            HStack {
                if groups.isEmpty {
                    Text("沒有選擇要看的角度或速度").font(.system(size: 14)).foregroundStyle(Theme.videoInkSoft)
                }
                Spacer(minLength: 0)
                ChooseButton(action: choose)
            }
            .frame(height: ReadingTableLayout.headerHeight)
        }
    }

    private func heading(of group: ReadingGroup) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Text(group.measure.name).foregroundStyle(Theme.videoInk)
                if let unit = group.measure.unit { Text(unit).foregroundStyle(Theme.videoInkSoft) }
            }
            .font(.system(size: 12, weight: .semibold))
            .fixedSize()
            .frame(width: Self.nameWidth, alignment: .leading)
            ForEach(group.sides, id: \.self) { side in
                SideName(side: side).frame(maxWidth: .infinity, alignment: .leading)
            }
            Color.clear.frame(width: Self.arrowWidth, height: 1)
        }
        .frame(height: ReadingTableLayout.headerHeight)
        .background(.black)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(group.measure.name)
        .accessibilityAddTraits(.isHeader)
    }

    private func rowButton(_ row: ReadingRow, sides: [BodySide]) -> some View {
        Button { open(row) } label: {
            HStack(spacing: 10) {
                Text(row.pair.name)
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.videoInk)
                    .frame(width: Self.nameWidth, alignment: .leading)
                    .accessibilityLabel(row.name)
                ForEach(sides, id: \.self) { side in
                    Group {
                        if let reading = row.reading(side) { cell(reading, in: row) } else { Color.clear }
                    }
                    .frame(maxWidth: .infinity)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.videoInkSoft)
                    .frame(width: Self.arrowWidth)
                    .accessibilityHidden(true)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("點兩下看曲線")
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
    }

    private func cell(_ reading: Reading, in row: ReadingRow) -> some View {
        HStack(spacing: 8) {
            ReadingFigure(playback: playback, analysis: analysis, reading: reading).frame(width: 46, alignment: .leading)
            SmallCurve(playback: playback, series: analysis.curves[reading], scale: analysis.curves.scale(for: row),
                       color: reading.joint.side.color)
                .padding(.vertical, 9)
        }
    }
}

/// Opens the choice of angles and speeds.
private struct ChooseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "figure.arms.open").font(.system(size: 13, weight: .semibold))
                Text("選擇").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(Theme.videoInk)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Theme.videoFill, in: Capsule())
            .background(.black, in: Capsule())
            .padding(.bottom, 1)
            .frame(height: Theme.touchSize, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
        // Reaches up into the empty space above the table, not down over the first row.
        .frame(height: ReadingTableLayout.headerHeight, alignment: .bottom)
        .accessibilityLabel("選擇要看的角度和速度")
    }
}

/// The curve of one reading, with the white line at the moment on screen.
private struct SmallCurve: View {
    @ObservedObject var playback: ClipPlayer
    let series: ReadingSeries
    let scale: ReadingScale
    let color: Color

    var body: some View {
        ReadingCurve(series: series, scale: scale, duration: playback.duration)
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .overlay {
                GeometryReader { geo in
                    Rectangle().fill(.white)
                        .frame(width: 1.5)
                        .offset(x: (playback.duration > 0 ? playback.position / playback.duration : 0) * geo.size.width - 0.75)
                }
            }
            .accessibilityHidden(true)
    }
}

/// "● 左"
private struct SideName: View {
    let side: BodySide

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(side.color).frame(width: 7, height: 7)
            Text(side == .left ? "左" : "右").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.videoInkSoft)
        }
    }
}

/// An angle or a speed at the moment on screen, or a dash where the joint was not recognised.
private struct ReadingFigure: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let reading: Reading

    var body: some View {
        let value = analysis.value(of: reading, at: playback.position)
        Text(value.map(reading.measure.figure) ?? Measure.unknown)
            .font(.timeFigures(23))
            .foregroundStyle(value == nil ? Theme.videoInkSoft : reading.joint.side.color)
            .lineLimit(1)
            .accessibilityLabel("\(reading.joint.side == .left ? "左" : "右") \(value.map(reading.measure.spoken) ?? "未辨識到")")
    }
}

// MARK: - One row

/// Curves, and the smallest, average and largest value within the chosen stretch.
/// Tapping the smallest or largest goes to the moment it happened.
private struct ReadingDetail: View {
    /// Not observed here, only by the pieces that change with every picture.
    let playback: ClipPlayer
    let analysis: PoseAnalysis
    let row: ReadingRow
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: close) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        Text(row.name).font(.system(size: 17, weight: .semibold))
                        if let unit = row.measure.unit {
                            Text(unit).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.videoInkSoft)
                        }
                    }
                    .foregroundStyle(Theme.videoInk)
                    .fixedSize()
                    .frame(height: Theme.touchSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel("\(row.name)，回到表格")
                Spacer(minLength: 0)
                ForEach(row.readings, id: \.self) { reading in
                    HStack(spacing: 6) {
                        SideName(side: reading.joint.side).accessibilityHidden(true)
                        ReadingFigure(playback: playback, analysis: analysis, reading: reading).frame(width: 46, alignment: .leading)
                    }
                    .fixedSize()
                }
            }
            .frame(height: 36)

            ReadingChart(playback: playback, analysis: analysis, row: row)

            ReadingExtents(playback: playback, analysis: analysis, row: row)
                .frame(height: Theme.touchSize)
        }
    }
}

private struct ReadingExtents: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let row: ReadingRow

    var body: some View {
        HStack(spacing: 12) {
            ForEach(row.readings, id: \.self) { reading in
                let extent = analysis.isFinished ? analysis.curves[reading].extent(in: playback.range) : nil
                HStack(spacing: 4) {
                    figure("最小", extent?.smallest.value, reading, goTo: extent?.smallest.time)
                    figure("平均", extent?.average, reading, goTo: nil)
                    figure("最大", extent?.largest.value, reading, goTo: extent?.largest.time)
                }
            }
        }
    }

    private func figure(_ name: String, _ value: Double?, _ reading: Reading, goTo time: Double?) -> some View {
        let side = reading.joint.side
        return Button { if let time { playback.jump(to: time) } } label: {
            VStack(spacing: 1) {
                Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.videoInkSoft)
                Text(value.map(reading.measure.figure) ?? Measure.unknown).font(.timeFigures(17)).foregroundStyle(side.color)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(time == nil ? .clear : Theme.videoFill, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
        .allowsHitTesting(time != nil)
        .accessibilityLabel("\(side == .left ? "左" : "右")側\(name)")
        .accessibilityValue(value.map(reading.measure.spoken) ?? "未辨識到")
        .accessibilityHint(time == nil ? "" : "點兩下跳到那個瞬間")
    }
}
