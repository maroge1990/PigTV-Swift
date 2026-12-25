import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigState
@testable import SportCore

/// maroge1990/PigTV#626 (Mark, 24 Dec 2026: "Ask first"): "Remind me" asks at the game's start and never switches by
/// itself. Before, it played the game over whatever was on, a recording or another game included, and at once when the
/// game was within five minutes.
@MainActor
final class WatchReminderTests: XCTestCase {
    private var cleanups: [@MainActor () async -> Void] = []

    override func tearDown() async throws {
        for cleanup in cleanups { await cleanup() }
        cleanups = []
    }

    private let feed = SportEventChannel(sourceId: 1, rawID: "w1", name: "Watch One")

    private func event(from start: TimeInterval, to end: TimeInterval = 3600) -> SportEvent {
        let now = Date().timeIntervalSince1970
        return SportEvent(id: "game", title: "Packers v Bears", league: "NFL", startTime: (now + start) * 1000,
                          endTime: (now + end) * 1000, channels: [feed])
    }

    /// `front`: the front page's answer, asked for at the start (none: the game stays as it was).
    private func app(front: Locked<String?> = Locked(nil)) throws -> AppModel {
        let server = try FakePigTVServer(routes: .init { request in
            request.path == "/api/sports/front" ? front.value.map { .json($0) } : nil
        })
        let client = try server.client()
        let app = AppModel()
        app.configureClientForTesting(client, browse: BrowseModel(client: client))
        let delay = AppModel.coverCloseDelay
        AppModel.coverCloseDelay = .milliseconds(50)
        cleanups.append {
            AppModel.coverCloseDelay = delay
            app.cancelPendingWatch()
            app.cancelHandoff()
            if let playback = app.playback { await app.endPlayback(playback) }
            server.http.stop()
        }
        return app
    }

