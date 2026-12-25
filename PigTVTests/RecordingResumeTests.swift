import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PlayerCore
@testable import PlayerUI
@testable import SportCore

// Resume position: server vs local source, the Resume / Start over question
// and when a position is worth saving.
final class RecordingResumeTests: XCTestCase {
    /// PigTV #628: the end of a recording is not a place to resume from; a play that ends short of the file broke off.
    func testTheEndOfARecording() {
        XCTAssertTrue(RecordingResume.atEnd(position: 3_575, of: 3_600))
        XCTAssertFalse(RecordingResume.atEnd(position: 3_500, of: 3_600))
        XCTAssertFalse(RecordingResume.atEnd(position: 3_575, of: nil))
        XCTAssertFalse(RecordingResume.atEnd(position: 0, of: 0))
        XCTAssertTrue(RecordingResume.reachedEnd(clock: 3_599.2, duration: 3_600))
        XCTAssertFalse(RecordingResume.reachedEnd(clock: 1_800, duration: 3_600))
        XCTAssertTrue(RecordingResume.reachedEnd(clock: 1_800, duration: .nan), "a length it does not say")
    }

    func testResumeFraction() {
        XCTAssertEqual(Recording.resumeFraction(position: 900, duration: 1800), 0.5)
        XCTAssertNil(Recording.resumeFraction(position: 5, duration: 1800), "barely started")
        XCTAssertNil(Recording.resumeFraction(position: 1790, duration: 1800), "finished")
        XCTAssertNil(Recording.resumeFraction(position: 900, duration: nil))
    }

    func testServerAnswerWins() {
        let server = RecordingPosition(position_sec: 900, watched: false)
        let picked = RecordingResume.source(server: server, local: 3000)
        XCTAssertEqual(picked.position, 900)
        XCTAssertFalse(picked.watched)
    }

    func testLocalKeyIsUsedWhenTheServerDidNotAnswer() {
        XCTAssertEqual(RecordingResume.source(server: nil, local: 3000).position, 3000)
        XCTAssertFalse(RecordingResume.source(server: nil, local: 3000).watched)
    }

    func testServerNullsMeanNothingRemembered() {
        let picked = RecordingResume.source(server: RecordingPosition(position_sec: nil, watched: nil), local: 3000)
        XCTAssertEqual(picked.position, 0)
        XCTAssertNil(RecordingResume.prompt(position: picked.position, watched: picked.watched))
    }

    func testPromptNeedsMoreThanTenSecondsAndNotWatched() {
        XCTAssertEqual(RecordingResume.prompt(position: 600, watched: false), 600)
        // #345 (Codex sign-off): only the ordinary Play asks for the saved position.
        XCTAssertTrue(RecordingResume.asksPosition(fromStart: false, fromLive: false, fromBeginning: false))
        XCTAssertFalse(RecordingResume.asksPosition(fromStart: true, fromLive: false, fromBeginning: false), "a Sport card's in-progress route")
        XCTAssertFalse(RecordingResume.asksPosition(fromStart: false, fromLive: true, fromBeginning: false))
        XCTAssertFalse(RecordingResume.asksPosition(fromStart: false, fromLive: false, fromBeginning: true))
        // #345: a finished game's recording from its Sport card starts at the beginning, never asked.
        XCTAssertNil(RecordingResume.prompt(position: 600, watched: false, fromBeginning: true))
        XCTAssertNil(RecordingResume.prompt(position: 10, watched: false))
        XCTAssertNil(RecordingResume.prompt(position: 600, watched: true))
        XCTAssertNil(RecordingResume.prompt(position: .nan, watched: false))
        XCTAssertEqual(RecordingResume.prompt(position: 3590, watched: false), 3590, "the server decides when it is watched")
    }

    func testClockFormat() {
        XCTAssertEqual(RecordingResume.clock(65), "1:05")
        XCTAssertEqual(RecordingResume.clock(3909), "1:05:09")
        XCTAssertEqual(RecordingResume.clock(-4), "0:00")
    }

