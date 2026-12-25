import XCTest
@testable import PigBase
@testable import RecordingsUI

/// maroge1990/PigTV#669: the Recorded page's panels keep room at their lists' sides for the focused row.
final class RecordedPanelRoomTests: XCTestCase {
    private typealias M = RecordedPanelMetrics

    /// A focused row's ring and lift fit inside the list's scroll view, and the list widens no further than the panel's
    /// own padding. Fails before the fix: the rows filled the scroll view, which cut the ring at both sides.
    func testAFocusedRowsRingFitsInsideThePanelsList() {
        #if os(tvOS)
        for (lift, room) in [(PigFocusLift.control, M.rowRoom), (.tile, M.partRoom)] {
            let width = M.rowWidth - 2 * room
            let growth = (lift.scale(forWidth: width) - 1) * width / 2
            XCTAssertGreaterThanOrEqual(room, PigFocus.ringOutset + growth)
            XCTAssertLessThanOrEqual(room, PigSpacing.l, "the list never passes the panel's edge")
        }
        #else
        XCTAssertEqual(M.rowRoom, 0, "touch draws no focus")
        XCTAssertEqual(M.partRoom, 0)
        #endif
    }

    /// Both panels' lists use the room, inside the scroll view and widened by as much outside it.
    func testBothPanelsListsKeepTheRoom() throws {
        let source = try SourceFiles.text("RecordedPage.swift")
        for name in ["rowRoom", "partRoom"] {
            XCTAssertTrue(source.contains(".padding(.horizontal, RecordedPanelMetrics.\(name))"), name)
            XCTAssertTrue(source.contains(".padding(.horizontal, -RecordedPanelMetrics.\(name))"), name)
        }
    }
}
