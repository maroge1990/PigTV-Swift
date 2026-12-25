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

    /// PigTV#623: a finished game, or a banner's Watch, pressed while the recordings list can't be read says so (before,
    /// nothing happened); an ended session says nothing.
    func testAFinishedGamesPressSaysWhenRecordingsCannotBeRead() async throws {
        let (_, browse, _, http) = try makeFlow { _ in .json(#"{"error":"down"}"#, status: 500) }
        defer { http.stop() }
        let app = try XCTUnwrap(heldApp)
        await SportGamePress.playFinished(gameId: "espn:afl:B", app: app)?.value
        let first = try XCTUnwrap(app.presenter.notice)
        XCTAssertEqual(first.text, SportGamePress.unreadWords)
        app.presenter.noticeSeen(first.id)
        await SportGamePress.playRecording(.watch, gameId: "espn:afl:B", recordingId: 1, app: app)?.value
        let second = try XCTUnwrap(app.presenter.notice)
        XCTAssertEqual(second.text, SportGamePress.unreadWords)
        XCTAssertNil(app.presenter.presented)
        app.presenter.noticeSeen(second.id)
        browse.retirePrivateCaches()
        await SportGamePress.playFinished(gameId: "espn:afl:B", app: app)?.value
        XCTAssertNil(app.presenter.notice)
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
