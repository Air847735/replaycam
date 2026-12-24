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

    let summer = cal.date(from: DateComponents(year: 2026, month: 7, day: 4, hour: 12))!
    check(ClipGrouping.dayTitle(summer, calendar: cal, now: cal.date(from: DateComponents(year: 2026, month: 12, day: 24))!)
              == summer.formatted(.dateTime.month().day())
          && ClipGrouping.dayTitle(summer, calendar: cal, now: cal.date(from: DateComponents(year: 2027, month: 1, day: 3))!)
              == summer.formatted(.dateTime.year().month().day()), "同一年只寫月日，跨年之後會加上年份")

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

    // ── Total playing time of a day ──
    var totals = DayTotals()
    let today = groups[0], yesterday = groups[1]
    check(totals.seconds(for: today) == nil && totals.needingCount(among: groups).map(\.id) == groups.map(\.id),
          "總時長：還沒算過的日子沒有數字，全部都要算")
    totals.set(12, for: today)
    check(totals.seconds(for: today) == 12 && totals.needingCount(among: groups).map(\.id) == [yesterday.id, groups[2].id],
          "算過的日子記住數字，不用再算")
    // A clip is added to today (an import, or a new recording).
    let withNew = ClipGrouping.dateGroups(from: [clip("new", at(0, 23, 59))] + clips, calendar: cal, now: now)
    check(withNew[0].id == today.id && totals.needingCount(among: withNew).contains { $0.id == today.id },
          "同一天多了一支片段：這一天要重算")
    check(totals.seconds(for: withNew[0]) == 12, "重算完成前先顯示原本的數字，不會閃一下消失")
    totals.set(15, for: withNew[0])
    check(totals.seconds(for: withNew[0]) == 15 && !totals.needingCount(among: withNew).contains { $0.id == today.id },
          "重算後換成新的數字")
    // A clip is deleted, or moved into a folder: the day lists fewer clips.
    let withFewer = ClipGrouping.dateGroups(from: [clip("new", at(0, 23, 59))] + clips.dropFirst(), calendar: cal, now: now)
    check(totals.needingCount(among: withFewer).contains { $0.id == today.id }, "同一天少了一支片段：也要重算")
    // The same clips again need no counting, and other days are left alone.
    totals.set(5, for: yesterday)
    check(!totals.needingCount(among: withNew).contains { $0.id == yesterday.id } && totals.seconds(for: yesterday) == 5,
          "沒有變動的日子不重算")
    check(ClipGrouping.countedClips(in: groups) == [["a.mp4", "b.mp4", "c.mp4"], ["d.mp4", "e.mp4"], ["f.mp4"]]
          && ClipGrouping.countedClips(in: groups) != ClipGrouping.countedClips(in: withNew)
          && ClipGrouping.countedClips(in: withNew) != ClipGrouping.countedClips(in: withFewer),
          "片段清單有任何變動，都會觸發重新檢查")

    // ── Time texts ──
    check(TimeFormat.clock(0) == "0:00" && TimeFormat.clock(7.9) == "0:07" && TimeFormat.clock(92) == "1:32",
          "播放時間格式為 分:秒")
    check(TimeFormat.clock(-3) == "0:00", "負的時間顯示為 0:00")
    check(TimeFormat.duration(7.4) == "7 秒" && TimeFormat.duration(65) == "1 分 5 秒",
          "總時長：不滿一分鐘顯示秒，超過顯示分與秒")
    check(TimeFormat.duration(59.6) == "1 分 0 秒", "總時長四捨五入到秒")
}

/// The player's scrubber arithmetic.
func testScrubberMath() {
    print("\n— 播放器：scrubber 的計算 —")
    let times = ScrubberMath.thumbnailTimes(duration: 3, count: 30)
    check(times.count == 30 && times.first == 0 && abs((times.last ?? 0) - 3) < 1e-9,
          "30 張縮圖平均分布在整支影片上，頭尾各一張")
    check(zip(times, times.dropFirst()).allSatisfy { $0 < $1 }, "縮圖時間由小到大")
    check(ScrubberMath.thumbnailTimes(duration: 0, count: 30).isEmpty
          && ScrubberMath.thumbnailTimes(duration: 3, count: 1).isEmpty, "長度為 0 或只要 1 張時不產生縮圖")

    check(ScrubberMath.progress(time: 1.5, duration: 3) == 0.5, "播放進度 = 時間 ÷ 長度")
    check(ScrubberMath.progress(time: 1.5, duration: 0) == 0, "長度未知時進度為 0")

    check(ScrubberMath.playheadX(progress: 0.5, width: 300) == 150, "播放頭在進度對應的位置")
    check(ScrubberMath.playheadX(progress: 1.2, width: 300) == 297 && ScrubberMath.playheadX(progress: -1, width: 300) == 0,
          "播放頭不會超出縮圖列")
    check(ScrubberMath.playheadX(progress: 0.5, width: 0) == 0, "寬度為 0 時不會當機")

    check(ScrubberMath.time(atX: 150, width: 300, duration: 4) == 2, "手指位置換算成時間")
    check(ScrubberMath.time(atX: -20, width: 300, duration: 4) == 0 && ScrubberMath.time(atX: 999, width: 300, duration: 4) == 4,
          "手指拖出縮圖列時停在頭或尾")
    check(ScrubberMath.time(atX: 10, width: 0, duration: 4) == 0, "寬度為 0 時時間為 0")

    check(ScrubberMath.thumbnailIndex(time: 0, duration: 3, count: 30) == 0
          && ScrubberMath.thumbnailIndex(time: 3, duration: 3, count: 30) == 29
          && ScrubberMath.thumbnailIndex(time: 1.5, duration: 3, count: 30) == 14, "預覽圖取對應時間的那一張")
    check(ScrubberMath.thumbnailIndex(time: 9, duration: 3, count: 30) == 29, "時間超過長度時取最後一張")
    check(ScrubberMath.thumbnailIndex(time: 1, duration: 3, count: 0) == nil
          && ScrubberMath.thumbnailIndex(time: 1, duration: 0, count: 30) == nil, "沒有縮圖或長度未知時沒有預覽圖")

    check(ScrubberMath.previewOffsetX(dragX: 150, width: 300) == 0, "預覽氣泡跟著手指（中間）")
    check(ScrubberMath.previewOffsetX(dragX: 0, width: 300) == -120 && ScrubberMath.previewOffsetX(dragX: 300, width: 300) == 120,
          "預覽氣泡不會超出縮圖列左右")
    check(ScrubberMath.previewOffsetX(dragX: 10, width: 40) == 10, "縮圖列很窄時不會當機")
}
