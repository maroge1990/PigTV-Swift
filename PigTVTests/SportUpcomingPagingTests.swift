import XCTest
@testable import GuideUI
@testable import PigBase
@testable import RecordingsCore
@testable import SportCore
@testable import SportUI

/// #437 (1.20.0, server C-AC `sportUpcoming`): Upcoming to the end of each followed season, paged. The page loader (first
/// page, next by cursor, stop at null, dedupe across pages, a new query starts again, 404 or no flag keeps today's
/// Upcoming, a refused cursor restarts once), the decoding of `schedule` and `calendar` cards (missing optionals,
/// `timeValid: false`) and their rows. Before 1.20.0 none of these existed (these tests do not compile on 1.19.0).
@MainActor
final class SportUpcomingPagingTests: XCTestCase {
    /// Fri 5 Mar 2027 09:00 Sydney (AEDT, UTC+11).
    static let now = Date(timeIntervalSince1970: 1_804_197_600)
    static let sydney = TimeZone(identifier: "Australia/Sydney")!
    static let hour: Double = 3_600_000
    static let day: Double = 24 * hour
    static var nowMs: Double { now.timeIntervalSince1970 * 1000 }

    private var context: SportScheduleRules.Context {
        SportScheduleRules.Context(labels: ["F1": "Formula 1"], timeZone: Self.sydney, now: Self.now,
                                   sport: { $0 == "F1" ? "Motor racing" : $0 == "NFL" ? "American football" : $0 })
    }

    // MARK: Fixtures

