import XCTest
@testable import PigTV

/// 1.12.0 (item 9, T8 = Q3 A with Mark's change): the Apple TV's full-list card (SportListCardRules.swift). Before 1.12.0
/// "All N" pushed a full page in fixed 6 + 6 + 4 columns (`SportShape.fullList`), so every test here fails on the base.
final class SportListCardRulesTests: XCTestCase {
    private typealias R = SportListCardRules

    /// Columns and width by count: up to 5 one column at 1120, 6-10 two at 1120, 11 and more three at 1680 (Fable: a
    /// 1680 card with five rows would look empty).
    func testColumnsAndWidthFollowTheCount() throws {
        for count in 1...5 {
            let layout = try XCTUnwrap(R.layout(count: count))
            XCTAssertEqual(layout.columns, 1, "\(count)")
            XCTAssertEqual(layout.width, 1120, "\(count)")
            XCTAssertEqual(layout.rows, count, "\(count)")
        }
        for count in 6...10 {
            let layout = try XCTUnwrap(R.layout(count: count))
            XCTAssertEqual(layout.columns, 2, "\(count)")
            XCTAssertEqual(layout.width, 1120, "\(count)")
            XCTAssertEqual(layout.rows, (count + 1) / 2, "\(count)")
        }
        for count in 11...45 {
            let layout = try XCTUnwrap(R.layout(count: count))
            XCTAssertEqual(layout.columns, 3, "\(count)")
            XCTAssertEqual(layout.width, 1680, "\(count)")
        }
        XCTAssertEqual(R.layout(count: 15)?.rows, 5, "the board's 15 games: three columns of five")
    }

    /// Fable: a list over ~45 rows (a golf field, a squad) stays a page; an empty list opens nothing.
    func testALongListStaysAPage() {
        XCTAssertTrue(R.opensAsCard(45))
        XCTAssertFalse(R.opensAsCard(46))
        XCTAssertNil(R.layout(count: 46))
        XCTAssertNil(R.layout(count: 78), "the golf field")
        XCTAssertNil(R.layout(count: 0))
        XCTAssertTrue(R.opensOnTV(16, tv: true), "the TV's All 16 games opens the card")
        XCTAssertFalse(R.opensOnTV(78, tv: true), "the TV's golf field stays a page")
        XCTAssertFalse(R.opensOnTV(16, tv: false), "the iPhone keeps its page")
        XCTAssertNotEqual(R.cardKey("g1"), "g1", "a card row's focus key differs from the page row's")
    }

    /// It scrolls inside only past 3 x 5, by row, the cut sixth row as the cue; up to 15 the grid is every row.
    func testItScrollsOnlyPastThreeColumnsOfFive() throws {
        XCTAssertEqual(R.scrollThreshold, 15)
        XCTAssertFalse(try XCTUnwrap(R.layout(count: 15)).scrolls)
        let sixteen = try XCTUnwrap(R.layout(count: 16))
        XCTAssertTrue(sixteen.scrolls)
        XCTAssertEqual(sixteen.rows, 6)
        XCTAssertEqual(try XCTUnwrap(R.layout(count: 15)).gridHeight, 5 * 116 + 4 * R.rowGap)
        XCTAssertEqual(sixteen.gridHeight, 5 * (116 + R.rowGap) + 58, "five rows and half the sixth")
        XCTAssertEqual(R.row, 116, "the page's Sport game row, not the board's 104")
    }

    /// The columns share the card's inner width with one gap between them.
    func testColumnsFillTheCard() throws {
        for count in [3, 8, 15] {
            let layout = try XCTUnwrap(R.layout(count: count))
            let drawn = Double(layout.columns) * layout.columnWidth + Double(layout.columns - 1) * R.columnGap
            XCTAssertLessThanOrEqual(drawn, layout.width - 2 * R.sidePadding, "\(count)")
            XCTAssertGreaterThan(drawn, layout.width - 2 * R.sidePadding - Double(layout.columns), "\(count)")
        }
    }

    private struct Game: Equatable {
        let id: String
        let live: Bool
        let upcoming: Bool
        let start: Double
    }

