import AVFoundation
import Foundation

/// One day's clips, as listed in the library.
nonisolated struct DateGroup: Identifiable {
    let id: String
    let displayDate: String
    let date: Date
    let clips: [SavedClip]
}

/// Which clips a page of the library shows.
nonisolated enum ClipScope: Hashable {
    case all
    /// In no folder.
    case unassigned
    case favourites
    /// In the folder with this id.
    case folder(String)
}

/// The total playing time of each day in a list.
///
/// A total is remembered together with the clips it was counted from. The same
/// day can hold different clips at different moments — a clip is added, deleted
/// or moved to a folder, or the list switches between "未分類" and all clips — and
/// then the day has to be counted again.
nonisolated struct DayTotals {
    private var counted: [String: (clipIDs: [String], seconds: Double)] = [:]

    /// The total to show for `group`, or nil if its day has never been counted.
    /// While a day is waiting to be counted again this is still the earlier
    /// total, so the row does not lose its time for a moment.
    func seconds(for group: DateGroup) -> Double? {
        counted[group.id]?.seconds
    }

    /// The groups that need counting: never counted, or counted from other clips.
    func needingCount(among groups: [DateGroup]) -> [DateGroup] {
        groups.filter { counted[$0.id]?.clipIDs != $0.clips.map(\.id) }
    }

    /// Remembers `seconds` as the total of exactly the clips now in `group`.
    mutating func set(_ seconds: Double, for group: DateGroup) {
        counted[group.id] = (group.clips.map(\.id), seconds)
    }
}

/// The rules for arranging clips in the library, kept apart from the views so
/// they can be tested without any UI.
nonisolated enum ClipGrouping {

    /// "今天" / "昨天" relative to `now`, otherwise month and day — with the year if it is another one.
    static func dayTitle(_ date: Date, calendar cal: Calendar = .current, now: Date = Date()) -> String {
        if cal.isDate(date, inSameDayAs: now) { return "今天" }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return "昨天" }
        if cal.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.month().day()) }
        return date.formatted(.dateTime.year().month().day())
    }

    /// Groups clips by calendar day, newest day first.
    static func dateGroups(from clips: [SavedClip],
                           calendar cal: Calendar = .current,
                           now: Date = Date()) -> [DateGroup] {
        let dict = Dictionary(grouping: clips) { clip in
            cal.startOfDay(for: clip.date)
                .formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
        }
        return dict.map { key, clips in
            let date = clips.first!.date
            return DateGroup(id: key, displayDate: dayTitle(date, calendar: cal, now: now), date: date, clips: clips)
        }
        .sorted { $0.date > $1.date }
    }

    /// The clips a page shows, in the order given.
    static func clips(_ clips: [SavedClip], in scope: ClipScope,
                      folderMap: [String: String], favoriteIDs: Set<String>) -> [SavedClip] {
        switch scope {
        case .all:            return clips
        case .unassigned:     return clips.filter { folderMap[$0.id] == nil }
        case .favourites:     return clips.filter { favoriteIDs.contains($0.id) }
        case .folder(let id): return clips.filter { folderMap[$0.id] == id }
        }
    }

    /// Total playing time of the clips, in seconds (reads each file's duration).
    /// A file that cannot be read counts as zero. If the task is cancelled part
    /// way the result is incomplete — check `Task.isCancelled` before using it.
    static func totalDuration(of clips: [SavedClip]) async -> Double {
        var total = 0.0
        for clip in clips {
            let asset = AVURLAsset(url: clip.url)
            if let d = try? await asset.load(.duration), d.isNumeric { total += d.seconds }
        }
        return total
    }

    /// What decides the totals of a list of days: every day's clips, in order.
    /// When this changes, the totals have to be brought up to date.
    static func countedClips(in groups: [DateGroup]) -> [[String]] {
        groups.map { $0.clips.map(\.id) }
    }
}
