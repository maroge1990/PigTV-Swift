import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore
@testable import SportUI

// 1.12.0 (item 12, Q7 B, Mark): Select on a game plays the best feed at once, with no channel picker; a feed chosen in
// the player's Quality list is kept for that game while it still airs it; the other feeds on air are the quiet step-down
// when the one playing fails to start. Before this change there was no `SportFeeds` (the play was always the first
// channel, and nothing followed a feed that failed).
final class SportFeedsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var ms: Double { now.timeIntervalSince1970 * 1000 }

    private func feed(_ id: String, from: Double? = nil, to: Double? = nil) -> SportEventChannel {
        SportEventChannel(sourceId: 1, rawID: id, name: "Channel \(id)",
                          startTime: from.map { ms + $0 * 60_000 }, endTime: to.map { ms + $0 * 60_000 })
    }

    private func game(_ feeds: [SportEventChannel]) -> SportEvent {
        SportEvent(id: "afl-1", title: "Collingwood v Carlton", league: "AFL", startTime: ms - 600_000,
                   endTime: ms + 3_600_000, channels: feeds)
    }

    func testTheBestFeedPlaysAndTheOthersOnAirFollowInOrder() throws {
        let event = game([feed("701"), feed("702"), feed("88")])
        let pick = try XCTUnwrap(SportFeeds.pick(event, kept: nil, now: now))
        XCTAssertEqual(pick.feed.id, "1:701", "the best (the server's first)")
        XCTAssertEqual(pick.stepDown.map(\.id), ["1:702", "1:88"], "the next feeds, best first")
    }

    func testAKeptChoicePlaysWhileItStillAirs() throws {
        let event = game([feed("701"), feed("702"), feed("88")])
        let pick = try XCTUnwrap(SportFeeds.pick(event, kept: "1:702", now: now))
        XCTAssertEqual(pick.feed.id, "1:702", "the feed chosen in the player's Quality list for this game")
        XCTAssertEqual(pick.stepDown.map(\.id), ["1:701", "1:88"], "then the best, and the rest")
    }

    func testAKeptChoiceThatNoLongerAirsGivesWayToTheBest() throws {
        let event = game([feed("701"), feed("702", from: -10, to: -1), feed("88", from: 90, to: 200)])
        let pick = try XCTUnwrap(SportFeeds.pick(event, kept: "1:702", now: now))
        XCTAssertEqual(pick.feed.id, "1:701", "its airing has ended: the best")
        XCTAssertEqual(pick.stepDown.map(\.id), [], "neither an ended feed nor one that starts later is stepped to")
        XCTAssertEqual(SportFeeds.pick(event, kept: "9:unknown", now: now)?.feed.id, "1:701", "a feed the game no longer has")
    }

    func testAGameWithNoFeedHasNothingToPlay() {
        XCTAssertNil(SportFeeds.pick(game([]), kept: nil, now: now))
    }

    /// 1.12.0 Codex R1 #7: the default and the step-down are feeds airing the game now, by their own airing: never one
    /// starting within five minutes, and never the best when none airs (it would tune what its channel shows first).
    /// Before, a feed starting in 3 minutes was the default and a game with no feed on air played its best regardless.
    func testOnlyFeedsAiringTheGameNowArePickedOrSteppedTo() throws {
        let soon = game([feed("701", from: 3, to: 120), feed("702"), feed("88", from: 4, to: 100)])
        let pick = try XCTUnwrap(SportFeeds.pick(soon, kept: nil, now: now))
        XCTAssertEqual(pick.feed.id, "1:702", "the best starts in 3 minutes: not yet")
        XCTAssertEqual(pick.stepDown.map(\.id), [], "nor is a feed starting in 4 minutes stepped to")
        XCTAssertEqual(SportFeeds.pick(soon, kept: "1:701", now: now)?.feed.id, "1:702", "a kept feed not on yet")
        let none = game([feed("701", from: 3, to: 120), feed("702", from: -60, to: -1)])
        XCTAssertNil(SportFeeds.pick(none, kept: nil, now: now), "nothing airs: nothing is tuned")
        XCTAssertNil(SportFeeds.pick(none, kept: "1:701", now: now))
    }

    /// Codex R1 #7: a step-down feed is checked again just before its resolve: the first still airing the game.
    func testAStepDownFeedIsTunedOnlyInsideItsAiring() {
        let at = { (minutes: Double) in self.now.addingTimeInterval(minutes * 60) }
        XCTAssertTrue(SportFeeds.airs(start: at(-10), end: at(10), at: now))
        XCTAssertFalse(SportFeeds.airs(start: at(-10), end: now, at: now), "its airing has ended")
        XCTAssertFalse(SportFeeds.airs(start: at(1), end: at(10), at: now), "not on yet")
        let airings = [(start: at(-60), end: at(-1)), (start: at(2), end: at(30)), (start: at(-5), end: at(30))]
        XCTAssertEqual(SportFeeds.nextAiring(airings, now: now), 2)
        XCTAssertNil(SportFeeds.nextAiring(Array(airings.prefix(2)), now: now))
    }
}
