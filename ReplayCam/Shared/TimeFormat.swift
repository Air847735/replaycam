import Foundation

/// Text for lengths of time shown in the UI.
nonisolated enum TimeFormat {
    /// A moment in a clip or the length of a stretch of it, e.g. `4.2 秒`.
    static func exact(_ seconds: Double) -> String {
        String(format: "%.1f 秒", max(0, seconds))
    }

    /// Total length of a group of clips, e.g. `7 秒`, `1 分 5 秒`.
    static func duration(_ seconds: Double) -> String {
        let t = Int(seconds.rounded())
        return t >= 60 ? "\(t / 60) 分 \(t % 60) 秒" : "\(t) 秒"
    }
}
