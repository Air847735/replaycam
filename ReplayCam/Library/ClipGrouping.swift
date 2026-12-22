import AVFoundation
import Foundation

/// One day's clips, as listed in the library.
nonisolated struct DateGroup: Identifiable {
    let id: String
    let displayDate: String
    let date: Date
    let clips: [SavedClip]
}

/// Which clips of a day a grid shows.
nonisolated enum ClipScope: Equatable {
    /// Every clip of the day, whatever folder it is in ("日期" mode).
    case all
    /// Only clips that are in no folder ("未分類").
    case unassigned
    /// Only clips in the folder with this id.
    case folder(String)
}

/// The rules for arranging clips in the library, kept apart from the views so
/// they can be tested without any UI.
nonisolated enum ClipGrouping {

    /// Groups clips by calendar day, newest day first. A day is titled
    /// "今天" / "昨天" relative to `now`, otherwise by its month and day.
    static func dateGroups(from clips: [SavedClip],
                           calendar cal: Calendar = .current,
                           now: Date = Date()) -> [DateGroup] {
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)
        let dict = Dictionary(grouping: clips) { clip in
            cal.startOfDay(for: clip.date)
                .formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
        }
        return dict.map { key, clips in
            let date = clips.first!.date
            let display: String
            if cal.isDate(date, inSameDayAs: now) { display = "今天" }
            else if let yesterday, cal.isDate(date, inSameDayAs: yesterday) { display = "昨天" }
            else { display = date.formatted(.dateTime.month().day()) }
            return DateGroup(id: key, displayDate: display, date: date, clips: clips)
        }
        .sorted { $0.date > $1.date }
    }

    /// The clips of one day that a grid shows: favourites first, then newest first.
    static func clips(onSameDayAs day: Date,
                      from clips: [SavedClip],
                      scope: ClipScope,
                      folderMap: [String: String],
                      favoriteIDs: Set<String>,
                      calendar cal: Calendar = .current) -> [SavedClip] {
        let byDate = clips.filter { cal.isDate($0.date, inSameDayAs: day) }
        let base: [SavedClip]
        switch scope {
        case .all:            base = byDate
        case .folder(let id): base = byDate.filter { folderMap[$0.id] == id }
        case .unassigned:     base = byDate.filter { folderMap[$0.id] == nil }
        }
        return base.sorted { a, b in
            let fa = favoriteIDs.contains(a.id), fb = favoriteIDs.contains(b.id)
            if fa != fb { return fa }
            return a.date > b.date
        }
    }

    /// Total playing time of the clips, in seconds (reads each file's duration).
    static func totalDuration(of clips: [SavedClip]) async -> Double {
        var total = 0.0
        for clip in clips {
            let asset = AVURLAsset(url: clip.url)
            if let d = try? await asset.load(.duration) { total += d.seconds }
        }
        return total
    }
}
