import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// Round 50: the sport skeleton's pure rules (SportSkeletonModels.swift, SportFixtureSkeletonRules): kick-off order,
/// the chip status (rule 2), the heading's counts, the recording mark's kind (rule 14), the strip without the
/// server's periods, the layout's sizes, and the additive contract fields.
final class SportSkeletonTests: XCTestCase {
    /// By start; two at one time keep the answer's order.
    func testItemsAreInKickOffOrder() {
        let items = [("c", 3.0), ("a", 1), ("b2", 2), ("b1", 2)]
        XCTAssertEqual(SportSkeletonText.inOrder(items, start: \.1).map(\.0), ["a", "b2", "b1", "c"])
    }

    func testMoreAndFullListWords() {
        XCTAssertEqual(SportSkeletonText.moreLabel(16, noun: "games"), "All 16 games")
    }

    // MARK: Chip status and counts

    func testChipStatus() {
        let now = Date(timeIntervalSince1970: 1_793_525_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_AU")
        XCTAssertEqual(SportSkeletonText.chipStatus(SportPeriod(key: "w14", label: "Week 14", state: .finished), now: now, calendar: calendar),
                       .init(text: "Finished", live: false))
        XCTAssertEqual(SportSkeletonText.chipStatus(SportPeriod(key: "w15", label: "Week 15", state: .live, live: 3), now: now, calendar: calendar),
                       .init(text: "3 live", live: true))
        XCTAssertEqual(SportSkeletonText.chipStatus(SportPeriod(key: "r", label: "Race", state: .live), now: now, calendar: calendar),
                       .init(text: "Live", live: true))
        XCTAssertEqual(SportSkeletonText.chipStatus(SportPeriod(key: "w16", label: "Week 16", sub: "Thu–Mon", state: .upcoming), now: now, calendar: calendar),
                       .init(text: "Thu–Mon", live: false))
        let later = SportSkeletonText.chipStatus(SportPeriod(key: "w17", label: "Week 17", state: .upcoming,
                                                             start: (1_793_525_400 + 20 * 86_400) * 1000), now: now, calendar: calendar)
        XCTAssertFalse(later.live)
        XCTAssertTrue(later.text.contains("21"), later.text)
    }

    func testCounts() {
        XCTAssertEqual(SportSkeletonText.counts([.live, .finished, .upcoming, .upcoming]), SportCounts(live: 1, finished: 1, toCome: 2))
    }

    // MARK: The strip without the server's periods

    func testPeriodsFromRoundsWindowAroundTheCurrentOne() {
        var sources: [SportSkeletonText.PeriodSource] = []
        for n in 1...8 {
            let phases: [SportSkeletonText.Phase] = n < 6 ? [.finished] : (n == 6 ? [.live, .upcoming] : [.upcoming])
            let recs: [SportRec?] = n == 6 ? [.will, .unwatched] : []
            sources.append(SportSkeletonText.PeriodSource(key: "r\(n)", label: "Round \(n)", phases: phases,
                                                          starts: [Double(n)], current: n == 6, recs: recs))
        }
        let periods = SportSkeletonText.periods(from: sources, selected: nil)
        XCTAssertEqual(periods.map { $0.key }, ["r4", "r5", "r6", "r7", "r8"])
        XCTAssertEqual(periods.first { $0.selected }?.key, "r6")
        XCTAssertEqual(periods[2].state, SportPeriod.State.live)
        XCTAssertEqual(periods[2].live, 1)
        XCTAssertEqual(periods[2].rec, SportRec.unwatched, "the strongest mark of the period")
        XCTAssertEqual(periods[0].state, SportPeriod.State.finished)
        XCTAssertEqual(SportSkeletonText.periods(from: sources, selected: "r1").map(\.key), ["r1", "r2", "r3", "r4", "r5"])
    }

    // MARK: Recording marks

    func testRecMarkKindAndStrength() throws {
        XCTAssertEqual(SportRec.strongest([nil, .will, .partial]), .partial)
        XCTAssertEqual(SportRec.strongest([.will, .unwatched, .partial]), .unwatched)
        XCTAssertNil(SportRec.strongest([nil, nil]))
        struct Probe: Decodable { let rec: SportRec?; init(from decoder: Decoder) throws { rec = SportRec.read(decoder) } }
        XCTAssertEqual(try JSONDecoder().decode(Probe.self, from: Data(#"{"rec":"partial"}"#.utf8)).rec, .partial)
        XCTAssertNil(try JSONDecoder().decode(Probe.self, from: Data(#"{"rec":"bogus"}"#.utf8)).rec)
        XCTAssertNil(try JSONDecoder().decode(Probe.self, from: Data(#"{}"#.utf8)).rec)
    }

    // MARK: Contract fields (all optional)

    func testSkeletonFieldsDecodeAndAreOptional() throws {
        let json = #"{"periods":[{"key":"w15","label":"Week 15","state":"live","live":1,"selected":true},{"label":"no key"}],"counts":{"live":1,"finished":3,"toCome":6},"offSeason":{"startsAt":1800000000000,"label":"2027 season"},"spoiler":{"hidden":true}}"#
        struct Probe: Decodable { let fields: SportSkeletonFields; init(from decoder: Decoder) throws { fields = SportSkeletonFields.read(decoder) } }
        let fields = try JSONDecoder().decode(Probe.self, from: Data(json.utf8)).fields
        XCTAssertEqual(fields.periods?.map(\.key), ["w15"], "a period without a key is dropped, not the page")
        XCTAssertEqual(fields.counts, SportCounts(live: 1, finished: 3, toCome: 6))
        XCTAssertEqual(fields.spoiler?.hidden, true)
        XCTAssertEqual(fields.offSeason?.label, "2027 season")
        let empty = try JSONDecoder().decode(Probe.self, from: Data("{}".utf8)).fields
        XCTAssertNil(empty.periods)
        XCTAssertNil(empty.counts)
    }

    func testOldLeagueAnswerStillDecodesWithoutTheNewFields() throws {
        let page: LeaguePage = try SportPagesFixture.part(["leagues", "AFL"]) { json in
            json["periods"] = nil; json["counts"] = nil
        }
        XCTAssertNil(page.skeleton.periods)
        XCTAssertFalse(page.rounds.isEmpty)
    }

    // MARK: Layout sizes

    func testTVLayoutSizes() {
        #if os(tvOS)
        XCTAssertEqual(SportSkeletonMetrics.gameRow, 116)
        XCTAssertEqual(SportSkeletonMetrics.statusWidth, 196)
        XCTAssertEqual(SportSkeletonMetrics.tableRow, 36)
        XCTAssertEqual(SportSkeletonMetrics.recDisc, 22)
        XCTAssertEqual(SportSkeletonMetrics.recMark, 12)
        // The page never scrolls: header 1080 minus what is below fits the strip, the heading and five rows.
        let used = SportSkeletonMetrics.headingHeight + SportSkeletonMetrics.stripGap + SportSkeletonMetrics.chipHeight
            + SportSkeletonMetrics.gapAbove + SportSkeletonMetrics.headingHeight + SportSkeletonMetrics.headingGap
            + 5 * SportSkeletonMetrics.gameRow
        XCTAssertLessThanOrEqual(used, 1080 - 260, "from the mock-up strip heading line (y 260) the skeleton fits")
        #endif
    }

    // MARK: Fixture rules

    func testTableColumnsPickPlayedDifferenceAndPoints() {
        XCTAssertEqual(SportSkeletonText.tableColumns(["played", "wins", "losses", "draws", "points", "percentage"],
                                                      labels: ["P", "W", "L", "D", "Pts", "%"]), [0, 5, 4])
        XCTAssertEqual(SportSkeletonText.tableColumns(["a", "b", "c", "d"], labels: ["A", "B", "C", "D"]), [1, 2, 3])
        XCTAssertEqual(SportSkeletonText.signed("-12"), "\u{2212}12")
    }

    // MARK: Round 50 phase 2: events, differences

    func testGoalDifferenceCarriesItsSign() {
        XCTAssertEqual(SportSkeletonText.difference("21"), "+21")
        XCTAssertEqual(SportSkeletonText.difference("0"), "0")
        XCTAssertEqual(SportSkeletonText.difference("-6"), "\u{2212}6")
        XCTAssertTrue(SportSkeletonText.isDifference(key: "GD", label: "GD"))
        XCTAssertFalse(SportSkeletonText.isDifference(key: "%", label: "%"))
    }

    /// Mark (round 50): a sport whose catalogue has one league is titled by that league's pill name; others keep their name.
    func testAOneLeagueSportIsTitledByItsLeague() throws {
        let front = try SportFrontLayoutTests.front()
        XCTAssertEqual(SportFrontLayout.sportTitle("American football", in: front), "NFL")
        XCTAssertEqual(SportFrontLayout.sportTitle("Combat"), "UFC")
        XCTAssertEqual(SportFrontLayout.sportTitle("Motorsport", in: front), "Motorsport", "F1 alone followed, five in the catalogue")
        XCTAssertEqual(SportFrontLayout.sportTitle("Golf"), "Golf", "several tours")
        XCTAssertEqual(SportFrontLayout.sportTitle("Football", in: front), "Football")
        XCTAssertEqual(SportFrontLayout.sportTitle("Netball", labels: ["Super Netball": "Suncorp"]), "Suncorp")
        XCTAssertEqual(SportFrontBannerRules.chips(front, labels: ["F1": "Formula 1"]).first { $0.sport == "Motorsport" }?.title,
                       "Motorsport")
    }

    /// TestFlight 504 (Mark): Australian football (AFL and AFLW in the catalogue) reads "AFL" on its chip and heading.
    func testAustralianFootballIsTitledAFL() throws {
        let front = try SportFrontLayoutTests.front()
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football"), "AFL")
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football", in: front, labels: ["AFL": "Australian Football League"]), "AFL")
        XCTAssertEqual(SportFrontBannerRules.chip("Australian football", in: front).title, "AFL")
    }

    /// N4 (Mark, 10 Dec): arrival focus is the live row, else the followed team's next, else the first row.
    func testArrivalFocusIsLiveThenFollowedNextThenFirst() {
        typealias Item = (id: String, start: Double, followed: Bool, phase: SportSkeletonText.Phase)
        func arrival(_ items: [Item]) -> String? {
            SportSkeletonText.arrival(items, id: { $0.id }, key: { SportSkeletonText.PickKey(start: $0.start, followed: $0.followed, phase: $0.phase) })
        }
        XCTAssertEqual(arrival([("a", 1, false, .finished), ("b", 2, true, .upcoming), ("c", 3, false, .live)]), "c")
        XCTAssertEqual(arrival([("a", 1, false, .finished), ("b", 5, true, .upcoming), ("c", 3, true, .upcoming)]), "c")
        XCTAssertEqual(arrival([("a", 1, true, .finished), ("b", 2, false, .upcoming)]), "a", "no followed game to come: the first row")
        XCTAssertNil(arrival([]))
    }

    /// Rule 48 (C-AA): the server's four sections and "More sports" (live first, with counts); the TV chips in the same
    /// order (sections, then more); the client's own order when the fields are absent.
    func testTheFrontFollowsTheServersSectionsAndMore() throws {
        var front = try SportPagesFixture.front()
        XCTAssertEqual(SportFrontBannerRules.chips(front).map(\.sport),
                       ["Football", "Cricket", "Australian football", "Tennis", "Combat", "Golf", "Motorsport"])
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(parts.map(\.sport), ["Football", "Cricket", "Australian football", "Tennis"], "four, in priority order")
        let tiles = SportFrontBannerRules.moreTiles(front, sections: parts)
        XCTAssertEqual(tiles.map(\.sport), ["Combat", "Golf", "Motorsport"])
        XCTAssertEqual(tiles.map(\.live), [1, 1, 0], "rule 40: live counts on every sport button")
        XCTAssertEqual(SportFrontBannerRules.chips(front).first { $0.sport == "Combat" }?.title, "UFC")
        front.sections = nil
        front.more = nil
        XCTAssertEqual(SportFrontBannerRules.chips(front).map(\.sport), SportFrontLayout.sports(front), "fallback: C-R's order")
    }

    /// D1 (build 2, server 1017): a present `sections`, even empty, is the server's answer: no sections (never the
    /// client's own), More sports straight from `more` in its order, and the game row in the server's priority order.
    func testAnEmptySectionsListIsTheServersAnswer() throws {
        var front = try SportPagesFixture.front()
        XCTAssertFalse(SportFrontBannerRules.liveRow(front).isEmpty, "control: the fixture has games live")
        let more = front.more ?? []
        front.sections = []
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(parts, [], "nothing qualifies: no sections, not the client's own")
        XCTAssertEqual(SportFrontBannerRules.moreSports(front, sections: parts), more.map(\.sport), "More sports is the server's")
        XCTAssertEqual(SportFrontBannerRules.moreTiles(front, sections: parts).map(\.sport), more.map(\.sport))
        XCTAssertEqual(SportFrontBannerRules.priorityOrder(front), more.map(\.sport), "the order is still the server's")
        // The row keeps the server's order (the sports with most live first only for an older server).
        let rank = Dictionary(uniqueKeysWithValues: more.map(\.sport).enumerated().map { ($1, $0) })
        let live = SportFrontBannerRules.liveRow(front).filter(\.live).map(\.sport).filter { rank[$0] != nil }
        XCTAssertEqual(live, live.sorted { rank[$0, default: 0] < rank[$1, default: 0] })
    }

    /// D1 (build 2): `more[].next` decodes (optional), and a More sports tile with nothing live shows its next date.
    func testAMoreSportsTileShowsItsNextDate() throws {
        let decode = { (json: String) in try JSONDecoder().decode(SportFront.Priority.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"sport":"Golf","live":0,"next":1765500000000}"#).next, 1_765_500_000_000)
        XCTAssertNil(try decode(#"{"sport":"Golf","live":0,"next":null}"#).next)
        XCTAssertNil(try decode(#"{"sport":"Golf"}"#).next, "an older server")
        XCTAssertNil(try decode(#"{"sport":"Golf","next":"soon"}"#).next, "tolerant of a wrong type")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9)))
        let ms = { (hours: Double) in (now.timeIntervalSince1970 + hours * 3_600) * 1000 }
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(10.25), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.compactWhen(now.addingTimeInterval(10.25 * 3_600), now: now, calendar: calendar))
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(48), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.compactWhen(now.addingTimeInterval(48 * 3_600), now: now, calendar: calendar))
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(24 * 9), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.dayDate(now.addingTimeInterval(24 * 9 * 3_600), calendar: calendar))
        XCTAssertNil(SportFrontBannerRules.nextWords(ms(-1), now: now, calendar: calendar), "a past date says nothing")
        XCTAssertNil(SportFrontBannerRules.nextWords(nil, now: now, calendar: calendar))

        var front = try SportPagesFixture.front()
        front.more = (front.more ?? []).map { entry in
            var entry = entry
            entry.next = ms(30)
            return entry
        }
        let tiles = SportFrontBannerRules.moreTiles(front, sections: SportFrontBannerRules.sections(front))
        let quiet = try XCTUnwrap(tiles.first { $0.live == 0 }, "the fixture's Motorsport has nothing live")
        XCTAssertEqual(quiet.next, ms(30))
        XCTAssertEqual(SportFrontBannerRules.chipLine(quiet, now: now, calendar: calendar), SportFrontBannerRules.nextWords(ms(30), now: now, calendar: calendar))
        let busy = try XCTUnwrap(tiles.first { $0.live > 0 })
        XCTAssertEqual(SportFrontBannerRules.chipLine(busy, now: now, calendar: calendar), "\(busy.live) live", "live: the count, not the date")
    }

    /// N8 (Mark, 10 Dec): a heading never opens the same page as a chip or tile; then it is a plain label.
    func testAHeadingNeverOpensWhatAChipOpens() throws {
        let front = try SportPagesFixture.front()
        let parts = SportFrontBannerRules.sections(front)
        let tiles = SportFrontBannerRules.moreTiles(front, sections: parts)
        for part in parts { XCTAssertTrue(SportFrontBannerRules.headingOpens(part.sport, besides: tiles), part.sport) }
        let chips = SportFrontBannerRules.chips(front)
        for part in parts { XCTAssertFalse(SportFrontBannerRules.headingOpens(part.sport, besides: chips), "TV: the chip opens \(part.sport)") }
    }

    /// C-AA standings freeze: `standings.frozen` decodes; a frozen table (not hidden) shows with its label under a
    /// page-level spoiler; the account's hiding still wins.
    func testAFrozenTableShowsWithItsLabel() throws {
        let json = #"{"spoiler":{"hidden":true,"reason":"unwatched"},"standings":{"hidden":false,"groups":[],"frozen":{"asOf":1765000000000,"label":"after round 12"}}}"#
        let fields = try JSONDecoder().decode(SportSkeletonFields.self, from: Data(json.utf8))
        XCTAssertEqual(fields.standings?.frozen?.label, "after round 12")
        XCTAssertEqual(fields.standings?.hidden, false)
        XCTAssertEqual(fields.tableState(accountHidden: false), .frozen("after round 12"))
        XCTAssertEqual(fields.tableState(accountHidden: true), .hidden, "the account's hiding wins")
        let hidden = try JSONDecoder().decode(SportSkeletonFields.self, from: Data(#"{"spoiler":{"hidden":true},"standings":{"hidden":true}}"#.utf8))
        XCTAssertEqual(hidden.tableState(accountHidden: false), .hidden)
        XCTAssertEqual(SportSkeletonFields().tableState(accountHidden: false), .shown)
        let unlabelled = try JSONDecoder().decode(SportSkeletonFields.self, from: Data(#"{"standings":{"hidden":false,"frozen":{"asOf":1765000000000}}}"#.utf8))
        guard case .frozen(let words) = unlabelled.tableState(accountHidden: false) else { return XCTFail("frozen") }
        XCTAssertTrue(words.hasPrefix("as of "), words)
    }

    /// Rule 17 / N2: a live card with no clock says "Live", not "Live".
    func testALiveCardWithNoClockSaysLive() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.progress.period == nil
            && $0.family != .cricket && $0.freshness == "fresh" })
        XCTAssertEqual(SportFrontText.cardClock(game, in: front, hidden: false), "Live")
    }

    /// Rule 17 / N2, S1: live words are "Live" (no capitals) wherever a row or chip falls back to them.
    func testLiveWordsHaveNoCapitals() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.family != .cricket })
        XCTAssertEqual(game.statusLabel, "Live")
        XCTAssertEqual(SportFrontBannerRules.chipTone("Live"), .live)
        XCTAssertEqual(SportLabels.yours(sport: "Football"), "Your team")
    }

    /// H2: week A asked, then week B; A's answer arrives after B's. B stays, with its period (before, A's late answer
    /// replaced B's and could bring back scores B had hidden).
    @MainActor
    func testALateAnswerForAnEarlierPeriodIsDropped() throws {
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture")
        let league = LeaguePageModel(client: client)
        let a = league.begin("EPL")
        let b = league.begin("EPL")
        let pageA = LeaguePage(available: true), pageB = try SportPagesFixture.part(["leagues", "EPL"]) as LeaguePage
        league.publish(.success(pageB), league: "EPL", ticket: b)
        league.publish(.success(pageA), league: "EPL", ticket: a)
        XCTAssertEqual(league.pages["EPL"], pageB, "the superseded answer is dropped")

        let nfl = NFLPageModel(client: client)
        let first = nfl.begin(), second = nfl.begin()
        nfl.publish(.success(NFLPage(available: true)), ticket: second)
        nfl.publish(.success(NFLPage(available: false)), ticket: first)
        XCTAssertEqual(nfl.page?.available, true)

        let events = SportEventsPageModel(client: client)
        let old = events.begin("WTA Tour"), new = events.begin("WTA Tour")
        let wta = try SportPagesFixture.events("WTA Tour")
        events.publish(.success(wta), league: "WTA Tour", ticket: new)
        events.publish(.success(try SportPagesFixture.events("WTA Tour") { $0["events"] = [] }), league: "WTA Tour", ticket: old)
        XCTAssertEqual(events.pages["WTA Tour"], wta)
    }

    /// M11: the TV's game row follows the server's section order within live (Football's one live game before
    /// Cricket's two); an older answer keeps most live first.
    func testTheGameRowFollowsTheServersOrder() throws {
        var front = try SportPagesFixture.front()
        let live = SportFrontBannerRules.liveRow(front).filter(\.live).map(\.sport)
        XCTAssertEqual(Array(live.prefix(4)), ["Football", "Cricket", "Australian football", "Tennis"])
        front.sections = nil
        front.more = nil
        let legacy = SportFrontBannerRules.liveRow(front).filter(\.live)
        XCTAssertEqual(legacy.first?.games.count, legacy.map(\.games.count).max(), "most live first without sections")
    }

    // MARK: Codex round 2

    /// Round 2 M6: a failed refresh after a populated live answer keeps the page and is stale with its age (the skeleton
    /// draws the notice and Try again from this state).
    @MainActor
    func testAFailedRefreshAfterALiveAnswerIsStale() throws {
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture")
        let league = LeaguePageModel(client: client)
        let page = try SportPagesFixture.part(["leagues", "EPL"]) as LeaguePage
        league.publish(.success(page), league: "EPL", ticket: league.begin("EPL"))
        XCTAssertEqual(league.state("EPL", label: "EPL"), .content)
        league.publish(.failure(URLError(.timedOut)), league: "EPL", ticket: league.begin("EPL"))
        XCTAssertEqual(league.pages["EPL"], page, "the live answer stays")
        guard case .stale(let since) = league.state("EPL", label: "EPL") else { return XCTFail("not stale") }
        XCTAssertNotNil(since, "with its age")
    }

    /// Round 2 M1 (validation): a request's in-flight and failed states are its own, apart from the committed period:
    /// a failed chip request leaves the cached round shown with the stale notice and no "loading"; a retry is in flight
    /// again; a cancelled one is neither.
    @MainActor
    func testAPeriodRequestTracksInFlightAndFailedApartFromTheCommittedKey() throws {
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture")
        let league = LeaguePageModel(client: client)
        let page = try SportPagesFixture.part(["leagues", "EPL"]) as LeaguePage
        league.publish(.success(page), league: "EPL", ticket: league.begin("EPL"))
        XCTAssertEqual(league.requests["EPL"], SportPeriodRequest(key: nil, inFlight: false, failed: false))
        let ticket = league.begin("EPL")
        XCTAssertEqual(league.requests["EPL"]?.inFlight, true)
        league.publish(.failure(URLError(.timedOut)), league: "EPL", ticket: ticket)
        XCTAssertEqual(league.requests["EPL"], SportPeriodRequest(key: nil, inFlight: false, failed: true), "failed, not loading")
        XCTAssertEqual(league.pages["EPL"], page, "the cached round stays")
        let again = league.begin("EPL")
        XCTAssertEqual(league.requests["EPL"]?.inFlight, true, "Try again is in flight")
        league.publish(.failure(URLError(.cancelled)), league: "EPL", ticket: again)
        XCTAssertEqual(league.requests["EPL"], SportPeriodRequest(key: nil, inFlight: false, failed: false), "cancelled: neither")
        let nfl = NFLPageModel(client: client)
        let week = nfl.begin()
        nfl.publish(.success(NFLPage(available: false)), ticket: week)
        XCTAssertEqual(nfl.request.failed, true, "not ready yet counts as failed")
    }

}
