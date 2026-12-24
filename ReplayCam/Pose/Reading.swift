import Foundation

// What an analysis can show below the video, and which of it the user wants to see.
// No drawing here.

/// What is measured. The raw values are part of the user's saved settings: do not rename them.
nonisolated enum Measure: String, CaseIterable, Identifiable {
    case angle, speed

    var id: Self { self }

    var name: String { self == .angle ? "角度" : "速度" }

    /// The joints it can be measured at: wrists and ankles have no angle.
    var pairs: [JointPair] {
        self == .angle ? JointPair.allCases.filter { JointAngleKind(at: $0.left) != nil } : JointPair.allCases
    }

    /// Written once beside several figures. (An angle has its sign with every figure.)
    var unit: String? { self == .angle ? nil : "m/s" }

    /// "142°" or "3.4"
    func figure(_ value: Double) -> String {
        self == .angle ? "\(Int(value.rounded()))°" : String(format: "%.1f", value)
    }

    /// Beside a line across a chart: "90°", "2" or "0.5"
    func mark(_ value: Double) -> String {
        self == .angle ? figure(value) : value == value.rounded() ? "\(Int(value))" : figure(value)
    }

    /// For VoiceOver.
    func spoken(_ value: Double) -> String {
        self == .angle ? "\(Int(value.rounded())) 度" : "每秒 \(String(format: "%.1f", value)) 公尺"
    }

    /// In place of a figure where the joint was not recognised.
    static let unknown = "—"
}

/// One number of the analysis: the angle at a joint, or how fast the joint moves.
nonisolated struct Reading: Hashable {
    let measure: Measure
    let joint: CocoKeypoint

    /// All there are, in the order they are shown.
    static let all: [Reading] = Measure.allCases.flatMap { measure in
        measure.pairs.flatMap { [Reading(measure: measure, joint: $0.left), Reading(measure: measure, joint: $0.right)] }
    }
}

// MARK: - What the user wants to see

/// The readings to show below the video.
nonisolated struct ReadingChoice: Equatable {
    private(set) var readings: Set<Reading>

    /// As long as the user has not chosen anything: all angles.
    static let standard = ReadingChoice(readings: Set(Reading.all.filter { $0.measure == .angle }))

    func contains(_ reading: Reading) -> Bool { readings.contains(reading) }

    func count(of measure: Measure) -> Int { readings.filter { $0.measure == measure }.count }

    mutating func toggle(_ reading: Reading) {
        if readings.remove(reading) == nil { readings.insert(reading) }
    }

    /// Everything a measure has, or nothing of it.
    mutating func choose(all: Bool, of measure: Measure) {
        for reading in Reading.all where reading.measure == measure {
            if all { readings.insert(reading) } else { readings.remove(reading) }
        }
    }

    /// The table: a group for each measure, a row for each joint.
    var groups: [ReadingGroup] {
        Measure.allCases.compactMap { measure in
            let rows = measure.pairs.compactMap { pair -> ReadingRow? in
                let row = ReadingRow(measure: measure, pair: pair,
                                     showsLeft: contains(Reading(measure: measure, joint: pair.left)),
                                     showsRight: contains(Reading(measure: measure, joint: pair.right)))
                return row.showsLeft || row.showsRight ? row : nil
            }
            return rows.isEmpty ? nil : ReadingGroup(measure: measure, rows: rows)
        }
    }

    /// "8 個角度、2 個速度"
    var counts: String {
        let parts = Measure.allCases.filter { count(of: $0) > 0 }.map { "\(count(of: $0)) 個\($0.name)" }
        return parts.isEmpty ? "不顯示" : parts.joined(separator: "、")
    }

    /// In words: "膝蓋的角度，右手腕的速度"
    var summary: String {
        groups.map { group in
            group.rows.map { row in
                (row.showsLeft && row.showsRight ? "" : row.showsLeft ? "左" : "右") + row.pair.name
            }.joined(separator: "、") + "的" + group.measure.name
        }.joined(separator: "，")
    }
}

nonisolated extension ReadingChoice: RawRepresentable {
    /// How it is saved in the settings: "angle.elbow.left,speed.wrist.right"
    var rawValue: String {
        Reading.all.filter(contains).map(\.code).joined(separator: ",")
    }

    /// Leaves out what it does not know. Nil if it knows nothing of it.
    init?(rawValue: String) {
        let codes = Set(rawValue.split(separator: ",").map(String.init))
        readings = Set(Reading.all.filter { codes.contains($0.code) })
        if readings.isEmpty, !codes.isEmpty { return nil }
    }
}

nonisolated private extension Reading {
    var code: String {
        let pair = JointPair.allCases.first { $0.left == joint || $0.right == joint }
        return "\(measure.rawValue).\(pair?.rawValue ?? "").\(joint.side == .left ? "left" : "right")"
    }
}

/// The rows of the table with the same measure.
nonisolated struct ReadingGroup: Equatable, Identifiable {
    let measure: Measure
    let rows: [ReadingRow]

    var id: Measure { measure }

    /// The sides that need a column.
    var sides: [BodySide] {
        [BodySide.left, .right].filter { side in rows.contains { $0.reading(side) != nil } }
    }
}

/// One row of the table: a joint, on both sides of the body or on one.
nonisolated struct ReadingRow: Hashable, Identifiable {
    let measure: Measure
    let pair: JointPair
    let showsLeft: Bool
    let showsRight: Bool

    var id: Self { self }

    /// "手腕速度"
    var name: String { pair.name + measure.name }

    /// Nil where that side is not to be shown.
    func reading(_ side: BodySide) -> Reading? {
        switch side {
        case .left:   return showsLeft ? Reading(measure: measure, joint: pair.left) : nil
        case .right:  return showsRight ? Reading(measure: measure, joint: pair.right) : nil
        case .center: return nil
        }
    }

    var readings: [Reading] { [reading(.left), reading(.right)].compactMap { $0 } }
}
