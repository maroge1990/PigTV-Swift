import XCTest
@testable import PlayerCore

/// PigTV #615: where a recording that stopped mid-play carries on.
final class RecordingPlaceTests: XCTestCase {
    func testItCarriesOnWhereTheClockWas() {
        var place = RecordingPlace()
        XCTAssertEqual(place.stopped(at: 1_800), 1_800)
        XCTAssertEqual(place.stopped(at: nil), 0)
        place.played(at: 12)
        XCTAssertEqual(place.stopped(at: 13), 13)
    }

    /// The seek had not landed (its part of the file never came): the clock still says the place it was leaving.
    func testASeekThatHasNotLandedIsThePlace() {
        var place = RecordingPlace()
        place.sought(3_000)
        XCTAssertEqual(place.stopped(at: 60), 3_000)
        place.played(at: 61) // the old picture runs on while it seeks
        XCTAssertEqual(place.stopped(at: 61), 3_000)
        place.sought(-5)
        XCTAssertEqual(place.stopped(at: 61), 0)
    }

    func testALandedSeekLeavesTheClock() {
        var place = RecordingPlace()
        place.sought(3_000)
        place.played(at: 3_001)
        XCTAssertEqual(place.stopped(at: 3_030), 3_030)
    }

    /// A seek that landed somewhere else does not pull a much later stop back to it.
    func testASeekThatNeverLandsIsForgotten() {
        var place = RecordingPlace()
        place.sought(3_000)
        for second in 60..<65 { place.played(at: Double(second)) }
        XCTAssertEqual(place.stopped(at: 65), 65)
        place.sought(.nan)
        XCTAssertEqual(place.stopped(at: 65), 65)
    }
}
