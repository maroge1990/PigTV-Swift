import XCTest
@testable import PigBase
@testable import SportCore

/// The Sport home's live words on the server's own answers (rounds 48 to 53).
final class SportSkeletonTests: XCTestCase {
    /// Rule 17 / N2: a live card with no clock says "Live", not "Live".
    func testALiveCardWithNoClockSaysLive() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.progress.period == nil
            && $0.family != .cricket && $0.freshness == "fresh" })
        XCTAssertEqual(SportFrontText.cardClock(game, in: front, hidden: false), "Live")
    }

    /// Rule 17 / N2, S1: live words are "Live" (no capitals) wherever a row or chip falls back to them.
    func testLiveWordsHaveNoCapitals() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.family != .cricket })
        XCTAssertEqual(game.statusLabel, "Live")
        XCTAssertEqual(SportLabels.yours(sport: "Football"), "Your team")
    }
}
