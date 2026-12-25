import XCTest
@testable import PigBase

/// #422 (1.19.0): a focusable list or grid inside a card or pane keeps room for its focused item's lift and ring on each
/// side. Fails before 1.19.0: `PigFocusLift.focusRoom(forWidth:)` did not exist (no room was reserved).
final class PigFocusRoomTests: XCTestCase {
    func testTheRoomHoldsTheRingAndTheLiftOnEachSide() {
        for lift in [PigFocusLift.card, .tile, .control, .row, .listRow] {
            for width in [CGFloat(300), 600, 1200] {
                let room = lift.focusRoom(forWidth: width)
                let growth = (lift.scale(forWidth: width) - 1) * width / 2
                XCTAssertGreaterThanOrEqual(room, PigFocus.ringOutset + growth, "\(lift) \(width)")
            }
        }
    }

    func testAWideRowNeedsLessRoomThanATile() {
        XCTAssertEqual(PigFocusLift.tile.focusRoom(forWidth: 400), 15)
        XCTAssertEqual(PigFocusLift.tile.focusRoom(forWidth: 1200), 7)
        XCTAssertEqual(PigFocusLift.cell.focusRoom(forWidth: 400), PigFocus.ringOutset)
        XCTAssertEqual(PigFocus.ringOutset, 4, "SportSettingsUITests takes it off the page's 80 (UI tests can't read the constant)")
    }
}