    /// Live first, then the rest in the order given; filled across the rows, so the live games form the top row.
    func testLiveFirstFilledAcrossTheRows() {
        let games = [
            Game(id: "a", live: false, upcoming: false, start: 1),
            Game(id: "b", live: true, upcoming: false, start: 2),
            Game(id: "c", live: false, upcoming: true, start: 3),
            Game(id: "d", live: true, upcoming: false, start: 4),
            Game(id: "e", live: true, upcoming: false, start: 5),
            Game(id: "f", live: false, upcoming: true, start: 6),
            Game(id: "g", live: false, upcoming: true, start: 7),
        ]
        let ordered = R.ordered(games, live: \.live)
        XCTAssertEqual(ordered.map(\.id), ["b", "d", "e", "a", "c", "f", "g"])
        let rows = R.rows(ordered, columns: 3)
        XCTAssertEqual(rows.map { $0.map(\.id) }, [["b", "d", "e"], ["a", "c", "f"], ["g"]], "across, not down")
        XCTAssertTrue(rows[0].allSatisfy(\.live), "the live games are the top row")
        XCTAssertEqual(R.rows([Int](), columns: 2), [])
    }

    /// Arrival focus: the first live game; else the next to start (not the first row, which may be finished); else the
    /// first.
    func testArrivalIsTheFirstLiveElseTheNextToStart() {
        func arrival(_ games: [Game]) -> Int? {
            R.arrival(games, live: \.live, upcoming: \.upcoming, start: \.start)
        }
        let live = [Game(id: "a", live: false, upcoming: false, start: 1), Game(id: "b", live: true, upcoming: false, start: 2)]
        XCTAssertEqual(arrival(R.ordered(live, live: \.live)), 0, "live first, so the top-left")
        XCTAssertEqual(arrival(live), 1, "the first live in the order given")
        let none = [Game(id: "a", live: false, upcoming: false, start: 1), Game(id: "b", live: false, upcoming: true, start: 9),
                    Game(id: "c", live: false, upcoming: true, start: 5)]
        XCTAssertEqual(arrival(none), 2, "the next to start")
        let over = [Game(id: "a", live: false, upcoming: false, start: 1), Game(id: "b", live: false, upcoming: false, start: 2)]
        XCTAssertEqual(arrival(over), 0, "all over: the first")
        XCTAssertNil(arrival([]))
    }

    /// Codex R1 #13: golf's "All N players" decides as the other lists: a card for a field of ~45 or fewer on the TV,
    /// the page above that (and on touch). It pushed the page for every field.
    func testGolfsFullFieldFollowsTheSameSizeDecision() throws {
        XCTAssertTrue(R.golfOpensOnTV(field: 45, rows: 45, tv: true), "45 players: a card")
        XCTAssertTrue(R.golfOpensOnTV(field: 0, rows: 30, tv: true), "no field count: the board's rows")
        XCTAssertFalse(R.golfOpensOnTV(field: 46, rows: 20, tv: true), "the row names 46: the page")
        XCTAssertFalse(R.golfOpensOnTV(field: 156, rows: 156, tv: true), "a full field stays a page")
        XCTAssertFalse(R.golfOpensOnTV(field: 30, rows: 30, tv: false), "touch keeps its page and the iPad its link")
        let source = try SourceFiles.text("SportEventsSkeleton.swift")
        XCTAssertTrue(source.contains("if SportListCardRules.golfOpensOnTV(field: field, rows: indexed.count) { padList = true; return }"),
                      "golf's All N row opens the card")
        XCTAssertTrue(source.contains("SportGolfCardRow(line:"), "the TV's cover draws the field as the list card")
    }

    /// The rose league kicker sits above the title; the title says how many are live.
    func testTheTitleSaysHowManyAreLive() {
        XCTAssertEqual(R.title("All 15 games", live: 4), "All 15 games · 4 live")
        XCTAssertEqual(R.title("All 15 games", live: 0), "All 15 games")
        XCTAssertEqual(R.liveNote(1), "1 live")
        XCTAssertNil(R.liveNote(0))
    }
}
