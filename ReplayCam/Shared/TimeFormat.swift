import Foundation

/// Text for lengths of time shown in the UI.
nonisolated enum TimeFormat {
    /// Playback position, e.g. `0:07`, `1:32`.
    static func clock(_ seconds: Double) -> String {
        let t = max(0, Int(seconds))
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    /// Total length of a group of clips, e.g. `7 秒`, `1 分 5 秒`.
    static func duration(_ seconds: Double) -> String {
        let t = Int(seconds.rounded())
        return t >= 60 ? "\(t / 60) 分 \(t % 60) 秒" : "\(t) 秒"
    }
}
