import XCTest
@testable import PigBase
@testable import SportCore

/// Mark, 23 Dec 2026: in a menu "Watched" read as what the recording already is, so the menu says what the press does.
final class WatchedMenuLookTests: XCTestCase {
    func testTheHoldMenuSaysWhatThePressDoes() {
        XCTAssertEqual(RecordedRules.Hold.watched.title, "Mark as watched")
        XCTAssertEqual(RecordedRules.Hold.unwatched.title, "Mark as unwatched")
    }
}
