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
            case ("DELETE", "/api/recordings/43"):
                return .json(#"{"error":"Share offline"}"#, status: 500)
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

    /// Codex fix checks (medium): a delete still on its way at Sign out, left with no answer, stays in the removal log
    /// and the session signed in next is told to send it (before, it was dropped with its retired model).
    func testADeleteLeftWithNoAnswerAtSignOutIsKeptForTheNextSession() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        let model = try model(http)
        model.recordings = try [40, 41].map(recording)
        let presenter = presenter()
        let told = Locked(0)
        let markedWhenTold = Locked(false)
        BrowseModel.keptForReplay = {
            told.value += 1
            if !model.removalLog.inFlight.isEmpty, told.value == 2 { markedWhenTold.value = true }
        }
        defer { BrowseModel.keptForReplay = nil }
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
        http.stop() // no answer
        model.markSigningOut()
        presenter.commitPendingUndo()
        await waitUntil { model.removalLog.inFlight.isEmpty && told.value >= 2 }
        let scope = try XCTUnwrap(model.removalScope)
        XCTAssertEqual(Set(model.removalLog.pending(scope: scope).map(\.id)), [40, 41], "both kept for the next sign-in")
        XCTAssertGreaterThanOrEqual(told.value, 2, "the next session is told once each flight ends")
        XCTAssertFalse(markedWhenTold.value, "told after the flights' markers are cleared, so a replay does not skip them")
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

    /// Codex R1 (medium): one refused and one deleted, in either order: the page says which was not deleted, and it is
    /// back in the library.
    func testABatchWithOneRefusalSaysWhichWhateverTheOrder() async throws {
        for order in [[43, 40], [40, 43]] {
            let log = Locked<[String]>([])
            let http = try server(log)
            defer { http.stop() }
            let model = try model(http)
            model.recordings = try order.map(recording)
            let presenter = presenter()
            model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
            presenter.commitPendingUndo()
            await waitUntil { model.actionError?.contains("not deleted") == true }
            XCTAssertEqual(model.actionError, "1 of 2 recordings not deleted: Day 43. They are back in the library.", "order \(order)")
            XCTAssertTrue(shownIDs(model).contains(43), "the refused one is back")
        }
    }

    /// Codex R1 (high): a recording in progress is left out of a delete of several unless its Stop and delete was answered.
    func testARecordingInProgressIsLeftOutUnlessConfirmed() throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        let live = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":42,"title":"Live","status":"recording"}"#.utf8))
        model.recordings = try [40, 41].map(recording) + [live]
        let presenter = presenter()
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "2 recordings deleted")
        XCTAssertEqual(shownIDs(model), [42], "the capture stays")
        presenter.undoPending()
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter, confirmedLive: true)
        XCTAssertEqual(presenter.pendingUndo?.message, "3 recordings deleted")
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
