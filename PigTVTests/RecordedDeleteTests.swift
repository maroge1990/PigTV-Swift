import XCTest
@testable import PigTV

/// 1.17.0 (Mocks 17-18): Select several's Delete N, and a group's Delete, go at once with one Undo ("N recordings
/// deleted"); Undo puts them all back without a call; the toast's end sends one DELETE each. Before 1.17.0 there was no
/// delete of several (`deleteSeveralWithUndo` did not exist).
@MainActor
final class RecordedDeleteTests: XCTestCase {
    private func server(_ log: Locked<[String]>) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"), ("DELETE", "/api/recordings/41"), ("DELETE", "/api/recordings/42"):
                return .json(#"{"success":true}"#)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"):
                return .json("[]")
            default:
                return .notFound
            }
        }
    }

    private lazy var defaults = UserDefaults(suiteName: "pigtv.recorded.\(UUID().uuidString)")!

    private func model(_ http: LocalHTTPServer) throws -> BrowseModel {
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        model.removalLog = PendingRemovalLog(defaults: defaults)
        return model
    }

    private func presenter() -> AppPresenter {
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        return presenter
    }

    private func recording(_ id: Int) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(id),"title":"Day \#(id)","status":"completed"}"#.utf8))
    }

    private func shownIDs(_ model: BrowseModel) -> [Int] {
        RecordingsHome.shelf(model.recordings, hidden: model.recordingStore.pendingRemovals).map(\.id).sorted()
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func testDeleteSeveralHidesThemAtOnceAndOneUndoPutsAllBack() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [40, 41, 42].map(recording)
        let presenter = presenter()
        model.deleteSeveralWithUndo([model.recordings[0], model.recordings[1]], presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "2 recordings deleted")
        XCTAssertEqual(shownIDs(model), [42], "both gone at once, no confirmation")
        presenter.undoPending()
        XCTAssertEqual(shownIDs(model), [40, 41, 42], "one Undo brings both back")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") }, "Undo sends nothing: \(log.value)")
    }

    func testTheToastsEndSendsOneDeleteEach() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [40, 41, 42].map(recording)
        let presenter = presenter()
        // The same recording twice (a tile and its part) is deleted once.
        model.deleteSeveralWithUndo([model.recordings[0], model.recordings[1], model.recordings[0]], presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "2 recordings deleted")
        presenter.commitPendingUndo()
        await waitUntil { model.recordingStore.pendingRemovals.isEmpty && !model.mutationBusy }
        XCTAssertEqual(log.value.filter { $0 == "DELETE /api/recordings/40" }.count, 1)
        XCTAssertEqual(log.value.filter { $0 == "DELETE /api/recordings/41" }.count, 1)
        XCTAssertFalse(log.value.contains("DELETE /api/recordings/42"))
    }

    func testOneRecordingGoesTheSingleDeletesWay() throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [40].map(recording)
        let presenter = presenter()
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Day 40 deleted with its file")
    }
}
