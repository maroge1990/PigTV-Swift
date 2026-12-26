import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SportCore

/// #618: Record pressed while another change is being saved (a booking, a delete, a rule) waits for it, then books. Before,
/// it was refused with "The recording could not be scheduled." and no reason, though nothing had been asked of the server.
@MainActor
final class RecordWhileSavingTests: XCTestCase {
    private let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000)

    /// The server's side: each booking is kept by its channel item; the first write is slow.
    nonisolated private final class DVR: @unchecked Sendable {
        let start: Int64
        let booked = Locked<[String]>([])
        let writeDelay = Locked<TimeInterval>(0.6)
        let refuses = Locked<String?>(nil) // the channel item whose booking fails
        init(start: Int64) { self.start = start }

        private func row(_ id: Int, _ item: String) -> String {
            #"{"id":\#(id),"title":"Show \#(item)","channel_name":"\#(item)","source_id":1,"channel_item_id":"\#(item)","program_start":\#(start),"program_end":\#(start + 3_600_000),"status":"scheduled"}"#
        }

        func answer(_ request: LocalHTTPServer.Request) -> LocalHTTPServer.Response {
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"):
                return .json("[" + booked.value.enumerated().map { row($0.offset + 1, $0.element) }.joined(separator: ",") + "]")
            case ("GET", "/api/recordings"):
                return .json("[]")
            case ("POST", "/api/recordings/schedule"):
                let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any]
                let item = body?["channelItemId"] as? String ?? ""
                var answer: LocalHTTPServer.Response
                if refuses.value == item {
                    answer = .json(#"{"error":"Internal error"}"#, status: 500)
                } else {
                    booked.value.append(item)
                    answer = .json(row(booked.value.count, item))
                }
                answer.delay = writeDelay.value
                return answer
            case ("POST", "/api/recordings/rules"):
                var answer = LocalHTTPServer.Response.json(#"{"id":3,"kind":"series","match":"News","enabled":true,"scheduled":0}"#)
                answer.delay = writeDelay.value
                return answer
            default:
                return .notFound
            }
        }
    }

    private func rig() throws -> (browse: BrowseModel, dvr: DVR, http: LocalHTTPServer) {
        let dvr = DVR(start: start)
        let http = try LocalHTTPServer { dvr.answer($0) }
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: UserDefaults(suiteName: "pigtv.recordbusy.\(UUID().uuidString)")!)
        return (browse, dvr, http)
    }

    private func record(_ browse: BrowseModel, _ item: String) throws -> Task<Bool, Never> {
        let channel = GuideChannel(rawID: item, sourceId: 1, name: item, logo: nil, category: nil, programmes: [])
        let programme = GuideProgramme(title: "Show \(item)", description: nil,
                                       startTime: Double(start), endTime: Double(start + 3_600_000))
        let request = browse.recordRequest(channel: channel, programme: programme)
        let airing = try XCTUnwrap(request.airings.first)
        return Task { await browse.record(request, airing: airing, before: nil, after: nil) }
    }

    private func writes(_ http: LocalHTTPServer) -> [String] { http.requests.filter { $0.method != "GET" }.map { "\($0.method) \($0.path)" } }
    private func untilSaving(_ browse: BrowseModel, _ http: LocalHTTPServer) async throws {
        for _ in 0..<1000 where !browse.mutationBusy || writes(http).isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(browse.mutationBusy, "the first change is being saved")
    }

    func testTwoRecordsAtOnceBothEndUpBooked() async throws {
        let (browse, dvr, http) = try rig()
        defer { http.stop() }
        let first = try record(browse, "one")
        try await untilSaving(browse, http)
        let second = try record(browse, "two")
        let made = (await first.value, await second.value)
        XCTAssertTrue(made.0)
        XCTAssertTrue(made.1, "\(String(describing: browse.actionError))")
        XCTAssertEqual(dvr.booked.value, ["one", "two"], "both, one after the other")
        XCTAssertNil(browse.actionError)
        XCTAssertFalse(browse.mutationBusy)
    }

    /// Both pressed in the same moment: both reads are out before either writes.
    func testTwoRecordsPressedTogetherBothEndUpBooked() async throws {
        let (browse, dvr, http) = try rig()
        defer { http.stop() }
        let tasks = [try record(browse, "one"), try record(browse, "two"), try record(browse, "three")]
        for task in tasks {
            let made = await task.value
            XCTAssertTrue(made, "\(String(describing: browse.actionError))")
        }
        XCTAssertEqual(Set(dvr.booked.value), ["one", "two", "three"])
        XCTAssertEqual(dvr.booked.value.count, 3, "each once")
    }

    /// The first one failing takes nothing from the second, whose own answer stands.
    func testARecordAfterAFailedOneIsStillBooked() async throws {
        let (browse, dvr, http) = try rig()
        defer { http.stop() }
        dvr.refuses.value = "one"
        let first = try record(browse, "one")
        try await untilSaving(browse, http)
        let second = try record(browse, "two")
        let made = (await first.value, await second.value)
        XCTAssertFalse(made.0)
        XCTAssertTrue(made.1, "\(String(describing: browse.actionError))")
        XCTAssertEqual(dvr.booked.value, ["two"])
        // maroge1990/PigTV#688: the second booking, pressed before the first failed, leaves what the first said. Fails on
        // the old code, which cleared it.
        XCTAssertEqual(browse.actionError, PageWords.scheduleUnconfirmed)
    }

    func testARecordWaitsForARuleAndARuleForARecord() async throws {
        let (browse, dvr, http) = try rig()
        defer { http.stop() }
        let rule = RuleBody(kind: "series", match: "News", sourceId: 1, channelId: "a", channelName: "A", newOnly: true)
        let first = Task { await browse.addRule(rule) }
        try await untilSaving(browse, http)
        let second = try record(browse, "one")
        let third = Task { await browse.addRule(rule) }
        let made = (await first.value, await second.value, await third.value)
        XCTAssertTrue(made.0)
        XCTAssertTrue(made.1, "\(String(describing: browse.actionError))")
        XCTAssertTrue(made.2, "\(String(describing: browse.actionError))")
        XCTAssertEqual(dvr.booked.value, ["one"])
        XCTAssertEqual(writes(http).count, 3)
    }

    /// Signed out while it waited: nothing is sent on the old session.
    func testARecordWaitingWhenTheSessionEndsSendsNothing() async throws {
        let (browse, dvr, http) = try rig()
        defer { http.stop() }
        let first = try record(browse, "one")
        try await untilSaving(browse, http)
        let second = try record(browse, "two")
        try await Task.sleep(for: .milliseconds(50))
        browse.retirePrivateCaches()
        _ = await first.value
        let made = await second.value
        XCTAssertFalse(made)
        XCTAssertEqual(writes(http).count, 1)
        XCTAssertFalse(dvr.booked.value.contains("two"))
    }
}
