import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// Apple 122 (D-44 point 9): delete a recording, cancel a schedule, remove a rule: the item goes at once, the server call
/// waits for the 10 s Undo (or the app going to the background), Undo puts it back without a call, and a committed call
/// that fails puts it back and says why.
@MainActor
final class RecordingUndoTests: XCTestCase {
    private func server(_ log: Locked<[String]>, ruleStatus: Int = 200) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/30"):
                return .json(#"{"success":true}"#)
            case ("DELETE", "/api/recordings/31"):
                return .json(#"{"error":"Recording not found"}"#, status: 500)
            case ("POST", "/api/recordings/scheduled/9/cancel"):
                return .json(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"cancelled"}"#)
            case ("DELETE", "/api/recordings/rules/7"):
                return ruleStatus == 200 ? .json(#"{"success":true,"cancelled":0}"#) : .json(#"{"error":"Share offline"}"#, status: ruleStatus)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"):
                return .json("[]")
            default:
                return .notFound
            }
        }
    }

    /// One test's UserDefaults: a "process" is a model with a new log on the same defaults.
    private lazy var defaults = UserDefaults(suiteName: "pigtv.undo.\(UUID().uuidString)")!

    private func model(_ http: LocalHTTPServer) throws -> BrowseModel {
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        model.removalLog = PendingRemovalLog(defaults: defaults)
        return model
    }

    private func deletes(_ log: Locked<[String]>, _ path: String) -> Int { log.value.filter { $0 == "DELETE \(path)" }.count }

    /// A presenter whose 10 s never run out by themselves (the test commits or undoes).
    private func presenter() -> AppPresenter {
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        return presenter
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func testDeleteHidesAtOnceAndUndoPutsItBackWithoutACall() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":30,"title":"The Headlines","status":"completed"}"#.utf8))
        model.recordings = [recording]
        let presenter = presenter()
        model.deleteWithUndo(recording, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "The Headlines deleted")
        XCTAssertTrue(RecordingsHome.shelf(model.recordings, hidden: model.recordingStore.pendingRemovals).isEmpty, "gone at once")
        presenter.undoPending()
        XCTAssertFalse(RecordingsHome.shelf(model.recordings, hidden: model.recordingStore.pendingRemovals).isEmpty, "back on Undo")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(log.value.contains("DELETE /api/recordings/30"), "Undo sends nothing: \(log.value)")
    }

