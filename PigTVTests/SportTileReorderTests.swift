import XCTest
@testable import GuideUI
@testable import PigBase
@testable import SportCore
@testable import SportUI

/// #438 (1.20.0, Mark's D1): moving a followed sport's tile in Settings › Sport › My sports on the Apple TV and the iPad
/// (`SportTileReorder`). Fails before 1.20.0: the D2 tile grid (#436) had no way to change the order.
final class SportTileReorderTests: XCTestCase {
    /// Six followed sports: rows of four, then a shorter row of two.
    private let six = ["Football", "Cricket", "AFL", "Tennis", "Golf", "Netball"]

    func testOnlyAFollowedTileLiftsAndOneAtATime() {
        var reorder = SportTileReorder(order: six)
        XCTAssertFalse(reorder.begin("Rugby league"), "a tile not followed is not in the order: it can't be lifted")
        XCTAssertFalse(reorder.isMoving)
        XCTAssertTrue(reorder.begin("AFL"))
        XCTAssertEqual(reorder.moving, "AFL")
        XCTAssertEqual(reorder.landing, 2)
        XCTAssertFalse(reorder.begin("Golf"), "one tile at a time")
    }

    /// Left and Right move one place (across a row's end, as the order runs); the others make room (no swap).
    func testLeftAndRightMoveOnePlaceAndTheOthersMakeRoom() {
        var reorder = SportTileReorder(order: six)
        reorder.begin("Tennis")
        XCTAssertTrue(reorder.move(.right))
        XCTAssertEqual(reorder.order, ["Football", "Cricket", "AFL", "Golf", "Tennis", "Netball"], "into the next row's first place")
        XCTAssertTrue(reorder.move(.left))
        XCTAssertTrue(reorder.move(.left))
        XCTAssertEqual(reorder.order, ["Football", "Cricket", "Tennis", "AFL", "Golf", "Netball"])
    }

    /// Up and Down move one row (four places), the tiles between shifting by one; not past the followed tiles.
    func testUpAndDownMoveOneRow() {
        var reorder = SportTileReorder(order: six)
        reorder.begin("Cricket")
        XCTAssertTrue(reorder.move(.down))
        XCTAssertEqual(reorder.order, ["Football", "AFL", "Tennis", "Golf", "Netball", "Cricket"], "one row down: place 5")
        XCTAssertEqual(reorder.landing, 5)
        XCTAssertFalse(reorder.move(.down), "no row below")
        XCTAssertTrue(reorder.move(.up))
        XCTAssertEqual(reorder.landing, 1, "one row up")
        XCTAssertFalse(reorder.move(.up), "no row above")
        XCTAssertEqual(reorder.order, six)
    }

    /// Down onto a shorter last row lands on its last place; the ends hold.
    func testDownOntoAShorterLastRowLandsOnItsLastPlace() {
        XCTAssertEqual(SportTileReorder.target(from: 3, step: .down, count: 6, columns: 4), 5)
        XCTAssertEqual(SportTileReorder.target(from: 1, step: .down, count: 6, columns: 4), 5)
        XCTAssertEqual(SportTileReorder.target(from: 0, step: .down, count: 6, columns: 4), 4)
        XCTAssertNil(SportTileReorder.target(from: 4, step: .down, count: 6, columns: 4), "already on the last row")
        XCTAssertNil(SportTileReorder.target(from: 0, step: .left, count: 6, columns: 4))
        XCTAssertNil(SportTileReorder.target(from: 5, step: .right, count: 6, columns: 4))
        XCTAssertNil(SportTileReorder.target(from: 2, step: .up, count: 6, columns: 4))
        XCTAssertNil(SportTileReorder.target(from: 0, step: .right, count: 1, columns: 4), "a single followed tile goes nowhere")
    }

    /// Apple TV: the hold's own release is not the drop; Select then drops it, with the order to save once (nil when it
    /// did not change).
    func testSelectDropsWithTheOrderToSaveAndTheReleaseIsNotTheDrop() {
        var reorder = SportTileReorder(order: six)
        reorder.begin("Golf")
        XCTAssertEqual(reorder.press(), .release)
        XCTAssertTrue(reorder.isMoving)
        reorder.move(.up)
        XCTAssertEqual(reorder.press(), .drop(save: ["Golf", "Football", "Cricket", "AFL", "Tennis", "Netball"]))
        XCTAssertFalse(reorder.isMoving)
        XCTAssertEqual(reorder.press(), .drop(save: nil), "nothing lifted: nothing to save")

        var still = SportTileReorder(order: six)
        still.begin("Golf")
        XCTAssertEqual(still.press(), .release)
        XCTAssertEqual(still.press(), .drop(save: nil), "dropped where it was: nothing to save")
        var there = SportTileReorder(order: six)
        there.begin("Golf")
        there.move(.left)
        there.move(.right)
        XCTAssertNil(there.drop(), "moved and back again: nothing to save")
    }

    /// A move before the release makes the next Select the drop.
    func testAMoveBeforeTheReleaseMakesTheNextSelectTheDrop() {
        var reorder = SportTileReorder(order: six)
        reorder.begin("Football")
        reorder.move(.right)
        XCTAssertEqual(reorder.press(), .drop(save: ["Cricket", "Football", "AFL", "Tennis", "Golf", "Netball"]))
    }

    /// Back restores the order before the lift and saves nothing.
    func testBackRestoresTheOrderBeforeTheLift() {
        var reorder = SportTileReorder(order: six)
        reorder.begin("Netball")
        reorder.move(.up)
        reorder.move(.left)
        XCTAssertNotEqual(reorder.order, six)
        XCTAssertEqual(reorder.cancel(), six)
        XCTAssertEqual(reorder.order, six)
        XCTAssertFalse(reorder.isMoving)
        XCTAssertNil(reorder.drop(), "nothing left to drop")
    }

