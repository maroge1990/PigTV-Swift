import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// 1.11.0 R9 (iPad Settings): the menu's rows with a value line each, the TV Guide's categories in two columns, and a
/// deeper step drawn in place of the right side with a back link above it.
final class SettingsPadTests: XCTestCase {
    private func facts() throws -> SettingsMenuFacts {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1,"features":{}}"#.utf8))
        return SettingsMenuFacts(
            sportFollows: SportFollows(spoilerFree: false, sports: [
                .init(sport: "Football", leagues: ["Premier League"], teams: ["Liverpool", "Arsenal"]),
                .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"])]),
            guideShown: 4, guideLoaded: true, user: "tester", server: "http://127.0.0.1:3000", appearance: "dark",
            labsOn: [Labs.streamInfo], appBuild: "627", serverInfo: info)
    }

    /// R9: Sport, TV Guide, Account, Appearance, Labs, About, each with its value line; no Diagnostics on the iPad.
    func testThePadMenuRowsEachHaveAValueLine() throws {
        let pages = SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: false)
        let rows = SettingsMenu.rows(pages, try facts())
        XCTAssertEqual(rows.map(\.page), [.sport, .tvGuide, .account, .appearance, .labs, .about], "no Diagnostics")
        XCTAssertEqual(rows.map(\.value), ["2 sports · 3 follows", "4 categories shown", "tester · 127.0.0.1", "Dark", "1 on",
                                           "App 627 · Server 0503"])
        XCTAssertEqual(rows.map(\.page.title), ["Sport", "TV Guide", "Account", "Appearance", "Labs", "About"])
    }

    /// Before the sports and the categories are read their lines are empty (the row keeps the line's place).
    func testUnreadValuesAreNil() throws {
        var unread = try facts()
        unread.sportFollows = nil
        unread.guideLoaded = false
        let rows = SettingsMenu.rows([.sport, .tvGuide, .account], unread)
        XCTAssertEqual(rows.map(\.value), [nil, nil, "tester · 127.0.0.1"])
    }

    /// R9: two columns, the order kept: down the left (the larger half), then down the right.
    func testTheCategoriesSplitIntoTwoColumnsInOrder() {
        let five = GuideCategoryColumns.split(["a", "b", "c", "d", "e"])
        XCTAssertEqual(five.left, ["a", "b", "c"])
        XCTAssertEqual(five.right, ["d", "e"])
        let four = GuideCategoryColumns.split([1, 2, 3, 4])
        XCTAssertEqual(four.left, [1, 2])
        XCTAssertEqual(four.right, [3, 4])
        let one = GuideCategoryColumns.split(["only"])
        XCTAssertEqual(one.left, ["only"])
        XCTAssertEqual(one.right, [])
        XCTAssertTrue(GuideCategoryColumns.split([String]()).left.isEmpty)
        for n in 0...9 {
            let items = Array(0..<n)
            let split = GuideCategoryColumns.split(items)
            XCTAssertEqual(split.left + split.right, items, "order kept for \(n)")
            XCTAssertLessThanOrEqual(split.left.count - split.right.count, 1)
            XCTAssertGreaterThanOrEqual(split.left.count, split.right.count)
        }
    }

    /// ≡: a dragged category takes the place of the one it is dropped on, in either direction.
    func testADraggedCategoryTakesItsTargetsPlace() {
        let order = ["a", "b", "c", "d"]
        XCTAssertEqual(GuideCategoryColumns.moved(order, moving: "d", onto: "a"), ["d", "a", "b", "c"])
        XCTAssertEqual(GuideCategoryColumns.moved(order, moving: "a", onto: "c"), ["b", "c", "a", "d"])
        XCTAssertEqual(GuideCategoryColumns.moved(order, moving: "b", onto: "b"), order)
        XCTAssertEqual(GuideCategoryColumns.moved(order, moving: "x", onto: "a"), order, "a hidden one never moves")
    }

    /// R9: the right side is the page itself; a deeper step replaces it with "‹ <where back goes>" above it.
    @MainActor
    func testADeeperStepReplacesTheRightSideWithABackLink() {
        var detail = SettingsPadDetail()
        XCTAssertEqual(detail.shown, .nothing)
        detail.open(.follow("Tennis"))
        XCTAssertEqual(detail.shown, .nothing, "no step without a page")
        detail.choose(.sport)
        XCTAssertEqual(detail.shown, .page(.sport), "the live page, no summary first")
        detail.open(.follow("Football"))
        XCTAssertEqual(detail.shown, .step(.follow("Football"), back: "Sport"))
        detail.open(.follow("Football"))
        XCTAssertEqual(detail.steps, [.follow("Football")], "the same step twice opens once")
        detail.open(.follow("Cricket"))
        XCTAssertEqual(detail.shown, .step(.follow("Cricket"), back: "Football"), "back to the step under it")
        detail.back()
        XCTAssertEqual(detail.shown, .step(.follow("Football"), back: "Sport"))
        detail.back()
        XCTAssertEqual(detail.shown, .page(.sport))
        detail.back()
        XCTAssertEqual(detail.shown, .page(.sport), "nothing further back than the page")
        detail.open(.follow("Tennis"))
        XCTAssertEqual(detail.shown, .step(.follow("Tennis"), back: "Sport"))
        detail.choose(.account)
        XCTAssertEqual(detail.shown, .page(.account), "a menu row opens its page at its top")
        XCTAssertEqual(SettingsPadStep.follow("Tennis").title, "Tennis")
    }