    /// 1.18.0 (Codex R1, R2, fix checks; high): the cancel sent after its Undo goes to the cancel-only route
    /// (`POST recordings/scheduled/:id/cancel`, never the DELETE that removes a failed one with its files). One the server
    /// says has ended meanwhile (409 `ended`, nothing deleted) comes back with the server's words; 410 is done.
    func testACommittedCancelIsACancelOnlyAndAnEndedOneComesBack() async throws {
        for answer in [409, 410] {
            let http = try LocalHTTPServer { request in
                switch (request.method, request.path) {
                case ("POST", "/api/recordings/scheduled/9/cancel"):
                    return answer == 409
                        ? .json(#"{"error":"That recording has already ended.","code":"ended","status":"failed"}"#, status: 409)
                        : .json(#"{"error":"Scheduled recording not found","code":"gone"}"#, status: 410)
                case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"):
                    return .json("[]")
                default:
                    return .notFound
                }
            }
            defer { http.stop() }
            let model = try model(http)
            let schedule = try JSONDecoder().decode(ScheduledRecording.self,
                from: Data(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"scheduled"}"#.utf8))
            model.schedules = [schedule]
            let presenter = presenter()
            model.cancelWithUndo(schedule, message: "News cancelled", presenter: presenter)
            presenter.commitPendingUndo()
            await waitUntil { http.requests(path: "/api/recordings/scheduled/9/cancel", method: "POST").count == 1
                && (model.actionError != nil || !model.recordingStore.pendingRemovals.contains("schedule:9")) }
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/9", method: "DELETE").isEmpty, "never the DELETE")
            if answer == 409 {
                XCTAssertEqual(model.actionError, "That recording has already ended.")
                XCTAssertFalse(model.recordingStore.pendingRemovals.contains("schedule:9"), "not hidden any more")
            } else {
                XCTAssertNil(model.actionError, "gone is done")
            }
        }
    }

    /// Codex fix check 2 (high): a server without the cancel-only route (older, or rolled back while this device stays
    /// signed in) answers 404 to it and changes nothing: the booking comes back and the app says the server needs
    /// updating; no DELETE is ever sent instead.
    func testOnAServerWithoutTheCancelRouteNothingIsCancelled() async throws {
        let log = Locked<[String]>([])
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"):
                return .json("[]")
            default:
                return .notFound // Express's "Cannot POST" on an older server
            }
        }
        defer { http.stop() }
        let model = try model(http)
        let schedule = try JSONDecoder().decode(ScheduledRecording.self,
            from: Data(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"scheduled"}"#.utf8))
        model.schedules = [schedule]
        let presenter = presenter()
        model.cancelWithUndo(schedule, message: "News cancelled", presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.actionError != nil }
        XCTAssertEqual(model.actionError, BrowseModel.cancelNeedsUpdate)
        XCTAssertFalse(log.value.contains("DELETE /api/recordings/scheduled/9"), "no DELETE instead: \(log.value)")
        XCTAssertFalse(model.recordingStore.pendingRemovals.contains("schedule:9"), "the booking is back")
    }

    /// Codex R1/R2 (medium): a confirmed "Record this one instead" waits out another change, and goes only while the
    /// booking still loses to the same winners the question named.
    func testAConfirmedChoiceWaitsAndGoesOnlyToTheWinnersItNamed() async throws {
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/scheduled/93/choose/checked"):
                return String(decoding: request.body, as: UTF8.self).contains(#""beatenBy":[92]"#) ? .json("{}")
                    : .json(#"{"error":"That clash has changed. Look at it again, then choose.","code":"clashChanged","beatenBy":[92]}"#, status: 409)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let model = try model(http)
        func row(_ beatenBy: [Int]) throws -> ScheduledRecording {
            try JSONDecoder().decode(ScheduledRecording.self, from: Data(
                #"{"id":93,"title":"Late Movie","program_start":1,"program_end":2,"status":"scheduled","conflictsWith":[92,94],"beatenBy":\#(beatenBy)}"#.utf8))
        }
        let asked = try row([92])
        model.schedules = [try row([94])] // another device's booking won meanwhile
        await model.chooseWhenFree(asked)
        XCTAssertEqual(model.actionError, BrowseModel.chooseChanged)
        XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/93/choose/checked", method: "POST").isEmpty, "asks again, sends nothing")
        model.actionError = nil
        model.schedules = [asked]
        model.mutationBusy = true
        let choice = Task { await model.chooseWhenFree(asked) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/93/choose/checked", method: "POST").isEmpty, "waits for the change in flight")
        model.mutationBusy = false
        await choice.value
        XCTAssertEqual(http.requests(path: "/api/recordings/scheduled/93/choose/checked", method: "POST").count, 1, "then sent, not dropped")
        XCTAssertNil(model.actionError)
        // Changed on the server only (this device's list still matches): the server refuses, nothing is chosen.
        let stale = try row([94])
        model.schedules = [stale]
        await model.chooseWhenFree(stale)
        XCTAssertEqual(model.actionError, "That clash has changed. Look at it again, then choose.")
    }

    /// Codex round 2 (high, 24 Dec 2026): the guide can move a booking earlier while its cancel's Undo is open (or before a
    /// logged one is replayed), and it is recording by then: the cancel sent only the id, and stopped it with no question. It
    /// goes with what the viewer saw now, and a refusal puts the booking back as it is.
    func testACancelIsOnlyForTheBookingAsItWasSeen() async throws {
        let bodies = Locked<[String]>([]), refuses = Locked(true)
        let seen = #"{"id":9,"title":"News","source_id":1,"channel_item_id":"fox","channel_stable_id":"fx","program_start":5000,"program_end":9000,"status":"scheduled"}"#
        let now = seen.replacingOccurrences(of: "5000", with: "2000").replacingOccurrences(of: "scheduled\"}", with: "recording\"}")
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/scheduled/9/cancel"):
                bodies.value.append(String(decoding: request.body, as: UTF8.self))
                return refuses.value ? .json(#"{"error":"That recording has moved to another channel or time.","code":"moved","status":"recording"}"#, status: 409)
                    : .json(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"cancelled"}"#)
            case ("GET", "/api/recordings/scheduled"): return .json("[\(now)]")
            case ("GET", "/api/recordings"), ("GET", "/api/recordings/rules"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        func decode(_ json: String) throws -> ScheduledRecording { try JSONDecoder().decode(ScheduledRecording.self, from: Data(json.utf8)) }
        func body(_ text: String) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], text)
        }
        let model = try model(http), presenter = presenter(), booking = try decode(seen)
        model.schedules = [booking]
        model.cancelWithUndo(booking, presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.schedules.first?.status == "recording" && model.actionError != nil }
        XCTAssertEqual(model.actionError, "That recording has moved to another channel or time.")
        XCTAssertEqual(model.schedules.first?.program_start, 2000, "back, as it is now")
        XCTAssertFalse(model.recordingStore.pendingRemovals.contains(PendingRemoval.key(.cancelSchedule, 9)))
        let sent = try body(try XCTUnwrap(bodies.value.first)), place = try XCTUnwrap(sent["expect"] as? [String: Any])
        XCTAssertEqual(sent["notStarted"] as? Bool, true)
        XCTAssertEqual(place["sourceId"] as? Int, 1)
        XCTAssertEqual(place["channelItemId"] as? String, "fox")
        XCTAssertEqual(place["stableId"] as? String, "fx")
        XCTAssertEqual(place["programStart"] as? Double, 5000)

        // Logged by a process that was killed before it was sent: replayed with the same conditions.
        let scope = try XCTUnwrap(model.removalScope)
        model.removalLog.add(PendingRemoval(kind: .cancelSchedule, id: 9, scope: scope, condition: CancelCondition(booking)))
        let next = try self.model(http)
        next.replayPendingRemovals()
        await waitUntil { bodies.value.count == 2 }
        XCTAssertEqual(try body(try XCTUnwrap(bodies.value.last)) as NSDictionary, sent as NSDictionary)
        await waitUntil { next.actionError != nil }

        // Codex, round 2's check (high): an earlier version's log has the id alone. It never stops a recording either.
        let old = try JSONDecoder().decode(PendingRemoval.self, from: Data(#"{"kind":"cancelSchedule","id":9,"scope":"\#(scope)"}"#.utf8))
        next.actionError = nil
        next.removalLog.add(old)
        next.replayPendingRemovals()
        await waitUntil { bodies.value.count == 3 && next.actionError != nil }
        XCTAssertEqual(try body(try XCTUnwrap(bodies.value.last)) as NSDictionary, ["notStarted": true] as NSDictionary)
        XCTAssertNil(PendingRemoval(kind: .cancelSchedule, id: 9, scope: scope, stops: true).replayCondition, "a stop was asked about")

        // One that was recording when it was cancelled was asked about: no conditions.
        refuses.value = false
        let live = try decode(now)
        next.schedules = [live]
        XCTAssertNil(CancelCondition(live))
        _ = await next.cancelCommitted(live)
        XCTAssertEqual(bodies.value.count, 4)
        XCTAssertEqual(bodies.value.last, "")
    }

    func testACommittedCancelWaitsForAChangeInFlightThenSendsIt() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        let schedule = try JSONDecoder().decode(ScheduledRecording.self,
            from: Data(#"{"id":9,"title":"News","program_start":1,"program_end":2,"status":"scheduled"}"#.utf8))
        model.schedules = [schedule]
        let presenter = presenter()
        model.cancelWithUndo(schedule, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Recording of News cancelled")
        XCTAssertTrue(model.marks.scheduledKeys.isEmpty, "the guide's mark goes at once")
        model.mutationBusy = true // another change in flight when the app goes to the background
        presenter.commitPendingUndo()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(log.value.contains("POST /api/recordings/scheduled/9/cancel"), "nothing is sent while the other change runs")
        model.mutationBusy = false
        await waitUntil { log.value.contains("POST /api/recordings/scheduled/9/cancel") && model.recordingStore.pendingRemovals.isEmpty }
        XCTAssertTrue(log.value.contains("POST /api/recordings/scheduled/9/cancel"), "sent once it is free: \(log.value)")
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty)
        XCTAssertNil(model.actionError)
    }

    func testARuleRemovalThatFailsComesBackAndSaysWhy() async throws {
        let log = Locked<[String]>([])
        let http = try server(log, ruleStatus: 500)
        defer { http.stop() }
        let model = try model(http)
        let rule = try JSONDecoder().decode(RecordingRule.self, from: Data(#"{"id":7,"kind":"series","match":"Gruen","enabled":true}"#.utf8))
        model.recordingStore.rules = [rule]
        let presenter = presenter()
        model.removeRuleWithUndo(rule, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Rule removed: Series: Gruen")
        XCTAssertTrue(ScheduledRows.rules(model.recordingStore.rules, hidden: model.recordingStore.pendingRemovals).isEmpty)
        presenter.commitPendingUndo()
        await waitUntil { model.recordingStore.pendingRemovals.isEmpty }
        XCTAssertTrue(log.value.contains("DELETE /api/recordings/rules/7"))
        XCTAssertEqual(ScheduledRows.rules(model.recordingStore.rules, hidden: model.recordingStore.pendingRemovals).map(\.id), [7],
                       "a removal the server refused shows the rule again")
        XCTAssertNotNil(model.actionError, "and says why")
        XCTAssertTrue(model.removalLog.all().isEmpty, "and leaves the log: nothing runs later without a new decision (126)")
    }

    /// Codex 5b round 1 (high): a removal committed as the app went to the background was only an in-memory task; a
    /// process killed before it ran lost it. It is in the log before anything is sent, and the next process sends it
    /// once; the first process, if it was not killed after all, finds it done and sends nothing.
    func testACommittedRemovalSurvivesAKilledProcessAndIsSentOnce() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let first = try model(http)
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":30,"title":"The Headlines","status":"completed"}"#.utf8))
        first.recordings = [recording]
        let presenter = presenter()
        first.deleteWithUndo(recording, presenter: presenter)
        first.mutationBusy = true // the send is held, as when the system suspends the app
        presenter.commitPendingUndo()
        XCTAssertEqual(first.removalLog.all().map(\.id), [30], "written before the toast went")
        // The process is killed; the next launch has a new model and log on the same defaults.
        let second = try model(http)
        second.replayPendingRemovals()
        await waitUntil { second.removalLog.all().isEmpty && !second.mutationBusy }
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 1, "the next process sends it")
        XCTAssertTrue(second.removalLog.all().isEmpty, "confirmed, so it leaves the log")
        second.replayPendingRemovals()
        first.mutationBusy = false
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 1, "never sent twice: \(log.value)")
    }

    /// Fails before the review's last check: at launch nothing has been read yet, so a delete left over from last time
    /// stopped a recording that had begun again. With no answer nothing is sent, now or later.
    func testALeftOverDeleteNeverStopsARecordingInProgress() async throws {
        let log = Locked<[String]>([])
        let answers = Locked(false)
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("GET", "/api/recordings"):
                return answers.value ? .json(#"[{"id":30,"title":"The Headlines","status":"recording"}]"#) : .json(#"{"error":"Starting"}"#, status: 503)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings/rules"):
                return .json("[]")
            case ("DELETE", "/api/recordings/30"):
                return .json(#"{"success":true}"#)
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let model = try model(http)
        let scope = CacheScope(address: model.client.address, accountID: 1).digest
        model.removalLog.add(PendingRemoval(kind: .recording, id: 30, scope: scope))
        model.replayPendingRemovals()
        await waitUntil { log.value.contains("GET /api/recordings") && model.removalLog.inFlight.isEmpty }
        XCTAssertTrue(model.removalLog.all().isEmpty, "no answer: nothing of it runs later")
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty, "it is back in the list")
        XCTAssertNotNil(model.actionError, "and says why")
        answers.value = true
        model.removalLog.add(PendingRemoval(kind: .recording, id: 30, scope: scope))
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.all().isEmpty }
        XCTAssertTrue(model.removalLog.all().isEmpty)
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty, "it is back in the list")
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 0, "never sent: \(log.value)")
    }

    /// The item already gone (the server's "Recording not found", a 404 to the client) counts as done.
    func testAReplayedRemovalOfSomethingAlreadyGoneClearsIt() async throws {
        let log = Locked<[String]>([])
        let http = try server(log)
        defer { http.stop() }
        let model = try model(http)
        let scope = CacheScope(address: model.client.address, accountID: 1).digest
        model.removalLog.add(PendingRemoval(kind: .recording, id: 31, scope: scope))
        model.removalLog.add(PendingRemoval(kind: .recording, id: 99, scope: "another account"))
        model.replayPendingRemovals()
        await waitUntil { model.removalLog.pending(scope: scope).isEmpty }
        XCTAssertEqual(deletes(log, "/api/recordings/31"), 1)
        XCTAssertTrue(model.removalLog.pending(scope: scope).isEmpty, "gone counts as done")
        XCTAssertNil(model.actionError)
        XCTAssertEqual(model.removalLog.all().map(\.id), [99], "another account's removal waits for that account")
        XCTAssertEqual(deletes(log, "/api/recordings/99"), 0)
    }

    /// Codex 5b round 1 (medium): the mask was cleared once the DELETE returned, but its own refresh returned at once
    /// while another was running; that older refresh, fetched before the delete, brought the recording back. Nor may a
    /// refresh that fails after the delete show it again. It stays hidden until a refresh that began after it loads.
    func testADeletedRecordingStaysGoneThroughAStaleRefreshAndAFailedOne() async throws {
        let log = Locked<[String]>([])
        let deleted = Locked(false)
        let failing = Locked(false)
        let staleRequests = Locked(0)
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/30"):
                deleted.value = true
                return .json(#"{"success":true}"#)
            case ("GET", "/api/recordings"):
                if failing.value { return .json(#"{"error":"busy"}"#, status: 500) }
                let body = deleted.value ? "[]" : #"[{"id":30,"title":"The Headlines","status":"completed"}]"#
                var response = LocalHTTPServer.Response.json(body)
                if !deleted.value {
                    staleRequests.value += 1
                    if staleRequests.value == 1 { response.delay = 0.8 } // fetched before the delete, answered after
                }
                return response
            case ("GET", "/api/recordings/scheduled"):
                return .json("[]")
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let model = try model(http)
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":30,"title":"The Headlines","status":"completed"}"#.utf8))
        model.recordings = [recording]
        func shown() -> Bool { !RecordingsHome.shelf(model.recordings, hidden: model.recordingStore.pendingRemovals).isEmpty }
        let stale = Task { await model.loadRecordings(quietly: true) }
        await waitUntil { staleRequests.value == 1 }
        let presenter = presenter()
        model.deleteWithUndo(recording, presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { deleted.value && model.removalLog.all().isEmpty }
        await stale.value
        XCTAssertTrue(deleted.value)
        XCTAssertFalse(shown(), "the refresh fetched before the delete brought it back")
        XCTAssertFalse(model.recordings.contains { $0.id == 30 }, "nor is it in the list it loaded")

        // A failed refresh after it: still gone.
        failing.value = true
        model.recordings = [recording] // as a list loaded before the delete would still hold it
        await model.loadRecordings()
        XCTAssertNotNil(model.recordingsError)
        XCTAssertFalse(shown(), "a failed refresh showed it again")

        // A refresh that began after the delete and loaded: settled.
        failing.value = false
        await model.loadRecordings()
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty)
        XCTAssertFalse(shown())
    }

    /// Codex 5b round 2 (high): a removal that failed stayed logged; deleting the item again and pressing Undo only
    /// lifted the mask, so the next launch replayed the old operation and deleted it despite Undo. A failure now leaves
    /// the log, Undo clears any operation of its item, and replay skips an item whose Undo is open.
    func testUndoAfterAFailedRemovalLeavesNothingToReplay() async throws {
        let log = Locked<[String]>([])
        let refuse = Locked(true)
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/30"):
                return refuse.value ? .json(#"{"error":"Share offline"}"#, status: 500) : .json(#"{"success":true}"#)
            case ("GET", "/api/recordings"), ("GET", "/api/recordings/scheduled"):
                return .json("[]")
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let model = try model(http)
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":30,"title":"The Headlines","status":"completed"}"#.utf8))
        model.recordings = [recording]
        let presenter = presenter()
        model.deleteWithUndo(recording, presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { model.actionError != nil }
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 1)
        XCTAssertTrue(model.recordingStore.pendingRemovals.isEmpty, "back, with its error")
        // The viewer deletes it again, and changes their mind.
        refuse.value = false
        model.deleteWithUndo(recording, presenter: presenter)
        presenter.undoPending()
        model.replayPendingRemovals() // back to the foreground, or the next launch
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 1, "deleted despite Undo: \(log.value)")
        XCTAssertTrue(model.removalLog.all().isEmpty)

        // An operation logged by an earlier process is not replayed while this item's Undo is open, and Undo clears it.
        let scope = CacheScope(address: model.client.address, accountID: 1).digest
        model.removalLog.add(PendingRemoval(kind: .recording, id: 30, scope: scope))
        model.deleteWithUndo(recording, presenter: presenter)
        model.replayPendingRemovals()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(deletes(log, "/api/recordings/30"), 1, "replayed while its Undo was open")
        presenter.undoPending()
        XCTAssertTrue(model.removalLog.all().isEmpty, "Undo clears the item's logged operation")
    }

    /// Codex 5b round 2 (medium): rule loads overlap, and each read the tombstones before its request; an answer from
    /// before the removal, arriving after the refresh that settled it, brought the rule back. An older answer than the
    /// last published is now dropped.
    func testAStaleRulesAnswerArrivingAfterTheRemovalIsSettledDoesNotBringTheRuleBack() async throws {
        let log = Locked<[String]>([])
        let deleted = Locked(false)
        let ruleLoads = Locked(0)
        let rule = #"[{"id":7,"kind":"series","match":"Gruen","enabled":true}]"#
        let http = try LocalHTTPServer { request in
            log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("DELETE", "/api/recordings/rules/7"):
                deleted.value = true
                return .json(#"{"success":true,"cancelled":0}"#)
            case ("GET", "/api/recordings/rules"):
                ruleLoads.value += 1
                if ruleLoads.value == 1 { var stale = LocalHTTPServer.Response.json(rule); stale.delay = 1.0; return stale }
                return .json(deleted.value ? "[]" : rule)
            case ("GET", "/api/recordings"), ("GET", "/api/recordings/scheduled"):
                return .json("[]")
            default:
                return .notFound
            }
        }
        defer { http.stop() }
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1,"features":{"recordingRules":true}}"#.utf8))
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1), accountID: 1)
        model.removalLog = PendingRemovalLog(defaults: defaults)
        let removed = try JSONDecoder().decode([RecordingRule].self, from: Data(rule.utf8))[0]
        model.recordingStore.rules = [removed]
        func shown() -> Bool { !ScheduledRows.rules(model.recordingStore.rules, hidden: model.recordingStore.pendingRemovals).isEmpty }
        let stale = Task { await model.reloadRules() }
        await waitUntil { ruleLoads.value == 1 }
        let presenter = presenter()
        model.removeRuleWithUndo(removed, presenter: presenter)
        presenter.commitPendingUndo()
        await waitUntil { deleted.value && ruleLoads.value >= 2 && model.recordingStore.pendingRemovals.isEmpty }
        XCTAssertFalse(shown(), "gone once the removal is settled")
        await stale.value
        XCTAssertFalse(shown(), "the answer from before the removal brought the rule back")
    }

    /// maroge1990/PigTV#513: a removal answered 401 is sent later only when that refusal ends the session: not when the
    /// confirming check finds the session stands.
    func testARefusedRemovalIsKeptOnlyWhenTheSessionEnds() async throws {
        for standing in [true, false] {
            let log = Locked<[String]>([])
            let http = try LocalHTTPServer { request in
                log.value.append("\(request.method) \(request.path)")
                if request.method == "DELETE" { return .json(#"{"error":"Invalid token"}"#, status: 401) }
                return .json("[]")
            }
            defer { http.stop() }
            let model = try model(http)
            let rule = try JSONDecoder().decode(RecordingRule.self, from: Data(#"{"id":7,"kind":"series","match":"News","enabled":true}"#.utf8))
            let presenter = presenter()
            model.removeRuleWithUndo(rule, presenter: presenter)
            presenter.commitPendingUndo()
            await waitUntil { model.removalLog.all().isEmpty && !model.mutationBusy && model.actionError != nil }
            if standing { model.sessionStands() }
            model.keepOpenRemoval(presenter)
            XCTAssertEqual(model.removalLog.all().map(\.id), standing ? [] : [7])
            model.removalLog.remove(scope: try XCTUnwrap(model.removalScope), key: PendingRemoval.key(.rule, 7))
        }
    }
}
