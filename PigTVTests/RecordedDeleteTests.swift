import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SettingsUI
@testable import SportCore

/// 1.17.0 (Mocks 17-18): Select several's Delete N, and a group's Delete, go at once with one Undo ("N recordings
/// deleted"); Undo puts them all back without a call; the toast's end sends one DELETE each. Before 1.17.0 there was no
/// delete of several (`deleteSeveralWithUndo` did not exist).
@MainActor
final class RecordedDeleteTests: XCTestCase {
    /// `listed`: what GET /api/recordings answers after a delete (the server's library: a refused one is still in it).
    private func server(_ log: Locked<[String]>, listed: String = "[]") throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"), ("DELETE", "/api/recordings/41"), ("DELETE", "/api/recordings/42"):
                return .json(#"{"success":true}"#)
            case ("DELETE", "/api/recordings/43"):
                return .json(#"{"error":"Share offline"}"#, status: 500)
            case ("GET", "/api/recordings"):
                return .json(listed)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings/rules"):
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
        // Mac gate (1.18.1): "no answer" is a request that is lost on its way (a stopped local server could leave it
        // waiting on the simulator, so nothing ended within the test's wait).
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NoAnswerProtocol.self]
        let model = BrowseModel(client: APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                                                  session: URLSession(configuration: configuration), accountID: 1), accountID: 1)
        model.removalLog = PendingRemovalLog(defaults: defaults)
        model.recordings = try [40, 41].map(recording)
        let presenter = presenter()
        let told = Locked(0)
        let markedWhenTold = Locked(false)
        BrowseModel.keptForReplay = {
            told.value += 1
            // Each tell follows its own flight's marker: by the nth, at most 2 - n are still in flight.
            if model.removalLog.inFlight.count > 2 - told.value { markedWhenTold.value = true }
        }
        defer { BrowseModel.keptForReplay = nil }
        model.publishesTopShelf = false
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
        NoAnswerProtocol.lost.value = []
        // As AppModel.logout(): commit, mark, then retire the session's model, in one main-actor turn (Codex check of 659,
        // medium): each delete's lost answer reaches the retired model, which starts no reads and keeps it logged.
        presenter.commitPendingUndo()
        model.markSigningOut()
        model.retirePrivateCaches()
        await waitUntil { model.removalLog.inFlight.isEmpty && told.value >= 2 }
        XCTAssertEqual(Set(NoAnswerProtocol.lost.value.filter { $0.hasPrefix("DELETE") }), ["DELETE /api/recordings/40", "DELETE /api/recordings/41"],
                       "both deletes were sent and lost on the way")
        let scope = try XCTUnwrap(model.removalScope)
        XCTAssertEqual(Set(model.removalLog.pending(scope: scope).map(\.id)), [40, 41], "both kept for the next sign-in")
        XCTAssertGreaterThanOrEqual(told.value, 2, "the next session is told once each flight ends (in flight: \(model.removalLog.inFlight), error: \(model.actionError ?? "none"), pending: \(model.recordingStore.pendingRemovals))")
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
            // Mac gate (1.18.1): the library read after 40's delete still has 43, as the server keeps it.
            let http = try server(log, listed: #"[{"id":43,"title":"Day 43","status":"completed"}]"#)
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
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter, confirmedLive: [42])
        XCTAssertEqual(presenter.pendingUndo?.message, "3 recordings deleted")
    }

    private func row(_ status: String) -> String { #"{"id":40,"title":"Final","status":"\#(status)"}"# }
    private func finalGame(_ status: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(row(status).utf8))
    }

    /// Codex on the look fixes (high): a failed recording's Delete never takes one that has started again, at the press or
    /// while its Undo is open.
    func testAFailedRecordingThatRecordsAgainIsKept() async throws {
        let log = Locked<[String]>([])
        let http = try server(log, listed: "[\(row("recording"))]")
        defer { http.stop() }
        let model = try model(http)
        let failed = try finalGame("failed")
        model.recordings = [failed]
        let presenter = presenter()
        model.recordingsData.deleteFailedWithUndo(failed, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Final deleted")
        model.recordings = [try finalGame("recording")]
        presenter.commitPendingUndo()
        XCTAssertEqual(shownIDs(model), [40], "it records again: kept, and back on the page")
        XCTAssertEqual(model.actionError, RecordingsData.noLongerFailed)
        model.recordingsData.deleteFailedWithUndo(failed, presenter: presenter)
        XCTAssertNil(presenter.pendingUndo, "an old card's Delete")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") }, "\(log.value)")
    }

    /// Codex fix check (high): the page still says failed, but the server records it again by the time the delete is sent
    /// (it waited for another change, or was logged and is sent at the next launch): kept. Still failed: deleted.
    func testTheServerIsAskedJustBeforeAFailedRecordingIsDeleted() async throws {
        for (listed, sent) in [("recording", 0), ("failed", 1)] {
            for replayed in [false, true] {
                let log = Locked<[String]>([])
                let http = try server(log, listed: "[\(row(listed))]")
                defer { http.stop() }
                let model = try model(http)
                model.recordings = [try finalGame("failed")]
                if replayed {
                    let scope = CacheScope(address: model.client.address, accountID: 1).digest
                    model.removalLog.add(PendingRemoval(kind: .recording, id: 40, scope: scope, onlyFailed: true))
                    model.replayPendingRemovals()
                } else {
                    let presenter = presenter()
                    model.mutationBusy = true
                    model.recordingsData.deleteFailedWithUndo(model.recordings[0], presenter: presenter)
                    presenter.commitPendingUndo()
                    try await Task.sleep(for: .milliseconds(200))
                    XCTAssertFalse(model.removalLog.all().isEmpty, "it waits for the other change")
                    XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") })
                    model.mutationBusy = false
                }
                await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy }
                XCTAssertEqual(log.value.filter { $0 == "DELETE /api/recordings/40" }.count, sent, "\(listed), replayed \(replayed)")
                XCTAssertTrue(model.removalLog.all().isEmpty, "decided: nothing runs later")
                let kept = replayed ? "Final has started recording again, so it was kept." : RecordingsData.noLongerFailed
                XCTAssertEqual(model.actionError, sent == 0 ? kept : nil)
            }
        }
    }

    func testAMissedScheduleThatRecordsAfterAllIsKept() async throws {
        @Sendable func schedule(_ status: String) -> String {
            #"{"id":7,"title":"Final","channel_name":"ABC TV","program_start":1000,"program_end":2000,"status":"\#(status)"}"#
        }
        let log = Locked<[String]>([])
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            return .json(request.path == "/api/recordings/scheduled" ? "[\(schedule("recording"))]" : "[]")
        }
        defer { http.stop() }
        let model = try model(http)
        let missed = try JSONDecoder().decode(ScheduledRecording.self, from: Data(schedule("missed").utf8))
        model.schedules = [missed]
        let presenter = presenter()
        model.deleteScheduleWithUndo(missed, presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy }
        XCTAssertEqual(model.actionError, RecordingsData.noLongerFailed)
        // Logged by an earlier version, with no mark: asked too.
        let scope = CacheScope(address: model.client.address, accountID: 1).digest
        model.removalLog.add(PendingRemoval(kind: .deleteSchedule, id: 7, scope: scope))
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy }
        XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") }, "\(log.value)")
    }

    /// Codex on the iPhone's Recordings (high): a finished recording deleted alone, which records again before its Undo ends,
    /// is kept (nobody was asked to stop it); one deleted while it was recording had its question.
    func testOneThatRecordsAgainBeforeItsUndoEndsIsKept() async throws {
        let live = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":40,"title":"Day 40","status":"recording"}"#.utf8))
        for asked in [false, true] {
            let log = Locked<[String]>([])
            let http = try server(log)
            defer { http.stop() }
            let model = try model(http)
            model.recordings = try [asked ? live : recording(40)]
            let presenter = presenter()
            model.deleteWithUndo(model.recordings[0], presenter: presenter)
            model.recordings = [live]
            presenter.commitPendingUndo()
            await waitUntil { model.recordingStore.pendingRemovals.isEmpty && !model.mutationBusy }
            XCTAssertEqual(log.value.contains("DELETE /api/recordings/40"), asked, "asked \(asked)")
            if !asked {
                XCTAssertEqual(shownIDs(model), [40], "it is back")
                XCTAssertEqual(model.actionError, RecordingsData.noLongerFailed, "and says why")
            }
        }
    }

    /// Fails before the review's second round: an answer about one part covered every other part of the group.
    func testAnAnswerAboutOnePartNeverStopsAnother() async throws {
        let live = try [40, 41].map { try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#($0),"title":"Day","status":"recording"}"#.utf8)) }
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [live[0], recording(41), recording(42)]
        let presenter = presenter()
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter, confirmedLive: [40])
        model.recordings = try live + [recording(42)] // 41 records again while the Undo is open
        presenter.commitPendingUndo()
        await waitUntil { log.value.contains("DELETE /api/recordings/42") && model.recordingStore.pendingRemovals.isEmpty }
        XCTAssertTrue(log.value.contains("DELETE /api/recordings/40"), "the one that was asked about")
        XCTAssertFalse(log.value.contains("DELETE /api/recordings/41"))
        await waitUntil { model.actionError != nil }
        XCTAssertEqual(model.actionError, "1 of 3 kept, recording again: Day 41.", "the one kept is named")
    }

    /// Fails before the review's second round: the check was made as the Undo ended, not once its turn came to be sent.
    /// The server decides: this device's list still says finished (Codex on the joined change, high).
    func testOneThatRecordsAgainWhileItsDeleteWaitsIsKept() async throws {
        let log = Locked<[String]>([])
        let http = try server(log, listed: #"[{"id":40,"title":"Day 40","status":"recording"}]"#)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [recording(40)]
        let presenter = presenter()
        model.mutationBusy = true // something else is being saved
        model.deleteWithUndo(model.recordings[0], presenter: presenter)
        presenter.commitPendingUndo()
        model.mutationBusy = false
        await waitUntil { model.recordingStore.pendingRemovals.isEmpty && !model.mutationBusy }
        XCTAssertFalse(log.value.contains("DELETE /api/recordings/40"))
        XCTAssertEqual(shownIDs(model), [40], "it is back")
        XCTAssertEqual(model.actionError, RecordingsData.noLongerFailed, "and says why")
    }

    /// Codex on the joined change (medium): this device's list still says it is recording, but it has finished on the server:
    /// a delete left over from last time is made, not dropped.
    func testALeftOverDeleteOfOneThatHasFinishedIsMade() async throws {
        let log = Locked<[String]>([])
        let http = try server(log, listed: #"[{"id":40,"title":"Day 40","status":"completed"}]"#)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = [try JSONDecoder().decode(Recording.self, from: Data(#"{"id":40,"title":"Day 40","status":"recording"}"#.utf8))]
        model.removalLog.add(PendingRemoval(kind: .recording, id: 40, scope: try XCTUnwrap(model.removalScope)))
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy }
        XCTAssertTrue(log.value.contains("DELETE /api/recordings/40"), "\(log.value)")
        XCTAssertNil(model.actionError)
    }

    /// Codex's check of the fixes (medium): the next delete's success wiped the reason one was kept.
    func testLeftOverDeletesStillSayWhichOneWasKept() async throws {
        let log = Locked<[String]>([])
        let http = try server(log, listed: #"[{"id":40,"title":"Day 40","status":"recording"},{"id":41,"title":"Day 41","status":"completed"}]"#)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [40, 41].map(recording)
        let scope = try XCTUnwrap(model.removalScope)
        for id in [40, 41] { model.removalLog.add(PendingRemoval(kind: .recording, id: id, scope: scope)) }
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty && model.removalLog.inFlight.isEmpty && !model.mutationBusy }
        XCTAssertEqual(log.value.filter { $0.hasPrefix("DELETE") }, ["DELETE /api/recordings/41"])
        XCTAssertEqual(model.actionError, "Day 40 has started recording again, so it was kept.")
    }

    /// #579: before the library and the schedules have loaded, the title is the one the server just gave. Before: "That
    /// recording has started again, so it was kept."
    func testALeftOverDeleteThatWasKeptIsNamedBeforeTheLibraryHasLoaded() async throws {
        let schedule = #"{"id":7,"title":"Cup final","channel_name":"ABC TV","program_start":1000,"program_end":2000,"status":"recording"}"#
        for (kind, id, title) in [(PendingRemoval.Kind.recording, 40, "Day 40"), (.deleteSchedule, 7, "Cup final")] {
            let http = try LocalHTTPServer { request in
                switch request.path {
                case "/api/recordings": .json(#"[{"id":40,"title":"Day 40","status":"recording"}]"#)
                case "/api/recordings/scheduled": .json("[\(schedule)]")
                default: .json("[]")
                }
            }
            defer { http.stop() }
            let model = try model(http)
            model.removalLog.add(PendingRemoval(kind: kind, id: id, scope: try XCTUnwrap(model.removalScope)))
            model.replayPendingRemovals()
            await waitUntil { model.actionError != nil && !model.mutationBusy }
            XCTAssertEqual(model.actionError, "\(title) has started recording again, so it was kept.")
            XCTAssertFalse(http.requests.contains { $0.method == "DELETE" })
        }
    }

    /// #579: a newer delete that failed while the left-over ones were still being sent. Before: the left-over one's words
    /// took its place.
    func testALeftOverDeletesWordsNeverReplaceANewerDeletes() async throws {
        let held = Locked(true)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings"):
                var answer = LocalHTTPServer.Response.json(#"[{"id":40,"title":"Day 40","status":"recording"},{"id":43,"title":"Day 43","status":"completed"}]"#)
                answer.held = held
                return answer
            default: return .json("[]")
            }
        }
        defer { held.value = false; http.stop() }
        let model = try model(http)
        model.recordings = try [40, 43].map(recording)
        model.removalLog.add(PendingRemoval(kind: .recording, id: 40, scope: try XCTUnwrap(model.removalScope)))
        model.replayPendingRemovals()
        await waitUntil { !http.requests(path: "/api/recordings").isEmpty }
        model.actionError = "Day 43 couldn’t be removed." // what a newer delete says, while the first is still asked about
        held.value = false
        await waitUntil { model.removalLog.all().isEmpty && model.removalLog.inFlight.isEmpty && !model.mutationBusy }
        XCTAssertEqual(model.actionError, "Day 43 couldn’t be removed. Day 40 has started recording again, so it was kept.")

        // A newer change that worked, and said something.
        held.value = true
        model.actionError = nil
        let asked = http.requests(path: "/api/recordings").count
        model.removalLog.add(PendingRemoval(kind: .recording, id: 40, scope: try XCTUnwrap(model.removalScope)))
        model.replayPendingRemovals()
        await waitUntil { http.requests(path: "/api/recordings").count > asked }
        model.actionMessage = "It clashes with News."
        held.value = false
        await waitUntil { model.removalLog.all().isEmpty && model.removalLog.inFlight.isEmpty && !model.mutationBusy }
        XCTAssertEqual(model.actionError, "It clashes with News. Day 40 has started recording again, so it was kept.")
    }

    /// #579: a server that takes the question and never answers holds up Record and Delete once, for the short wait, not
    /// 35 s for each left-over delete.
    func testAServerThatHangsHoldsUpLeftOverDeletesOnlyOnce() async throws {
        let held = Locked(true)
        let http = try LocalHTTPServer { request in
            var answer = LocalHTTPServer.Response.json("[]")
            answer.held = held
            return answer
        }
        defer { held.value = false; http.stop() }
        let model = try model(http)
        XCTAssertEqual(model.recordingsData.replayAskTimeout, 8)
        model.recordingsData.replayAskTimeout = 1
        let scope = try XCTUnwrap(model.removalScope)
        for id in [40, 41, 42] { model.removalLog.add(PendingRemoval(kind: .recording, id: id, scope: scope)) }
        let began = Date()
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy } // at most 5 s
        XCTAssertTrue(model.removalLog.all().isEmpty, "all answered")
        XCTAssertLessThan(Date().timeIntervalSince(began), 4.5)
        XCTAssertEqual(http.requests(path: "/api/recordings", method: "GET").count, 1, "the others are not asked about")
        XCTAssertFalse(http.requests.contains { $0.method == "DELETE" }, "nothing is deleted unasked")
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty, "they are back")
        XCTAssertNotNil(model.actionError, "and it says so")
    }

    /// Codex's check of the fixes (medium): the library could not be read (404 or 503) before a delete: none is sent and it is
    /// not counted as gone; while Sign out ends the session it stays logged for the next one.
    func testADeleteWhoseCheckFailsIsNotCountedAsDone() async throws {
        for status in [404, 503] {
            for leaving in [false, true] {
                let log = Locked<[String]>([])
                let http = try LocalHTTPServer { request in
                    log.value.append("\(request.method) \(request.path)")
                    return .json(#"{"error":"Not now"}"#, status: status)
                }
                defer { http.stop() }
                let model = try model(http)
                model.recordings = try [recording(40)]
                let presenter = presenter()
                model.deleteWithUndo(model.recordings[0], presenter: presenter)
                presenter.commitPendingUndo()
                if leaving { model.markSigningOut() }
                await waitUntil { model.removalLog.inFlight.isEmpty && model.recordingStore.pendingRemovals.isEmpty }
                XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") }, "\(status)")
                XCTAssertEqual(shownIDs(model), [40], "it is back (\(status))")
                XCTAssertNotNil(model.actionError)
                XCTAssertTrue(model.recordingStore.uncertainRemovals.isEmpty, "nothing was sent: nothing to settle")
                XCTAssertEqual(model.removalLog.all().map(\.id), leaving ? [40] : [], "\(status), signing out \(leaving)")
                if let scope = model.removalScope { model.removalLog.remove(scope: scope, key: PendingRemoval.key(.recording, 40)) }
            }
        }
    }

    /// Codex on the joined change (medium): Sign out that fails leaves the session as it was: a delete with no answer is not
    /// kept for a next session (this one would send it again and again).
    func testAFailedSignOutKeepsNothingForLater() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NoAnswerProtocol.self]
        let model = BrowseModel(client: APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                                                  session: URLSession(configuration: configuration), accountID: 1), accountID: 1)
        model.removalLog = PendingRemovalLog(defaults: defaults)
        let told = Locked(0)
        BrowseModel.keptForReplay = { told.value += 1 }
        defer { BrowseModel.keptForReplay = nil; model.retirePrivateCaches() }
        model.markSigningOut()
        model.markSigningOut(false)
        model.removalLog.add(PendingRemoval(kind: .recording, id: 40, scope: try XCTUnwrap(model.removalScope)))
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty }
        XCTAssertTrue(model.removalLog.all().isEmpty)
        XCTAssertEqual(told.value, 0)
    }

    /// #620: the delete was made but its answer was lost. Before, the row came back with "That couldn't be removed" until the
    /// next list; now the recordings are asked first.
    func testADeleteMadeWhoseAnswerWasLostNeverComesBack() async throws {
        let deleted = Locked(false)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"):
                deleted.value = true
                var lost = LocalHTTPServer.Response.json("")
                lost.drop = true
                return lost
            case ("GET", "/api/recordings"):
                return .json(deleted.value ? "[]" : #"[{"id":40,"title":"Day 40","status":"completed"}]"#)
            default: return .json("[]")
            }
        }
        defer { http.stop() }
        let model = try model(http)
        defer { model.retirePrivateCaches() }
        model.recordings = try [recording(40)]
        let presenter = presenter()
        model.deleteWithUndo(model.recordings[0], presenter: presenter)
        presenter.commitPendingUndo()
        var cameBack = false
        for _ in 0..<500 where !model.removalLog.all().isEmpty || !model.recordingStore.pendingRemovals.isEmpty {
            if !shownIDs(model).isEmpty { cameBack = true }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(deleted.value)
        XCTAssertFalse(cameBack, "never back on the page")
        XCTAssertEqual(shownIDs(model), [])
        XCTAssertNil(model.actionError, "it was deleted: nothing went wrong")
        XCTAssertNil(model.actionMessage, "#682: a plain success says nothing")
        XCTAssertTrue(model.recordingStore.uncertainRemovals.isEmpty)
    }

    /// The server is still removing it (its files are large) when the request gives up: the first lists still have it. It
    /// goes from the page, with its failure, as soon as a list no longer has it, with nothing asked of the viewer.
    func testASlowDeleteWhoseAnswerWasLostGoesOnceTheServerIsDone() async throws {
        let sent = Locked<Date?>(nil)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"):
                sent.value = Date()
                var lost = LocalHTTPServer.Response.json("")
                lost.drop = true
                return lost
            case ("GET", "/api/recordings"):
                let done = sent.value.map { Date().timeIntervalSince($0) > 1.2 } ?? false
                return .json(done ? "[]" : #"[{"id":40,"title":"Day 40","status":"completed"}]"#)
            default: return .json("[]")
            }
        }
        defer { http.stop() }
        let model = try model(http)
        defer { model.retirePrivateCaches() }
        model.recordingsData.reconcileRetry = .seconds(1)
        model.recordings = try [recording(40)]
        let presenter = presenter()
        model.deleteWithUndo(model.recordings[0], presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.recordings.isEmpty }
        XCTAssertEqual(shownIDs(model), [], "gone without a refresh")
        await waitUntil { model.recordingStore.uncertainRemovals.isEmpty }
        XCTAssertTrue(model.recordingStore.uncertainRemovals.isEmpty)
        XCTAssertNil(model.actionError, "its failure is no longer said")
        XCTAssertNil(model.actionMessage, "#682: a plain success says nothing")
    }

    /// #620: the delete never reached the server: the row is back with the reason, and the recordings (never the scheduled
    /// list, which knows nothing of it and is down here) settle it, so it can be deleted again.
    func testADeleteNotMadeIsSettledByTheRecordings() async throws {
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"): var lost = LocalHTTPServer.Response.json(""); lost.drop = true; return lost
            case ("GET", "/api/recordings"): return .json(#"[{"id":40,"title":"Day 40","status":"completed"}]"#)
            case ("GET", "/api/recordings/scheduled"): return .json(#"{"error":"down"}"#, status: 500)
            default: return .notFound
            }
        }
        defer { http.stop() }
        let model = try model(http)
        defer { model.retirePrivateCaches() }
        model.recordingsData.reconcileRetry = .milliseconds(50)
        model.recordings = try [recording(40)]
        let presenter = presenter()
        model.deleteWithUndo(model.recordings[0], presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.actionError != nil }
        XCTAssertEqual(model.actionError, PageWords.removeFailed)
        XCTAssertEqual(shownIDs(model), [40], "it is back")
        await waitUntil { model.recordingStore.uncertainRemovals.isEmpty }
        XCTAssertTrue(model.recordingStore.uncertainRemovals.isEmpty, "settled: it can be deleted again")
        XCTAssertEqual(shownIDs(model), [40])
    }

    func testOneRecordingGoesTheSingleDeletesWay() throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [40].map(recording)
        let presenter = presenter()
        model.deleteSeveralWithUndo(model.recordings, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Day 40 deleted")
    }

    /// #572: a delete nobody was asked to stop a recording with says so; one that was asked about does not.
    func testADeleteSaysUnlessRecordingUnlessAStopWasAsked() async throws {
        for (status, query) in [("completed", Optional("unlessRecording=true")), ("recording", nil)] {
            let log = Locked<[String]>([])
            let http = try server(log, listed: "[]")
            defer { http.stop() }
            let model = try model(http)
            model.recordings = [try JSONDecoder().decode(Recording.self, from: Data(#"{"id":40,"title":"Day 40","status":"\#(status)"}"#.utf8))]
            let presenter = presenter()
            model.deleteWithUndo(model.recordings[0], presenter: presenter)
            presenter.commitPendingUndo()
            await waitUntil { http.requests.contains { $0.method == "DELETE" } }
            XCTAssertEqual(http.requests.first { $0.method == "DELETE" }?.query, query, status)
        }
    }

    /// #572: the server keeps one that started recording after the list was read: it is back, shown recording, and the
    /// page says why. Fails on the old code, which sends no condition and says the delete failed.
    func testARecordingTheServerKeepsIsBackAndSaysWhy() async throws {
        let deleted = Locked(false)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/40"):
                deleted.value = true
                return .json(#"{"error":"That recording is being recorded now.","code":"recording"}"#, status: 409)
            case ("GET", "/api/recordings"):
                return .json(#"[{"id":40,"title":"Day 40","status":"\#(deleted.value ? "recording" : "completed")"}]"#)
            default:
                return .json("[]")
            }
        }
        defer { http.stop() }
        let model = try model(http)
        model.recordings = try [recording(40)]
        let presenter = presenter()
        model.deleteWithUndo(model.recordings[0], presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.recordings.first?.status == "recording" && !model.mutationBusy }
        XCTAssertEqual(shownIDs(model), [40], "it is back")
        XCTAssertEqual(model.recordings.first?.status, "recording", "as it is now")
        XCTAssertEqual(model.actionError, RecordingsData.noLongerFailed)
        XCTAssertTrue(model.removalLog.all().isEmpty, "decided: nothing runs later")
    }
}

/// Every request is lost on its way: no answer (URLError), as a server that went away mid-request. But for the library, which
/// a delete reads first.
private final class NoAnswerProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    static let lost = Locked<[String]>([])
    override func startLoading() {
        Self.lost.value.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
        if request.httpMethod == "GET", request.url?.path == "/api/recordings", let url = request.url,
           let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("[]".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
    }
    override func stopLoading() {}
}