    func testNeverSavesZeroOrJunk() {
        XCTAssertFalse(RecordingResume.shouldSave(0))
        XCTAssertFalse(RecordingResume.shouldSave(-1))
        XCTAssertFalse(RecordingResume.shouldSave(.nan))
        XCTAssertTrue(RecordingResume.shouldSave(0.5))
        XCTAssertFalse(RecordingResume.dueForPeriodicSave(now: 0, lastSaved: nil))
    }

    func testPeriodicSavesEveryTenSeconds() {
        XCTAssertTrue(RecordingResume.dueForPeriodicSave(now: 3, lastSaved: nil))
        XCTAssertFalse(RecordingResume.dueForPeriodicSave(now: 12, lastSaved: 3))
        XCTAssertTrue(RecordingResume.dueForPeriodicSave(now: 13, lastSaved: 3))
        XCTAssertTrue(RecordingResume.dueForPeriodicSave(now: 5, lastSaved: 300), "a rewind counts")
    }

    func testPositionReplyDecodes() throws {
        let reply = try JSONDecoder().decode(RecordingPosition.self, from: Data(#"{"position_sec":812.5,"watched":false,"updated_at":"2026-10-10T01:02:03Z"}"#.utf8))
        XCTAssertEqual(reply, RecordingPosition(position_sec: 812.5, watched: false))
    }

    // MARK: A1 (build 47): this device's saved positions are per server and account

    func testLocalKeysAreScopedToServerAndAccount() throws {
        let home = try ServerAddress("http://192.168.1.235:3000")
        let other = try ServerAddress("http://10.0.0.2:3000")
        let key = { (address: ServerAddress, account: Int?) in Recording.localResumeKey(42, address: address, accountID: account) }
        XCTAssertNotNil(key(home, 1))
        XCTAssertNotEqual(key(home, 1), key(other, 1), "recording 42 on another server is another recording")
        XCTAssertNotEqual(key(home, 1), key(home, 2), "another login on the same server")
        XCTAssertEqual(key(home, 1), key(try ServerAddress("http://192.168.1.235:3000/"), 1), "the canonical address")
        XCTAssertNil(key(home, nil), "no account: nothing local")
        XCTAssertFalse(key(home, 1)!.contains("192.168"), "the address is not in the key")
        XCTAssertTrue(key(home, 1)!.hasSuffix(".42"))
    }

    /// #17: "Play from live" joins a recording being made 30 s behind its playlist's end (the live player's hold), never
    /// before the start; nothing seekable yet is nil (the start).
    func testPlayFromLiveJoinsThirtySecondsBehindTheEdge() {
        XCTAssertEqual(RecordingLiveEdge.target([(0, 7200)]), 7170, "a two-hour game: half a minute from its live edge")
        XCTAssertEqual(RecordingLiveEdge.target([(0, 12)]), 0, "younger than the hold: from its start")
        XCTAssertEqual(RecordingLiveEdge.target([(0, 40), (100, 400)]), 370, "the last range")
        XCTAssertNil(RecordingLiveEdge.target([]))
        XCTAssertNil(RecordingLiveEdge.target([(0, .nan)]))
        XCTAssertEqual(RecordingLiveEdge.title, "Watch from live", "1.5.0: the verb is Watch everywhere")
    }

    // MARK: #335 Go to live

    /// Offered only while the recording is still being made (its live playlist plays) and the playhead is more than 30 s
    /// short of the live point (the "Play from live" target, itself 30 s behind the playlist's end).
    func testGoToLiveIsOfferedOnlyWhenWellBehindALiveRecording() {
        let twoHours = [(start: 0.0, end: 7200.0)] // live point 7170
        XCTAssertTrue(RecordingGoLive.available(watchingLive: true, current: 600, ranges: twoHours))
        XCTAssertTrue(RecordingGoLive.available(watchingLive: true, current: 7139, ranges: twoHours), "31 s behind")
        XCTAssertFalse(RecordingGoLive.available(watchingLive: true, current: 7140, ranges: twoHours), "30 s behind: not more")
        XCTAssertFalse(RecordingGoLive.available(watchingLive: true, current: 7170, ranges: twoHours), "at the live point")
        XCTAssertFalse(RecordingGoLive.available(watchingLive: false, current: 600, ranges: twoHours), "a finished recording's file")
        XCTAssertFalse(RecordingGoLive.available(watchingLive: true, current: .nan, ranges: twoHours))
        XCTAssertFalse(RecordingGoLive.available(watchingLive: true, current: 0, ranges: []), "nothing seekable yet")
        // #345: a finished game's recording opened from its Sport card never offers the live edge (post-game coverage).
        XCTAssertFalse(RecordingGoLive.available(watchingLive: true, current: 600, ranges: twoHours, noLive: true))
        XCTAssertNil(RecordingGoLive.target(watchingLive: true, current: 600, ranges: twoHours, noLive: true))
    }

    func testGoToLiveJumpsToTheLivePoint() {
        XCTAssertEqual(RecordingGoLive.target(watchingLive: true, current: 600, ranges: [(0, 7200)]), 7170)
        XCTAssertEqual(RecordingGoLive.target(watchingLive: true, current: 10, ranges: [(0, 40), (100, 400)]), 370, "the last range")
        XCTAssertNil(RecordingGoLive.target(watchingLive: true, current: 7160, ranges: [(0, 7200)]), "not offered: no jump")
        XCTAssertEqual(RecordingGoLive.target(watchingLive: true, current: 600, ranges: [(0, 7200)]),
                       RecordingLiveEdge.target([(0, 7200)]), "where Play from live joins")
    }

    /// Back to returns to exactly where the viewer was, for 8 s only.
    func testBackToRestoresThePositionForEightSeconds() {
        let at = Date(timeIntervalSince1970: 1_000_000)
        let undo = RecordingGoLive.undo(from: 3723.4, at: at)
        XCTAssertEqual(RecordingGoLive.back(undo, at: at), 3723.4, "the exact position")
        XCTAssertEqual(RecordingGoLive.back(undo, at: at.addingTimeInterval(7.9)), 3723.4)
        XCTAssertNil(RecordingGoLive.back(undo, at: at.addingTimeInterval(8)), "gone after 8 s")
        XCTAssertNil(RecordingGoLive.back(nil, at: at))
        XCTAssertEqual(RecordingGoLive.backLabel(undo), "Back to 1:02:03")
        XCTAssertEqual(RecordingGoLive.notice, "Jumped to live")
        XCTAssertEqual(RecordingGoLive.label, "Go to live")
        XCTAssertNotEqual(RecordingGoLive.icon, "forward.end.fill", "its own symbol, not Skip break's")
    }

    /// #58 option B: Go to live sits at the progress bar's end, after Skip break, never in the row where the remote
    /// starts (#335: the first selection is never it). The row is Pause, then Auto-skip breaks when breaks were found.
    func testGoToLiveIsAtTheBarsEndNeverInTheRow() {
        for inBreak in [false, true] {
            for hasBreaks in [false, true] {
                let buttons = PlayerButtons.recording(inBreak: inBreak, hasBreaks: hasBreaks, canGoLive: true)
                XCTAssertEqual(buttons.bar.last, .goLive)
                XCTAssertFalse(buttons.row.contains(.goLive))
                XCTAssertEqual(buttons.row.first, .playPause)
                XCTAssertFalse(PlayerButtons.recording(inBreak: inBreak, hasBreaks: hasBreaks, canGoLive: false).bar.contains(.goLive))
            }
        }
        let every = PlayerButtons.recording(inBreak: true, hasBreaks: true, canGoLive: true)
        XCTAssertEqual(every.row, [.playPause, .autoSkip])
        XCTAssertEqual(every.bar, [.skipBreak, .goLive])
        let fewest = PlayerButtons.recording(inBreak: false, hasBreaks: false, canGoLive: false)
        XCTAssertEqual(fewest.row, [.playPause])
        XCTAssertEqual(fewest.bar, [])
    }
}
