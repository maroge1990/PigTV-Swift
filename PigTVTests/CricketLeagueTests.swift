import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

// The cricket scoreboard's words, on `sport-pages-d43.json`.
final class CricketLeagueTests: XCTestCase {
    private func page() throws -> CricketPage { try SportPagesFixture.part(["cricket"]) }

    func testTheScoreboardHasAnInningsPerColumn() throws {
        let lead = try XCTUnwrap(try page().lead)
        let board = CricketPageText.scoreboard(lead)
        XCTAssertEqual(board.headers, ["1st inns", "2nd inns", "Overs"])
        XCTAssertEqual(board.rows.count, 2)
        XCTAssertEqual(board.rows[0].prefix(2).map { $0 }, ["329", "294/5"])
        XCTAssertNotNil(board.rows[0][2], "the open innings' overs")
        XCTAssertNil(board.rows[1][1], "one innings: nothing in the second column")
    }
}
