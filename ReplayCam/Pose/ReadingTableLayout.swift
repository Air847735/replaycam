import CoreGraphics

/// How high the table of angles and speeds is, and its rows. The fewer the user wants to see,
/// the higher each row — up to a point, from which on the room goes to the video.
nonisolated struct ReadingTableLayout {
    static let headerHeight: CGFloat = 28
    /// A table whose rows would have to be lower than this scrolls instead.
    static let lowestRow: CGFloat = 40

    /// How many rows there are under each header.
    private let rowCounts: [Int]

    init(_ groups: [ReadingGroup]) { rowCounts = groups.map(\.rows.count) }

    private var rowCount: Int { rowCounts.reduce(0, +) }

    /// All headers together; one is there even without any row, for the button that opens the choice.
    private var headers: CGFloat { CGFloat(max(1, rowCounts.count)) * Self.headerHeight }

    /// The height with rows of a certain height.
    func height(rows: CGFloat) -> CGFloat { headers + CGFloat(rowCount) * rows }

    /// The height on an upright screen, `usualRow` being that of a row in a table of four: as
    /// much as those four take, and for more than four rows a little under a third of the screen.
    func height(usualRow: CGFloat, screen: CGFloat) -> CGFloat {
        let ofFour = headers + 4 * usualRow
        return min(height(rows: usualRow * 1.5), rowCount <= 4 ? ofFour : max(ofFour, screen * 0.31))
    }

    struct Rows: Equatable {
        let height: CGFloat
        /// Not all of them fit.
        let scrolls: Bool
    }

    /// The rows in a table of a certain height. If they do not all fit, one is cut in half at
    /// the lower edge: that shows that there is more.
    func rows(in height: CGFloat) -> Rows {
        let share = (height - headers) / CGFloat(max(1, rowCount))
        guard rowCount > 0, share < Self.lowestRow else { return Rows(height: share, scrolls: false) }
        // How high the rows would have to be for each of them to be the one cut in half.
        var above = 0, heights: [CGFloat] = []
        for (group, count) in rowCounts.enumerated() {
            let room = height - CGFloat(group + 1) * Self.headerHeight
            heights += (above..<above + count).map { room / (CGFloat($0) + 0.5) }
            above += count
        }
        let easyToTouch: CGFloat = 44
        let best = heights.filter { (Self.lowestRow...60).contains($0) }.min { abs($0 - easyToTouch) < abs($1 - easyToTouch) }
        return Rows(height: best ?? easyToTouch, scrolls: true)
    }
}
