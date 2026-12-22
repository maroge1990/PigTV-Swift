import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

/// 1.5.0 Watched / Unwatched against a stub server (Codex round 1 and its validate pass).
private final class WatchedRoutes: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var positionStatus = 200
    nonisolated(unsafe) static var positionBody = #"{"position_sec":2400,"watched":false}"#
    nonisolated(unsafe) static var recordingsBody = #"[{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":600,"watched":false}]"#
    nonisolated(unsafe) static var puts: [Data] = []
    nonisolated(unsafe) static var gets = 0
    nonisolated(unsafe) static var refuseFlagOnly = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url?.path ?? ""
        let method = request.httpMethod ?? "GET"
        var status = 200
        var body = "{}"
        if path.hasSuffix("recordings/7/position") {
            if method == "PUT" {
                let sent = request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data()
                Self.puts.append(sent)
                body = #"{"success":true}"#
                if Self.refuseFlagOnly, !String(decoding: sent, as: UTF8.self).contains("position_sec") {
                    status = 400
                    body = #"{"error":"position_sec must be a number, 0 or more"}"#
                }
            } else {
                Self.gets += 1
                status = Self.positionStatus
                body = Self.positionBody
            }
        } else if path.hasSuffix("recordings/scheduled") {
            body = "[]"
        } else if path.hasSuffix("recordings") {
            body = Self.recordingsBody
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

@MainActor
final class WatchedToggleTests: XCTestCase {
    override func setUp() {
        super.setUp()
        WatchedRoutes.positionStatus = 200
        WatchedRoutes.positionBody = #"{"position_sec":2400,"watched":false}"#
        WatchedRoutes.recordingsBody = #"[{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":600,"watched":false}]"#
        WatchedRoutes.puts = []
        WatchedRoutes.gets = 0
        WatchedRoutes.refuseFlagOnly = false
    }

    private func makeBrowse(flag: Bool = false) throws -> BrowseModel {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WatchedRoutes.self]
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"1","apiVersion":1,"features":{"library":true,"recordingWatchedFlag":\#(flag)}}"#.utf8))
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info, accountID: 1)
        return BrowseModel(client: client, accountID: 1,
                           guideCacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("watched-\(UUID())"))
    }

    func testWatchedSendsThePositionTheServerHasNow() async throws {
        let browse = try makeBrowse()
        await browse.loadRecordings()
        let row = try XCTUnwrap(browse.recordings.first)
        await browse.toggleWatched(row)
        let put = try XCTUnwrap(WatchedRoutes.puts.last)
        let sent = try JSONDecoder().decode(RecordingWatchedBody.self, from: put)
        XCTAssertEqual(sent, RecordingWatchedBody(position_sec: 2400, watched: true),
                       "the server's newer position, not the row's 600")
        XCTAssertNil(browse.actionError)
    }

    func testAServerWithTheFlagGetsTheFlagAlone() async throws {
        WatchedRoutes.positionStatus = 500 // never read
        let browse = try makeBrowse(flag: true)
        await browse.loadRecordings()
        await browse.toggleWatched(try XCTUnwrap(browse.recordings.first))
        let put = try XCTUnwrap(WatchedRoutes.puts.last)
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: put) as? [String: Any])
        XCTAssertEqual(sent.keys.sorted(), ["watched"], "no position: the server keeps the newer one (server 1046)")
        XCTAssertEqual(sent["watched"] as? Bool, true)
        XCTAssertEqual(WatchedRoutes.gets, 0)
        XCTAssertNil(browse.actionError)
    }

    func testAServerRolledBackSinceSignInStillTakesThePress() async throws {
        WatchedRoutes.refuseFlagOnly = true
        let browse = try makeBrowse(flag: true)
        await browse.loadRecordings()
        await browse.toggleWatched(try XCTUnwrap(browse.recordings.first))
        let put = try XCTUnwrap(WatchedRoutes.puts.last)
        XCTAssertEqual(try JSONDecoder().decode(RecordingWatchedBody.self, from: put),
                       RecordingWatchedBody(position_sec: 2400, watched: true), "the older way, after the 400")
        XCTAssertNil(browse.actionError)
    }

    func testWatchedSendsNothingWhenThePositionCannotBeRead() async throws {
        WatchedRoutes.positionStatus = 500
        let browse = try makeBrowse()
        await browse.loadRecordings()
        let row = try XCTUnwrap(browse.recordings.first)
        await browse.toggleWatched(row)
        XCTAssertTrue(WatchedRoutes.puts.isEmpty, "never the row's older position (Codex validate of round 1, high)")
        XCTAssertNotNil(browse.actionError)
        XCTAssertEqual(browse.recordings.first?.watched, false, "the press is put back")
    }

    func testAButtonThatSaysWhatItSetsSetsThat() async throws {
        let browse = try makeBrowse()
        await browse.loadRecordings()
        await browse.toggleWatched(try XCTUnwrap(browse.recordings.first), to: false)
        let put = try XCTUnwrap(WatchedRoutes.puts.last)
        XCTAssertEqual(try JSONDecoder().decode(RecordingWatchedBody.self, from: put).watched, false,
                       "never the opposite of the row (Codex round 2, medium)")
    }

    func testWatchDecidesFromWhereTheServerIsNow() async throws {
        WatchedRoutes.recordingsBody = #"[{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":0,"watched":false}]"#
        let browse = try makeBrowse()
        await browse.loadRecordings()
        let row = try XCTUnwrap(browse.recordings.first)
        XCTAssertEqual(RecordingActions.start(row, progress: row.progress()), .fromStart, "the row alone: from the start")
        let start = await browse.watchStart(row)
        XCTAssertEqual(start, .ask(position: 2400), "a player closed since saved 40 min (Codex round 2, medium)")
        WatchedRoutes.positionStatus = 500
        let offline = await browse.watchStart(row)
        XCTAssertEqual(offline, .fromStart, "no answer: the row")
    }

    func testADeleteBegunIsCountedEvenOnceUndone() async throws {
        let browse = try makeBrowse()
        await browse.loadRecordings()
        let row = try XCTUnwrap(browse.recordings.first)
        XCTAssertEqual(browse.deletesBegun(for: row.id), 0)
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        browse.deleteWithUndo(row, presenter: presenter)
        presenter.undoPending()
        XCTAssertEqual(browse.deletesBegun(for: row.id), 1,
                       "a Watch press waiting meanwhile opens nothing (Codex validate of round 2, medium)")
    }

    /// 1.6.2 (item 27, Mark): Unwatched puts it back at 0 min: shown at once at the start, so Watch plays from the start
    /// with no Resume / Start again ask (it kept the old spot before).
    func testUnwatchedIsBackAtTheStartWithNoResumeAsk() throws {
        let row = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":2400,"watched":true}"#.utf8))
        let body = RecordingActions.toggleBody(row, progress: row.progress())
        XCTAssertEqual(body, RecordingWatchedBody(position_sec: 0, watched: false))
        let shown = RecordingActions.toggled(row, to: RecordingWatchedBody(position_sec: 2400, watched: false))
        XCTAssertEqual(shown.position_sec, 0, "back at the start whatever position the body carried")
        XCTAssertNil(shown.progress().fraction, "no progress left")
        XCTAssertEqual(RecordingActions.start(shown, progress: shown.progress()), .fromStart, "Watch asks nothing")
    }

    func testUnwatchedSendsTheStartOnEveryServerAndForgetsTheLocalPosition() async throws {
        WatchedRoutes.recordingsBody = #"[{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":2400,"watched":true}]"#
        for flag in [false, true] {
            WatchedRoutes.puts = []
            let browse = try makeBrowse(flag: flag)
            let key = try XCTUnwrap(browse.client.localResumeKey(7))
            UserDefaults.standard.set(2400.0, forKey: key)
            RecordingResume.setPending(2400, resumeKey: key)
            await browse.loadRecordings()
            await browse.toggleWatched(try XCTUnwrap(browse.recordings.first))
            let put = try XCTUnwrap(WatchedRoutes.puts.last)
            XCTAssertEqual(try JSONDecoder().decode(RecordingWatchedBody.self, from: put),
                           RecordingWatchedBody(position_sec: 0, watched: false), "flag \(flag): the start goes with the flag")
            XCTAssertNil(UserDefaults.standard.object(forKey: key), "flag \(flag): no local position to resume from")
            XCTAssertNil(RecordingResume.pending(key), "flag \(flag): no offline position waiting")
            XCTAssertNil(browse.actionError)
        }
    }

    func testANeverPlayedRecordingIsMarkedFromTheStart() async throws {
        WatchedRoutes.positionBody = #"{"position_sec":null,"watched":false}"#
        let browse = try makeBrowse()
        await browse.loadRecordings()
        await browse.toggleWatched(try XCTUnwrap(browse.recordings.first))
        let put = try XCTUnwrap(WatchedRoutes.puts.last)
        XCTAssertEqual(try JSONDecoder().decode(RecordingWatchedBody.self, from: put),
                       RecordingWatchedBody(position_sec: 0, watched: true))
    }
}
