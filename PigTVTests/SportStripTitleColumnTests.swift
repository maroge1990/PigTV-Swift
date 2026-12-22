import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

/// 1.12.0 (item 6, T1): on the Apple TV the F1 page's weekend name leads the session strip's row in a FIXED-WIDTH column,
/// so the session cells start at the same x on every weekend (a long name no longer pushes them; a short one no longer
/// lets them slide left). The width is one shared metric and the TV strip lays its title out with it.
final class SportStripTitleColumnTests: XCTestCase {
    func testTheTitleColumnIsOneFixedWidth() {
        XCTAssertGreaterThan(SportSkeletonMetrics.stripTitleWidth, 0)
        #if os(tvOS)
        XCTAssertEqual(SportSkeletonMetrics.stripTitleWidth, 300)
        // the column and its five cells (statusWidth minimum) fit the main column
        XCTAssertLessThanOrEqual(SportSkeletonMetrics.stripTitleWidth + 5 * (SportSkeletonMetrics.statusWidth + SportSkeletonMetrics.chipGap),
                                 SportSkeletonMetrics.mainWidth + SportSkeletonMetrics.sideWidth)
        #endif
    }

    func testTheTVStripUsesTheColumnForTheWeekendName() throws {
        let text = try SourceFiles.text("SportSkeletonViews.swift")
        let body = try XCTUnwrap(text.range(of: "struct SportStrip: View"))
        let strip = String(text[body.lowerBound...].prefix(6000))
        let tv = try XCTUnwrap(strip.range(of: "} else if titleInRow, eventID == nil"), "the weekend name leads the row when titleInRow")
        let branch = String(strip[tv.lowerBound...])
        XCTAssertTrue(branch.contains(".frame(width: SportSkeletonMetrics.stripTitleWidth"), "in the fixed-width column")
    }
}
