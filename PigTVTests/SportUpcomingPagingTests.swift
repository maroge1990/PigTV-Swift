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

    /// The same restart, as the list sees it: the new first page has the same cards and the same cursor, and still redraws
    /// the footer, whose trigger (`moreKey`) is a new one; without that the list would stop loading more.
    func testARestartWithTheSameCursorRedrawsTheFooter() async {
        let a = Self.schedule("a", start: Self.nowMs + 4 * Self.day)
        let server = Server { _, cursor in
            if cursor != nil { throw PigTVError.http(400) }
            return Self.page([a], next: "stale")
        }
        let loader = server.loader()
        await loader.start(SportUpcomingQuery(scope: .following))
        let before = loader.moreKey
        let redraws = await Invalidations.during(observing: [loader], reads: { _ = loader.moreKey }) { await loader.loadMore() }
        XCTAssertNotEqual(loader.moreKey, before)
        XCTAssertGreaterThan(redraws, 0)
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
        let rows = SportScheduleRules.rows(.following, upcoming: [tbd, gp, timed], frontGames: [], context: context,
                                           mark: { _ in .willRecord })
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
        let rows = SportScheduleRules.rows(.following, upcoming: [near, live], frontGames: [front], context: context,
                                           mark: { SportHomeRules.mark($0, waiting: false) })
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
        let before = SportScheduleRules.rows(.following, upcoming: [planned], frontGames: [], context: context,
                                             mark: { SportHomeRules.mark($0, waiting: false) })
        XCTAssertEqual(before.first?.planned, .schedule, "not listed yet: planned")
        var listedJSON = Self.scoreboardJSON(id, start: start)
        listedJSON["recording"] = ["scheduleId": 9, "status": "scheduled"]
        let listed: SportsGame = try Self.decode(listedJSON)
        let after = SportScheduleRules.rows(.following, upcoming: [planned], frontGames: [listed], context: context,
                                            mark: { SportHomeRules.mark($0, waiting: false) })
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
        let rows = SportScheduleRules.rows(.following, upcoming: [tbd], frontGames: [placeholder], context: context,
                                           mark: { _ in nil })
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
        let rows = SportScheduleRules.rows(.following, upcoming: [nrl, nfl], frontGames: [], context: context,
                                           mark: { _ in nil })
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

    // MARK: #544: All events filtered to one competition

    /// The menus offer a followed competition none of whose rows has loaded, and choosing it asks the server for it: before,
    /// the menus came from the loaded rows alone and only a followed team's query sent `league=`.
    func testAChosenCompetitionIsOfferedBeforeItsRowsAndAskedOfTheServer() {
        typealias Rules = SportScheduleRules
        let rows = Rules.rows(.all, upcoming: [Self.schedule("p", start: Self.nowMs + 4 * Self.day)], frontGames: [], context: context,
                              mark: { _ in nil })
        let offered = [Rules.Competition(league: "NFL", name: "NFL", sport: "American football"),
                       Rules.Competition(league: "BBL", name: "Big Bash", sport: "Cricket"),
                       Rules.Competition(league: "Cricket", name: "World Cup", sport: "Cricket"),
                       Rules.Competition(league: "Internationals", name: "World Cup", sport: "Football")]
        XCTAssertEqual(Rules.sports(rows, offered: offered), ["American football", "Cricket", "Football"])
        XCTAssertEqual(Rules.leagues(rows, Rules.Filter(sport: "Cricket"), offered: offered), ["Big Bash", "World Cup"])
        let bash = Rules.Filter(sport: "Cricket", league: "Big Bash")
        XCTAssertEqual(Rules.normalized(bash, rows: rows, offered: offered), bash, "kept with no row loaded")
        XCTAssertEqual(Rules.normalized(bash, rows: rows), Rules.Filter(), "not offered (Following): as before")

        func query(_ filter: Rules.Filter, _ scope: Rules.Scope = .all) -> SportUpcomingQuery? {
            SportUpcomingPaging.leagueQuery(scope: scope, filter: filter, offered: offered)
        }
        XCTAssertEqual(query(bash)?.items(cursor: nil), [URLQueryItem(name: "scope", value: "all"), URLQueryItem(name: "league", value: "BBL")])
        XCTAssertNil(query(bash, .following))
        XCTAssertNil(query(Rules.Filter(sport: "Cricket")), "no competition chosen")
        XCTAssertNil(query(Rules.Filter(league: "World Cup")), "two competitions of that name: the loaded pages")
        XCTAssertEqual(query(Rules.Filter(sport: "Football", league: "World Cup"))?.league, "Internationals")
    }

    /// Two followed competitions of one name (cricket's and football's internationals): each is offered with its sport, and
    /// choosing it asks for its own season. Fails before: one choice, which asked for neither.
    func testTwoCompetitionsOfOneNameAreOfferedApart() {
        typealias Rules = SportScheduleRules
        let offered = [Rules.Competition(league: "Cricket", name: "International (men)", sport: "Cricket"),
                       Rules.Competition(league: "Internationals", name: "International (men)", sport: "Football"),
                       Rules.Competition(league: "BBL", name: "Big Bash", sport: "Cricket")]
        XCTAssertEqual(Rules.leagueChoices([], Rules.Filter(), offered: offered),
                       ["International (men) · Cricket", "International (men) · Football", "Big Bash"])
        XCTAssertEqual(Rules.leagueChoices([], Rules.Filter(sport: "Cricket"), offered: offered), ["International (men)", "Big Bash"])
        let football = Rules.choosing(league: "International (men) · Football", in: Rules.Filter(), offered: offered)
        XCTAssertEqual(football, Rules.Filter(sport: "Football", league: "International (men)"))
        XCTAssertEqual(SportUpcomingPaging.leagueQuery(scope: .all, filter: football, offered: offered)?.league, "Internationals")
        XCTAssertEqual(Rules.choosing(league: "Big Bash", in: Rules.Filter(), offered: offered), Rules.Filter(league: "Big Bash"))
        XCTAssertEqual(Rules.choosing(league: nil, in: football, offered: offered), Rules.Filter(sport: "Football"))
        XCTAssertEqual(Rules.normalized(football, rows: [], offered: offered), football)
        XCTAssertEqual(Rules.normalized(Rules.Filter(league: "International (men)"), rows: [], offered: offered), Rules.Filter(),
                       "back to All sports: which of the two is no longer said")
    }

    /// A first page cancelled from below offers Try again. Fails before: the list waited for good.
    func testAFirstPageCancelledFromBelowOffersTryAgain() async {
        let bash = SportUpcomingQuery(scope: .all, league: "BBL")
        let loader = SportUpcomingLoader(fetch: { _, _ in throw URLError(.cancelled) })
        await loader.start(bash)
        XCTAssertFalse(loader.awaits(bash))
        XCTAssertTrue(loader.firstPageFailed)

        let later = SportUpcomingLoader(fetch: { _, cursor in
            guard cursor == nil else { throw URLError(.cancelled) }
            return Self.page([Self.schedule("a", start: Self.nowMs + 4 * Self.day)], next: "c2")
        })
        await later.start(bash)
        await later.loadMore()
        XCTAssertTrue(later.moreFailed, "a later page too")
    }

    /// The list waits (never "Nothing coming up") until the competition's first page has come.
    func testACompetitionsPagesAreAwaitedUntilTheFirstHasCome() async {
        let bash = SportUpcomingQuery(scope: .all, league: "BBL")
        let loader = SportUpcomingLoader(fetch: { _, _ in SportUpcomingPage(items: []) })
        XCTAssertTrue(loader.awaits(bash), "not asked for yet")
        await loader.start(bash)
        XCTAssertFalse(loader.awaits(bash))
        XCTAssertTrue(loader.awaits(SportUpcomingQuery(scope: .all, league: "NFL")), "another competition")
        XCTAssertFalse(SportUpcomingLoader(fetch: nil).awaits(bash), "a server without the route")
    }

    /// Codex (high): the filter cleared and chosen again while its request is on its way. Fails before: the request ran in
    /// the view's task, so the cancelled one reset the loader to `.idle` after the second ask had found it loading.
    func testACompetitionClearedAndChosenAgainStillLoads() async {
        let bash = SportUpcomingQuery(scope: .all, league: "BBL")
        var calls = 0
        let loader = SportUpcomingLoader(fetch: { _, _ in
            calls += 1
            try await Task.sleep(for: .milliseconds(100))
            return SportUpcomingPage(items: [Self.schedule("a", start: Self.nowMs + 4 * Self.day)])
        })
        let first = Task { await loader.start(bash) }
        while loader.phase != .loading { await Task.yield() }
        first.cancel()
        await loader.start(bash)
        await first.value
        XCTAssertEqual(loader.phase, .loaded)
        XCTAssertFalse(loader.awaits(bash))
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertEqual(calls, 1, "one request for the one choice")
    }

    /// Codex round 2 (high): the same with a later page on its way: its footer goes and another comes before the cancelled
    /// request has unwound. Fails before: the page was dropped with its cursor unchanged, so nothing asked for it again.
    func testALaterPageOutlivesItsFooter() async {
        let bash = SportUpcomingQuery(scope: .all, league: "BBL")
        let loader = SportUpcomingLoader(fetch: { _, cursor in
            guard cursor != nil else { return Self.page([Self.schedule("a", start: Self.nowMs + 4 * Self.day)], next: "c2") }
            try await Task.sleep(for: .milliseconds(100))
            return Self.page([Self.schedule("b", start: Self.nowMs + 11 * Self.day)])
        })
        await loader.start(bash)
        let footer = Task { await loader.loadMore() }
        while !loader.loadingMore { await Task.yield() }
        footer.cancel()
        await loader.start(bash)
        await loader.loadMore()
        await footer.value
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertFalse(loader.hasMore)
        XCTAssertFalse(loader.loadingMore)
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

    // MARK: Codex R2 (high): an ask that failed never hides Upcoming (the rest in SportHomeColumnsTests)

    private static func ask(_ fetch: @escaping SportUpcomingLoader.Fetch) async -> SportUpcomingPaging.ProbeAnswer? {
        await SportUpcomingPaging.probeAnswer(SportHomeTopUp.query, fetch: fetch)
    }

    func testTheHomesAskTellsAFailureFromNothing() async {
        let timedOut = await Self.ask { _, _ in throw URLError(.timedOut) }
        XCTAssertEqual(timedOut, SportUpcomingPaging.ProbeAnswer.failed)
        let busy = await Self.ask { _, _ in throw PigTVError.http(503) }
        XCTAssertEqual(busy, SportUpcomingPaging.ProbeAnswer.failed)
        let gone = await Self.ask { _, _ in throw PigTVError.http(404) }
        XCTAssertEqual(gone, SportUpcomingPaging.ProbeAnswer.missing, "an older server")
        let empty = await Self.ask { _, _ in Self.page([], complete: true) }
        XCTAssertEqual(empty, SportUpcomingPaging.ProbeAnswer.page(Self.page([], complete: true)))
        let cancelled = await Self.ask { _, _ in throw CancellationError() }
        XCTAssertNil(cancelled, "a cancelled ask leaves the answer to the next one")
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
        let rowsBranch = try XCTUnwrap(views.range(of: "if let failed {\n"))
        let headings = try XCTUnwrap(views.range(of: "columnHeadings }\n                ScrollViewReader"))
        XCTAssertLessThan(rowsBranch.lowerBound, headings.lowerBound, "Try again above the rows")
    }
}
