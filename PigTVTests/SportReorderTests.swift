import XCTest
@testable import GuideUI
@testable import PigBase
@testable import SportCore

/// Build 2 D10/D14: moving a sport in Apple TV Settings › Sport (`SportReorder`).
final class SportReorderTests: XCTestCase {
    private let sports = ["Football", "Cricket", "NFL", "Tennis"]

    func testHoldMoveAndMenuRestoresTheOldOrder() {
        var reorder = SportReorder(order: sports)
        XCTAssertTrue(reorder.begin(2))
        XCTAssertEqual(reorder.moving, "NFL")
        XCTAssertTrue(reorder.move(.up))
        XCTAssertTrue(reorder.move(.up))
        XCTAssertEqual(reorder.order, ["NFL", "Football", "Cricket", "Tennis"], "the others slide and renumber live")
        XCTAssertEqual(reorder.cancel(), sports)
        XCTAssertEqual(reorder.order, sports)
        XCTAssertFalse(reorder.isMoving)
    }

    func testHoldMoveAndSelectSavesTheNewOrder() {
        var reorder = SportReorder(order: sports)
        reorder.begin(1)
        XCTAssertEqual(reorder.press(), .release, "releasing the hold is not the drop")
        XCTAssertTrue(reorder.isMoving)
        reorder.move(.up)
        XCTAssertEqual(reorder.press(), .drop(save: ["Cricket", "Football", "NFL", "Tennis"]))
        XCTAssertFalse(reorder.isMoving)
        XCTAssertEqual(reorder.order, ["Cricket", "Football", "NFL", "Tennis"])
    }

    func testAMoveBeforeTheReleaseMakesTheNextSelectTheDrop() {
        var reorder = SportReorder(order: sports)
        reorder.begin(1)
        reorder.move(.down)
        XCTAssertEqual(reorder.press(), .drop(save: ["Football", "NFL", "Cricket", "Tennis"]))
    }

    func testDropWithoutAMoveSavesNothing() {
        var reorder = SportReorder(order: sports)
        reorder.begin(0)
        XCTAssertEqual(reorder.press(), .release)
        XCTAssertEqual(reorder.press(), .drop(save: nil))
        XCTAssertFalse(reorder.isMoving)
        var back = SportReorder(order: sports)
        back.begin(1)
        back.move(.up)
        back.move(.down)
        XCTAssertNil(back.drop(), "moved and back again: nothing to save")
    }

    func testMovesClampAtTheEnds() {
        var top = SportReorder(order: sports)
        top.begin(0)
        XCTAssertFalse(top.move(.up))
        XCTAssertEqual(top.order, sports)
        XCTAssertNil(top.drop())

        var bottom = SportReorder(order: sports)
        bottom.begin(3)
        XCTAssertFalse(bottom.move(.down))
        XCTAssertTrue(bottom.move(.up))
        XCTAssertEqual(bottom.order, ["Football", "Cricket", "Tennis", "NFL"])
        XCTAssertEqual(bottom.drop(), ["Football", "Cricket", "Tennis", "NFL"])
    }

    func testNothingMovesUnlessASportIsLifted() {
        var reorder = SportReorder(order: sports)
        XCTAssertFalse(reorder.move(.down))
        XCTAssertNil(reorder.drop())
        XCTAssertFalse(reorder.begin(4), "not a row")
        XCTAssertFalse(reorder.begin(-1))
        XCTAssertTrue(reorder.begin(1))
        XCTAssertFalse(reorder.begin(2), "one sport at a time")
        XCTAssertEqual(reorder.moving, "Cricket")
    }

    /// The order saved goes through the same whole-list save as a drag on iPhone and iPad (`SportFollowLogic.orderSports`):
    /// each sport keeps its leagues and names.
    func testTheSavedOrderKeepsEachSportsLeaguesAndNames() {
        let follows = SportFollows(spoilerFree: true, sports: [
            .init(sport: "Football", leagues: ["Premier League"], teams: ["Arsenal"]),
            .init(sport: "Cricket", leagues: ["BBL"], teams: ["Australia"])
        ])
        var reorder = SportReorder(order: follows.sports.map(\.sport))
        reorder.begin(1)
        reorder.move(.up)
        let saved = SportFollowLogic.orderSports(follows, reorder.drop() ?? [])
        XCTAssertEqual(saved.sports.map(\.sport), ["Cricket", "Football"])
        XCTAssertEqual(saved.sports.first?.teams, ["Australia"])
        XCTAssertEqual(saved.sports.last?.leagues, ["Premier League"])
        XCTAssertTrue(saved.spoilerFree)
    }
}
