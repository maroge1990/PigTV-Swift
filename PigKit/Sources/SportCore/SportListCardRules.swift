import Foundation
import PigBase

// 1.12.0 (item 9, T8 = Q3 A with Mark's change; board Q3Lists A, fable-review-1 Q3, AGREED "Full list card in columns"):
// on the Apple TV "All N" stays the full-size row slot, and Select on it opens the full list as a centred card in columns,
// not a pushed page. The card hugs its content: one column up to five games and two columns in a 1120 card, three columns
// only at 1680 (a 1680 card with five rows would look empty); rows are the page's 116 pt Sport game rows (one height),
// filled across the rows with the live games first, so they form the top row; it scrolls inside, by row, only past three
// columns of five (the cut row is the cue); arrival focus on the first live game, else the next to start. A list longer
// than about 45 rows (a golf field, a squad) stays a page. Pure (tests `SportListCardRulesTests`).

/// The Apple TV's full-list card. Pure.
nonisolated package enum SportListCardRules {
    /// The rows a column shows before the card scrolls (three columns of five).
    package static let rowsShown = 5
    package static let maxColumns = 3
    /// Past this many items the card scrolls inside (3 x 5).
    package static let scrollThreshold = rowsShown * maxColumns
    /// Fable: a list longer than about 45 rows stays a page.
    package static let pageLimit = 45
    /// The card's widths: the Record pop-up family's 1120, and 1680 for three columns only.
    package static let narrowWidth: Double = 1120
    package static let wideWidth: Double = 1680
    /// The page's Sport game row on the TV (`SportSkeletonMetrics.gameRow`, N3): one height, never the board's 104.
    package static let row: Double = 116
    /// Between rows (the rows are tiles) and between columns (`SportSkeletonMetrics.columnGap`).
    package static let rowGap: Double = 12
    package static let columnGap: Double = 24
    /// The card's padding at its sides and at its top and foot.
    package static let sidePadding: Double = 40
    package static let endPadding: Double = 36

    package struct Layout: Equatable, Sendable {
        /// 1, 2 or 3.
        package let columns: Int
        /// The grid's rows (filled across).
        package let rows: Int
        /// The card's width: 1120, or 1680 for three columns.
        package let width: Double
        /// Past 3 x 5: the grid scrolls inside the card.
        package let scrolls: Bool

        /// The columns' share of the card's inside, before any focus room.
        private var inner: Double {
            width - 2 * SportListCardRules.sidePadding - Double(columns - 1) * SportListCardRules.columnGap
        }

        /// #422 (1.19.0): the focus room the grid keeps round its tiles when it scrolls (the scroll view clips at its
        /// edges, so the focused tile's lift and ring, `PigFocusLift.tile`, would be cut at the sides and the top). An
        /// unscrolled grid is not clipped (the card's 40 pt sides hold the ring): none.
        package var focusRoom: Double {
            guard scrolls else { return 0 }
            return Double(PigFocusLift.tile.focusRoom(forWidth: CGFloat(inner / Double(max(1, columns)))))
        }

        /// One column's width inside the card (and inside the focus room).
        package var columnWidth: Double {
            ((inner - 2 * focusRoom) / Double(max(1, columns))).rounded(.down)
        }

        /// The grid's shown height: every row, or (scrolling) the focus room above, five rows and half of the sixth, the
        /// cut row as the cue.
        package var gridHeight: Double {
            let row = SportListCardRules.row, gap = SportListCardRules.rowGap
            if scrolls { return focusRoom + Double(SportListCardRules.rowsShown) * (row + gap) + row / 2 }
            return Double(rows) * row + Double(max(0, rows - 1)) * gap
        }

        package init(columns: Int, rows: Int, width: Double, scrolls: Bool) {
            self.columns = columns
            self.rows = rows
            self.width = width
            self.scrolls = scrolls
        }
    }

    /// The list opens as a card (else it stays a page: over ~45 rows).
    package static func opensAsCard(_ count: Int) -> Bool { count > 0 && count <= pageLimit }

    /// "All N"'s row slot opens the card: on the Apple TV, up to ~45 rows. The iPhone keeps its page; the iPad has its
    /// own link and card (1.8.0 C8).
    package static func opensOnTV(_ count: Int, tv: Bool = onTV) -> Bool { tv && opensAsCard(count) }

    /// Codex R1 #13: golf's "All N players" decides as every other list, on the size its row names (the larger of the
    /// field count and the board's rows): a card up to ~45, else the page.
    package static func golfOpensOnTV(field: Int, rows: Int, tv: Bool = onTV) -> Bool { opensOnTV(max(field, rows), tv: tv) }

    package static var onTV: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }

    /// A row's focus key inside the card, apart from the same row's on the page under it.
    package static func cardKey(_ id: String) -> String { "card:\(id)" }

    /// The card for `count` items: 1 column (up to 5) or 2 (up to 10) at 1120, 3 at 1680; nil when it stays a page.
    /// `unbounded` (1.14.0, All live games): the Sport home's lists never become a page; past ~45 they keep scrolling.
    package static func layout(count: Int, unbounded: Bool = false) -> Layout? {
        guard opensAsCard(count) || (unbounded && count > 0) else { return nil }
        let columns = count <= rowsShown ? 1 : count <= 2 * rowsShown ? 2 : maxColumns
        let rows = (count + columns - 1) / columns
        return Layout(columns: columns, rows: rows, width: columns == maxColumns ? wideWidth : narrowWidth,
                      scrolls: count > scrollThreshold)
    }

    /// The live items first, then the rest, each in the order given (kick-off order).
    package static func ordered<T>(_ items: [T], live: (T) -> Bool) -> [T] {
        items.filter(live) + items.filter { !live($0) }
    }

    /// The grid's rows, filled across: row r holds items r * columns ..< (r + 1) * columns.
    package static func rows<T>(_ items: [T], columns: Int) -> [[T]] {
        guard columns > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
    }

    /// Arrival focus (N4) in the ordered items: the first live one; else the next to start (the earliest `start` among the
    /// ones to come, ties to the first); else the first.
    package static func arrival<T>(_ items: [T], live: (T) -> Bool, upcoming: (T) -> Bool, start: (T) -> Double) -> Int? {
        guard !items.isEmpty else { return nil }
        if let first = items.firstIndex(where: live) { return first }
        var best: Int?
        for index in items.indices where upcoming(items[index]) {
            if best == nil || start(items[index]) < start(items[best!]) { best = index }
        }
        return best ?? 0
    }

    /// The title's live note: "4 live", none with nothing live.
    package static func liveNote(_ live: Int) -> String? { live > 0 ? "\(live) live" : nil }

    /// The title as spoken and as the board writes it: "All 15 games · 4 live".
    package static func title(_ title: String, live: Int) -> String {
        [title, liveNote(live)].compactMap { $0 }.joined(separator: " · ")
    }
}
