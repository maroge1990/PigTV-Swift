import XCTest
@testable import PigBase
@testable import SportCore

/// 1.12.0 (fix 5): the Sport home tiles read "Half" / "End Q1" at a break, not the clock the game stopped on ("Q2 0:00").
/// The player's clock was fixed in 1.7.1 (L2) but `SportFrontText.cardClock`, which the tiles use, still built period + clock.
final class SportCardClockBreakTests: XCTestCase {
    private static let now = 1_793_000_000_000

    private func front(status: String, breakLabel: String?) throws -> SportFront {
        var game: [String: Any] = [
            "id": "g", "league": "NFL", "title": "Game g", "start": Self.now - 600_000, "status": status,
            "freshness": "fresh", "progress": ["clock": "0:00", "period": 2],
            "availability": "matched", "broadcastStatus": "on-tv", "channels": [], "events": [], "canWatch": true,
            "competitors": [["id": "1", "name": "Green Bay Packers"], ["id": "2", "name": "Chicago Bears"]],
            "followed": false, "scores": ["7", "3"],
        ]
        if let breakLabel { game["breakLabel"] = breakLabel }
        let json: [String: Any] = ["now": Self.now, "spoilerFree": false, "scores": "fresh", "sports": [], "follows": [],
                                   "rails": [], "games": [game]]
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testABreakReadsAsItsWordsNotTheStoppedClock() throws {
        let half = try front(status: "break", breakLabel: "Half")
        XCTAssertEqual(SportFrontText.cardClock(try XCTUnwrap(half.games.first), in: half, hidden: false), "Half")
        let quarter = try front(status: "break", breakLabel: "End Q1")
        XCTAssertEqual(SportFrontText.cardClock(try XCTUnwrap(quarter.games.first), in: quarter, hidden: false), "End Q1")
        let bare = try front(status: "break", breakLabel: nil)
        XCTAssertEqual(SportFrontText.cardClock(try XCTUnwrap(bare.games.first), in: bare, hidden: false), "Break")
    }

    func testPlayOnStillReadsTheClock() throws {
        let live = try front(status: "live", breakLabel: nil)
        XCTAssertEqual(SportFrontText.cardClock(try XCTUnwrap(live.games.first), in: live, hidden: false), "Q2 0:00")
    }
}
