import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SportCore

/// #620, the small points: the two lists of a load, a group's Watched, and how long Watch waits for a slow server.
@MainActor
final class RecordingsLoadTests: XCTestCase {
    nonisolated private static let schedule = #"{"id":5,"title":"News","channel_name":"ABC","program_start":4102444800000,"program_end":4102448400000,"status":"scheduled"}"#

    private func browse(_ http: LocalHTTPServer) throws -> BrowseModel {
        BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
    }

    /// Before, Scheduled was asked for only once the recordings had answered.
    func testScheduledDoesNotWaitForASlowRecordingsList() async throws {
        let http = try LocalHTTPServer { request in
            switch request.path {
            case "/api/recordings":
                var slow = LocalHTTPServer.Response.json(#"[{"id":7,"title":"Day","status":"completed"}]"#)
                slow.delay = 3
                return slow
            case "/api/recordings/scheduled": return .json("[\(Self.schedule)]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let browse = try browse(http)
        let load = Task { await browse.loadRecordings() }
        for _ in 0..<200 where browse.schedules.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(browse.schedules.map(\.id), [5], "on its page while the recordings are still on their way")
        XCTAssertTrue(browse.recordings.isEmpty)
        XCTAssertFalse(browse.recordingStore.loaded, "the load is not over")
        await load.value
        XCTAssertEqual(browse.recordings.map(\.id), [7])
        XCTAssertTrue(browse.recordingStore.loaded)
        XCTAssertNil(browse.recordingsError)
    }

    /// Before, a recordings list that failed left Scheduled as it was, never asked for.
    func testOneListFailingLeavesTheOther() async throws {
        let down = Locked("/api/recordings")
        let http = try LocalHTTPServer { request in
            if request.path == down.value { return .json(#"{"error":"down"}"#, status: 500) }
            switch request.path {
            case "/api/recordings": return .json(#"[{"id":7,"title":"Day","status":"completed"}]"#)
            case "/api/recordings/scheduled": return .json("[\(Self.schedule)]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let first = try browse(http)
        await first.loadRecordings()
        XCTAssertEqual(first.schedules.map(\.id), [5], "Scheduled has its list")
        XCTAssertNotNil(first.recordingsError, "and the failure is still said")
        XCTAssertEqual(first.scheduledState(isEmpty: false), .content, "Scheduled shows it, with no error of its own")
        XCTAssertEqual(first.recordingsState(isEmpty: true), .failed(PageWords.recordingsFailed), "Recorded says its own")
        XCTAssertFalse(first.recordingStore.loaded)
        down.value = "/api/recordings/scheduled"
        let second = try browse(http)
        await second.loadRecordings()
        XCTAssertEqual(second.recordings.map(\.id), [7])
        XCTAssertNotNil(second.recordingsError)
        XCTAssertEqual(second.scheduledState(isEmpty: true), .failed(PageWords.scheduledFailed))
        XCTAssertFalse(second.recordingStore.loaded)
    }

    /// A group's Watched: every part, one reload. The server refuses one part: it is put back and said, the others stay.
    func testAGroupsWatchedSendsEachPartAndReadsTheListsOnce() async throws {
        let watched = Locked<Set<Int>>([])
        let http = try LocalHTTPServer { request in
            let part = Int(request.path.split(separator: "/").dropLast().last ?? "")
            switch (request.method, request.path) {
            case ("GET", "/api/recordings"):
                let on = watched.value
                return .json("[" + [1, 2, 3].map {
                    #"{"id":\#($0),"title":"Day \#($0)","status":"completed","duration_sec":6000,"position_sec":0,"watched":\#(on.contains($0))}"#
                }.joined(separator: ",") + "]")
            case ("GET", "/api/recordings/scheduled"): return .json("[]")
            case ("GET", _) where request.path.hasSuffix("/position"): return .json(#"{"position_sec":0,"watched":false}"#)
            case ("PUT", _) where request.path.hasSuffix("/position"):
                guard let part, part != 2 else { return .json(#"{"error":"Internal error"}"#, status: 500) }
                watched.value.insert(part)
                return .json(#"{"success":true}"#)
            default: return .notFound
            }
        }
        defer { http.stop() }
        let browse = try browse(http)
        await browse.loadRecordings()
        let before = http.requests(path: "/api/recordings", method: "GET").count
        await browse.setWatched(browse.recordings, to: true)
        XCTAssertEqual(watched.value, [1, 3])
        XCTAssertEqual(browse.recordings.filter { $0.watched == true }.map(\.id).sorted(), [1, 3], "the refused one is put back")
        XCTAssertNotNil(browse.actionError, "and said, though another part was sent after it")
        XCTAssertEqual(http.requests(path: "/api/recordings", method: "GET").count, before + 1, "the lists are read once, not once a part")
    }

    /// Before, Watch waited 5 s for the position, and 8 s more for each save still on its way.
    func testWatchDoesNotWaitForASlowServer() async throws {
        let http = try LocalHTTPServer { request in
            var slow = LocalHTTPServer.Response.json(#"{"position_sec":3000,"watched":false}"#)
            slow.delay = 4
            return slow
        }
        defer { http.stop() }
        let browse = try browse(http)
        browse.recordingsData.watchBudget = .milliseconds(300)
        let row = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":7,"title":"T","status":"completed","duration_sec":6800,"position_sec":600,"watched":false}"#.utf8))
        browse.recordings = [row]
        let key = try XCTUnwrap(browse.client.localResumeKey(7))
        UserDefaults.standard.set(1200.0, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let pressed = Date()
        let start = await browse.watchStart(row)
        XCTAssertLessThan(Date().timeIntervalSince(pressed), 2.5)
        XCTAssertEqual(start, .ask(position: 600), "no answer: the row")
        // A player just closed at 20 min, and its save is still on its way: that is where it was left.
        let save = PositionSends.enqueue(key) { try? await Task.sleep(for: .seconds(3)) }
        let again = Date()
        let closed = await browse.watchStart(row)
        XCTAssertLessThan(Date().timeIntervalSince(again), 2.5)
        XCTAssertEqual(closed, .ask(position: 1200))
        await save.value
    }
}