    /// The iPad's drag: the landing place follows the place under the tile's centre, clamped to the followed tiles.
    func testTheDragPlacesTheTileUnderItsCentreAmongTheFollowed() {
        // A 1000 pt grid of four, 12 pt gaps: tiles 241 wide, 140 high.
        let width = 1000.0, gap = 12.0, height = 140.0
        XCTAssertEqual(SportTileReorder.tileWidth(width: width, columns: 4, gap: gap), 241)
        func index(_ x: Double, _ y: Double, count: Int = 6) -> Int {
            SportTileReorder.index(x: x, y: y, width: width, columns: 4, tileHeight: height, gap: gap, count: count)
        }
        XCTAssertEqual(index(120, 70), 0)
        XCTAssertEqual(index(380, 70), 1)
        XCTAssertEqual(index(990, 70), 3)
        XCTAssertEqual(index(120, 220), 4, "the second row")
        XCTAssertEqual(index(990, 220), 5, "past the followed tiles: their last place")
        XCTAssertEqual(index(-40, -40), 0, "above and left of the grid: the first place")
        XCTAssertEqual(index(990, 900, count: 3), 2)
        XCTAssertEqual(SportTileReorder.origin(of: 5, width: width, columns: 4, tileHeight: height, gap: gap).x, 253)
        XCTAssertEqual(SportTileReorder.origin(of: 5, width: width, columns: 4, tileHeight: height, gap: gap).y, 152)

        var reorder = SportTileReorder(order: six)
        reorder.begin("Football")
        XCTAssertTrue(reorder.place(at: index(990, 220)))
        XCTAssertEqual(reorder.order, ["Cricket", "AFL", "Tennis", "Golf", "Netball", "Football"])
        XCTAssertFalse(reorder.place(at: 99), "already at the end")
        XCTAssertEqual(reorder.drop(), ["Cricket", "AFL", "Tennis", "Golf", "Netball", "Football"], "lifting the finger drops it")
    }

    /// VoiceOver and Full Keyboard Access: Move earlier / Move later, one place, nothing past an end.
    func testMoveEarlierAndLaterAreOnePlace() {
        XCTAssertEqual(SportTileReorder.moved(six, "AFL", by: -1), ["Football", "AFL", "Cricket", "Tennis", "Golf", "Netball"])
        XCTAssertEqual(SportTileReorder.moved(six, "AFL", by: 1), ["Football", "Cricket", "Tennis", "AFL", "Golf", "Netball"])
        XCTAssertNil(SportTileReorder.moved(six, "Football", by: -1))
        XCTAssertNil(SportTileReorder.moved(six, "Netball", by: 1))
        XCTAssertNil(SportTileReorder.moved(six, "Rugby league", by: 1), "a sport not followed")
    }

    /// The order dropped goes through the Sport home order's save (`SportFollowLogic.orderSports`, as
    /// `setSportOrder` sends it): each sport keeps its competitions and names, and the tiles then lead in that order.
    func testTheSavedOrderKeepsEachSportsCompetitionsAndNamesAndLeadsTheTiles() {
        let follows = SportFollows(spoilerFree: true, sports: [
            .init(sport: "Football", leagues: ["Premier League"], teams: ["Arsenal"]),
            .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"])
        ])
        var reorder = SportTileReorder(order: follows.sports.map(\.sport))
        reorder.begin("Cricket")
        reorder.move(.left)
        let saved = SportFollowLogic.orderSports(follows, reorder.drop() ?? [])
        XCTAssertEqual(saved.sports.map(\.sport), ["Cricket", "Football"])
        XCTAssertEqual(saved.sports.first?.teams, ["Australia"])
        XCTAssertEqual(saved.sports.last?.leagues, ["Premier League"])
        XCTAssertTrue(saved.spoilerFree)
        let catalog = SportCatalog(sports: [
            .init(sport: "Football", leagues: [.init(league: "Premier League")]),
            .init(sport: "Cricket", leagues: [.init(league: "Cricket")]),
            .init(sport: "Rugby league", leagues: [.init(league: "NRL")])
        ])
        XCTAssertEqual(SettingsSportHome.tiles(catalog: catalog, follows: saved).map(\.sport), ["Cricket", "Football", "Rugby league"])
    }

    /// 1.20.0 (Mac gate, then Codex fix check of 728): on the TV the Settings menu takes no focus while a tile is lifted,
    /// and the lock is let go with the lift: a lift ends when changes can no longer be saved (a failed save left the page
    /// offline, the lifted tile disabled), so the menu never stays locked.
    func testALiftHoldsTheSettingsMenuOnlyWhileItLasts() throws {
        let page = try SourceFiles.text("SettingsSportHomeView.swift")
        XCTAssertTrue(page.contains(".onChange(of: reorder != nil) { _, lifted in holdFocus?.hold(lifted) }"),
                      "the page holds the menu while a tile is lifted")
        XCTAssertTrue(page.contains(".onDisappear { holdFocus?.hold(false) }"), "and lets go when it closes")
        XCTAssertTrue(page.contains(".onChange(of: model.canEdit) { _, can in if !can { putBack() } }"),
                      "a lift ends when changes can no longer be saved")
        let settings = try SourceFiles.text("SettingsView.swift")
        XCTAssertTrue(settings.contains(".disabled(menuLocked)"), "the TV's menu takes no focus while held")
        XCTAssertTrue(settings.contains(".environment(\\.settingsHoldFocus, SettingsFocusHold { menuLocked = $0 })"))
    }
}
