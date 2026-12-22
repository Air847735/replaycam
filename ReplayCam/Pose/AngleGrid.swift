import SwiftUI

/// The fixed grid of joint-angle cards on the result page. Every joint always
/// has a card; one that was not recognised in the current frame shows "未辨識到".
struct AngleGrid: View {
    /// Joints in display order.
    static let jointNames = ["左肘","右肘","左膝","右膝","左髖","右髖","左肩","右肩"]

    let angles: [JointAngle]
    var columns: Int = 2
    /// Called with the joint's name when its card is tapped.
    let onSelect: (String) -> Void

    var body: some View {
        let byName = Dictionary(uniqueKeysWithValues: angles.map { ($0.name, $0) })
        let names = Self.jointNames
        let rowCount = (names.count + columns - 1) / columns
        let rows = (0..<rowCount).map { r in
            Array(names[(r * columns)..<min((r + 1) * columns, names.count)])
        }
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowNames in
                GridRow {
                    ForEach(rowNames, id: \.self) { name in
                        let angle = byName[name]
                        let isValid = angle?.isValid == true
                        Button { onSelect(name) } label: {
                            AngleCard(name: name, degrees: isValid ? angle?.degrees : nil, valid: isValid)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// One joint's angle: its name and the value, colour-coded by how bent it is.
struct AngleCard: View {
    let name: String
    let degrees: Double?
    let valid: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(name)
                .font(.caption)
                .foregroundColor(.white.opacity(0.55))
            if let deg = degrees {
                Text("\(Int(deg))°")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(AngleBand(degrees: deg).color)
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.3))
            } else {
                Text("未辨識到")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.25))
                    .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(valid ? 0.06 : 0.03),
                    in: RoundedRectangle(cornerRadius: 12))
    }
}

extension AngleBand {
    var color: Color {
        switch self {
        case .sharp:    return .red
        case .bent:     return .orange
        case .open:     return .green
        case .straight: return .blue
        }
    }
}
