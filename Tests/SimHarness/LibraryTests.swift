import Foundation

/// Library rules: grouping clips by day, choosing and ordering the clips of a
/// day, and the texts for lengths of time.
func testClipGrouping() {
    print("\n— 片段庫：日期分組、當日片段排序、時間文字 —")
    let cal = Calendar.current
    // A fixed "now" so the result does not depend on when the test runs.
    let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
    func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: now))!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
    func clip(_ name: String, _ date: Date) -> SavedClip {
        SavedClip(url: URL(fileURLWithPath: "/tmp/\(name).mp4"), date: date)
    }
    // ClipStore hands clips over newest first.
    let clips = [
        clip("a", at(0, 23, 59)), clip("b", at(0, 9)), clip("c", at(0, 0, 1)),
        clip("d", at(-1, 23, 59)), clip("e", at(-1, 8)),
        clip("f", at(-5, 10)),
    ]

    // ── Grouping by day ──
    let groups = ClipGrouping.dateGroups(from: clips, calendar: cal, now: now)
    check(groups.count == 3, "三天的片段分成三組（實際 \(groups.count) 組）")
    check(groups.map(\.clips.count) == [3, 2, 1],
          "最新的一天排最前，每組片段數正確（實際 \(groups.map(\.clips.count))）")
    check(groups.map(\.displayDate).prefix(2) == ["今天", "昨天"], "今天、昨天用文字標示")
    check(groups.last?.displayDate == at(-5, 10).formatted(.dateTime.month().day()),
          "更早的日期顯示月日（實際「\(groups.last?.displayDate ?? "")」）")
    check(Set(groups.map(\.id)).count == 3, "每組的識別碼不重複")
    check(groups.first?.clips.map(\.id) == ["a.mp4", "b.mp4", "c.mp4"], "同一天內維持新到舊的順序")
    check(groups.first?.date == at(0, 23, 59), "一組的代表時間是當天最新的片段")
    check(ClipGrouping.dateGroups(from: [], calendar: cal, now: now).isEmpty, "沒有片段時沒有分組")

    // Midnight is the boundary: 23:59 and 00:01 the next day are different days.
    let midnight = ClipGrouping.dateGroups(from: [clip("x", at(0, 0, 1)), clip("y", at(-1, 23, 59))],
                                           calendar: cal, now: now)
    check(midnight.map(\.displayDate) == ["今天", "昨天"], "午夜前後的片段分屬兩天")

    // "今天" follows `now`: the same clips seen two days later are no longer today.
    let later = ClipGrouping.dateGroups(from: clips, calendar: cal, now: at(2, 12))
    check(!later.contains { $0.displayDate == "今天" || $0.displayDate == "昨天" },
          "過了兩天之後，不再標成今天或昨天")

    // ── Clips of one day ──
    let folderMap = ["b.mp4": "F1", "d.mp4": "F1"]
    let favorites: Set<String> = ["c.mp4"]
    func pick(_ scope: ClipScope, from source: [SavedClip] = clips) -> [String] {
        ClipGrouping.clips(onSameDayAs: at(0, 12), from: source, scope: scope,
                           folderMap: folderMap, favoriteIDs: favorites, calendar: cal).map(\.id)
    }
    check(pick(.all) == ["c.mp4", "a.mp4", "b.mp4"], "當日全部片段：最愛排最前，其餘新到舊（實際 \(pick(.all))）")
    check(pick(.unassigned) == ["c.mp4", "a.mp4"], "未分類：只列沒放進資料夾的片段")
    check(pick(.folder("F1")) == ["b.mp4"], "資料夾內：只列這個資料夾、這一天的片段")
    check(pick(.folder("none")).isEmpty, "不存在的資料夾沒有片段")
    check(pick(.all, from: clips.reversed()) == ["c.mp4", "a.mp4", "b.mp4"], "排序結果不受輸入順序影響")

    // ── Time texts ──
    check(TimeFormat.clock(0) == "0:00" && TimeFormat.clock(7.9) == "0:07" && TimeFormat.clock(92) == "1:32",
          "播放時間格式為 分:秒")
    check(TimeFormat.clock(-3) == "0:00", "負的時間顯示為 0:00")
    check(TimeFormat.duration(7.4) == "7 秒" && TimeFormat.duration(65) == "1 分 5 秒",
          "總時長：不滿一分鐘顯示秒，超過顯示分與秒")
    check(TimeFormat.duration(59.6) == "1 分 0 秒", "總時長四捨五入到秒")
}
