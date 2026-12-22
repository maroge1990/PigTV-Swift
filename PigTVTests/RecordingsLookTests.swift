import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// The look review's Recordings fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Recordings").
final class RecordingsLookTests: XCTestCase {
    #if os(tvOS)
    /// The page is inside the Apple TV's 80 pt safe area already: a margin of its own put its content at 160.
    func testTheTelevisionPageAddsNoMarginToTheSafeArea() {
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).margin, 0)
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).content, 1_760)
    }
    #endif

    /// The Apple TV recording page's banner: a game's first team was in the wash, under the title.
    func testAGamesTeamsStandClearOfTheTitleAndTheWash() {
        typealias Banner = RecordingBannerTeams
        // The badges, the gaps (0.3 of a badge each) and the "v" (under 0.3), centred in the art: the first one's leading edge.
        let firstTeam = Banner.artWidth / 2 - Banner.badge * 2.9 / 2
        XCTAssertGreaterThan(Banner.washFrom, 0, "the art's own edge is under the whole wash")
        XCTAssertLessThan(Banner.artWidth * Banner.washTo, firstTeam)
        XCTAssertGreaterThan(Banner.wordsInset + 36, Banner.artWidth - firstTeam, "the words end first (36: the banner's padding)")
    }

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        let scheduled = try SourceFiles.text("ScheduledSection.swift"), record = try SourceFiles.text("RecordPage.swift")
        let downloads = try SourceFiles.text("RecordingDownloadsView.swift")
        XCTAssertTrue(scheduled.contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(record.contains("onAir ? Color.pigDanger : Color.pigText"))
        XCTAssertFalse(downloads.contains("ContentUnavailableView"))
    }
}
