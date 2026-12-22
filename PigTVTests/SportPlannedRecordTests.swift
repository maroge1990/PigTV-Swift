import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore

/// PigTV#540: a Coming up row past the near window (a season game or event with no listing yet). Its press asks to record it once
/// it is listed, says what records it already, or says why it can't be recorded yet; its mark comes from the recording rules and
/// schedules, since a season card carries none. Before, a press returned without a word and no such row was ever marked.
@MainActor
final class SportPlannedRecordTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_804_197_600)
    private let id = "espn:football/nfl:9001"

    private func decode<T: Decodable>(_ json: [String: Any]) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// A C-AC card as the contract draws it, 14 days ahead.
    private func item(_ source: String = "schedule", id: String? = nil, sides: [String] = ["Packers", "Bears"],
                      timeValid: Bool = true) throws -> SportUpcomingItem {
        try decode(["source": source, "listed": false, "timeValid": timeValid, "id": id ?? self.id, "league": "NFL",
                    "start": now.timeIntervalSince1970 * 1000 + 14 * 86_400_000, "status": "scheduled", "freshness": "unavailable",
                    "title": sides.joined(separator: " v "), "competitors": sides.map { ["name": $0] }, "followed": true,
                    "channels": [Any]()])
    }

    private func rule(_ id: Int = 7, kind: String = "game", on: Bool = true, waiting: Bool? = true, upcoming: Int = 0) -> RecordingRule {
        RecordingRule(id: id, kind: kind, match: "Packers v Bears", enabled: on, upcoming: upcoming, gameId: self.id, waiting: waiting)
    }

    private func schedule(rule: Int?, status: String = "scheduled") throws -> ScheduledRecording {
        var json: [String: Any] = ["id": 31, "title": "Packers v Bears", "channel_name": "ESPN HD", "program_start": 1, "program_end": 2,
                                   "status": status, "gameId": id]
        json["rule_id"] = rule
        return try decode(json)
    }

    private func press(_ record: SportPlannedRecord, _ item: SportUpcomingItem, _ planned: SportScheduleRules.Planned = .schedule,
                       answered: SportFutureRecord.Answer? = nil) -> SportPlannedRecord.Press {
        record.press(item.game, planned: planned, answered: answered, now: now)
    }

    func testASeasonGameAsksToRecordWhenItIsListed() throws {
        let nothing = SportPlannedRecord(rules: [], schedules: [])
        let game = try item()
        XCTAssertEqual(press(nothing, game), .ask(nothing.card(game.game), .record))
        XCTAssertNil(nothing.mark(game.game, answered: nil))
    }

    /// After a relaunch only the server's rules know: the ring is there and the press offers Don't record it.
    func testAGameWithItsOwnRuleIsMarkedAndOffersToStop() throws {
        let game = try item()
        for set in [rule(), rule(waiting: false, upcoming: 1)] {
            let record = SportPlannedRecord(rules: [set], schedules: [])
            XCTAssertEqual(record.mark(game.game, answered: nil), .willRecord)
            guard case .ask(let card, let offer) = press(record, game) else { return XCTFail("asks") }
            XCTAssertEqual(offer, .cancel(ruleId: 7))
            XCTAssertEqual(card.recordWhenListed?.ruleId, 7)
        }
        let booked = try SportPlannedRecord(rules: [rule(waiting: false, upcoming: 1)], schedules: [schedule(rule: 7)])
        guard case .ask(_, .cancel(ruleId: 7)) = press(booked, game) else { return XCTFail("its own rule's booking stops with the rule") }
    }

    func testARuleThatWillNotRecordIsNotShownAsSet() throws {
        let game = try item()
        let cases: [(String, [RecordingRule], Set<String>)] = [
            ("off", [rule(on: false)], []), ("cancelled by the viewer", [rule(waiting: false)], []),
            ("being removed here", [rule()], ["rule:7"]), ("a team's", [rule(kind: "team")], []),
        ]
        for (why, rules, hidden) in cases {
            let record = SportPlannedRecord(rules: rules, schedules: [], hidden: hidden)
            XCTAssertNil(record.mark(game.game, answered: nil), why)
            guard case .ask(_, .record) = press(record, game) else { return XCTFail(why) }
        }
    }

    /// Record every game (or a schedule someone made) has it: the ring, and never a second rule for it.
    func testAGameSomethingElseRecordsSaysSo() throws {
        let game = try item()
        for maker in [2, nil] {
            let record = try SportPlannedRecord(rules: [], schedules: [schedule(rule: maker)])
            XCTAssertEqual(record.mark(game.game, answered: nil), .willRecord)
            XCTAssertEqual(press(record, game), .booked(channel: "ESPN HD"))
        }
        let cancelled = try SportPlannedRecord(rules: [], schedules: [schedule(rule: 2, status: "cancelled")])
        XCTAssertNil(cancelled.mark(game.game, answered: nil))
        let hidden = try SportPlannedRecord(rules: [], schedules: [schedule(rule: 2)], hidden: ["schedule:31"])
        XCTAssertNil(hidden.mark(game.game, answered: nil))
        XCTAssertEqual(SportPlannedRecord.bookedWords(channel: "ESPN HD"), "It records on ESPN HD. You can change it in Recordings.")
        XCTAssertEqual(SportPlannedRecord.bookedWords(channel: ""), "You can change it in Recordings.")
    }

    /// This device's answer shows at once, before the rules are read again.
    func testAnAnswerOnThisDeviceCountsUntilTheRulesAreRead() throws {
        let game = try item()
        let before = SportPlannedRecord(rules: [], schedules: []), after = SportPlannedRecord(rules: [rule()], schedules: [])
        let set = SportFutureRecord.Answer(basis: nil, rule: 7), stopped = SportFutureRecord.Answer(basis: 7, rule: nil)
        XCTAssertEqual(before.mark(game.game, answered: set), .willRecord)
        XCTAssertNil(after.mark(game.game, answered: stopped))
        guard case .ask(_, .record) = press(after, game, answered: stopped) else { return XCTFail("can be set again") }
    }

    func testARaceWeekendOrTournamentSaysWhyNot() throws {
        let race = try item("calendar", id: "cal:F1:700", sides: [])
        let record = SportPlannedRecord(rules: [], schedules: [])
        XCTAssertEqual(press(record, race, .calendar), .notYet("You can record this event closer to the day, once it's on the Sport page."))
        XCTAssertEqual(press(record, try item(sides: ["Packers"])), .notYet(SportFrontBannerRules.notYetWords), "no second side yet")
    }

    func testARowCarriesItsPlannedMark() throws {
        let context = SportScheduleRules.Context(now: now), record = SportPlannedRecord(rules: [rule()], schedules: [])
        let rows = SportScheduleRules.rows(.following, upcoming: [try item(), try item("calendar", id: "cal:F1:700", sides: [])],
                                           frontGames: [], context: context, mark: { _ in nil },
                                           plannedMark: { record.mark($0, answered: nil) })
        XCTAssertEqual(rows.first { $0.id == id }?.mark, .willRecord)
        XCTAssertEqual(rows.count, 2)
        XCTAssertNil(rows.first { $0.planned == .calendar }?.mark)
    }

    /// A game whose time is to be decided: Record says its day, never the stand-in time.
    func testRecordSaysTheDayAloneWhenTheTimeIsNotSet() throws {
        let game = try item(timeValid: false).game
        let header = { (known: Bool) in
            RecordPlan.when(RecordRequest(title: game.title, airings: [], listing: .init(game: game, offer: .record, timeKnown: known)),
                            airing: nil, now: self.now)
        }
        let day = try XCTUnwrap(header(false)), full = try XCTUnwrap(header(true))
        XCTAssertFalse(day.contains("·"), day)
        XCTAssertTrue(full.hasPrefix(day + " · "), full)
    }

    /// Codex R1: the header says the row's own day and time (the server's zone), whatever this device's zone is.
    func testRecordSaysTheRowsDayInTheRowsTimeZone() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-03-27T20:30:00Z"))
        let west = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles")), east = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let game: SportsGame = try decode(["id": id, "league": "NFL", "start": start.timeIntervalSince1970 * 1000, "status": "scheduled",
                                           "title": "Packers v Bears", "competitors": [["name": "Packers"], ["name": "Bears"]],
                                           "channels": [Any]()])
        func header(_ zone: TimeZone, known: Bool) throws -> String {
            try XCTUnwrap(RecordPlan.when(RecordRequest(title: game.title, airings: [], listing: .init(
                game: game, offer: .record, timeKnown: known, timeZone: zone)), airing: nil, now: now))
        }
        for known in [true, false] {
            XCTAssertTrue(try header(west, known: known).contains("27"), "Saturday 27 in Los Angeles")
            XCTAssertTrue(try header(east, known: known).contains("28"), "Sunday 28 in Tokyo")
        }
        XCTAssertNotEqual(try header(west, known: true).components(separatedBy: " · ").last,
                          try header(east, known: true).components(separatedBy: " · ").last, "the time too")
    }

    // MARK: The rules read while Coming up is open (Codex R1)

    /// A server whose rule can be deleted elsewhere; its first answer to a rules read can be slow, with what was set when asked.
    private func server(rule set: Locked<Bool>, reads: Locked<Int>, slowFirst: TimeInterval = 0) throws -> LocalHTTPServer {
        let id = id
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/rules"):
                reads.value += 1
                var answer = LocalHTTPServer.Response.json(set.value
                    ? #"[{"id":7,"kind":"game","match":"Packers v Bears","enabled":true,"gameId":"\#(id)","waiting":true}]"# : "[]")
                if reads.value == 1 { answer.delay = slowFirst }
                return answer
            case ("DELETE", "/api/recordings/rules/7"): return .json(#"{"error":"Rule not found"}"#, status: 404)
            case ("GET", "/api/recordings"), ("GET", "/api/recordings/scheduled"): return .json("[]")
            default: return .notFound
            }
        }
    }

    private func model(_ http: LocalHTTPServer) throws -> BrowseModel {
        BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
    }

    private func waitUntil(_ done: () -> Bool) async {
        for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Another device deletes the rule while Coming up stays open: the ring goes and Record is offered again.
    func testARuleDeletedOnAnotherDeviceClearsItsRowWhileTheListIsOpen() async throws {
        let set = Locked(true), reads = Locked(0)
        let http = try server(rule: set, reads: reads)
        defer { http.stop() }
        let browse = try model(http), kept = SportPlannedAnswers(), game = try item()
        let answers = [id: SportFutureRecord.Answer(basis: nil, rule: 7)] // set on this device
        func record() -> SportPlannedRecord { SportPlannedRecord(rules: browse.recordingStore.rules, schedules: []) }
        func mark() -> PigRecordingState? { record().mark(game.game, answered: kept.pending(answers[id], for: id)) }
        XCTAssertEqual(mark(), .willRecord, "at once, before any read")
        let open = Task { await kept.keepReading(every: .milliseconds(50), answers: { answers }, rules: { await browse.readRules() }) }
        defer { open.cancel() }
        await waitUntil { browse.recordingStore.rules.count == 1 }
        XCTAssertEqual(mark(), .willRecord)
        set.value = false
        await waitUntil { mark() == nil }
        XCTAssertNil(mark())
        guard case .ask(_, .record) = press(record(), game, answered: kept.pending(answers[id], for: id)) else {
            return XCTFail("can be set again")
        }
    }

    /// The opening's slow read, overtaken by the one after an answer, must not bring that answer back once settled.
    func testAnOvertakenReadSettlesNothing() async throws {
        let set = Locked(false), reads = Locked(0)
        let http = try server(rule: set, reads: reads, slowFirst: 1.5)
        defer { http.stop() }
        let browse = try model(http), kept = SportPlannedAnswers()
        let opening = Task { await kept.read(answers: [:], rules: { await browse.readRules() }) }
        await waitUntil { reads.value == 1 }
        set.value = true
        let answer = SportFutureRecord.Answer(basis: nil, rule: 7)
        await kept.read(answers: [id: answer], rules: { await browse.readRules() })
        XCTAssertNil(kept.pending(answer, for: id), "the rules have it")
        await opening.value
        XCTAssertNil(kept.pending(answer, for: id), "still settled after the older read came back")
        XCTAssertEqual(browse.recordingStore.rules.count, 1)
    }

    /// Don't record it for a rule already gone is done, not an error that leaves the ring.
    func testStoppingARuleAlreadyDeletedIsDone() async throws {
        let http = try server(rule: Locked(false), reads: Locked(0))
        defer { http.stop() }
        let browse = try model(http)
        let done = await browse.deleteRule(id: 7)
        XCTAssertTrue(done)
        XCTAssertNil(browse.actionError)
    }
}
