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

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        let scheduled = try SourceFiles.text("ScheduledSection.swift"), record = try SourceFiles.text("RecordPage.swift")
        let downloads = try SourceFiles.text("RecordingDownloadsView.swift")
        XCTAssertTrue(scheduled.contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(record.contains("stopping ? Color.pigDanger : Color.pigText"))
        XCTAssertFalse(downloads.contains("ContentUnavailableView"))
    }
}
