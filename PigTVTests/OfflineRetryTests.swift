import XCTest
@testable import PigBase

/// D-44 batch 6 (Apple 132): the Offline screen's ring counts down the 20 seconds to the next retry.
final class OfflineRetryTests: XCTestCase {
    func testTheRingCountsDownTwentySecondsFromTheLastAttempt() {
        let start = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(RetryCountdown.fraction(from: start, now: start), 1)
        XCTAssertEqual(RetryCountdown.fraction(from: start, now: start.addingTimeInterval(5)), 0.75, accuracy: 0.0001)
        XCTAssertEqual(RetryCountdown.fraction(from: start, now: start.addingTimeInterval(30)), 0)
    }
}
