import XCTest
@testable import PigBase
@testable import SportCore

/// #489 (Mark, 22 Dec 2026: "there should be no empty columns"): the Sport home's columns. Who gets the spare column,
/// Coming up's top-up from the season's later games, the pause before the columns move, and where focus goes when its
/// card has gone. Before #489 any recording at all kept all three columns, so nothing live was an empty one.
@MainActor
final class SportHomeColumnsTests: XCTestCase {
    private typealias Lane = SportHomeRules.Lane
    private typealias Column = SportHomeRules.Column
    private typealias Drawn = SportHomeRules.Drawn

    private func spans(_ catchUp: Int, _ live: Int, _ comingUp: Int, rows: Int = 3, stacked: Bool = false,
                       unknown: Bool = false) -> [String] {
        SportHomeRules.lanes(catchUp: catchUp, live: live, comingUp: comingUp, rows: rows, stacked: stacked, unknown: unknown)
            .map { "\($0.column.rawValue) \($0.span)" }
    }

    // MARK: Who gets the columns

    func testMarksFourCases() {
        XCTAssertEqual(spans(0, 4, 9), ["liveNow 2", "comingUp 1"], "more than 3 live, no recordings")
        XCTAssertEqual(spans(0, 3, 9), ["liveNow 1", "comingUp 2"], "fewer than 4 live, no recordings")
        XCTAssertEqual(spans(5, 0, 9), ["catchUp 1", "comingUp 2"], "nothing live, recordings (fails before: three columns)")
        XCTAssertEqual(spans(0, 0, 9), ["comingUp 3"], "nothing live, no recordings")
        XCTAssertEqual(spans(0, 4, 9, rows: 4), ["liveNow 1", "comingUp 2"], "four fit in one column on a 13-inch iPad")
        XCTAssertEqual(spans(0, 5, 9, rows: 4), ["liveNow 2", "comingUp 1"])
    }

    func testTheCasesBetweenThem() {
        XCTAssertEqual(spans(5, 9, 9), ["catchUp 1", "liveNow 1", "comingUp 1"], "all three")
        XCTAssertEqual(spans(2, 4, 0), ["catchUp 1", "liveNow 2"], "nothing coming up, more live than a column holds")
        XCTAssertEqual(spans(2, 3, 0), ["catchUp 2", "liveNow 1"])
        XCTAssertEqual(spans(1, 3, 0), ["catchUp 1", "liveNow 2"], "one recording cannot fill two columns")
        XCTAssertEqual(spans(5, 0, 1), ["catchUp 2", "comingUp 1"], "one game to come cannot fill two columns")
        XCTAssertEqual(spans(5, 0, 0), ["catchUp 3"])
        XCTAssertEqual(spans(0, 2, 0), ["liveNow 3"])
        XCTAssertEqual(spans(0, 0, 0), [], "nothing at all: the page's one message")
    }

    /// Every mix of 0 to 13 items a column, three and four rows, side by side and stacked: never a column with nothing
    /// in it, never more than three widths, and no blank column (or row) while there are cards enough for all three.
    func testNoColumnIsEverEmpty() {
        for rows in [3, 4] {
            for stacked in [false, true] {
                for catchUp in 0...13 {
                    for live in 0...13 {
                        for comingUp in 0...13 {
                            let counts: [Column: Int] = [.catchUp: catchUp, .liveNow: live, .comingUp: comingUp]
                            let lanes = SportHomeRules.lanes(catchUp: catchUp, live: live, comingUp: comingUp, rows: rows, stacked: stacked)
                            // The columns (or, stacked, rows of three) a number of cards reaches.
                            func reach(_ count: Int) -> Int { stacked ? (count + 2) / 3 : count }
                            let used = lanes.map { min($0.span, reach(counts[$0.column] ?? 0)) }.reduce(0, +)
                            let enough = counts.values.map(reach).reduce(0, +) >= 3
                            let name = "\(catchUp) recordings, \(live) live, \(comingUp) to come, \(rows) rows, stacked \(stacked)"
                            if lanes.contains(where: { counts[$0.column] == 0 }) { return XCTFail("an empty column: \(name)") }
                            if lanes.map(\.span).reduce(0, +) > 3 { return XCTFail("too wide: \(name)") }
                            if enough, used != 3 { return XCTFail("a blank column: \(name)") }
                            if lanes.contains(where: { $0.limit != $0.span * rows }) { return XCTFail("a wrong cut: \(name)") }
                            if lanes.map(\.column) != Column.allCases.filter({ counts[$0] != 0 }) { return XCTFail("the order: \(name)") }
                        }
                    }
                }
            }
        }
    }

