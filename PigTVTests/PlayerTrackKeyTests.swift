import XCTest
@testable import PigBase
@testable import PigState
@testable import PlayerUI

/// maroge1990/PigTV#378 (Codex round 1): a track's id was its group and display name, so two audio tracks both named
/// "English" (the main mix and a commentary) shared one id and only the last could be chosen.
final class PlayerTrackKeyTests: XCTestCase {
    func testTracksWithTheSameNameHaveTheirOwnIDs() {
        let ids = (0..<3).map { PlaybackModel.trackKey("audio", index: $0) }
        XCTAssertEqual(Set(ids).count, 3)
        XCTAssertNotEqual(PlaybackModel.trackKey("audio", index: 0), PlaybackModel.trackKey("sub", index: 0))
        XCTAssertFalse(ids.contains(PlaybackModel.subtitleOffID))
    }

    /// Codex round 1: auto-skip seeked to a break's end during a paused scan or scrub, pulling the picture off the knob.
    @MainActor
    func testAutoSkipWaitsForOrdinaryPlayback() {
        XCTAssertTrue(RecordingPlayerModel.autoSkipAllowed(rate: 1, transportActive: false, pendingSeeks: 0))
        XCTAssertFalse(RecordingPlayerModel.autoSkipAllowed(rate: 0, transportActive: false, pendingSeeks: 0), "paused")
        XCTAssertFalse(RecordingPlayerModel.autoSkipAllowed(rate: 1, transportActive: true, pendingSeeks: 0), "scanning")
        XCTAssertFalse(RecordingPlayerModel.autoSkipAllowed(rate: 1, transportActive: false, pendingSeeks: 1), "a seek landing")
    }
}
