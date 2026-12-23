import XCTest
@testable import GuideCore
@testable import PigBase

/// 1.12.0 Codex V2: an item's next step queued behind the long-press menu's close runs once the close has played, unless
/// an outside play came during the close. Before, the close's own task held the step, so a Top Shelf play during the
/// close still opened the item's card or page afterwards.
@MainActor
final class ProgrammeMenuCloseTests: XCTestCase {
    func testTheItemsNextStepRunsOnceAfterTheClose() {
        let closer = ProgrammeMenuClose()
        var ran = 0
        XCTAssertTrue(closer.begin(then: { ran += 1 }))
        XCTAssertTrue(closer.closing)
        closer.finish()?()
        closer.finish()?()
        XCTAssertEqual(ran, 1, "once")
    }

    func testAnOutsidePlayDuringTheCloseDropsTheNextStep() {
        let closer = ProgrammeMenuClose()
        var ran = 0
        XCTAssertTrue(closer.begin(then: { ran += 1 }))
        // The outside play's close: it drops the step, then its own close finds one already playing.
        closer.dropPending()
        XCTAssertFalse(closer.begin(then: nil), "the close already playing wins")
        closer.finish()?()
        XCTAssertEqual(ran, 0, "the item's card or page never opens after the outside play")
    }

    func testASecondCloseNeverReplacesTheFirstsStep() {
        let closer = ProgrammeMenuClose()
        var first = 0, second = 0
        XCTAssertTrue(closer.begin(then: { first += 1 }))
        XCTAssertFalse(closer.begin(then: { second += 1 }))
        closer.finish()?()
        XCTAssertEqual(first, 1)
        XCTAssertEqual(second, 0)
    }

    func testTheMenuQueuesItsStepWhereAnOutsidePlayCanDropIt() throws {
        let menu = try SourceFiles.text("ProgrammeMenu.swift")
        XCTAssertTrue(menu.contains(".closesForOutsidePlay { closer.dropPending(); dismiss() }"),
                      "an outside play drops the queued step")
        XCTAssertTrue(menu.contains("guard cover.stage != .after, closer.begin(then: then) else { return }"))
        XCTAssertTrue(menu.contains("closer.finish()?()"), "the step runs from the closer, not from the close's task")
        XCTAssertFalse(menu.contains("            close()\n            then?()\n        }\n        #else"),
                       "the TV's close task never holds the step itself")
    }
}
