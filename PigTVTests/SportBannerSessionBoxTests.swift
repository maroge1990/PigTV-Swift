import SwiftUI
import XCTest
@testable import PigBase
@testable import SportUI

/// 1.12.1 (FIXES.md item G, Mark 17 Dec 2026): on the iPad's F1 banner each session's date sat on the bottom edge of its
/// 48 pt box (a spacer pinned the name to the top and the date to the bottom, with the TV's 18 pt padding). The iPad's
/// box now stacks the name over the date, centred, with slimmer padding; the Apple TV's 128 pt box is unchanged.
@MainActor
final class SportBannerSessionBoxTests: XCTestCase {
    func testTheIPadCentresTheSessionBoxTheTVDoesNot() {
        for size in [PadMetrics.Size.large, .small] {
            let pad = SportFrontBannerMetrics.pad(size)
            XCTAssertTrue(pad.sessionCentred, "\(size): name over date, centred")
            let content = pad.sessionHeight - pad.sessionPadding.top - pad.sessionPadding.bottom
            XCTAssertGreaterThanOrEqual(content, 30, "\(size): room for both lines inside the box (\(content) pt)")
        }
        let tv = SportFrontBannerMetrics.standard
        XCTAssertFalse(tv.sessionCentred, "the TV keeps the date on the bottom line")
        XCTAssertEqual(tv.sessionPadding.top, PigSpacing.m)
        XCTAssertEqual(tv.sessionPadding.bottom, PigSpacing.m)
    }

    func testTheSessionBoxDropsTheSpacerWhenCentred() throws {
        let banners = try SourceFiles.text("SportFrontBanners.swift")
        let start = try XCTUnwrap(banners.range(of: "private func sessionTiles(")).upperBound
        let tiles = String(banners[start...].prefix(2600))
        XCTAssertTrue(tiles.contains("if !m.sessionCentred { Spacer(minLength: 0) }"))
        XCTAssertTrue(tiles.contains(".padding(m.sessionPadding)"))
        XCTAssertTrue(tiles.contains("alignment: m.sessionCentred ? .leading : .topLeading"))
    }
}