    /// An iPad upright shares out rows of three cards: a second row needs a fourth card.
    func testStackedSectionsTakeASecondRowOnlyWithCardsForIt() {
        XCTAssertEqual(spans(5, 0, 3, stacked: true), ["catchUp 2", "comingUp 1"])
        XCTAssertEqual(spans(5, 0, 4, stacked: true), ["catchUp 1", "comingUp 2"])
        XCTAssertEqual(spans(2, 0, 3, stacked: true), ["catchUp 1", "comingUp 1"])
    }

    /// Whether later games exist could not be read: Coming up keeps one column, its words and its way into Upcoming
    /// (#437 Codex R2), and never takes the spare one.
    func testAFailedReadKeepsTheWayIntoUpcoming() {
        XCTAssertEqual(spans(0, 2, 0, unknown: true), ["liveNow 2", "comingUp 1"])
        XCTAssertEqual(spans(3, 0, 0, unknown: true), ["catchUp 2", "comingUp 1"])
        XCTAssertEqual(spans(0, 0, 0, unknown: true), ["comingUp 3"])
        XCTAssertTrue(SportHomeRules.opens(.comingUp, count: 0, unknown: true))
        XCTAssertFalse(SportHomeRules.opens(.comingUp, count: 0, unknown: false))
        XCTAssertFalse(SportHomeRules.opens(.liveNow, count: 0, unknown: true))
        XCTAssertTrue(SportHomeRules.opens(.comingUp, count: 3, unknown: false))
    }

    // MARK: Coming up's top-up

    private static let day: Double = 86_400_000
    private static let at = Date(timeIntervalSince1970: 1_804_197_600)