    private static func decode<T: Decodable>(_ json: Any, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// A C-AC `schedule` card as the contract draws it: no progress, availability, airings or competitor ids.
    private static func scheduleJSON(_ id: String, start: Double, sides: [(String, String?)] = [("Packers", "/api/logo/espn-gb"), ("Bears", nil)],
                                     extra: [String: Any] = [:]) -> [String: Any] {
        var json: [String: Any] = [
            "source": "schedule", "listed": false, "id": id, "league": "NFL", "start": start, "end": NSNull(),
            "status": "scheduled", "freshness": "unavailable", "title": sides.map(\.0).joined(separator: " v "),
            "competitors": sides.enumerated().map { index, side -> [String: Any] in
                var out: [String: Any] = ["name": side.0, "abbreviation": String(side.0.prefix(3)).uppercased(),
                                          "homeAway": index == 0 ? "home" : "away"]
                out["logo"] = side.1 ?? NSNull()
                return out
            },
            "venue": NSNull(), "followed": true, "followedSides": [0], "competitionLogo": "/api/logo/nfl", "channels": [Any](),
        ]
        for (key, value) in extra { json[key] = value }
        return json
    }

    private static func calendarJSON(_ id: String, title: String, start: Double, end: Double?) -> [String: Any] {
        ["source": "calendar", "listed": false, "id": id, "league": "F1", "title": title, "start": start,
         "end": end ?? NSNull(), "status": "scheduled", "competitors": [Any](), "venue": NSNull(), "followed": true,
         "competitionLogo": "/api/logo/f1", "channels": [Any]()]
    }

    /// A near-window card: a full C-O card (`/front`'s own), with its channel.
    private static func scoreboardJSON(_ id: String, start: Double, followed: Bool = true) -> [String: Any] {
        ["source": "scoreboard", "listed": true, "id": id, "league": "NFL", "title": "Chiefs v Bills", "start": start,
         "end": NSNull(), "competitors": [["id": "12", "name": "Chiefs", "logo": NSNull()], ["id": "2", "name": "Bills", "logo": NSNull()]],
         "status": "scheduled", "freshness": "fresh", "progress": [String: Any](), "availability": "matched",
         "broadcastStatus": "scheduled",
         "channels": [["sourceId": 1, "id": "pos_5", "name": "ESPN HD", "start": start, "end": start + 3 * hour]],
         "events": [[String: Any]](), "canWatch": false, "followed": followed]
    }

    private static func item(_ json: [String: Any]) -> SportUpcomingItem { try! decode(json) }

    private static func schedule(_ id: String, start: Double) -> SportUpcomingItem { item(scheduleJSON(id, start: start)) }

    private static func page(_ items: [SportUpcomingItem], next: String? = nil, complete: Bool = true) -> SportUpcomingPage {
        SportUpcomingPage(items: items, nextCursor: next, complete: complete)
    }

    /// A server answering from `answer`, recording every ask.
    private final class Server {
        var calls: [(query: SportUpcomingQuery, cursor: String?)] = []
        var answer: (SportUpcomingQuery, String?) throws -> SportUpcomingPage

        init(_ answer: @escaping (SportUpcomingQuery, String?) throws -> SportUpcomingPage) { self.answer = answer }

        @MainActor func loader() -> SportUpcomingLoader {
            SportUpcomingLoader(fetch: { query, cursor in
                self.calls.append((query, cursor))
                return try self.answer(query, cursor)
            })
        }
    }

    // MARK: Decoding

    func testAScheduleCardWithoutTheScoreboardFieldsDecodesAsAPlannedGame() throws {
        let start = Self.nowMs + 21 * Self.day
        let item: SportUpcomingItem = try Self.decode(Self.scheduleJSON("espn:football/nfl:9001", start: start))
        XCTAssertEqual(item.source, .schedule)
        XCTAssertTrue(item.planned)
        XCTAssertFalse(item.listed)
        XCTAssertTrue(item.timeValid, "absent timeValid: the time is known")
        XCTAssertEqual(item.id, "espn:football/nfl:9001")
        XCTAssertEqual(item.game.start, start)
        XCTAssertNil(item.game.end)
        XCTAssertEqual(item.game.competitors.map(\.name), ["Packers", "Bears"])
        XCTAssertEqual(item.game.competitors.first?.cachedLogo, "/api/logo/espn-gb")
        XCTAssertEqual(item.game.competitors.first?.abbreviation, "PAC")
        XCTAssertEqual(Set(item.game.competitors.map(\.id)).count, 2, "each side has its own id")
        XCTAssertTrue(item.game.channels.isEmpty)
        XCTAssertEqual(item.game.followed, true)
        XCTAssertEqual(item.game.followedSides, [0])
        XCTAssertEqual(item.game.cachedCompetitionLogo, "/api/logo/nfl")
        XCTAssertNil(item.game.venueName)
    }

    func testTimeToBeDecidedAndMissingOptionalsNeverFailTheCard() throws {
        var json = Self.scheduleJSON("espn:football/nfl:9002", start: Self.nowMs + 28 * Self.day)
        for key in ["end", "venue", "followedSides", "competitionLogo", "title", "freshness", "status", "channels", "listed"] {
            json.removeValue(forKey: key)
        }
        json["timeValid"] = false
        json["somethingNew"] = ["nested": 1]
        json["followed"] = "yes"  // of another type: absent
        let item: SportUpcomingItem = try Self.decode(json)
        XCTAssertFalse(item.timeValid)
        XCTAssertFalse(item.listed, "no channels: not listed")
        XCTAssertEqual(item.game.title, "Packers v Bears", "a missing title is the two sides")
        XCTAssertEqual(item.game.status, "scheduled")
        XCTAssertNil(item.game.followed)
        XCTAssertNil(item.game.cachedCompetitionLogo)
    }

    func testACalendarCardIsTheEventWithItsDates() throws {
        let start = Self.nowMs + 14 * Self.day
        let item: SportUpcomingItem = try Self.decode(Self.calendarJSON("cal:F1:600", title: "Monaco Grand Prix",
                                                                        start: start, end: start + 2 * Self.day))
        XCTAssertEqual(item.source, .calendar)
        XCTAssertTrue(item.planned)
        XCTAssertEqual(item.game.title, "Monaco Grand Prix")
        XCTAssertTrue(item.game.competitors.isEmpty)
        XCTAssertEqual(item.game.end, start + 2 * Self.day)
    }

    func testANearWindowCardDecodesAsTheFrontPagesCard() throws {
        let json = Self.scoreboardJSON("espn:football/nfl:406", start: Self.nowMs + Self.hour)
        let item: SportUpcomingItem = try Self.decode(json)
        let card: SportsGame = try Self.decode(json)
        XCTAssertEqual(item.game, card)
        XCTAssertEqual(item.source, .scoreboard)
        XCTAssertFalse(item.planned)
        XCTAssertTrue(item.listed)
    }

    func testAPageSkipsABadItemAndReadsItsDefaults() throws {
        let json: [String: Any] = [
            "now": Self.nowMs, "timezone": "Australia/Sydney", "spoilerFree": false, "horizon": Self.nowMs + 72 * Self.hour,
            "items": [Self.scheduleJSON("espn:football/nfl:9001", start: Self.nowMs + 21 * Self.day), ["source": "schedule"], 42],
            "nextCursor": NSNull(), "another": true,
        ]
        let page: SportUpcomingPage = try Self.decode(json)
        XCTAssertEqual(page.items.map(\.id), ["espn:football/nfl:9001"], "an item with no id is skipped, never the page")
        XCTAssertTrue(page.complete, "absent: complete")
        XCTAssertNil(page.nextCursor)
        XCTAssertEqual(page.horizon, Self.nowMs + 72 * Self.hour)
        let next: SportUpcomingPage = try Self.decode(["items": [Any](), "complete": false, "nextCursor": "abc"])
        XCTAssertFalse(next.complete)
        XCTAssertEqual(next.nextCursor, "abc")
    }

    func testTheQueryNamesTheScopeTheTeamAndTheCursor() {
        XCTAssertEqual(SportUpcomingQuery(scope: .following).items(cursor: nil), [URLQueryItem(name: "scope", value: "following")])
        XCTAssertEqual(SportUpcomingQuery(scope: .all, team: "Green Bay Packers").items(cursor: "c2"),
                       [URLQueryItem(name: "scope", value: "all"), URLQueryItem(name: "team", value: "Green Bay Packers"),
                        URLQueryItem(name: "cursor", value: "c2")])
        XCTAssertEqual(SportUpcomingPaging.path, "sports/upcoming")
    }

    // MARK: The loader

    func testTheFirstPageThenTheNextByCursorAndNoMoreAtNull() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = Server { _, cursor in cursor == nil ? Self.page([a], next: "c2") : Self.page([b]) }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(loader.phase, .loaded)
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertTrue(loader.hasMore)
        await loader.loadMore()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertFalse(loader.hasMore, "null: the last page")
        await loader.loadMore()
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, "c2"], "nothing asked past the last page")
        XCTAssertEqual(server.calls.map { $0.query.scope }, [.following, .following])
    }

    func testACardOnTwoPagesIsListedOnce() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let moved = Self.schedule("a", start: Self.nowMs + 5 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = Server { _, cursor in cursor == nil ? Self.page([a, a], next: "c2") : Self.page([moved, b]) }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        await loader.loadMore()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertEqual(SportUpcomingPaging.merged([a], [moved, b]).map(\.id), ["a", "b"])
    }

    func testANewTeamOrScopeStartsAgainFromTheFirstPage() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let t = Self.schedule("t", start: Self.nowMs + 60 * Self.day)
        let server = Server { query, cursor in
            query.team == nil ? Self.page([a], next: cursor == nil ? "c2" : nil) : Self.page([t])
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(server.calls.count, 2, "the same query, loaded, is not asked again")
        await loader.start(SportUpcomingQuery(scope: .following, team: "Green Bay Packers"))
        XCTAssertEqual(loader.items.map(\.id), ["t"], "the earlier query's pages are gone")
        XCTAssertEqual(server.calls.last?.cursor, nil)
        XCTAssertEqual(server.calls.last?.query.team, "Green Bay Packers")
        await loader.start(SportUpcomingQuery(scope: .all, team: "Green Bay Packers"))
        XCTAssertEqual(server.calls.last?.query.scope, .all)
        XCTAssertNil(server.calls.last?.cursor)
    }

    func testAServerWithoutTheRouteOrTheFlagKeepsTodaysUpcoming() async {
        let server = Server { _, _ in throw PigTVError.http(404) }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(loader.phase, .fallback)
        XCTAssertFalse(loader.paged)
        await loader.start(SportUpcomingQuery(scope: .all))
        XCTAssertEqual(server.calls.count, 1, "a 404 is not asked again")

        let off = SportUpcomingLoader(fetch: nil)
        XCTAssertEqual(off.phase, .fallback)
        await off.start(SportUpcomingQuery(scope: .following))
        XCTAssertFalse(off.paged)
        XCTAssertTrue(off.items.isEmpty)
    }

    func testAnotherFailureIsNotPagedAndIsAskedAgain() async {
        var fail = true
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let server = Server { _, _ in
            if fail { throw PigTVError.http(503) }
            return Self.page([a])
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(loader.phase, .failed)
        XCTAssertFalse(loader.paged, "the front page's rows stay")
        fail = false
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertEqual(loader.phase, .loaded)
    }

    func testARefusedCursorRestartsFromTheFirstPageOnce() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let server = Server { _, cursor in
            if cursor != nil { throw PigTVError.http(400) }
            return Self.page([a], next: "stale")
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, "stale", nil], "restarted from the first page")
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertTrue(loader.hasMore)
        await loader.loadMore()
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, "stale", nil, "stale"], "only once")
        XCTAssertFalse(loader.hasMore, "a second refusal stops the paging")
        XCTAssertEqual(loader.items.map(\.id), ["a"])
    }

    func testIncompleteIsKeptAcrossPages() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = Server { _, cursor in cursor == nil ? Self.page([a], next: "c2", complete: false) : Self.page([b]) }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertFalse(loader.complete)
        XCTAssertEqual(SportUpcomingPaging.incompleteWords, "Some games could not be loaded")
    }

    // MARK: Codex R1 (medium): the load-more trigger, a repeated cursor, a failed or missing later page

    /// A page of cards already listed that moves the cursor on: the trigger's key changes (the old key, the unique-item
    /// count, did not: a permanent spinner), so the next page is asked for and its card listed.
    func testAPageOfDuplicatesThatMovesTheCursorOnStillLoadsTheNext() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = Server { _, cursor in
            switch cursor {
            case nil: return Self.page([a], next: "c2")
            case "c2": return Self.page([a], next: "c3")
            default: return Self.page([b])
            }
        }
        let loader = server.loader()
        let query = SportUpcomingQuery(scope: .following)
        await loader.start(query)
        XCTAssertEqual(loader.moreKey, SportUpcomingMoreKey(query: query, cursor: "c2", revision: 1))
        await loader.loadMore()
        XCTAssertEqual(loader.items.map(\.id), ["a"], "nothing new on that page")
        XCTAssertEqual(loader.moreKey, SportUpcomingMoreKey(query: query, cursor: "c3", revision: 1), "the trigger fires again")
        await loader.loadMore()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertNil(loader.moreKey, "the last page: no trigger")
    }

    /// A cursor given again (the server going round) ends the paging instead of asking the same pages for ever.
    func testARepeatedCursorEndsThePaging() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let server = Server { _, _ in Self.page([a], next: "c2") }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertFalse(loader.hasMore, "c2 again: the end")
        XCTAssertNil(loader.moreKey)
        await loader.loadMore()
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, "c2"])
        XCTAssertEqual(loader.items.map(\.id), ["a"])
    }

    /// A later page that fails shows Try again (no spinner left turning): nothing is asked until it is pressed, and then
    /// the same cursor is asked again.
    func testAFailedLaterPageWaitsForTryAgain() async {
        var fail = true
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = Server { _, cursor in
            guard cursor != nil else { return Self.page([a], next: "c2") }
            if fail { throw PigTVError.http(503) }
            return Self.page([b])
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertTrue(loader.moreFailed)
        XCTAssertTrue(loader.hasMore, "the cursor is kept")
        XCTAssertEqual(loader.phase, .loaded, "the pages so far stay")
        await loader.loadMore()
        XCTAssertEqual(server.calls.count, 2, "nothing asked until Try again")
        fail = false
        await loader.retryMore()
        XCTAssertFalse(loader.moreFailed)
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, "c2", "c2"])
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertFalse(loader.hasMore)
    }

    /// A later page answered 404 (the route gone): `/front`'s Upcoming, as for a first page's 404.
    func testALaterPagesNotFoundFallsBackToTheFrontPage() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let server = Server { _, cursor in
            if cursor != nil { throw PigTVError.http(404) }
            return Self.page([a], next: "c2")
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertEqual(loader.phase, .fallback)
        XCTAssertFalse(loader.paged, "the front page's rows")
        XCTAssertFalse(loader.hasMore)
        XCTAssertFalse(loader.moreFailed)
        await loader.start(SportUpcomingQuery(scope: .all))
        XCTAssertEqual(server.calls.count, 2, "not asked again")
    }

    // MARK: Rows

    func testScheduleAndCalendarRowsHaveTheirDatesAndNoAction() {
        let tbd = Self.item(Self.scheduleJSON("espn:football/nfl:9002", start: Self.nowMs + 21 * Self.day,
                                              extra: ["timeValid": false]))
        let timed = Self.schedule("espn:football/nfl:9001", start: Self.nowMs + 14 * Self.day)
        let gp = Self.item(Self.calendarJSON("cal:F1:600", title: "Monaco Grand Prix", start: Self.nowMs + 14 * Self.day + Self.hour,
                                             end: Self.nowMs + 16 * Self.day))
        let rows = SportScheduleRules.rows(.following, upcoming: [tbd, gp, timed], frontGames: [], events: [], context: context,
                                           mark: { _ in .willRecord }, eventMark: { _ in nil })
        XCTAssertEqual(rows.map(\.id), ["espn:football/nfl:9001", "cal:F1:600", "espn:football/nfl:9002"], "soonest first")
        let dated = rows[2]
        XCTAssertEqual(dated.planned, .schedule)
        XCTAssertEqual(dated.day, "Fri 26 Mar")
        XCTAssertEqual(dated.time, "", "time to be decided: the date only")
        XCTAssertTrue(SportScheduleRules.speech(dated).hasPrefix("Fri 26 Mar, Packers v Bears"), SportScheduleRules.speech(dated))
        XCTAssertNil(dated.mark, "nothing to record yet")
        XCTAssertTrue(dated.sessions.isEmpty)
        XCTAssertEqual(dated.teams, ["Packers", "Bears"], "the team filter has its sides")
        XCTAssertFalse(rows[0].time.isEmpty, "a known time is shown")
        let calendar = rows[1]
        XCTAssertEqual(calendar.planned, .calendar)
        XCTAssertEqual(calendar.title, "Monaco Grand Prix")
        XCTAssertEqual(calendar.day, "Fri 19 Mar")
        XCTAssertEqual(calendar.time, "")
        XCTAssertEqual(calendar.subtitle, "19–21 Mar")
        XCTAssertEqual(calendar.art, .logo("/api/logo/f1"))
    }

    func testTheNearWindowUsesTheFrontPagesCardAndLeavesOutALiveOne() throws {
        let id = "espn:football/nfl:406"
        let near = Self.item(Self.scoreboardJSON(id, start: Self.nowMs + Self.hour))
        var fresh = Self.scoreboardJSON(id, start: Self.nowMs + Self.hour)
        fresh["recording"] = ["scheduleId": 7, "status": "scheduled"]
        let front: SportsGame = try Self.decode(fresh)
        var liveJSON = Self.scoreboardJSON("espn:football/nfl:407", start: Self.nowMs - Self.hour)
        liveJSON["status"] = "live"
        let live = Self.item(liveJSON)
        let rows = SportScheduleRules.rows(.following, upcoming: [near, live], frontGames: [front], events: [], context: context,
                                           mark: { SportHomeRules.mark($0, waiting: false) }, eventMark: { _ in nil })
        XCTAssertEqual(rows.map(\.id), [id], "nothing live in Upcoming")
        XCTAssertEqual(rows.first?.mark, .willRecord, "the front page's copy (its recording) is the one shown")
        XCTAssertNil(rows.first?.planned)
        XCTAssertEqual(rows.first?.sessions.count, 1)
    }

    /// Codex R2 (medium): a season-schedule card loaded while the pop-up is open whose game has since come into the near
    /// window with its channels: the front page's fresh card (the same id by contract) makes it an actionable row with
    /// its session and mark, never a planned (unrecordable) one.
    func testAScheduleItemThatEntersTheNearWindowBecomesActionable() throws {
        let id = "espn:football/nfl:9001"
        let start = Self.nowMs + 2 * Self.hour
        let planned = Self.item(Self.scheduleJSON(id, start: start))
        XCTAssertTrue(planned.planned)
        let before = SportScheduleRules.rows(.following, upcoming: [planned], frontGames: [], events: [], context: context,
                                             mark: { SportHomeRules.mark($0, waiting: false) }, eventMark: { _ in nil })
        XCTAssertEqual(before.first?.planned, .schedule, "not listed yet: planned")
        var listedJSON = Self.scoreboardJSON(id, start: start)
        listedJSON["recording"] = ["scheduleId": 9, "status": "scheduled"]
        let listed: SportsGame = try Self.decode(listedJSON)
        let after = SportScheduleRules.rows(.following, upcoming: [planned], frontGames: [listed], events: [], context: context,
                                            mark: { SportHomeRules.mark($0, waiting: false) }, eventMark: { _ in nil })
        XCTAssertEqual(after.map(\.id), [id], "one row")
        XCTAssertNil(after.first?.planned, "the front page's listed game: actionable")
        XCTAssertEqual(after.first?.sessions.count, 1, "its airing")
        XCTAssertEqual(after.first?.mark, .willRecord, "the front page's copy (its recording) is the one shown")
    }

    /// Codex fix check (low; fails before: the time showed): a day-only schedule item (`timeValid: false`) matched to the
    /// front page's next-round placeholder of the same id stays a planned row with the date only.
    func testADayOnlyItemMatchedToANextRoundPlaceholderKeepsTheDateOnly() throws {
        let id = "espn:football/nfl:9002"
        let start = Self.nowMs + 21 * Self.day
        let tbd = Self.item(Self.scheduleJSON(id, start: start, extra: ["timeValid": false]))
        var placeholderJSON = Self.scoreboardJSON(id, start: start)
        placeholderJSON["nextRound"] = true
        let placeholder: SportsGame = try Self.decode(placeholderJSON)
        let rows = SportScheduleRules.rows(.following, upcoming: [tbd], frontGames: [placeholder], events: [], context: context,
                                           mark: { _ in nil }, eventMark: { _ in nil })
        XCTAssertEqual(rows.map(\.id), [id])
        XCTAssertEqual(rows.first?.planned, .schedule, "a next round: planned")
        XCTAssertEqual(rows.first?.time, "", "time to be decided: the date only")
    }

    // MARK: The team filter's follow

    func testTheTeamFilterAsksForTheFollowsOwnName() throws {
        let follows: [SportFront.Follow] = try Self.decode([
            ["league": "NFL", "name": "Green Bay Packers", "logo": "/api/logo/espn-gb", "state": "next"],
            ["league": "NFL", "name": "Kansas City Chiefs", "logo": NSNull(), "state": "none"],
            ["league": "AFL", "name": "Collingwood", "logo": NSNull(), "state": "none"],
        ])
        let packers = Self.schedule("p", start: Self.nowMs + Self.day).game
        let chiefs = Self.item(Self.scheduleJSON("k", start: Self.nowMs + Self.day, sides: [("Chiefs", nil), ("Bills", nil)])).game
        var afl = Self.scheduleJSON("c", start: Self.nowMs + Self.day, sides: [("Collingwood", nil), ("Carlton", nil)])
        afl["league"] = "AFL"
        let pies = Self.item(afl).game
        let games = [packers, chiefs, pies]
        XCTAssertEqual(SportUpcomingPaging.followName(team: "Packers", games: games, follows: follows), "Green Bay Packers", "by logo")
        XCTAssertEqual(SportUpcomingPaging.followName(team: "Chiefs", games: games, follows: follows), "Kansas City Chiefs",
                       "the one follow whose name holds it")
        XCTAssertEqual(SportUpcomingPaging.followName(team: "Collingwood", games: games, follows: follows), "Collingwood")
        XCTAssertNil(SportUpcomingPaging.followName(team: "Bears", games: games, follows: follows), "not followed")
        XCTAssertNil(SportUpcomingPaging.followName(team: "Carlton", games: games, follows: follows))
    }

    /// Codex R1 (medium): "Panthers" in the NFL and the NRL, both followed: the team is resolved within the chosen sport
    /// and league (never the first game anywhere with that side), and the league goes with it (`league=`) when one is
    /// chosen. With neither chosen, which Panthers is meant cannot be told: the loaded pages are filtered instead.
    func testTheTeamFilterResolvesTheTeamWithinTheChosenLeague() throws {
        let follows: [SportFront.Follow] = try Self.decode([
            ["league": "NFL", "name": "Carolina Panthers", "logo": NSNull(), "state": "none"],
            ["league": "NRL", "name": "Penrith Panthers", "logo": NSNull(), "state": "none"],
        ])
        let nfl = Self.item(Self.scheduleJSON("espn:football/nfl:9201", start: Self.nowMs + 3 * Self.day,
                                              sides: [("Panthers", nil), ("Bears", nil)]))
        var nrlJSON = Self.scheduleJSON("espn:rugby-league/nrl:9301", start: Self.nowMs + 2 * Self.day,
                                        sides: [("Panthers", nil), ("Eels", nil)])
        nrlJSON["league"] = "NRL"
        let nrl = Self.item(nrlJSON)
        let rows = SportScheduleRules.rows(.following, upcoming: [nrl, nfl], frontGames: [], events: [], context: context,
                                           mark: { _ in nil }, eventMark: { _ in nil })
        let nrlRow = try XCTUnwrap(rows.first { $0.league == "NRL" })
        let nflRow = try XCTUnwrap(rows.first { $0.league == "NFL" })
        XCTAssertEqual(rows.first?.league, "NRL", "the NRL game comes first")
        func query(_ filter: SportScheduleRules.Filter) -> SportUpcomingQuery? {
            SportUpcomingPaging.teamQuery(scope: .following, filter: filter, rows: rows, follows: follows)
        }

        let inNFL = query(SportScheduleRules.Filter(sport: nflRow.sport, league: nflRow.competition, team: "Panthers"))
        XCTAssertEqual(inNFL, SportUpcomingQuery(scope: .following, team: "Carolina Panthers", league: "NFL"),
                       "the NFL's follow, never the NRL's listed first")
        XCTAssertEqual(inNFL?.items(cursor: nil), [URLQueryItem(name: "scope", value: "following"),
                                                   URLQueryItem(name: "league", value: "NFL"),
                                                   URLQueryItem(name: "team", value: "Carolina Panthers")])
        XCTAssertEqual(query(SportScheduleRules.Filter(sport: nrlRow.sport, league: nrlRow.competition, team: "Panthers")),
                       SportUpcomingQuery(scope: .following, team: "Penrith Panthers", league: "NRL"))
        XCTAssertEqual(query(SportScheduleRules.Filter(sport: nflRow.sport, team: "Panthers")),
                       SportUpcomingQuery(scope: .following, team: "Carolina Panthers"),
                       "the sport alone narrows it to one league; no league chosen, none sent")
        XCTAssertNil(query(SportScheduleRules.Filter(team: "Panthers")), "two leagues' Panthers: the loaded pages")
        XCTAssertNil(SportUpcomingPaging.followName(team: "Panthers", games: [nrl.game, nfl.game], follows: follows))
        XCTAssertNil(query(SportScheduleRules.Filter(sport: nflRow.sport, league: nflRow.competition)), "no team chosen")
    }

    // MARK: Codex R1 (high): Upcoming with an empty near window

    /// Nothing coming up in the next 72 hours: the Sport home asks Following's first page for one item; with cards in
    /// Coming up it asks nothing (the lane's button is there already).
    func testAnEmptyNearWindowAsksUpcomingForOneItemOfFollowing() {
        let probe = SportUpcomingPaging.probe(comingUp: 0)
        XCTAssertEqual(probe, SportUpcomingQuery(scope: .following, limit: 1))
        XCTAssertEqual(probe?.items(cursor: nil), [URLQueryItem(name: "scope", value: "following"),
                                                   URLQueryItem(name: "limit", value: "1")])
        XCTAssertNil(SportUpcomingPaging.probe(comingUp: 2), "Coming up has cards: nothing asked")
        XCTAssertTrue(SportUpcomingPaging.holdsLater(Self.page([Self.schedule("a", start: Self.nowMs + 9 * Self.day)])))
        XCTAssertFalse(SportUpcomingPaging.holdsLater(Self.page([])))
    }

    /// F1 between race weekends: games live, nothing in the near window, nothing to catch up on, but Upcoming holds the
    /// season's later games: Coming up is not left out by the sparse layout (#426), keeps its empty words and its button.
    func testAnEmptyComingUpStaysWithItsButtonWhenUpcomingHoldsLaterGames() {
        typealias Lane = SportHomeRules.Lane
        let lanes = SportHomeRules.lanes(catchUp: 0, live: 2, comingUp: 0, rows: 3, later: true)
        XCTAssertEqual(lanes, [Lane(column: .liveNow, span: 2, limit: 6), Lane(column: .comingUp, span: 1, limit: 3)])
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 2, comingUp: 0, rows: 3),
                       [Lane(column: .liveNow, span: 3, limit: 9)], "nothing later: Live now fills the page, as 1.19.0")
        XCTAssertTrue(SportHomeRules.lanes(catchUp: 0, live: 0, comingUp: 0, rows: 3, later: true).contains { $0.column == .comingUp })
        XCTAssertTrue(SportHomeRules.lanes(catchUp: 1, live: 0, comingUp: 0, rows: 3, later: true).contains { $0.column == .comingUp })
        XCTAssertTrue(SportHomeRules.opens(.comingUp, count: 0, later: true), "the empty lane's button opens Upcoming")
        XCTAssertFalse(SportHomeRules.opens(.comingUp, count: 0, later: false), "nothing later: words only, as 1.19.0")
        XCTAssertFalse(SportHomeRules.opens(.liveNow, count: 0, later: true))
        XCTAssertFalse(SportHomeRules.opens(.catchUp, count: 0, later: true))
        XCTAssertTrue(SportHomeRules.opens(.comingUp, count: 3, later: false))
        XCTAssertEqual(SportHomeRules.Column.comingUp.emptyWords, "Nothing coming up", "the lane keeps its empty words")
        XCTAssertFalse(SportHomeRules.pageEmpty(frontEmpty: true, catchUp: 0, live: 0, comingUp: 0, later: true),
                       "the lanes, not the page's empty state")
        XCTAssertTrue(SportHomeRules.pageEmpty(frontEmpty: true, catchUp: 0, live: 0, comingUp: 0, later: false))
    }

    // MARK: Codex R2 (medium): a refused cursor's restart outlives the footer's task

    /// A server whose first pages after the first one are answered late (and fail while `failRestart`).
    private final class SlowServer {
        var cursors: [String?] = []
        var failRestart = false
        let first: SportUpcomingPage
        let replacement: SportUpcomingPage

        init(first: SportUpcomingPage, replacement: SportUpcomingPage) {
            self.first = first
            self.replacement = replacement
        }

        @MainActor func loader() -> SportUpcomingLoader {
            SportUpcomingLoader(fetch: { _, cursor in
                self.cursors.append(cursor)
                if cursor != nil { throw PigTVError.http(400) }
                if self.cursors.count == 1 { return self.first }
                // A slow first page: a cancelled caller would end this sleep with CancellationError.
                try await Task.sleep(for: .milliseconds(150))
                if self.failRestart { throw PigTVError.http(503) }
                return self.replacement
            })
        }
    }

    /// The footer's task that met the refused cursor is cancelled (SwiftUI removed the footer) while the replacement
    /// first page is on its way: the loader's own restart goes on, the old pages stay on screen meanwhile, and the new
    /// pages replace them (R1's restart ran in that task: cancelled, it reset to `.idle` with no retry).
    func testARefusedCursorsRestartOutlivesACancelledCaller() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = SlowServer(first: Self.page([a], next: "stale"), replacement: Self.page([b], next: "c2"))
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        let footer = Task { await loader.loadMore() }
        while loader.restart == nil { await Task.yield() }
        footer.cancel()
        XCTAssertEqual(loader.phase, .loaded, "the pages so far stay while the restart runs")
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertTrue(loader.loadingMore, "the footer's spinner turns")
        await loader.restart?.value
        await footer.value
        XCTAssertEqual(loader.phase, .loaded, "never reset to idle")
        XCTAssertEqual(loader.items.map(\.id), ["b"], "the replacement first page")
        XCTAssertEqual(loader.nextCursor, "c2")
        XCTAssertFalse(loader.loadingMore)
        XCTAssertFalse(loader.moreFailed)
        XCTAssertEqual(server.cursors, [nil, "stale", nil])
    }

    /// The restart fails: the pages stay with Try again, which restarts again (never asks the refused cursor).
    func testAFailedRestartShowsTryAgain() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let b = Self.schedule("b", start: Self.nowMs + 11 * Self.day)
        let server = SlowServer(first: Self.page([a], next: "stale"), replacement: Self.page([b]))
        server.failRestart = true
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        await loader.loadMore()
        XCTAssertEqual(loader.phase, .loaded)
        XCTAssertEqual(loader.items.map(\.id), ["a"], "the pages stay")
        XCTAssertTrue(loader.moreFailed, "Try again")
        XCTAssertTrue(loader.hasMore, "the footer stays to hold it")
        XCTAssertFalse(loader.loadingMore)
        server.failRestart = false
        await loader.retryMore()
        XCTAssertEqual(server.cursors, [nil, "stale", nil, nil], "Try again restarts; the refused cursor is not asked again")
        XCTAssertEqual(loader.items.map(\.id), ["b"])
        XCTAssertFalse(loader.moreFailed)
    }

    // MARK: Codex R2 (high): a probe that failed never hides Upcoming

    private static let probeQuery = SportUpcomingQuery(scope: .following, limit: 1)

    private static func probe(_ fetch: @escaping SportUpcomingLoader.Fetch) async -> SportUpcomingPaging.ProbeAnswer? {
        await SportUpcomingPaging.probeAnswer(probeQuery, fetch: fetch)
    }

    /// A timeout or a 503 says nothing about later games: Coming up and its "All coming up" button stay (R1 hid them,
    /// and never asked again while the near window stayed empty).
    func testAFailedProbeKeepsUpcomingsEntry() async {
        let timedOut = await Self.probe { _, _ in throw URLError(.timedOut) }
        XCTAssertEqual(timedOut, SportUpcomingPaging.ProbeAnswer.failed)
        let busy = await Self.probe { _, _ in throw PigTVError.http(503) }
        XCTAssertEqual(busy, SportUpcomingPaging.ProbeAnswer.failed)
        XCTAssertTrue(SportUpcomingPaging.keepsEntry(.failed), "a failure keeps the lane and its button")
        let cancelled = await Self.probe { _, _ in throw CancellationError() }
        XCTAssertNil(cancelled, "a cancelled ask leaves the answer to the next probe")
    }

    /// Only a definite "nothing" hides it: an empty page that is complete, or a 404 (an older server).
    func testAnEmptyCompleteProbeOrA404HidesUpcomingsEntry() async throws {
        let empty = await Self.probe { _, _ in Self.page([], complete: true) }
        XCTAssertEqual(empty, SportUpcomingPaging.ProbeAnswer.page(Self.page([], complete: true)))
        XCTAssertFalse(SportUpcomingPaging.keepsEntry(try XCTUnwrap(empty)), "nothing later, for certain")
        let gone = await Self.probe { _, _ in throw PigTVError.http(404) }
        XCTAssertEqual(gone, SportUpcomingPaging.ProbeAnswer.missing)
        XCTAssertFalse(SportUpcomingPaging.keepsEntry(.missing))
        let later = await Self.probe { _, _ in Self.page([Self.schedule("a", start: Self.nowMs + 9 * Self.day)]) }
        XCTAssertTrue(SportUpcomingPaging.keepsEntry(try XCTUnwrap(later)))
    }

    /// An empty page with `complete: false` (a season could not be read): later games may be there, so the entry stays.
    func testAnEmptyIncompleteProbeKeepsUpcomingsEntry() async throws {
        let answer = await Self.probe { _, _ in Self.page([], complete: false) }
        XCTAssertTrue(SportUpcomingPaging.keepsEntry(try XCTUnwrap(answer)))
    }

    /// Each successful /front refresh while the near window stays empty is a new probe (R1's never changed, so a failed
    /// probe was never asked again); the same answer is the same probe; cards in Coming up: no probe.
    func testEachFrontRefreshWithAnEmptyNearWindowProbesAgain() {
        let first = Date(timeIntervalSince1970: 1_804_197_600)
        let second = first.addingTimeInterval(60)
        let before = SportUpcomingPaging.probe(comingUp: 0, refreshedAt: first)
        XCTAssertEqual(before?.query, Self.probeQuery)
        XCTAssertEqual(before, SportUpcomingPaging.probe(comingUp: 0, refreshedAt: first), "the same answer: not asked again")
        XCTAssertNotEqual(before, SportUpcomingPaging.probe(comingUp: 0, refreshedAt: second), "a refresh asks again")
        XCTAssertNil(SportUpcomingPaging.probe(comingUp: 2, refreshedAt: second), "Coming up has cards: nothing asked")
    }

    /// Inside the pop-up a failed first page (with no rows from the near window) offers Try again, which asks again.
    func testAFailedFirstPageOffersTryAgain() async {
        var fail = true
        let a = Self.schedule("a", start: Self.nowMs + 9 * Self.day)
        let server = Server { _, _ in
            if fail { throw PigTVError.http(503) }
            return Self.page([a])
        }
        let loader = server.loader()
        XCTAssertFalse(loader.firstPageFailed, "nothing asked yet")
        await loader.start(SportUpcomingQuery(scope: .following))
        XCTAssertTrue(loader.firstPageFailed)
        fail = false
        await loader.retryFirstPage()
        XCTAssertFalse(loader.firstPageFailed)
        XCTAssertEqual(loader.phase, .loaded)
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertEqual(server.calls.map { $0.cursor }, [nil, nil])

        let gone = Server { _, _ in throw PigTVError.http(404) }.loader()
        await gone.start(SportUpcomingQuery(scope: .following))
        XCTAssertFalse(gone.firstPageFailed, "a 404 is /front's Upcoming, not a failure")
    }

    // MARK: Codex fix check of the R2 fixes

    /// Fails before: the restarted list's new first page gave the refused cursor's value back, the trigger's identity was
    /// unchanged and the footer's finished task never asked again (the spinner stayed).
    func testARestartedFirstPageGivingTheSameCursorStillTriggersTheNextPage() {
        let query = SportUpcomingQuery(scope: .following)
        let first = SportUpcomingMoreKey(query: query, cursor: "c2", revision: 1)
        let afterRestart = SportUpcomingMoreKey(query: query, cursor: "c2", revision: 2)
        XCTAssertNotEqual(first, afterRestart, "a new first page is a new trigger, whatever its cursor")
        XCTAssertEqual(first, SportUpcomingMoreKey(query: query, cursor: "c2", revision: 1))
    }

    /// Fails before: the list showed the near window's rows alone when the season's first page failed (no Try again).
    func testAFailedFirstPageWithNearRowsStillOffersTryAgain() throws {
        let views = try SourceFiles.text("SportScheduleViews.swift")
        let rowsBranch = try XCTUnwrap(views.range(of: "if pages.firstPageFailed {\n"))
        let headings = try XCTUnwrap(views.range(of: "columnHeadings\n                ScrollViewReader"))
        XCTAssertLessThan(rowsBranch.lowerBound, headings.lowerBound, "Try again above the rows")
    }
}
