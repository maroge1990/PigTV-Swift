import SwiftUI
import XCTest
@testable import PigTV

/// Round 53, F6 A (TV-TABS-DECISIONS.md): on the Apple TV the Record page's kicker is "Record" in sentence case (it was
/// "RECORD · LEAGUE", tracked), the league leads the date line, the chosen option is rose words on the 14% rose tint, and
/// there is no Cancel (Menu closes the page; BrandDepthUITests).
@MainActor
final class RecordPageR53Tests: XCTestCase {
    func testTheKicker() {
        #if os(tvOS)
        XCTAssertEqual(RecordPage.kicker(league: "A-League Men"), "Record")
        XCTAssertEqual(RecordPage.kickerTracking, 0)
        #else
        XCTAssertEqual(RecordPage.kicker(league: "A-League Men"), "RECORD · A-LEAGUE MEN")
        #endif
    }

    func testTheChosenOptionIsRose() {
        #if os(tvOS)
        XCTAssertEqual(RecordPage.optionNameColor(chosen: true), Color.pigAccentText)
        XCTAssertEqual(RecordPage.optionNameColor(chosen: false), Color.primary)
        #endif
    }
}
