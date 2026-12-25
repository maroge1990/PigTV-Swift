import XCTest
@testable import PlayerCore

/// PigTV #616: the viewer's sound or subtitle track in a reconnected stream.
final class RememberedTrackTests: XCTestCase {
    func testTheSameTrackIsFoundAgain() {
        let second = RememberedTrack(index: 1, name: "English")
        XCTAssertEqual(second.find(in: ["English", "English"]), 1, "two of one name: where it was")
        XCTAssertEqual(second.find(in: ["French", "German", "English"]), 2, "moved")
        XCTAssertNil(second.find(in: ["English", "French", "English"]), "two, and neither where it was")
        XCTAssertNil(second.find(in: ["French"]))
        XCTAssertNil(second.find(in: []))
    }
}