    private func wait(_ seconds: TimeInterval = 5, until done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func other(_ app: AppModel) throws -> PlaybackModel {
        app.beginPlayback(Channel(rawID: "other", sourceId: 1, name: "Other", logo: nil, category: nil, now: nil, next: nil))
        return try XCTUnwrap(app.playback)
    }

    func testAtTheStartItAsksAndNothingPlaysUntilWatch() async throws {
        let app = try app()
        app.remindWhenStarts(event(from: 0.5))
        XCTAssertEqual(app.pendingWatch?.eventID, "game", "seconds before the start it still waits")
        XCTAssertNil(app.playback, "never played at once")
        try await wait { app.askedWatch != nil }
        let asked = try XCTUnwrap(app.askedWatch)
        XCTAssertEqual([asked.title, asked.message], ["Packers v Bears", "Starting now on Watch One"])
        XCTAssertNil(app.pendingWatch)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(app.playback, "nothing plays by itself")
        app.answerWatchReminder(asked, watch: true)
        XCTAssertNil(app.askedWatch)
        try await wait { app.playback != nil }
        XCTAssertEqual(app.playback?.channel.id, "1:w1")
    }

    func testLiveTVStaysUntilWatchSwitchesIt() async throws {
        let app = try app()
        let playing = try other(app)
        app.remindWhenStarts(event(from: 0.3))
        try await wait { app.askedWatch != nil }
        let asked = try XCTUnwrap(app.askedWatch)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(app.playback === playing, "what is playing stays")
        app.answerWatchReminder(asked, watch: true)
        try await wait { app.playback?.channel.id == "1:w1" }
        XCTAssertEqual(app.playback?.channel.id, "1:w1")
    }

    func testARecordingStaysOpenOnNotNow() async throws {
        let app = try app()
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":7,"title":"Match","status":"completed"}"#.utf8))
        app.presenter.present(.recordingPlayer(recording))
        let closed = expectation(forNotification: .pigCloseCovers, object: nil)
        closed.isInverted = true
        app.remindWhenStarts(event(from: 0.3))
        try await wait { app.askedWatch != nil }
        app.answerWatchReminder(try XCTUnwrap(app.askedWatch), watch: false)
        await fulfillment(of: [closed], timeout: 0.6)
        XCTAssertNil(app.askedWatch)
        XCTAssertNil(app.playback)
        XCTAssertNotNil(app.presenter.presented, "the recording is still open")
    }

    /// Watch never tunes what follows the game: the question goes when the airing ends, and a late press plays nothing.
    func testTheQuestionGoesWithTheAiring() async throws {
        let app = try app()
        app.remindWhenStarts(event(from: 0.2, to: 4))
        try await wait { app.askedWatch != nil }
        let asked = try XCTUnwrap(app.askedWatch)
        try await wait(10) { app.askedWatch == nil }
        XCTAssertNil(app.askedWatch, "gone with the airing")
        app.answerWatchReminder(asked, watch: true)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(app.playback, "a question no longer asked does nothing")

        app.remindWhenStarts(event(from: 0.2))
        try await wait { app.askedWatch != nil }
        let late = try XCTUnwrap(app.askedWatch)
        app.answerWatchReminder(late, watch: true, now: late.ends.addingTimeInterval(1))
        try await wait { app.error != nil }
        XCTAssertNil(app.playback)
        XCTAssertEqual(app.error, "The game isn’t on Watch One now")
    }

    func testNothingIsAskedWhenItsChannelIsPlayingOrItIsCancelled() async throws {
        let app = try app()
        app.remindWhenStarts(event(from: 0.4))
        app.cancelPendingWatch()
        // Nothing plays yet: with its channel on, the question would stay away even if the cancel did nothing.
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertNil(app.askedWatch, "cancelled")
        app.beginPlayback(Channel(rawID: "w1", sourceId: 1, name: "Watch One", logo: nil, category: nil, now: nil, next: nil))
        app.remindWhenStarts(event(from: 0.3))
        try await wait { app.pendingWatch == nil }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(app.askedWatch, "already watching it")
    }

    private static let card = "espn:football/nfl:401"

    /// The front page with the game as `card`: its status, on Watch One from `start` seconds from now.
    private func front(_ status: String, from start: TimeInterval, on channel: String = "w1") throws -> String {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        var game = try XCTUnwrap((json["games"] as? [[String: Any]])?.first { $0["id"] as? String == Self.card })
        let at = (Date().timeIntervalSince1970 + start) * 1000
        game["status"] = status
        game["start"] = at
        game["channels"] = [["sourceId": 1, "id": channel, "name": "Watch One", "start": at, "end": at + 3_600_000]]
        json["games"] = [game]
        return String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
    }

    /// PigTV#652: at the start the game is looked up again: postponed, nothing is asked and nothing plays (a "Watch when it
    /// starts" too); moved, it waits for the new time and asks then.
    func testAPostponedGameAsksNothingAndAMovedOneWaits() async throws {
        let answer = Locked<String?>(try front("postponed", from: 0))
        let app = try app(front: answer)
        app.remindWhenStarts(event(from: 0.3), gameID: Self.card)
        try await wait { app.pendingWatch == nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(app.askedWatch, "postponed")
        app.watchWhenStarts(event(from: 0.3), gameID: Self.card, now: Date().addingTimeInterval(-600))
        try await wait { app.pendingWatch == nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(app.playback, "nor played")

        let first = Date().addingTimeInterval(0.3)
        answer.value = try front("scheduled", from: 8)
        app.remindWhenStarts(event(from: 0.3), gameID: Self.card)
        try await wait { (app.pendingWatch?.at ?? first) > first.addingTimeInterval(5) }
        XCTAssertGreaterThan(try XCTUnwrap(app.pendingWatch?.at), first.addingTimeInterval(5), "waits for the new time")
        XCTAssertNil(app.askedWatch)
        try await wait(15) { app.askedWatch != nil }
        XCTAssertNotNil(app.askedWatch, "asks then")
    }

    /// PigTV#652: and on Watch: postponed while the question was up, its channel is not opened.
    func testWatchLooksAgain() async throws {
        let answer = Locked<String?>(try front("scheduled", from: 0))
        let app = try app(front: answer)
        app.remindWhenStarts(event(from: 0.3), gameID: Self.card)
        try await wait { app.askedWatch != nil }
        answer.value = try front("postponed", from: 0)
        app.answerWatchReminder(try XCTUnwrap(app.askedWatch), watch: true)
        try await wait { app.error != nil || app.playback != nil }
        XCTAssertNil(app.playback)
        XCTAssertEqual(app.error, "The game isn’t on Watch One now")
    }

    /// PigTV#652: put back while the question was up: Watch says so, and it asks again then.
    func testWatchOfAMovedGameSaysSoAndWaits() async throws {
        let answer = Locked<String?>(try front("scheduled", from: 0))
        let app = try app(front: answer)
        app.remindWhenStarts(event(from: 0.3), gameID: Self.card)
        try await wait { app.askedWatch != nil }
        let asked = try XCTUnwrap(app.askedWatch)
        answer.value = try front("scheduled", from: 7200)
        app.answerWatchReminder(asked, watch: true)
        try await wait { app.error != nil || app.playback != nil }
        XCTAssertNil(app.playback)
        XCTAssertEqual(app.error, WatchReminder.moved)
        XCTAssertGreaterThan(try XCTUnwrap(app.pendingWatch?.at), Date().addingTimeInterval(3600))
    }

    /// PigTV#652: the game is on already, on another of its channels.
    func testNothingIsAskedWhenAnotherOfItsChannelsIsPlaying() async throws {
        let app = try app()
        _ = try other(app)
        let now = Date().timeIntervalSince1970 * 1000
        let game = SportEvent(id: "game", title: "Packers v Bears", league: "NFL", startTime: now + 300, endTime: now + 3_600_000,
                              channels: [feed, SportEventChannel(sourceId: 1, rawID: "other", name: "Other")])
        app.remindWhenStarts(game)
        try await wait { app.pendingWatch == nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(app.askedWatch)
    }

    /// Codex: an auto-watch cancelled just as it woke, and a reminder set for the same game and channel in its place: the
    /// old timer must not take the reminder for its own and play. The main thread is held while the old timer wakes.
    func testACancelledWatchNeverActsForTheReminderThatReplacedIt() async throws {
        let app = try app()
        let game = event(from: 1.5) // over a second to spare on a busy Mac before the hold
        app.watchWhenStarts(game, now: Date().addingTimeInterval(-600)) // not "within five minutes": it waits
        XCTAssertNotNil(app.pendingWatch)
        try await Task.sleep(for: .milliseconds(100))
        holdTheMainThread(1.8)
        app.remindWhenStarts(game)
        try await wait { app.askedWatch != nil || app.playback != nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(app.playback, "nothing plays without Watch")
        XCTAssertNotNil(app.askedWatch)
    }

    private func holdTheMainThread(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    func testTheBackgroundTakesTheQuestionAway() async throws {
        let app = try app()
        app.remindWhenStarts(event(from: 0.2))
        try await wait { app.askedWatch != nil }
        XCTAssertNotNil(app.askedWatch)
        await app.background()
        XCTAssertNil(app.askedWatch)
    }

    /// The hold menu's Remind me is the one that asks; the channel picker's "Watch <channel> when it starts" still plays.
    func testTheHoldMenusRemindMeAsks() throws {
        let code = try SourceFiles.text("SportGameCard.swift")
        XCTAssertTrue(code.contains("app?.remindWhenStarts("))
        XCTAssertFalse(code.contains("watchWhenStarts("))
        XCTAssertTrue(code.contains("app?.tellServer(reminder: event, on: true, card: gameID)"), "the server keeps it too")
    }
}
