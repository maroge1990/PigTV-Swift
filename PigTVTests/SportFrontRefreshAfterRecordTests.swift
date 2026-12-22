import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore

/// 1.4.2 (TestFlight 1.4.1 item 14): after a game was set to record from the Sport banner, the banner showed no record
/// mark until Sport was left and opened again: the front's answer (where the mark comes from) was reloaded only on
/// appearing and on its 60 s timer, and nothing asked it to reload after a schedule or rule changed.
private final class RecordChangeRoutes: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var asked: [String] = []
    /// Codex round 1: the next front request is held (no answer) until `release()`.
    nonisolated(unsafe) static var holdNextFront = false
    nonisolated(unsafe) static var held: RecordChangeRoutes?
    static func release() { let one = held; held = nil; one?.answer() }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url?.path ?? ""
        Self.asked.append("\(request.httpMethod ?? "GET") \(path)")
        if path.hasSuffix("sports/front"), Self.holdNextFront {
            Self.holdNextFront = false
            Self.held = self
            return
        }
        answer()
    }
    func answer() {
        let path = request.url?.path ?? ""
        let body: Data
        if path.hasSuffix("sports/front") { body = (try? Fixture.data("sport-front-0381.json")) ?? Data("{}".utf8) }
        else if path.hasSuffix("recordings/rules") { body = Data(#"{"id":7,"kind":"game","match":"Chicago Bulls v Utah Jazz"}"#.utf8) }
        else if path.hasSuffix("recordings/scheduled") { body = Data("[]".utf8) }
        else { body = Data("{}".utf8) }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
final class SportFrontRefreshAfterRecordTests: XCTestCase {
    func testWhatCountsAsAChange() {
        XCTAssertTrue(APIClient.changesRecordings(method: "POST", path: "recordings/schedule"))
        XCTAssertTrue(APIClient.changesRecordings(method: "PUT", path: "recordings/scheduled/12"))
        XCTAssertTrue(APIClient.changesRecordings(method: "DELETE", path: "recordings/scheduled/12"))
        XCTAssertTrue(APIClient.changesRecordings(method: "POST", path: "recordings/scheduled/12/move"))
        XCTAssertTrue(APIClient.changesRecordings(method: "POST", path: "recordings/rules"))
        XCTAssertTrue(APIClient.changesRecordings(method: "PUT", path: "recordings/rules/3"))
        XCTAssertTrue(APIClient.changesRecordings(method: "DELETE", path: "recordings/rules/3"))
        XCTAssertFalse(APIClient.changesRecordings(method: "GET", path: "recordings/scheduled"))
        XCTAssertFalse(APIClient.changesRecordings(method: "GET", path: "recordings/rules"))
        XCTAssertFalse(APIClient.changesRecordings(method: "DELETE", path: "recordings/31"), "a recording deleted is not a schedule")
        XCTAssertFalse(APIClient.changesRecordings(method: "POST", path: "playback/resolve"))
    }

    /// A game rule made (record when it's listed) and a schedule made: the Sport front reloads at once; a read does not.
    func testASuccessfulScheduleOrRuleReloadsTheSportFront() async throws {
        RecordChangeRoutes.asked = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordChangeRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration))
        let browse = BrowseModel(client: client)
        await browse.sportFront.load()
        XCTAssertNotNil(browse.sportFront.front)
        func fronts() -> Int { RecordChangeRoutes.asked.filter { $0.hasSuffix("sports/front") }.count }
        XCTAssertEqual(fronts(), 1)

        _ = try await client.response("recordings/scheduled")
        XCTAssertEqual(browse.sportFront.changeReloads, 0, "a read changes nothing")

        _ = try await client.response("recordings/rules", method: "POST", body: RuleBody(kind: "game", match: "x", gameId: "espn:basketball/nba:1"))
        XCTAssertEqual(browse.sportFront.changeReloads, 1, "the rule made asks the front to reload")
        for _ in 0..<750 where fronts() < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(fronts(), 2, "the front was asked again at once, not on its 60 s timer")

        _ = try await client.response("recordings/schedule", method: "POST", body: RuleEnabledBody(enabled: true))
        XCTAssertEqual(browse.sportFront.changeReloads, 2)
        for _ in 0..<750 where fronts() < 3 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(fronts(), 3)
    }

    /// Codex round 1 (medium): a change made while the page's first load is in flight (that load may have read the state
    /// before it) is followed by a fresh load once it lands, not left to the 60 s timer.
    func testAChangeDuringTheFirstLoadReloadsAfterIt() async throws {
        RecordChangeRoutes.asked = []
        RecordChangeRoutes.holdNextFront = true
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordChangeRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration))
        let browse = BrowseModel(client: client)
        func fronts() -> Int { RecordChangeRoutes.asked.filter { $0.hasSuffix("sports/front") }.count }
        let first = Task { await browse.sportFront.load() }
        for _ in 0..<1000 where RecordChangeRoutes.held == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(RecordChangeRoutes.held, "the first load is in flight")
        XCTAssertNil(browse.sportFront.front)

        _ = try await client.response("recordings/rules", method: "POST", body: RuleBody(kind: "game", match: "x", gameId: "espn:basketball/nba:1"))
        XCTAssertEqual(browse.sportFront.changeReloads, 1, "the change counts while the first load is in flight")
        RecordChangeRoutes.release()
        await first.value
        for _ in 0..<750 where fronts() < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(fronts(), 2, "a fresh load after the one that began before the change")
    }

    /// A page never loaded this session is not loaded by a change (it loads when it opens).
    func testAFrontNeverLoadedIsLeftAlone() async throws {
        RecordChangeRoutes.asked = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordChangeRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration))
        let browse = BrowseModel(client: client)
        _ = try await client.response("recordings/rules", method: "DELETE")
        XCTAssertEqual(browse.sportFront.changeReloads, 0)
        XCTAssertFalse(RecordChangeRoutes.asked.contains { $0.hasSuffix("sports/front") })
    }
}
