import XCTest
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

// #347 finding 1 (Codex sign-off, high): the press-time read authorized Record whenever it answered, even when its answer
// lost the ticket check to a poll published first and was discarded. Record then checked the poll's list, which can
// predate a cancellation the discarded read showed, and the POST went ahead. Now only a published press-time read
// authorizes the write: a superseded one is read again until one is published (#688), and no answer sends nothing.
@MainActor
final class RecordPressSupersededReadTests: XCTestCase {
    private let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000)
    private var cancellingRow: String {
        #"{"id":5,"title":"B v C","channel_name":"Fox Footy","source_id":1,"channel_item_id":"fox","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"cancelling","gameId":"espn:afl:B"}"#
    }

    private func page(_ handler: @escaping LocalHTTPServer.Handler) throws -> (BrowseModel, RecordRequest, LocalHTTPServer) {
        let http = try LocalHTTPServer(handler: handler)
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let channel = SportEventChannel(sourceId: 1, rawID: "fox", name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000))
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(start + 7_200_000), channels: [channel])
        return (browse, try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B")), http)
    }

    private struct NotReached: Error { let what: String }

    /// Until the server has had `count` scheduled-list reads (polled; CI's 2 vCPUs need room). Throws when they
    /// do not come, so that the test ends and lets go of the answers it holds.
    private func waitForReads(_ http: LocalHTTPServer, _ count: Int) async throws {
        for _ in 0..<1000 where http.requests(path: "/api/recordings/scheduled").count < count {
            try await Task.sleep(for: .milliseconds(10))
        }
        let had = http.requests(path: "/api/recordings/scheduled").count
        guard had >= count else { throw NotReached(what: "\(count) reads: only \(had) came") }
    }

    /// `slow`: the reads (1-based) that show the row being cancelled, each answered only once its gate is false (#444: not
    /// after a fixed time, which a busy Mac can outlast); every other read answers at once with the empty list a poll had
    /// from before the cancellation started.
    private func server(slow: [Int: Locked<Bool>], posted: Locked<Bool>) throws -> (BrowseModel, RecordRequest, LocalHTTPServer) {
        let reads = Locked(0), row = cancellingRow
        return try page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"):
                reads.value += 1
                guard let gate = slow[reads.value] else { return .json("[]") }
                var late = LocalHTTPServer.Response.json("[\(row)]")
                late.held = gate
                return late
            case ("POST", "/api/recordings/schedule"): posted.value = true; return .json(row, status: 201)
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
    }

    func testADiscardedPressReadShowingTheCancelIsReadAgainAndNothingIsSent() async throws {
        let posted = Locked(false)
        // Read 1 (the press) shows the cancel but answers late; read 2 (a poll) answers first with the older empty list;
        // read 3 (the press's second read) is the server's state now.
        let press1 = Locked(true)
        let (browse, request, http) = try server(slow: [1: press1, 3: Locked(false)], posted: posted)
        defer { press1.value = false; http.stop() }
        let press = Task { await browse.record(request, airing: request.airings[0], before: nil, after: nil) }
        try await waitForReads(http, 1)
        let polled = await browse.readSchedulesNow()
        press1.value = false
        XCTAssertTrue(polled, "the poll answers first and is published")
        let made = await press.value
        XCTAssertFalse(made)
        XCTAssertFalse(posted.value, "nothing sent")
        XCTAssertEqual(browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertEqual(http.requests(path: "/api/recordings/scheduled").count, 3, "the press read once more")
    }

    /// maroge1990/PigTV#688: a press read overtaken twice is read again, and that answer decides. Fails on the old code,
    /// which gave up after the second ("couldn't check what's set to record") without asking again.
    func testAPressReadOvertakenTwiceIsReadAgain() async throws {
        for cancelling in [true, false] {
            let posted = Locked(false)
            // Both first press reads (1 and 3) are overtaken by polls (2 and 4); read 5 is the server's state now.
            let press1 = Locked(true), press3 = Locked(true)
            var slow = [1: press1, 3: press3]
            if cancelling { slow[5] = Locked(false) }
            let (browse, request, http) = try server(slow: slow, posted: posted)
            defer { press1.value = false; press3.value = false; http.stop() }
            let press = Task { await browse.record(request, airing: request.airings[0], before: nil, after: nil) }
            try await waitForReads(http, 1)
            let first = await browse.readSchedulesNow()
            press1.value = false
            try await waitForReads(http, 3)
            let second = await browse.readSchedulesNow()
            press3.value = false
            XCTAssertTrue(first && second)
            let made = await press.value
            XCTAssertEqual(made, !cancelling, "\(String(describing: browse.actionError))")
            XCTAssertEqual(posted.value, !cancelling, "only what the fifth read allows is sent")
            XCTAssertEqual(browse.actionError, cancelling ? PageWords.cancellingEarlierText : nil)
        }
    }
}
