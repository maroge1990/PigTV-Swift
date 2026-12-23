import XCTest
@testable import GuideCore
@testable import PigBase
@testable import SportCore

/// The order and arrival of "All live games" (SportListCardRules.swift).
final class SportListCardRulesTests: XCTestCase {
    private typealias R = SportListCardRules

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
}