    /// Codex r1: a step's finish (a slow save completing) closes only the step it came from, and only once.
    @MainActor
    func testAStepsFinishClosesOnlyThatStepOnce() throws {
        var detail = SettingsPadDetail()
        detail.choose(.sport)
        XCTAssertNil(detail.currentID, "the page itself has no step to close")
        detail.open(.follow("Tennis"))
        let tennis = try XCTUnwrap(detail.currentID)
        // Back during the save, then another step opens: the old save's finish leaves it alone.
        detail.back()
        detail.open(.follow("Football"))
        detail.close(tennis)
        XCTAssertEqual(detail.shown, .step(.follow("Football"), back: "Sport"), "closing A while B is shown changes nothing")
        // The same step closed and opened again is a new opening: the old finish leaves it too.
        let football = try XCTUnwrap(detail.currentID)
        detail.back()
        detail.open(.follow("Football"))
        detail.close(football)
        XCTAssertEqual(detail.shown, .step(.follow("Football"), back: "Sport"))
        // Closed from two places at once: it goes back once.
        let again = try XCTUnwrap(detail.currentID)
        detail.open(.follow("Cricket"))
        detail.close(again)
        XCTAssertEqual(detail.steps, [.follow("Football"), .follow("Cricket")], "a step under the one shown stays")
        let follow = try XCTUnwrap(detail.currentID)
        detail.close(follow)
        detail.close(follow)
        XCTAssertEqual(detail.shown, .step(.follow("Football"), back: "Sport"), "closing twice goes back once")
        detail.close(again)
        detail.close(again)
        XCTAssertEqual(detail.shown, .page(.sport), "and never past the page")
        detail.open(.follow("Tennis"))
        let added = try XCTUnwrap(detail.currentID)
        detail.choose(.account)
        detail.close(added)
        XCTAssertEqual(detail.shown, .page(.account), "a finish after another page was chosen changes nothing")
    }

    /// Codex r1: a ≡ drag's preview goes when the drag ends without a drop here, and only this editor's drag saves.
    func testACancelledCategoryDragClearsItsPreview() {
        let shown = ["a", "b", "c", "d"]
        var drag = GuideCategoryDrag()
        XCTAssertFalse(drag.accepts, "no drag under way: a drop is refused")
        drag.entered("a", shown: shown)
        XCTAssertNil(drag.order, "a drag from elsewhere previews nothing")
        XCTAssertNil(drag.drop(shown: shown), "and saves nothing")

        drag.begin("d", shown: shown)
        drag.entered("a", shown: shown)
        XCTAssertEqual(drag.order, ["d", "a", "b", "c"])
        XCTAssertEqual(drag.item, "d")
        drag.end("b")
        XCTAssertEqual(drag.item, "d", "another category's end leaves this drag")
        drag.end("d")
        XCTAssertEqual(drag, GuideCategoryDrag(), "released outside the editor: no dimmed row, the order shown again")
        drag.entered("b", shown: shown)
        XCTAssertNil(drag.order)
        XCTAssertNil(drag.drop(shown: shown), "a later drop cannot save the stale order")

        drag.begin("a", shown: shown)
        drag.entered("c", shown: shown)
        XCTAssertTrue(drag.accepts)
        XCTAssertEqual(drag.drop(shown: shown), ["b", "c", "a", "d"], "the drop saves the order made")
        XCTAssertEqual(drag, GuideCategoryDrag(), "and the drag is over")
        drag.end("a")
        XCTAssertEqual(drag, GuideCategoryDrag(), "the session's own end after the drop changes nothing")
        XCTAssertNil(drag.drop(shown: shown), "a second drop saves nothing")

        drag.begin("b", shown: shown)
        XCTAssertNil(drag.drop(shown: shown), "dropped where it started: nothing to save")
    }

    /// Codex r2: a drag that starts in the left column and crosses into the right one (its row is redrawn there) still
    /// ends by the category it started with: let go without a drop, the account's order is drawn again.
    func testACrossColumnDragEndedWithoutADropRestoresTheOrder() {
        let shown = ["a", "b", "c", "d"]
        XCTAssertEqual(GuideCategoryColumns.split(shown).left, ["a", "b"])
        var drag = GuideCategoryDrag()
        drag.begin("a", shown: shown)
        drag.entered("c", shown: shown)
        drag.entered("d", shown: shown)
        let previewed = GuideCategoryColumns.split(drag.order ?? shown)
        XCTAssertEqual(previewed.left, ["b", "c"])
        XCTAssertEqual(previewed.right, ["d", "a"], "the dragged one is drawn in the right column now")
        drag.end("a")
        XCTAssertNil(drag.order)
        XCTAssertNil(drag.item)
        XCTAssertEqual(GuideCategoryColumns.split(drag.order ?? shown).left, ["a", "b"], "the original order")
    }

    /// Codex r1: no red confirmation on the iPad (red only for live and Recording); Cancel stays the safe default there,
    /// and the Apple TV and the iPhone keep their destructive role.
    func testThePadsSportQuestionsAreNotRed() {
        let stop = SportFollowLogic.stopRecordingQuestion("Liverpool")
        XCTAssertTrue(stop.roles(isPad: true) == (.plain, .cancel))
        XCTAssertTrue(stop.roles(isPad: false) == (.destructive, .cancel))
        let keep = SportFollowLogic.keepRecordingQuestion("Liverpool")
        XCTAssertTrue(keep.roles(isPad: true) == (.cancel, .plain))
        XCTAssertTrue(keep.roles(isPad: false) == (.cancel, .destructive))
        XCTAssertNil(SportQuestionRole.plain.button, "plain: no role, so not red")
        XCTAssertNotNil(SportQuestionRole.cancel.button)
    }
}
