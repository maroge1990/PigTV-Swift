import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SettingsUI

/// Codex batch 4 (high): the Guide's "Cancel recording" commits after its 10 s Undo. If another change (a schedule, a
/// rule) was still in flight then, `cancel` returned at once and no DELETE was sent, though the toast had said
/// "cancelled". The committed cancel waits for that change and then sends it.
@MainActor
final class RecordingCancelCommittedTests: XCTestCase {
    func testACommittedCancelWaitsForAChangeInFlightInsteadOfBeingDropped() async throws {
        let log = Locked<[String]>([])
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/scheduled/9/cancel"):
                return .json(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"cancelled"}"#)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"):
                return .json("[]")
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let schedule = try JSONDecoder().decode(ScheduledRecording.self,
            from: Data(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"scheduled"}"#.utf8))
        model.mutationBusy = true // another change in flight when the Undo runs out
        let committed = Task { await model.cancelCommitted(schedule) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(log.value.contains("POST /api/recordings/scheduled/9/cancel"), "nothing is sent while the other change runs")
        model.mutationBusy = false
        let refusal = await committed.value
        XCTAssertNil(refusal)
        XCTAssertTrue(log.value.contains("POST /api/recordings/scheduled/9/cancel"), "the cancel is sent once it is free: \(log.value)")
        XCTAssertNil(model.actionError)
        XCTAssertFalse(model.mutationBusy)
    }

    /// 1.18.0 (Mark, SPEC Q4; Codex validation, medium): Scheduled's confirmed "Stop recording" on a recording in
    /// progress is this committed cancel: it waits for a change in flight, then sends exactly one cancel-only POST (never
    /// the DELETE), and the row goes once the schedules are read again.
    func testAConfirmedStopOfARecordingInProgressSendsOneCancelOnlyPost() async throws {
        let log = Locked<[String]>([])
        let stopped = Locked(false)
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/scheduled/95/cancel"):
                stopped.value = true
                return .json(#"{"id":95,"title":"Evening News","program_start":1,"program_end":2,"status":"cancelled"}"#)
            case ("GET", "/api/recordings/scheduled"):
                return .json(stopped.value ? "[]" : #"[{"id":95,"title":"Evening News","program_start":1,"program_end":2,"status":"recording"}]"#)
            case ("GET", "/api/recordings"):
                return .json("[]")
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let live = try JSONDecoder().decode(ScheduledRecording.self,
            from: Data(#"{"id":95,"title":"Evening News","program_start":1,"program_end":2,"status":"recording"}"#.utf8))
        model.schedules = [live]
        let presenter = AppPresenter()
        model.presenter = presenter
        XCTAssertEqual(ScheduledRules.actions(live, rules: []), [.stop])
        XCTAssertEqual(ScheduledRules.outcome(.stop, live, confirming: false), .ask, "the question comes first")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(log.value.filter { !$0.hasPrefix("GET") }.isEmpty, "asking (and Back or Keep recording) sends nothing")
        XCTAssertEqual(ScheduledRules.outcome(.stop, live, confirming: true), .stopNow)
        model.mutationBusy = true
        let confirmed = Task { await model.cancelCommitted(live) }
        try await Task.sleep(for: .milliseconds(150))
        // Playback elsewhere closes every cover while the confirmed stop waits: it goes on.
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(log.value.contains("POST /api/recordings/scheduled/95/cancel"), "waits for the change in flight")
        model.mutationBusy = false
        _ = await confirmed.value
        XCTAssertEqual(log.value.filter { $0 == "POST /api/recordings/scheduled/95/cancel" }.count, 1, "\(log.value)")
        XCTAssertFalse(log.value.contains { $0.hasPrefix("DELETE") }, "never the DELETE: \(log.value)")
        XCTAssertNil(model.actionError)
        XCTAssertFalse(model.schedules.contains { $0.id == 95 }, "gone once read again")
        XCTAssertNil(presenter.pendingUndo, "no Undo")
    }

    /// Codex fix check (medium): a stop answers for itself. Fails before: the page read the shared `actionError`, so another
    /// action failing while the lists were read again made a stop that worked look refused.
    func testAStopAnswersForItselfWhateverElseFails() async throws {
        let accepts = Locked(true), reads = Locked(0), held = Locked(true)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/scheduled/95/cancel"):
                return accepts.value ? .json(#"{"id":95,"title":"News","program_start":1,"program_end":2,"status":"cancelled"}"#) : .notFound
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"):
                reads.value += 1
                var answer = LocalHTTPServer.Response.json("[]")
                answer.held = held
                return answer
            default:
                return .notFound
            }
        }
        defer { held.value = false; http.stop() }
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let live = try JSONDecoder().decode(ScheduledRecording.self,
            from: Data(#"{"id":95,"title":"News","program_start":1,"program_end":2,"status":"recording"}"#.utf8))
        /// One stop, answered within 10 s or not at all: a stop that never ends fails here instead of holding the suite.
        func answer(_ during: () async throws -> Void = {}) async throws -> (failure: String?, done: Bool) {
            var result: (failure: String?, done: Bool) = (nil, false)
            let stop = Task { result = (await model.cancelCommitted(live), true) }
            func ended() async -> Bool {
                for _ in 0..<500 where !result.done { try? await Task.sleep(for: .milliseconds(20)) }
                return result.done
            }
            let thrown: Error?
            do { try await during(); thrown = nil } catch { thrown = error }
            if thrown == nil, await ended() { return result }
            // Nothing of a stuck stop outlives the test: free what it can be waiting for, then see it end.
            held.value = false
            model.mutationBusy = false
            stop.cancel()
            let left = await ended()
            XCTAssertTrue(left, "the stuck stop ended once it was freed")
            if let thrown { throw thrown }
            return (nil, false)
        }
        let worked = try await answer {
            for _ in 0..<500 where reads.value == 0 { try await Task.sleep(for: .milliseconds(20)) }
            guard reads.value > 0 else { throw PigTVError.message("The lists were never read again.") }
            // The stop is still waiting for the lists when another action fails.
            model.actionError = "Watched could not be saved."
            held.value = false
        }
        XCTAssertTrue(worked.done, "the stop ended")
        XCTAssertNil(worked.failure, "the stop worked")
        XCTAssertEqual(model.actionError, "Watched could not be saved.", "the other failure was there when it answered")
        accepts.value = false
        let refused = try await answer()
        XCTAssertTrue(refused.done, "the refused stop ended")
        XCTAssertNotNil(refused.failure, "a refused stop says so")
    }
}
