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

    /// The Apple TV recording page's banner (1,760 wide, its words 36 in): a game's first team was in the wash, under the title.
    func testAGamesTeamsStandClearOfTheTitleAndTheWash() {
        func firstTeam(_ art: RecordingBannerArt) -> CGFloat {
            // The badges, the gaps between them (0.3 of a badge each) and the "v" (about 0.3), centred in the art.
            1_760 - RecordingBannerArt.width / 2 - art.badge * 2.9 / 2
        }
        let art = RecordingBannerArt.teams
        XCTAssertGreaterThan(firstTeam(art), 1_760 * art.wash.to)
        XCTAssertGreaterThan(firstTeam(art), 36 + (art.title ?? 1_760))
        XCTAssertLessThan(1_760 * art.wash.from, 1_760 - RecordingBannerArt.width, "the art's own edge is under the wash")
        XCTAssertLessThan(firstTeam(.picture), 1_760 * RecordingBannerArt.picture.wash.to, "the old layout")
    }

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        let scheduled = try SourceFiles.text("ScheduledSection.swift"), record = try SourceFiles.text("RecordPage.swift")
        let downloads = try SourceFiles.text("RecordingDownloadsView.swift")
        XCTAssertTrue(scheduled.contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(record.contains("onAir ? Color.pigDanger : Color.pigText"))
        XCTAssertFalse(downloads.contains("ContentUnavailableView"))
    }
}
