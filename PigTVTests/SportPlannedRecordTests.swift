import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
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

    // MARK: The rules read while Coming up is open (Codex R1, R2)

    /// A server's rule for the game: its id (nil: none), so another device can delete or replace it; every call logged. The first
    /// answer to a rules read can be slow, with what was set when asked.
    private final class Rules: @unchecked Sendable {
        let set: Locked<Int?>, reads = Locked(0), log = Locked<[String]>([])
        init(_ id: Int?) { set = Locked(id) }
    }

    private func server(_ rules: Rules, slowFirst: TimeInterval = 0) throws -> LocalHTTPServer {
        let game = id
        @Sendable func json(_ id: Int) -> String {
            #"{"id":\#(id),"kind":"game","match":"Packers v Bears","enabled":true,"gameId":"\#(game)","waiting":true}"#
        }
        return try LocalHTTPServer { request in
            rules.log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/rules"):
                rules.reads.value += 1
                var answer = LocalHTTPServer.Response.json(rules.set.value.map { "[\(json($0))]" } ?? "[]")
                if rules.reads.value == 1 { answer.delay = slowFirst }
                return answer
            case ("POST", "/api/recordings/rules"): // the server answers the game's rule when it has one
                let now = rules.set.value ?? 8
                rules.set.value = now
                return .json(json(now))
            case ("DELETE", "/api/recordings/rules/7"):
                guard rules.set.value == 7 else { return .json(#"{"error":"Rule not found"}"#, status: 404) }
                rules.set.value = nil
                return .json(#"{"success":true,"cancelled":0}"#)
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

    private func held(_ browse: BrowseModel) -> SportPlannedRecord {
        let store = browse.recordingStore
        return SportPlannedRecord(rules: store.rules, schedules: [], hidden: store.pendingRemovals.union(store.tombstones.keys))
    }

    /// Another device deletes the rule while Coming up stays open: the ring goes and Record is offered again, and the game's
    /// near-window card (no listing, no rule on it) does not bring it back.
    func testARuleDeletedOnAnotherDeviceStaysGoneAlsoOnceTheGameIsNear() async throws {
        let rules = Rules(7)
        let http = try server(rules)
        defer { http.stop() }
        let browse = try model(http), presenter = SportPresenter(app: AppModel()), game = try item().game
        presenter.noteFuture(game, rule: 7, planned: true) // set on this device
        func mark() -> PigRecordingState? { held(browse).mark(game, answered: presenter.futureAnswer(game)) }
        XCTAssertEqual(mark(), .willRecord, "at once, before any read")
        let open = Task { await SportPresenter.keepReadingRules(presenter, browse: browse, every: .milliseconds(50)) }
        defer { open.cancel() }
        await waitUntil { browse.recordingStore.rules.count == 1 }
        XCTAssertEqual(mark(), .willRecord)
        rules.set.value = nil
        await waitUntil { mark() == nil }
        XCTAssertNil(mark())
        XCTAssertEqual(held(browse).press(game, planned: .schedule, answered: presenter.futureAnswer(game), now: now),
                       .ask(game, .record), "can be set again")
        XCTAssertNil(SportFutureRecord.waiting(game, answered: presenter.futureAnswer(game)), "nor on its near-window card")
    }

    /// A near card's answer stays until its card is drawn again (the front page is read less often), unless its rule has gone.
    func testANearCardsAnswerStaysWhileItsRuleRecords() async throws {
        let rules = Rules(7)
        let http = try server(rules)
        defer { http.stop() }
        let browse = try model(http), presenter = SportPresenter(app: AppModel()), game = try item().game
        presenter.noteFuture(game, rule: 7)
        await presenter.readRules(browse)
        XCTAssertEqual(presenter.futureAnswer(game)?.rule, 7)
        rules.set.value = nil
        await presenter.readRules(browse)
        XCTAssertNil(presenter.futureAnswer(game))
    }

    /// A season game set here comes near on a card read before that: it stays set until its card has been read again; then the
    /// answer goes, so a later deletion elsewhere cannot be hidden by it, even with Coming up closed.
    func testASeasonGamesAnswerOutlivesAnOlderNearCardThenGoes() async throws {
        let http = try server(Rules(7))
        defer { http.stop() }
        let browse = try model(http), presenter = SportPresenter(app: AppModel()), game = try item().game
        presenter.plannedKept = .milliseconds(600)
        presenter.noteFuture(game, rule: 7, planned: true)
        await presenter.readRules(browse)
        XCTAssertEqual(SportFutureRecord.waiting(game, answered: presenter.futureAnswer(game)), 7, "its older near card is still marked")
        await waitUntil { presenter.futureAnswer(game) == nil }
        XCTAssertNil(presenter.futureAnswer(game))
        XCTAssertEqual(held(browse).mark(game, answered: nil), .willRecord, "Coming up has it from the rules")
    }

    /// The opening's slow read, overtaken by the one after an answer, says nothing of that answer.
    func testAnOvertakenReadIsNotPublished() async throws {
        let rules = Rules(nil)
        let http = try server(rules, slowFirst: 1.5)
        defer { http.stop() }
        let browse = try model(http)
        let opening = Task { await browse.readRules() }
        await waitUntil { rules.reads.value == 1 }
        rules.set.value = 7
        let later = await browse.readRules(), first = await opening.value
        XCTAssertEqual(later, .published)
        XCTAssertEqual(first, .superseded)
        XCTAssertEqual(browse.recordingStore.rules.map(\.id), [7])
    }

    /// Codex R2: Record pressed inside the Undo of this game's own rule: that removal is finished first, so its DELETE never
    /// takes the rule Record sets.
    func testRecordDuringTheRulesUndoOutlivesTheRemoval() async throws {
        let suite = "planned-undo", rules = Rules(7)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let http = try server(rules)
        defer { http.stop() }
        let browse = try model(http), game = try item().game
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        await browse.reloadRules()
        let undo = AppPresenter()
        undo.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        browse.removeRuleWithUndo(try XCTUnwrap(browse.recordingStore.rules.first), presenter: undo)
        let added = SportFutureRecord.Answer(basis: nil, rule: 7) // this device set it, and still holds that answer
        XCTAssertNil(held(browse).mark(game, answered: added), "being removed: not marked")
        let request = browse.recordRequest(listing: held(browse).card(game), answered: held(browse).current(added), now: now)
        XCTAssertEqual(request?.listing?.offer, .record, "Record opens on Record, not on stopping the rule being removed")
        let made = await browse.addGameRule(game)
        XCTAssertEqual(made, 8, "a new rule, after the old one went")
        undo.commitPendingUndo()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(rules.set.value, 8, "still set: \(rules.log.value)")
        XCTAssertEqual(rules.log.value.filter { $0.hasPrefix("DELETE") }.count, 1)
    }

    /// Don't record it for a rule already gone is done; when another device set the game again, that is said instead.
    func testStoppingARuleAlreadyDeleted() async throws {
        let rules = Rules(nil)
        let http = try server(rules)
        defer { http.stop() }
        let browse = try model(http)
        let gone = await browse.deleteRule(id: 7, game: id)
        XCTAssertTrue(gone)
        XCTAssertNil(browse.actionError)
        rules.set.value = 9
        let replaced = await browse.deleteRule(id: 7, game: id)
        XCTAssertFalse(replaced)
        XCTAssertEqual(browse.actionError, PageWords.recordSetAgain)
        XCTAssertEqual(rules.set.value, 9, "left as it is")
    }

    /// Codex fix check: the read after the 404 overtaken by a newer one still finds the replacement.
    func testAReplacementIsFoundWhenTheReadAfterIsOvertaken() async throws {
        let rules = Rules(9)
        let http = try server(rules, slowFirst: 1.5)
        defer { http.stop() }
        let browse = try model(http)
        let stop = Task { await browse.deleteRule(id: 7, game: id) }
        await waitUntil { rules.reads.value == 1 }
        let poll = await browse.readRules()
        XCTAssertEqual(poll, .published)
        let stopped = await stop.value
        XCTAssertFalse(stopped)
        XCTAssertEqual(browse.actionError, PageWords.recordSetAgain)
    }
}
