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
        func info(_ status: String?, finished: Bool = false, progress: Double? = nil) -> GuideGridProgrammeInfo {
            GuideGridProgrammeInfo(channelName: "ABC", programme: nil, caption: nil, scheduleStatus: status, finished: finished,
                                   progress: progress)
        }
        XCTAssertNil(info(nil).recordingMark)
        XCTAssertEqual(info("scheduled").recordingMark, .willRecord)
        XCTAssertEqual(info("recording", progress: 0.4).recordingMark, .recording)
        XCTAssertEqual(info("completed", finished: true).recordingMark, .recorded)
        // Codex review of 465: the clock never decides. A waiting schedule is words through its slot and after it; a
        // scheduled one on air is still a ring; a finished slot with no completed recording is not "Recorded".
        for (finished, progress) in [(false, nil), (false, 0.5), (true, nil)] as [(Bool, Double?)] {
            let waiting = info("waiting", finished: finished, progress: progress)
            XCTAssertNil(waiting.recordingMark)
            XCTAssertEqual(waiting.scheduleWords, "Waiting to record")
        }
        XCTAssertEqual(info("scheduled", progress: 0.5).recordingMark, .willRecord)
        XCTAssertEqual(info("scheduled", progress: 0.5).scheduleWords, "Set to record")
        XCTAssertEqual(info("recording", progress: 0.5).scheduleWords, "Recording")
        XCTAssertNil(info("failed", finished: true).recordingMark)
    }

    func testTheMenuRecordRowIsARoseRing() {
        XCTAssertEqual(ProgrammeMenuCard.recordMark("recordThis"), .willRecord)
        XCTAssertNil(ProgrammeMenuCard.recordMark("moreOptions"))
    }

    func testAScheduleShowsItsMarkAndAWaitingOneOnlyWords() {
        XCTAssertEqual(ScheduledRecording.markState(status: "recording"), .recording)
        XCTAssertEqual(ScheduledRecording.markState(status: "scheduled"), .willRecord)
        XCTAssertNil(ScheduledRecording.markState(status: "waiting"))
        XCTAssertEqual(PigScheduleMark.words(status: "waiting"), "Waiting to record")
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
