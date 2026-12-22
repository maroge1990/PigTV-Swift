import SwiftUI
import XCTest
@testable import PigBase
@testable import RecordingsUI

/// Round 53, F6 A (TV-TABS-DECISIONS.md): on the Apple TV the Record page's kicker is "Record" in sentence case (it was
/// "RECORD · LEAGUE", tracked), the league leads the date line, the chosen option is rose words on the 14% rose tint, and
/// there is no Cancel (Menu closes the page; BrandDepthUITests).
@MainActor
final class RecordPageR53Tests: XCTestCase {
    /// 1.12.1 (I1): the iPad's kicker is the TV's ("Record", untracked); it was "RECORD · A-LEAGUE MEN", tracked 2.
    func testTheKicker() {
        XCTAssertEqual(RecordPage.kicker(league: "A-League Men"), "Record")
        XCTAssertEqual(RecordPage.kicker(league: nil), "Record")
        XCTAssertEqual(RecordPage.kickerTracking, 0)
    }

    /// F6 A, and the iPad since 1.12.1 (I1): the league leads the date line.
    func testTheLeagueLeadsTheDateLine() {
        XCTAssertEqual(RecordPage.metaLine("Today · 7:50 am – 9:50 am", league: "NRL"), "NRL · Today · 7:50 am – 9:50 am")
        XCTAssertEqual(RecordPage.metaLine("Today · 7:50 am", league: nil), "Today · 7:50 am")
        XCTAssertEqual(RecordPage.metaLine("Today · 7:50 am", league: ""), "Today · 7:50 am")
    }

    /// The TV, and the iPad's Quality list since 1.12.1 (I1).
    func testTheChosenOptionIsRose() {
        XCTAssertEqual(RecordPage.optionNameColor(chosen: true), Color.pigAccentText)
        XCTAssertEqual(RecordPage.optionNameColor(chosen: false), Color.primary)
    }
}
