import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// 1.12.0 (item 1, fix 3; TestFlight 171: Arsenal v Bournemouth did not record). Mark cancelled a game to record it again
/// at another quality and pressed Record inside the 10 s Undo: the Record was refused on the device ("The earlier
/// recording is still being cancelled"), the Undo ran out, and only the cancel reached the server. Now a Record whose only
/// wait is this device's own cancel, held by its open Undo, ends scheduled: the same game on another feed takes the cancel
/// back and moves the schedule (`POST recordings/scheduled/:id/move`); otherwise the cancel is sent at once and the Record
/// only once the server has confirmed it. A cancel already sent, or one made on another device, still waits as before,
/// and a refused cancel sends no Record.
@MainActor
final class RecordAfterHeldCancelTests: XCTestCase {
    private let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000)

    /// The server's side: schedule 7 of game espn:afl:B on Fox Footy, and whatever the requests made of it.
    nonisolated private final class DVR: @unchecked Sendable {
        let start: Int64
        let status = Locked("scheduled") // schedule 7
        let feed = Locked("fox") // schedule 7's channel item
        let made = Locked(false) // schedule 8, a new Record
        let deleteStatus = Locked(200)
        let deleteDelay = Locked<TimeInterval>(0)
        let filesDelay = Locked<TimeInterval>(0) // `/recordings`: the refresh after each write
        /// 1.12.0 (Codex V1, high): the scheduled list's answer, as each read arrives: how late, and whether it never
        /// comes (the connection closed, a transport error). The Codex R2 #3 tests used these with no declaration.
        let scheduledDelay = Locked<TimeInterval>(0)
        let scheduledDrop = Locked(false)
        init(start: Int64) { self.start = start }

        func row7(_ status: String? = nil) -> String {
            let stable = feed.value == "fox" ? "fx" : "k2", name = feed.value == "fox" ? "Fox Footy" : "Kayo 2"
            return #"{"id":7,"title":"B v C","channel_name":"\#(name)","source_id":1,"channel_item_id":"\#(feed.value)","channel_stable_id":"\#(stable)","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"\#(status ?? self.status.value)","gameId":"espn:afl:B"}"#
        }
        var row8: String {
            #"{"id":8,"title":"B v C","channel_name":"Fox Footy","source_id":1,"channel_item_id":"fox","channel_stable_id":"fx","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"scheduled","gameId":"espn:afl:B"}"#
        }
        /// The game has a schedule the server will record, on `feed`.
        func endsScheduled(on feed: String) -> Bool {
            (["scheduled", "recording"].contains(status.value) && self.feed.value == feed) || (made.value && feed == "fox")
        }

        func answer(_ request: LocalHTTPServer.Request) -> LocalHTTPServer.Response {
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"):
                var rows: [String] = []
                if status.value != "cancelled" { rows.append(row7()) }
                if made.value { rows.append(row8) }
                var answer = LocalHTTPServer.Response.json("[\(rows.joined(separator: ","))]")
                answer.delay = scheduledDelay.value
                answer.drop = scheduledDrop.value
                return answer
            case ("GET", "/api/recordings"):
                var answer = LocalHTTPServer.Response.json("[]")
                answer.delay = filesDelay.value
                return answer
            case ("POST", "/api/recordings/scheduled/7/choose/checked"):
                // Another write ("Record this one instead"), slow to answer.
                var answer = LocalHTTPServer.Response.json("{}")
                answer.delay = 1.0
                return answer
            case ("POST", "/api/recordings/scheduled/7/cancel"):
                guard deleteStatus.value == 200 else { return .json(#"{"error":"Internal error"}"#, status: deleteStatus.value) }
                // A slow answer (in flight): the list keeps the row meanwhile, as it was when the cancel was sent.
                if deleteDelay.value == 0 { status.value = "cancelled" }
                var answer = LocalHTTPServer.Response.json(row7("cancelled"))
                answer.delay = deleteDelay.value
                return answer
            case ("POST", "/api/recordings/scheduled/7/move"):
                guard status.value == "scheduled" else { return .json(#"{"error":"Not found"}"#, status: 404) }
                feed.value = "kayo2"
                return .json(row7())
            case ("POST", "/api/recordings/schedule"):
                // The game still set to record: the server keeps that one (as since #329).
                if status.value == "scheduled" {
                    return .json(row7().replacingOccurrences(of: #""status":"scheduled""#, with: #""status":"scheduled","alreadyScheduled":true"#))
                }
                made.value = true
                return .json(row8)
            default:
                return .notFound
            }
        }
    }

    @MainActor private struct Rig {
        let browse: BrowseModel
        let presenter: AppPresenter
        let dvr: DVR
        let http: LocalHTTPServer
        let event: SportEvent

        /// The pop-up opened now (after the cancel: the schedule being cancelled is never bound as Change recording).
        func request() throws -> RecordRequest { try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B")) }
        func airing(_ request: RecordRequest, _ rawID: String) throws -> RecordRequest.Airing {
            try XCTUnwrap(request.airings.first { $0.channel.rawID == rawID })
        }
        func sent(_ method: String, _ path: String) -> Int { http.requests(path: path, method: method).count }
        func order() -> [String] { http.requests.filter { $0.method != "GET" }.map { "\($0.method) \($0.path)" } }
        /// The Undo runs out (if one is still open) and every send has settled.
        func settle() async {
            presenter.commitPendingUndo()
            for _ in 0..<100 where !browse.recordingStore.pendingRemovals.isEmpty || browse.mutationBusy {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// The game on Kayo 2 (listed first) and Fox Footy, set to record on Fox Footy.
    /// `moveFeature`: the server can move a schedule by stable id; `kayoStable`: Kayo 2's stable id (Codex R2 #4).
    private func rig(status: String = "scheduled", moveFeature: Bool = true, kayoStable: String? = "k2") async throws -> Rig {
        let dvr = DVR(start: start)
        dvr.status.value = status
        let http = try LocalHTTPServer { dvr.answer($0) }
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"1","apiVersion":1,"features":{"library":true,"recordingMoveStableId":\#(moveFeature)}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1),
                                 accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: UserDefaults(suiteName: "pigtv.heldcancel.\(UUID().uuidString)")!)
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) } // the test commits or undoes
        browse.presenter = presenter
        await browse.readSchedulesNow()
        let channels = [
            SportEventChannel(sourceId: 1, rawID: "kayo2", stableId: kayoStable, name: "Kayo 2", startTime: Double(start), endTime: Double(start + 7_200_000)),
            SportEventChannel(sourceId: 1, rawID: "fox", stableId: "fx", name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000)),
        ]
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(start + 7_200_000),
                               channels: channels)
        return Rig(browse: browse, presenter: presenter, dvr: dvr, http: http, event: event)
    }

    /// Cancel, then Record the game on another quality inside the Undo: the cancel is taken back and the schedule moves.
    func testCancelThenRecordAnotherFeedInsideTheUndoEndsScheduled() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        XCTAssertNil(request.schedule, "the pop-up offers Record, not Change recording")
        let kayo = try rig.airing(request, "kayo2")
        XCTAssertFalse(rig.browse.cancellingEarlier(request, airing: kayo, exceptHeld: true),
                       "Record is on: the only wait is this device's own held cancel")

        let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil)
        XCTAssertTrue(made, "\(String(describing: rig.browse.actionError))")
        XCTAssertNotEqual(rig.browse.actionError, PageWords.cancellingEarlierText, "never blocked")
        XCTAssertNil(rig.presenter.pendingUndo, "the Undo has gone with the decision")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 0, "the cancel is taken back, never sent: \(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/move"), 1, "\(rig.order())")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "kayo2"), "the server ends with the game scheduled on Kayo 2: \(rig.order())")
        XCTAssertEqual(rig.browse.actionMessage, "Now recording on Kayo 2 instead of Fox Footy.")
    }

    /// Cancel, then Record the same feed inside the Undo (to record it again): the cancel is sent at once and the Record
    /// only once the server has confirmed it.
    func testCancelThenRecordTheSameFeedInsideTheUndoCommitsTheCancelThenRecords() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let fox = try rig.airing(request, "fox")

        let made = await rig.browse.record(request, airing: fox, before: 2, after: 10)
        XCTAssertTrue(made, "\(String(describing: rig.browse.actionError))")
        XCTAssertNil(rig.presenter.pendingUndo)
        await rig.settle()
        XCTAssertEqual(rig.order(), ["POST /api/recordings/scheduled/7/cancel", "POST /api/recordings/schedule"],
                       "the cancel first, confirmed, then the Record")
        XCTAssertTrue(rig.dvr.made.value, "a new schedule was made")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "fox"), "the server ends with the game scheduled")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(rig.http.requests(path: "/api/recordings/schedule").first).body) as? [String: Any])
        XCTAssertEqual(body["preBufferMin"] as? Int, 2, "the pop-up's own padding")
        XCTAssertEqual(body["postBufferMin"] as? Int, 10)
    }

    /// Codex R1 #2: the entry points offer Record while the only wait is this device's own held cancel (the Sport hold
    /// menu, the programme card, the Guide's hold menu), never Cancelling… nor Change recording of the schedule being
    /// cancelled; and the Guide's quick Record (a gameless request, through `BrowseModel.record`) commits the cancel
    /// first, then records. Before, each entry point was blocked and only the record pop-up reached the fix.
    func testTheEntryPointsOfferRecordAndTheGuidesQuickRecordCommitsTheCancelFirst() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        XCTAssertFalse(rig.browse.quickRecordWaits(request), "the Sport hold menu offers Record this game")
        let fox = try rig.airing(request, "fox")
        XCTAssertNil(rig.browse.changeableSchedule(channel: fox.channel, programme: fox.programme), "never Change recording of it")
        XCTAssertEqual(rig.browse.programmeRecordAction(channel: fox.channel, programme: fox.programme, now: Date()), .record,
                       "the programme card offers Record")
        XCTAssertFalse(rig.browse.cancellingEarlier(gameId: nil, channel: fox.channel, start: fox.programme.startTime,
                                                    end: fox.programme.endTime, exceptHeld: true),
                       "the Guide's hold menu offers Record this programme")

        let guide = rig.browse.recordRequest(channel: fox.channel, programme: fox.programme)
        let made = await rig.browse.record(guide, airing: try XCTUnwrap(guide.airings.first), before: nil, after: nil)
        XCTAssertTrue(made, "\(String(describing: rig.browse.actionError))")
        XCTAssertNil(rig.presenter.pendingUndo)
        await rig.settle()
        XCTAssertEqual(rig.order(), ["POST /api/recordings/scheduled/7/cancel", "POST /api/recordings/schedule"],
                       "the cancel first, confirmed, then the Record")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "fox"), "the server ends with the programme scheduled")
    }

    /// The held cancel is refused when committed: no Record is sent, and the page says why (the cancel's own words).
    func testARefusedHeldCancelSendsNoRecord() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.dvr.deleteStatus.value = 500
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()

        let made = await rig.browse.record(request, airing: try rig.airing(request, "fox"), before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertNotNil(rig.browse.actionError)
        XCTAssertNotEqual(rig.browse.actionError, PageWords.cancellingEarlierText, "the cancel's failure, as when the Undo runs out")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/schedule"), 0, "no Record: \(rig.order())")
        XCTAssertEqual(rig.dvr.status.value, "scheduled", "the schedule stands")
        XCTAssertFalse(rig.browse.recordingStore.pendingRemovals.contains(PendingRemoval.key(.cancelSchedule, 7)), "and shows again")
    }

    /// Codex R1 #3 (high): another write pressed while the confirmed cancel's refresh is out never comes between the held
    /// cancel and the Record: the slot is held across the cancel, its refresh and the write, and the game ends scheduled.
    /// Before, the cancel released the slot before its refresh, "Record this one instead" took it, and the Record was
    /// refused as busy with the cancel already made (the game left unrecorded).
    func testAnotherWriteCannotComeBetweenTheHeldCancelAndTheRecord() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.dvr.filesDelay.value = 0.6
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let fox = try rig.airing(request, "fox")
        let browse = rig.browse
        let record = Task { await browse.record(request, airing: fox, before: nil, after: nil) }
        // The cancel confirmed and its refresh out: another write is pressed then.
        for _ in 0..<300 where rig.sent("GET", "/api/recordings") == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 1, "\(rig.order())")
        await browse.choose(item)
        let made = await record.value
        XCTAssertTrue(made, "\(String(describing: browse.actionError))")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/schedule"), 1, "the Record was sent: \(rig.order())")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "fox"), "the server ends with the game scheduled: \(rig.order())")
    }

    /// Codex R2 #3 (high): Record pressed near the Undo's end, its press-time read of the scheduled list still out when
    /// the 10 s run out. The held cancel is reserved at the press, so it never goes on its own: the Record takes it back
    /// and moves the schedule, and the game ends scheduled. Before, the Undo ran out during the read and sent the DELETE,
    /// and the Record then found the cancel in flight and made nothing.
    func testRecordPressedAsTheUndoRunsOutStillEndsScheduled() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.presenter.sleep = { _ in try await Task.sleep(for: .milliseconds(150)) } // the Undo's end, soon after the press
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let kayo = try rig.airing(request, "kayo2")
        rig.dvr.scheduledDelay.value = 0.6 // the press-time read answers after the Undo has run out

        let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil)
        XCTAssertTrue(made, "\(String(describing: rig.browse.actionError))")
        XCTAssertNil(rig.presenter.pendingUndo, "the Undo has gone with the decision")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 0, "the cancel never went on its own: \(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/move"), 1, "\(rig.order())")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "kayo2"), "the server ends with the game scheduled on Kayo 2: \(rig.order())")
    }

    /// Codex R2 #3: a Record that ends without deciding (here its press-time read fails) releases the held cancel, and
    /// an Undo that ran out meanwhile commits then, as it would have: the cancel is sent once, never lost or kept open.
    func testAReservedUndoThatRanOutCommitsWhenTheRecordGivesUp() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.presenter.sleep = { _ in try await Task.sleep(for: .milliseconds(150)) }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let fox = try rig.airing(request, "fox")
        rig.dvr.scheduledDelay.value = 0.6
        rig.dvr.scheduledDrop.value = true // the press-time read gets no answer

        let made = await rig.browse.record(request, airing: fox, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.scheduleCheckFailed)
        XCTAssertNil(rig.presenter.pendingUndo, "the Undo that ran out during the read has committed")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 1, "\(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/schedule"), 0, "\(rig.order())")
    }

    /// Waits until the scheduled list has been asked for more than `count` times (a Record's press-time read is out).
    private func waitForRead(_ rig: Rig, after count: Int) async throws {
        for _ in 0..<200 where rig.sent("GET", "/api/recordings/scheduled") <= count {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertGreaterThan(rig.sent("GET", "/api/recordings/scheduled"), count, "the Record's read went out")
    }

    /// Codex V1 (medium): two Records hold the same held cancel, the second pressed after its Undo has run out, and both
    /// reads fail. The Undo commits once, when the last of them gives up. Before, the second press wiped out that the
    /// 10 s had run out, so neither release committed it and the Undo stayed open for good.
    func testTwoRecordsAcrossTheUndosEndCommitItOnceWhenBothGiveUp() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.presenter.sleep = { _ in try await Task.sleep(for: .milliseconds(150)) }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let fox = try rig.airing(request, "fox"), kayo = try rig.airing(request, "kayo2")
        let browse = rig.browse
        rig.dvr.scheduledDelay.value = 0.6
        rig.dvr.scheduledDrop.value = true // neither read gets an answer
        let reads = rig.sent("GET", "/api/recordings/scheduled")
        let first = Task { await browse.record(request, airing: fox, before: nil, after: nil) }
        try await waitForRead(rig, after: reads)
        try await Task.sleep(for: .milliseconds(300)) // the Undo's 10 s run out while the first read is out
        let second = Task { await browse.record(request, airing: kayo, before: nil, after: nil) }

        let firstMade = await first.value
        XCTAssertFalse(firstMade)
        XCTAssertNotNil(rig.presenter.pendingUndo, "the second Record still holds the Undo")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 0, "\(rig.order())")
        let secondMade = await second.value
        XCTAssertFalse(secondMade)
        XCTAssertNil(rig.presenter.pendingUndo, "the last to give up commits it")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 1, "once: \(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/schedule"), 0, "\(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/move"), 0, "\(rig.order())")
    }

    /// Codex V1 (medium): two Records hold the same held cancel across its Undo's end; the later one's read fails first,
    /// the earlier one's answers. The failed one lets go without committing (the other still holds it), and the one that
    /// answers moves the schedule: the game ends scheduled. Before, the first to let go committed the cancel for both.
    func testTwoRecordsAcrossTheUndosEndTheOneThatAnswersEndsScheduled() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.presenter.sleep = { _ in try await Task.sleep(for: .milliseconds(150)) }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let fox = try rig.airing(request, "fox"), kayo = try rig.airing(request, "kayo2")
        let browse = rig.browse
        var reads = rig.sent("GET", "/api/recordings/scheduled")
        // The first read answers after the Undo has run out, and well after the second has failed. The second fails after
        // the Undo's end (150 ms here) too: 0.2 s, or 0.4 s if URLSession retries the dropped GET once, never near 1 s.
        rig.dvr.scheduledDelay.value = 1.0
        let first = Task { await browse.record(request, airing: kayo, before: nil, after: nil) }
        try await waitForRead(rig, after: reads)
        reads = rig.sent("GET", "/api/recordings/scheduled")
        rig.dvr.scheduledDelay.value = 0.2
        rig.dvr.scheduledDrop.value = true // the second gets no answer, before the first's comes
        let second = Task { await browse.record(request, airing: fox, before: nil, after: nil) }
        try await waitForRead(rig, after: reads)

        let secondMade = await second.value
        XCTAssertFalse(secondMade)
        XCTAssertNotNil(rig.presenter.pendingUndo, "the first Record still holds the Undo")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 0, "\(rig.order())")
        let firstMade = await first.value
        XCTAssertTrue(firstMade, "\(String(describing: browse.actionError))")
        XCTAssertNil(rig.presenter.pendingUndo, "the Undo has gone with the decision")
        await rig.settle()
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/cancel"), 0, "the cancel never went: \(rig.order())")
        XCTAssertEqual(rig.sent("POST", "/api/recordings/scheduled/7/move"), 1, "\(rig.order())")
        XCTAssertTrue(rig.dvr.endsScheduled(on: "kayo2"), "the server ends with the game scheduled on Kayo 2: \(rig.order())")
    }

    /// Codex R1 #3 (high): the game recording now on Fox Footy, its stop held by the Undo, and Record pressed on Kayo 2:
    /// a recording in progress never moves, so the move is refused as without the cancel, and the running capture is
    /// kept (the held stop is taken back). Before, the stop was sent and a new schedule made (cancel-and-create).
    func testRecordingNowIsNeverStoppedToMoveIt() async throws {
        let rig = try await rig(status: "recording")
        defer { rig.http.stop() }
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let kayo = try rig.airing(request, "kayo2")

        let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.cannotMoveRecordingText("Fox Footy"))
        XCTAssertNil(rig.presenter.pendingUndo, "the held stop is taken back")
        await rig.settle()
        XCTAssertEqual(rig.order(), [], "nothing is stopped, moved or made")
        XCTAssertEqual(rig.dvr.status.value, "recording", "the running capture is kept")
        XCTAssertFalse(rig.browse.recordingStore.pendingRemovals.contains(PendingRemoval.key(.cancelSchedule, 7)))
    }

    /// Codex R2 #4 (high): the same running capture, its stop held by the Undo, and Record pressed on Kayo 2 where no move
    /// is possible (a server without the stable-id move, or a feed with no stable id): still the same game on another
    /// feed, so the capture is kept (the held stop taken back) and the move refused with the same words. Before, the
    /// guard was only asked when a move was possible, so the stop was sent and a new schedule made (the capture cut short).
    func testRecordingNowIsKeptWhenNoMoveIsPossible() async throws {
        let cases: [(moveFeature: Bool, kayoStable: String?, why: String)] = [
            (false, "k2", "no move feature"), (true, nil, "no stable id"),
        ]
        for (moveFeature, kayoStable, why) in cases {
            let rig = try await rig(status: "recording", moveFeature: moveFeature, kayoStable: kayoStable)
            defer { rig.http.stop() }
            let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
            rig.browse.cancelWithUndo(item, presenter: rig.presenter)
            let request = try rig.request()
            let kayo = try rig.airing(request, "kayo2")

            let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil)
            XCTAssertFalse(made, why)
            XCTAssertEqual(rig.browse.actionError, PageWords.cannotMoveRecordingText("Fox Footy"), why)
            XCTAssertNil(rig.presenter.pendingUndo, "the held stop is taken back: \(why)")
            await rig.settle()
            XCTAssertEqual(rig.order(), [], "nothing is stopped, moved or made: \(why)")
            XCTAssertEqual(rig.dvr.status.value, "recording", "the running capture is kept: \(why)")
            XCTAssertFalse(rig.browse.recordingStore.pendingRemovals.contains(PendingRemoval.key(.cancelSchedule, 7)), why)
        }
    }

    /// A cancel already sent (in flight, its Undo gone) keeps today's wait: nothing races it.
    func testACancelAlreadySentStillWaits() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.dvr.deleteDelay.value = 1.5
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        rig.presenter.commitPendingUndo()
        for _ in 0..<100 where rig.sent("POST", "/api/recordings/scheduled/7/cancel") == 0 { try await Task.sleep(for: .milliseconds(20)) }
        let request = try rig.request()
        let fox = try rig.airing(request, "fox")
        XCTAssertTrue(rig.browse.cancellingEarlier(request, airing: fox, exceptHeld: true), "Cancelling… on the pop-up")

        let made = await rig.browse.record(request, airing: fox, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertEqual(rig.sent("POST", "/api/recordings/schedule"), 0, "\(rig.order())")
        await rig.settle()
    }

    /// A cancel made on another device (the server lists it "cancelling") keeps today's wait.
    func testAnotherDevicesCancelStillWaits() async throws {
        let rig = try await rig(status: "cancelling")
        defer { rig.http.stop() }
        let request = try rig.request()
        let kayo = try rig.airing(request, "kayo2")
        XCTAssertTrue(rig.browse.cancellingEarlier(request, airing: kayo, exceptHeld: true), "Cancelling… on the pop-up")

        let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertEqual(rig.order(), [], "nothing is sent")
    }

    /// 1.15.0 (Codex fix check, high): a session press in the Upcoming sessions panel is create-only. A cancel started
    /// (its Undo open) while that press is reading the scheduled list is never committed nor taken back by it: the press
    /// waits, sends nothing, and the Undo stays open to act.
    func testASessionPressNeverCommitsACancelHeldWhileItReads() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        let request = try rig.request()
        let kayo = try rig.airing(request, "kayo2")
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.dvr.scheduledDelay.value = 0.4
        let reads = rig.sent("GET", "/api/recordings/scheduled")
        let press = Task { await rig.browse.record(request, airing: kayo, before: nil, after: nil, keepsBooking: true) }
        try await waitForRead(rig, after: reads)
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let made = await press.value
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertNotNil(rig.presenter.pendingUndo, "the Undo is still open")
        XCTAssertEqual(rig.order(), [], "nothing is sent")
        await rig.settle()
        XCTAssertEqual(rig.order(), ["POST /api/recordings/scheduled/7/cancel"], "only the cancel, once its Undo runs out")
    }

    /// maroge1990/PigTV#407: a session press (create-only) made inside a cancel's Undo, the Undo running out while the
    /// press-time read is out. The press reserves nothing (unlike the Record pop-up's press,
    /// `testRecordPressedAsTheUndoRunsOutStillEndsScheduled`), so the Undo's end sends the cancel on its own; the read then
    /// answers with that cancel in flight, and the press waits (Cancelling…), sending nothing of its own: no Record, no
    /// move, no second cancel.
    func testASessionPressWaitsWhenTheUndoRunsOutDuringItsRead() async throws {
        let rig = try await rig()
        defer { rig.http.stop() }
        rig.presenter.sleep = { _ in try await Task.sleep(for: .milliseconds(150)) } // the Undo's end, soon after the press
        rig.dvr.deleteDelay.value = 1.5 // the cancel that end sends is still unanswered when the press's read answers
        let item = try XCTUnwrap(rig.browse.schedules.first { $0.id == 7 })
        rig.browse.cancelWithUndo(item, presenter: rig.presenter)
        let request = try rig.request()
        let kayo = try rig.airing(request, "kayo2")
        rig.dvr.scheduledDelay.value = 0.6 // the press-time read answers after the Undo has run out

        let made = await rig.browse.record(request, airing: kayo, before: nil, after: nil, keepsBooking: true)
        XCTAssertFalse(made)
        XCTAssertEqual(rig.browse.actionError, PageWords.cancellingEarlierText, "it waits for the cancel")
        XCTAssertNil(rig.presenter.pendingUndo, "the Undo ran out on its own: the press never held it")
        await rig.settle()
        XCTAssertEqual(rig.order(), ["POST /api/recordings/scheduled/7/cancel"], "only the Undo's own cancel, once")
        XCTAssertFalse(rig.dvr.made.value, "no Record was made")
    }
}
