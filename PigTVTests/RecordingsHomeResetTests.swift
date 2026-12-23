import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigState
@testable import RecordingsCore
@testable import SportCore

/// 1.12.0 (fix 4): selecting the Recordings tab (again while on it, or coming back from another tab) asks its page for
/// the home page, as Sport does (`LibraryView.tabSelected`, #214). Another tab leaves the request alone.
@MainActor
final class RecordingsHomeResetTests: XCTestCase {
    func testSelectingTheRecordingsTabRequestsTheHomePage() {
        let recordings = RecordingsNavigation()
        XCTAssertEqual(recordings.homeRequests, 0)
        LibraryView.tabSelected("guide", navigation: nil, recordings: recordings)
        XCTAssertEqual(recordings.homeRequests, 0, "another tab leaves Recordings as it is")
        LibraryView.tabSelected("recordings", navigation: nil, recordings: recordings)
        XCTAssertEqual(recordings.homeRequests, 1)
        LibraryView.tabSelected("recordings", navigation: nil, recordings: recordings)
        XCTAssertEqual(recordings.homeRequests, 2, "re-selecting it while on it asks again")
        LibraryView.tabSelected("recordings", navigation: nil, recordings: nil) // signed out: nothing to do
    }

    func testTheSportTabStillShowsItsFrontPage() {
        let sport = SportNavigation()
        sport.path = [SportRoute(sport: "Motorsport")]
        let recordings = RecordingsNavigation()
        LibraryView.tabSelected("sport", navigation: sport, recordings: recordings)
        XCTAssertEqual(sport.path, [])
        XCTAssertEqual(recordings.homeRequests, 0)
    }
}
