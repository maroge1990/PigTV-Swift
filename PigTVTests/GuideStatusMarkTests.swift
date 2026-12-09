import SwiftUI
import XCTest
@testable import PigTV

/// D-85 rollout batch B (APP-STANDARDS-ROLLOUT.md §1, §3, §4, §7): recording marks in the Guide, details, Search and the
/// long-press menu are rose (rules 13, 14, 41); the StatusPill is gone (N9); a favourite channel takes the follow tint
/// (Q1 A). Before build 463 these were red (`pigDanger`) or did not exist.
@MainActor
final class GuideStatusMarkTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("PigTV")

    func testRecordingNowIsRose() {
        XCTAssertEqual(GuideStatusMarkView.colour(.recording), Color.pigAccent)
        XCTAssertEqual(GuideStatusMarkView.colour(.unreliable), Color.pigWarning)
    }

    func testAGridCellMarksASetRecordingWithARingAndARecordingOneFilled() {
        func info(scheduled: Bool, finished: Bool = false, progress: Double? = nil) -> GuideGridProgrammeInfo {
            GuideGridProgrammeInfo(channelName: "ABC", programme: nil, caption: nil, scheduled: scheduled, finished: finished,
                                   progress: progress)
        }
        XCTAssertNil(info(scheduled: false).recordingMark)
        XCTAssertEqual(info(scheduled: true).recordingMark, .willRecord)
        XCTAssertEqual(info(scheduled: true, progress: 0.4).recordingMark, .recording)
        XCTAssertEqual(info(scheduled: true, finished: true).recordingMark, .recorded)
    }

    func testTheMenuRecordRowIsARoseRing() {
        XCTAssertEqual(ProgrammeMenuCard.recordMark("recordThis"), .willRecord)
        XCTAssertNil(ProgrammeMenuCard.recordMark("moreOptions"))
    }

    func testAScheduleShowsItsMarkAndAWaitingOneOnlyWords() {
        XCTAssertEqual(ScheduledRecording.markState(status: "recording"), .recording)
        XCTAssertEqual(ScheduledRecording.markState(status: "scheduled"), .willRecord)
        XCTAssertNil(ScheduledRecording.markState(status: "waiting"))
    }

    func testStatusPillsAreGone() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.sources.path).filter { $0.hasSuffix(".swift") }
        for name in names {
            let text = try String(contentsOf: Self.sources.appendingPathComponent(name), encoding: .utf8)
            XCTAssertFalse(text.contains("StatusPill("), "\(name): N9 removed the StatusPill")
        }
    }

    func testAFavouriteChannelTakesTheFollowTintNotAnOutline() {
        XCTAssertNotNil(ChannelTile.followTint(favourite: true))
        XCTAssertNil(ChannelTile.followTint(favourite: false))
    }
}
