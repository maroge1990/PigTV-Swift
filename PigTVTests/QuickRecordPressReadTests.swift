import XCTest
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

// #357 (Codex review of 359-360, medium): the Sport hold menu's quick Record called `schedule()` directly, so it checked
// only the cached list: with the scheduled list down it still sent the POST, and a cancellation started since the last
// poll was not seen. It now goes through the record page's press (`BrowseModel.record`): read at the press, a superseded
// read once more, nothing sent without a usable answer.
@MainActor
final class QuickRecordPressReadTests: XCTestCase {
    private let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000)
    private var cancellingRow: String {
        #"{"id":5,"title":"B v C","channel_name":"Fox Footy","source_id":1,"channel_item_id":"fox","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"cancelling","gameId":"espn:afl:B"}"#
    }

    /// The app the flow is attached to (weakly): kept for the test's length.
    private var heldApp: AppModel?

    private func makeFlow(_ handler: @escaping LocalHTTPServer.Handler) throws -> (SportRecordFlow, BrowseModel, SportEvent, LocalHTTPServer) {
        let http = try LocalHTTPServer(handler: handler)
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let app = AppModel()
        app.configureClientForTesting(browse.client, browse: browse)
        let flow = SportRecordFlow()
        flow.attach(app)
        heldApp = app
        let channel = SportEventChannel(sourceId: 1, rawID: "fox", name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000))
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(start + 7_200_000), channels: [channel])
        return (flow, browse, event, http)
    }

    private struct NotReached: Error {}

    /// Until `done` (CI's 2 vCPUs need room). Throws after 10 s, so that the test ends and lets go of the answer it holds.
    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<1000 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        guard done() else { throw NotReached() }
    }

    func testQuickRecordDuringAScheduledListOutageSendsNothing() async throws {
        let posted = Locked(false)
        let (flow, browse, event, http) = try makeFlow { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json(#"{"error":"down"}"#, status: 500)
            case ("POST", "/api/recordings/schedule"): posted.value = true; return .json("{}", status: 201)
            default: return .notFound
            }
        }
        defer { http.stop() }
        flow.run(.recordThis(game: true), event: event, game: nil, card: "espn:afl:B")
        try await waitUntil { browse.actionError != nil || posted.value }
        XCTAssertFalse(posted.value, "nothing sent")
        XCTAssertEqual(browse.actionError, PageWords.scheduleCheckFailed)
    }

    /// PigTV#623: it failed after the viewer opened something else: that stays, and the failure is said once it has gone
    /// (before, it was dropped). With nothing else opened, the record page still says it.
    func testAFailureThatComesLateIsSaidOnceThePopUpHasGone() async throws {
        let waiting = Locked(true)
        let (flow, browse, event, http) = try makeFlow { request in
            guard request.path == "/api/recordings/scheduled" else { return .notFound }
            var late = LocalHTTPServer.Response.json(#"{"error":"down"}"#, status: 500)
            late.held = waiting
            return late
        }
        defer { waiting.value = false; http.stop() }
        let app = try XCTUnwrap(heldApp)
        flow.run(.recordThis(game: true), event: event, game: nil, card: "espn:afl:B")
        let other = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":1,"title":"Show","status":"completed"}"#.utf8))
        app.presenter.present(.recording(other))
        waiting.value = false
        try await waitUntil { browse.actionError != nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(app.presenter.presented?.id, "recording:1", "never closed or replaced")
        XCTAssertEqual(app.notices, [], "nor covered")
        app.presenter.hostSet(nil)
        app.presenter.didDismiss()
        XCTAssertEqual(app.notices.map(\.title), [SportRecordFlow.notSetTitle])
        XCTAssertEqual(app.notices.map(\.message), ["B v C. " + PageWords.scheduleCheckFailed])
        app.notices.first.map(app.dismissNotice)

        flow.run(.recordThis(game: true), event: event, game: nil, card: "espn:afl:B")
        try await waitUntil { app.presenter.presented != nil }
        XCTAssertEqual(app.notices, [], "said by the record page")
        guard case .record = app.presenter.presented else { return XCTFail("the record page") }
    }

    /// Set to record meanwhile, on any feed of that airing: nothing left to say. Another day's booking is not it.
    func testSetMeanwhileCountsOnlyForThatAiring() throws {
        func airing(_ id: String, from start: Double) -> RecordRequest.Airing {
            RecordRequest.Airing(channel: GuideChannel(rawID: id, sourceId: 1, name: id, logo: nil, category: nil, programmes: []),
                                 programme: GuideProgramme(title: "Test", description: nil, startTime: start, endTime: start + 7_200_000))
        }
        let schedule = try JSONDecoder().decode(ScheduledRecording.self, from: Data(cancellingRow.utf8))
        let day1 = airing("a", from: 1e12), otherFeed = airing("b", from: 1e12 + 600_000), day2 = airing("a", from: 1e12 + 86_400_000)
        var request = RecordRequest(title: "Test", airings: [day1, otherFeed, day2])
        XCTAssertFalse(SportRecordFlow.isSet(day1, in: request))
        request.airingSchedules = [day2.id: schedule]
        XCTAssertFalse(SportRecordFlow.isSet(day1, in: request), "day two's")
        request.airingSchedules = [otherFeed.id: schedule]
        XCTAssertTrue(SportRecordFlow.isSet(day1, in: request), "the same airing on another feed")
        var single = RecordRequest(title: "Test", airings: [day1])
        XCTAssertFalse(SportRecordFlow.isSet(day1, in: single))
        single.schedule = schedule
        XCTAssertTrue(SportRecordFlow.isSet(day1, in: single))
        XCTAssertFalse(SportRecordFlow.isSet(day2, in: single), "another day's is all that is left")
    }

    /// PigTV#623: a finished game pressed while the recordings list can't be read says so (before, nothing happened).
    func testAFinishedGamesPressSaysWhenRecordingsCannotBeRead() async throws {
        let (_, _, _, http) = try makeFlow { _ in .json(#"{"error":"down"}"#, status: 500) }
        defer { http.stop() }
        let app = try XCTUnwrap(heldApp)
        await SportGamePress.playFinished(gameId: "espn:afl:B", app: app)?.value
        XCTAssertEqual(app.notices.map(\.message), [SportGamePress.unreadWords])
        app.notices.first.map(app.dismissNotice)
        await SportGamePress.playRecording(.watch, gameId: "espn:afl:B", recordingId: 1, app: app)?.value
        XCTAssertEqual(app.notices.map(\.message), [SportGamePress.unreadWords])
        XCTAssertNil(app.presenter.presented)
    }

    func testQuickRecordReadsAgainWhenItsPressReadIsSuperseded() async throws {
        let posted = Locked(false), reads = Locked(0), row = cancellingRow, waiting = Locked(true)
        // Read 1 (the press) shows the cancel but waits until the poll is in (#444: not a fixed time); read 2 (a poll)
        // answers first with the older empty list; read 3 (the press's second read) is the server's state now.
        let (flow, browse, event, http) = try makeFlow { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"):
                reads.value += 1
                guard reads.value != 2 else { return .json("[]") }
                var late = LocalHTTPServer.Response.json("[\(row)]")
                late.held = waiting
                return late
            case ("POST", "/api/recordings/schedule"): posted.value = true; return .json(row, status: 201)
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { waiting.value = false; http.stop() }
        flow.run(.recordThis(game: true), event: event, game: nil, card: "espn:afl:B")
        try await waitUntil { reads.value >= 1 }
        let polled = await browse.readSchedulesNow()
        waiting.value = false
        XCTAssertTrue(polled, "the poll answers first and is published")
        try await waitUntil { browse.actionError != nil || posted.value }
        XCTAssertFalse(posted.value, "nothing sent")
        XCTAssertEqual(browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertGreaterThanOrEqual(reads.value, 3, "the press read once more")
    }
}
