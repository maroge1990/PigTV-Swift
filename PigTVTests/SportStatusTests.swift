import XCTest
@testable import PigBase
@testable import SportCore

// One definition of "a game is under way" (`SportStatus.underWay`): live, break and suspended. Before it, a page
// counted only live and break, so a suspended game was polled at the slow rate there and the fast one everywhere else.
@MainActor
final class SportStatusTests: XCTestCase {
    func testUnderWayStatuses() {
        for status in ["live", "break", "suspended"] { XCTAssertTrue(SportStatus.underWay(status), status) }
    }

    func testOtherStatusesAreNotUnderWay() {
        for status in ["scheduled", "done", "finished", "postponed", "cancelled", "", "unknown"] {
            XCTAssertFalse(SportStatus.underWay(status), status)
        }
    }

    func testTheFrontsSetIsTheSameSet() {
        XCTAssertEqual(SportFrontHero.ongoing, SportStatus.underWayStatuses)
    }
}