    private func front(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        change(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func item(_ id: String, start: Double, source: String = "schedule", sides: [String] = ["Packers", "Lions"],
                      timeValid: Bool = true) throws -> SportUpcomingItem {
        let json: [String: Any] = ["source": source, "listed": false, "timeValid": timeValid, "id": id, "league": "NFL",
                                   "start": start, "status": "scheduled", "title": sides.joined(separator: " v "),
                                   "competitors": sides.map { ["name": $0] }, "followed": true, "channels": [Any]()]
        return try JSONDecoder().decode(SportUpcomingItem.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testLaterGamesFillAShortComingUpAfterTheNearOnes() throws {
        let front = try front()
        let near = SportHomeRules.comingUp(front)
        XCTAssertEqual(near.count, 2)
        var topUp = SportHomeTopUp()
        XCTAssertTrue(topUp.due(near: near.count, follows: front.follows, now: Self.at))
        XCTAssertFalse(topUp.heard)
        let items = [try item("b", start: front.now + 21 * Self.day), try item("a", start: front.now + 14 * Self.day),
                     try item("gone", start: front.now - Self.day),
                     try item("near", start: front.now + Self.day, source: "scoreboard")]
        topUp.hear(.page(SportUpcomingPage(items: items)), follows: front.follows, now: Self.at)
        XCTAssertTrue(topUp.heard)
        XCTAssertEqual(topUp.comingUp(near: near, front: front).map(\.id), near.map(\.id) + ["a", "b"],
                       "soonest first; not one that has started, nor a near-window card (the front page's own)")
        XCTAssertNotNil(topUp.planned("a"))
        XCTAssertNil(topUp.planned(near[0].id))
        XCTAssertFalse(topUp.due(near: 2, follows: front.follows, now: Self.at.addingTimeInterval(60)), "a good answer is kept")
        XCTAssertTrue(topUp.due(near: 2, follows: front.follows, now: Self.at.addingTimeInterval(SportHomeTopUp.maxAge)))
        XCTAssertFalse(topUp.due(near: SportHomeTopUp.slots, follows: [], now: Self.at), "a full page asks nothing")
    }

    /// A game that has come into the near window since the last answer is one card: the front page's.
    func testAGameTheFrontPageHasIsNeverTwice() throws {
        let front = try front()
        let near = SportHomeRules.comingUp(front)
        let game = try XCTUnwrap(near.first { $0.competitors.count == 2 })
        var topUp = SportHomeTopUp()
        topUp.hear(.page(SportUpcomingPage(items: [
            try item(game.id, start: game.start), try item("other-id", start: game.start, sides: game.competitors.map(\.name)),
        ])), follows: front.follows, now: Self.at)
        XCTAssertEqual(topUp.comingUp(near: near, front: front).map(\.id), near.map(\.id))
    }

    func testAFailureKeepsTheLastGoodAnswerAndIsAskedAgain() throws {
        let front = try front()
        var topUp = SportHomeTopUp()
        topUp.hear(.failed, follows: front.follows, now: Self.at)
        XCTAssertTrue(topUp.unsure)
        XCTAssertTrue(topUp.due(near: 0, follows: front.follows, now: Self.at), "asked again with the next answer")
        topUp.hear(.page(SportUpcomingPage(items: [try item("a", start: front.now + 14 * Self.day)])), follows: front.follows, now: Self.at)
        XCTAssertFalse(topUp.unsure)
        topUp.hear(.failed, follows: front.follows, now: Self.at)
        XCTAssertEqual(topUp.later(in: front).map(\.id), ["a"], "the last good answer stays")
        topUp.hear(.page(SportUpcomingPage(items: [], complete: false)), follows: front.follows, now: Self.at)
        XCTAssertEqual(topUp.later(in: front).map(\.id), ["a"], "a season that could not be read says nothing")
        XCTAssertTrue(topUp.unsure)
        topUp.hear(.failed, follows: [], now: Self.at)
        XCTAssertTrue(topUp.later(in: front).isEmpty, "other follows: never an unfollowed team's games")
    }

    func testNothingLaterIsCertainOnlyFromACompleteAnswerOrAnOlderServer() throws {
        let front = try front()
        var topUp = SportHomeTopUp()
        topUp.hear(.page(SportUpcomingPage(items: [])), follows: front.follows, now: Self.at)
        XCTAssertFalse(topUp.unsure)
        topUp.hear(.missing, follows: front.follows, now: Self.at)
        XCTAssertFalse(topUp.unsure)
        topUp.unavailable()
        XCTAssertTrue(topUp.heard)
        XCTAssertFalse(topUp.unsure)
    }

    func testTheCountIsTheNearGamesOrTheCardsShown() {
        XCTAssertEqual(SportHomeTopUp.count(near: 11, total: 12, limit: 3), 11)
        XCTAssertEqual(SportHomeTopUp.count(near: 1, total: 12, limit: 9), 9)
        XCTAssertEqual(SportHomeTopUp.count(near: 0, total: 0, limit: 3), 0)
    }

    func testAGameWithNoTimeYetShowsItsDayAlone() {
        let when = SportHomeRules.when(1_804_197_600_000, timed: false)
        XCTAssertFalse(when.day.isEmpty)
        XCTAssertEqual(when.time, "")
        XCTAssertNotEqual(SportHomeRules.when(1_804_197_600_000).time, "")
    }

    // MARK: Columns that hold still

    func testTheColumnsHoldWhileThePageIsInUse() {
        let one = SportHomeRules.lanes(catchUp: 0, live: 3, comingUp: 9, rows: 3)
        let two = SportHomeRules.lanes(catchUp: 0, live: 4, comingUp: 9, rows: 3)
        let shape = SportHomeSteady.Shape(rows: 3, stacked: false)
        var steady = SportHomeSteady()
        XCTAssertEqual(steady.lanes(one, shape: shape), one, "the page opens on what is wanted")
        steady.take(one, shape: shape)
        XCTAssertTrue(steady.waits(two, shape: shape))
        XCTAssertEqual(steady.lanes(two, shape: shape), one, "a fourth live game does not move the columns at once")
        XCTAssertFalse(steady.waits(two, shape: SportHomeSteady.Shape(rows: 3, stacked: true)), "a turned iPad does")
        XCTAssertEqual(steady.lanes([], shape: shape), [], "nothing left at all: the message, at once")
        steady.take(two, shape: shape)
        XCTAssertEqual(steady.lanes(two, shape: shape), two)
        steady.release()
        XCTAssertEqual(steady.lanes(one, shape: shape), one, "a new opening")
    }

    func testTheHoldIsTenSecondsFromTheLastMove() {
        XCTAssertEqual(SportHomeSteady.wait(since: nil, now: Self.at), 0, "never touched")
        XCTAssertEqual(SportHomeSteady.wait(since: Self.at, now: Self.at), 10, accuracy: 0.001)
        XCTAssertEqual(SportHomeSteady.wait(since: Self.at, now: Self.at.addingTimeInterval(4)), 6, accuracy: 0.001)
        XCTAssertEqual(SportHomeSteady.wait(since: Self.at, now: Self.at.addingTimeInterval(60)), 0)
        XCTAssertEqual(SportHomeSteady.wait(since: Self.at.addingTimeInterval(60), now: Self.at), 10, "a clock set back")
    }

    // MARK: Focus

    private func after(_ focus: String?, _ before: [Drawn], _ after: [Drawn]) -> String? {
        SportHomeRules.focusAfter(focus, before: before, after: after)
    }

    func testFocusStaysOnItsCard() {
        let before = [Drawn(column: .liveNow, ids: ["a"]), Drawn(column: .comingUp, ids: ["b", "c", "d"])]
        XCTAssertNil(after("sport.home.comingUp.c", before, [Drawn(column: .comingUp, ids: ["b", "c", "d"])]),
                     "still drawn: left alone")
        XCTAssertNil(after(nil, before, []), "focus elsewhere (the tab bar) is never taken")
        XCTAssertNil(after("something.else", before, []))
    }

    func testFocusFollowsAGameThatGoesLive() {
        let before = [Drawn(column: .liveNow, ids: ["a"]), Drawn(column: .comingUp, ids: ["b", "c"])]
        let now = [Drawn(column: .liveNow, ids: ["b", "a"]), Drawn(column: .comingUp, ids: ["c"])]
        XCTAssertEqual(after("sport.home.comingUp.b", before, now), "sport.home.liveNow.b")
    }

    func testFocusGoesToTheNeighbourThenTheNextColumn() {
        let before = [Drawn(column: .catchUp, ids: ["1", "2"]), Drawn(column: .liveNow, ids: ["a", "b"]),
                      Drawn(column: .comingUp, ids: ["c"])]
        XCTAssertEqual(after("sport.home.liveNow.b", before,
                             [Drawn(column: .liveNow, ids: ["a"]), Drawn(column: .comingUp, ids: ["c"])]), "sport.home.liveNow.a")
        XCTAssertEqual(after("sport.home.liveNow.a", before,
                             [Drawn(column: .catchUp, ids: ["1", "2"]), Drawn(column: .comingUp, ids: ["c"])]), "sport.home.comingUp.c")
        XCTAssertEqual(after("sport.home.liveNow.a", before, [Drawn(column: .catchUp, ids: ["1", "2"])]), "sport.home.catchUp.1")
        XCTAssertEqual(after("sport.home.liveNow.a", before,
                             [Drawn(column: .liveNow, ids: [], button: false), Drawn(column: .comingUp, ids: ["c"])]),
                       "sport.home.comingUp.c", "an emptied column still holding")
        XCTAssertNil(after("sport.home.liveNow.a", before, []), "nothing left to go to")
    }

    func testFocusOnAColumnsButtonThatHasGoneGoesToTheNextColumn() {
        let before = [Drawn(column: .liveNow, ids: ["a"]), Drawn(column: .comingUp, ids: ["c"])]
        XCTAssertEqual(after("sport.home.button.liveNow", before, [Drawn(column: .comingUp, ids: ["c"])]), "sport.home.comingUp.c")
        XCTAssertNil(after("sport.home.button.comingUp", before, [Drawn(column: .comingUp, ids: ["c", "d"])]))
    }
}
