import XCTest
@testable import RecordingsCore

/// 1.12.0 (fix 4): the Recordings tab returns to its home page when you come back to it (like Sport, #214). The wiring is
/// scanned here (runs off the Mac); the behaviour is RecordingsHomeResetTests.
final class RecordingsHomeResetSourceTests: XCTestCase {
    func testTheTabBarAsksForTheRecordingsHomeAndTheViewObeys() throws {
        let library = try SourceFiles.text("LibraryView.swift")
        XCTAssertTrue(library.contains("recordings: model.browse?.recordingsNavigation"), "the selection binding asks for the Recordings home")
        XCTAssertTrue(library.contains("recordings: browse.recordingsNavigation"), "a requested tab (Guide's Open Recordings etc.) too")
        let browse = try SourceFiles.text("RecordingsData.swift")
        XCTAssertTrue(browse.contains("recordingsNavigation = RecordingsNavigation()"))
        let view = try SourceFiles.text("RecordingsView.swift")
        XCTAssertTrue(view.contains("onChange(of: navigation.homeRequests"), "RecordingsView observes the request counter")
        let block = try XCTUnwrap(view.range(of: "onChange(of: navigation.homeRequests")).upperBound
        let body = String(view[block...].prefix(500))
        for reset in ["path = []", "asking = nil", "navigation.section = .recorded"] {
            XCTAssertTrue(body.contains(reset), "the home request must set \(reset)")
        }
    }
}
