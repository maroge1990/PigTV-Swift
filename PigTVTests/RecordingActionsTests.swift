import XCTest
@testable import PigBase
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

/// 1.5.0 (recording actions, board RFinal): the words and choices of a recording's actions. Before this build none of
/// these existed: the banner said Play / Resume with Start again beside it, the player asked where to carry on, nothing
/// marked a recording watched, the record button said "Record every game" whichever pill was chosen, and programme
/// details offered Record series and Favourite.
final class RecordingActionsTests: XCTestCase {
    private func recording(position: Double? = nil, watched: Bool? = nil, duration: Double = 6800,
                           status: String = "completed") throws -> Recording {
        var json: [String: Any] = ["id": 7, "title": "Arsenal v Real Madrid", "status": status, "duration_sec": duration]
        if let position { json["position_sec"] = position }
        if let watched { json["watched"] = watched }
        return try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: R1, R2, R4: Watch

    func testWatchAsksOnlyOnAPartlyWatchedRecording() throws {
        let fresh = try recording()
        XCTAssertEqual(RecordingActions.start(fresh, progress: fresh.progress()), .fromStart, "not started: from the start at once")
        let barely = try recording(position: 8)
        XCTAssertEqual(RecordingActions.start(barely, progress: barely.progress()), .fromStart, "8 s in is not partly watched")
        let partly = try recording(position: 2480)
        XCTAssertEqual(RecordingActions.start(partly, progress: partly.progress()), .ask(position: 2480))
        let seen = try recording(position: 6790, watched: true)
        XCTAssertEqual(RecordingActions.start(seen, progress: seen.progress()), .fromStart, "watched: from the start at once")
        XCTAssertEqual(RecordingActions.resumeClock(2480), "41:20", "the card's Resume line")
        let noLength = try JSONDecoder().decode(Recording.self,
                                                from: Data(#"{"id":7,"title":"T","status":"completed","position_sec":2480}"#.utf8))
        XCTAssertEqual(RecordingActions.start(noLength, progress: noLength.progress()), .ask(position: 2480),
                       "no length: still asked from the saved position (Codex round 1, medium)")
        let atEnd = try recording(position: 6790)
        XCTAssertEqual(RecordingActions.start(atEnd, progress: atEnd.progress()), .fromStart, "inside the last 30 s")
        XCTAssertEqual(RecordingLiveEdge.title, "Watch from live", "the verb is Watch everywhere")
    }

    // MARK: Watched / Unwatched

    func testWatchedTogglesToUnwatchedAndStartsAgain() throws {
        XCTAssertEqual(RecordingActions.watchedTitle(watched: false), "Watched")
        XCTAssertEqual(RecordingActions.watchedTitle(watched: true), "Unwatched")
        XCTAssertEqual(RecordingActions.watchedLabel(watched: false), "Mark as watched")
        XCTAssertEqual(RecordingActions.watchedLabel(watched: true), "Mark as not watched")

        let partly = try recording(position: 2480)
        let mark = RecordingActions.toggleBody(partly, progress: partly.progress())
        XCTAssertEqual(mark, RecordingWatchedBody(position_sec: 2480, watched: true))
        let marked = RecordingActions.toggled(partly, to: mark)
        XCTAssertTrue(marked.progress().watched)
        XCTAssertTrue(RecordingsRows.continueWatching([marked]) { $0.progress() }.isEmpty, "marked watched: it leaves Continue")

        let clear = RecordingActions.toggleBody(marked, progress: marked.progress())
        // 1.6.2 (item 27, Mark): Unwatched starts again: position 0 with the flag (no Resume ask).
        XCTAssertEqual(clear, RecordingWatchedBody(position_sec: 0, watched: false), "Unwatched goes back to 0 min")
        let cleared = RecordingActions.toggled(marked, to: clear)
        XCTAssertFalse(cleared.progress().watched)

        let never = try recording()
        XCTAssertEqual(RecordingActions.toggleBody(never, progress: never.progress()),
                       RecordingWatchedBody(position_sec: 0, watched: true), "the server needs a position: 0")
    }

    func testTheToggleBodyIsWhatTheServerTakes() throws {
        let body = try JSONEncoder().encode(RecordingWatchedBody(position_sec: 12.5, watched: false))
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(decoded["position_sec"] as? Double, 12.5)
        XCTAssertEqual(decoded["watched"] as? Bool, false)
        XCTAssertEqual(decoded.count, 2)
    }

    // MARK: R6: programme details

    func testProgrammeDetailsOfferWatchLiveAndRecordOnly() {
        XCTAssertEqual(ProgrammeActions.titles(live: true, record: .record), ["Watch live", "Record"])
        XCTAssertEqual(ProgrammeActions.titles(live: false, record: .record), ["Record"], "a programme to come: Record alone")
        XCTAssertEqual(ProgrammeActions.titles(live: false, record: .options), ["Record options"], "set to record")
        XCTAssertEqual(ProgrammeActions.titles(live: true, record: .options), ["Watch live", "Record options"])
        XCTAssertFalse(ProgrammeActions.titles(live: true, record: .record).contains("Record series"))
    }
}
