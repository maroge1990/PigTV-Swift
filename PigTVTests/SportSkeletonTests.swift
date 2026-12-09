import XCTest
@testable import PigTV

/// Round 50: the sport skeleton's pure rules (SportSkeletonModels.swift, SportFixtureSkeletonRules): nine and "All N"
/// (rule 47), the chip status (rule 2), the heading's counts, the recording mark's kind (rule 14), the strip without the
/// server's periods, the layout's sizes, and the additive contract fields.
final class SportSkeletonTests: XCTestCase {
    private typealias Phase = SportSkeletonText.Phase
    private struct Item: Equatable { var id: String; var start: Double; var followed = false; var phase: Phase }

    private func key(_ item: Item) -> SportSkeletonText.PickKey {
        SportSkeletonText.PickKey(start: item.start, followed: item.followed, phase: item.phase)
    }

    // MARK: Nine and "All N"

    func testAListThatFitsIsShownWholeInKickOffOrder() {
        let items = [Item(id: "b", start: 2, phase: .upcoming), Item(id: "a", start: 1, phase: .finished)]
        let trimmed = SportSkeletonText.pick(items, slots: 10, key: key)
        XCTAssertEqual(trimmed.shown.map(\.id), ["a", "b"])
        XCTAssertFalse(trimmed.trimmed)
        XCTAssertEqual(trimmed.total, 2)
    }

    func testSixteenGamesKeepNineFollowedLiveNextThenLatestInKickOffOrder() {
        // 4 finished (starts 1-4), 2 live (5, 6), 10 to come (7-16); one followed game to come last (16).
        var items = (1...4).map { Item(id: "f\($0)", start: Double($0), phase: .finished) }
        items += (5...6).map { Item(id: "l\($0)", start: Double($0), phase: .live) }
        items += (7...16).map { Item(id: "u\($0)", start: Double($0), phase: .upcoming) }
        items[15].followed = true
        let trimmed = SportSkeletonText.pick(items, slots: 10, key: key)
        XCTAssertTrue(trimmed.trimmed)
        XCTAssertEqual(trimmed.total, 16)
        XCTAssertEqual(trimmed.shown.count, 9, "the tenth slot is the All 16 games row")
        // followed u16, live l5 l6, then the next six to start u7...u12; no finished game fits.
        XCTAssertEqual(trimmed.shown.map(\.id), ["l5", "l6", "u7", "u8", "u9", "u10", "u11", "u12", "u16"])
    }

    func testWhenFewAreToComeTheMostRecentlyFinishedFillTheRest() {
        var items = (1...12).map { Item(id: "f\($0)", start: Double($0), phase: .finished) }
        items.append(Item(id: "u13", start: 13, phase: .upcoming))
        let trimmed = SportSkeletonText.pick(items, slots: 10, key: key)
        XCTAssertEqual(trimmed.shown.map(\.id), ["f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12", "u13"])
    }

    func testColumnsFillFirstColumnsFull() {
        XCTAssertEqual(SportSkeletonText.columns(Array(1...16), per: 6).map(\.count), [6, 6, 4])
        XCTAssertEqual(SportSkeletonText.columns(Array(1...10), per: 5).map(\.count), [5, 5])
        XCTAssertEqual(SportSkeletonText.columns([Int](), per: 5).count, 0)
    }

    func testMoreAndFullListWords() {
        XCTAssertEqual(SportSkeletonText.moreLabel(16, noun: "games"), "All 16 games")
        XCTAssertEqual(SportSkeletonText.fullListNote(SportCounts(live: 9, finished: 1, toCome: 6), total: 16, noun: "games"),
                       "9 live · 1 finished · 6 to come · all 16 games")
        XCTAssertEqual(SportSkeletonText.fullListNote(nil, total: 16, noun: "games"), "all 16 games")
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

    func testCountsNoteLeavesOutZeros() {
        XCTAssertEqual(SportSkeletonText.countsNote(SportCounts(live: 1, finished: 3, toCome: 6)), "1 live · 3 finished · 6 to come")
        XCTAssertEqual(SportSkeletonText.countsNote(SportCounts(live: 0, finished: 0, toCome: 10)), "10 to come")
        XCTAssertEqual(SportSkeletonText.countsNote(SportCounts(live: 0, finished: 10, toCome: 0)), "finished")
        XCTAssertNil(SportSkeletonText.countsNote(SportCounts()))
        XCTAssertEqual(SportSkeletonText.counts([.live, .finished, .upcoming, .upcoming]), SportCounts(live: 1, finished: 1, toCome: 2))
    }

    // MARK: The strip without the server's periods

    func testPeriodsFromRoundsWindowAroundTheCurrentOne() {
        var sources: [SportSkeletonText.PeriodSource] = []
        for n in 1...8 {
            let phases: [Phase] = n < 6 ? [.finished] : (n == 6 ? [.live, .upcoming] : [.upcoming])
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
        XCTAssertEqual(SportSkeletonMetrics.mainWidth + SportSkeletonMetrics.gutter + SportSkeletonMetrics.sideWidth, 1760,
                       "main and side fill the safe width (80 to 1840)")
        XCTAssertEqual(SportSkeletonMetrics.recDisc, 22)
        XCTAssertEqual(SportSkeletonMetrics.recMark, 12)
        // The page never scrolls: header 1080 minus what is below fits the strip, the heading and five rows.
        let used = SportSkeletonMetrics.headingHeight + SportSkeletonMetrics.stripGap + SportSkeletonMetrics.chipHeight
            + SportSkeletonMetrics.gapAbove + SportSkeletonMetrics.headingHeight + SportSkeletonMetrics.headingGap
            + 5 * SportSkeletonMetrics.gameRow
        XCTAssertLessThanOrEqual(used, 1080 - 260, "from the mock-up strip heading line (y 260) the skeleton fits")
        XCTAssertEqual(SportB2Metrics.gameRow, 116)
        #endif
    }

    // MARK: Fixture rules

    func testTableColumnsPickPlayedDifferenceAndPoints() {
        XCTAssertEqual(SportSkeletonText.tableColumns(["played", "wins", "losses", "draws", "points", "percentage"],
                                                      labels: ["P", "W", "L", "D", "Pts", "%"]), [0, 5, 4])
        XCTAssertEqual(SportSkeletonText.tableColumns(["a", "b", "c", "d"], labels: ["A", "B", "C", "D"]), [1, 2, 3])
        XCTAssertEqual(SportSkeletonText.signed("-12"), "\u{2212}12")
    }

    func testNFLConferencesFallBackToDivisionsBySeed() throws {
        let page = try JSONDecoder().decode(NFLPage.self, from: SportFrontLayoutTests.fixture("nfl-page-0379.json"))
        let conferences = SportFixtureSkeletonRules.conferences(page, following: [])
        XCTAssertEqual(Set(conferences.map(\.name)), ["AFC", "NFC"])
        for conference in conferences {
            XCTAssertEqual(conference.rows.count, 16)
            XCTAssertEqual(conference.rows.first?.place, "1")
        }
        XCTAssertEqual(SportFixtureSkeletonRules.conference(conferences, chosen: nil, focus: "AFC")?.name, "AFC")
        XCTAssertEqual(SportFixtureSkeletonRules.conference(conferences, chosen: nil, focus: nil)?.name, "NFC")
    }

    func testScoresMissingAreBlankAndHiddenAreDashes() throws {
        let league = FixtureText.league(try SportPagesFixture.part(["leagues", "AFL"]), league: "AFL", following: [], spoilerFree: false)
        let game = try XCTUnwrap(league.rounds.flatMap(\.games).first { $0.status == "done" })
        XCTAssertEqual(SportSkeletonRowText.scores(game, hidden: true, missing: false).0, "–")
        XCTAssertNil(SportSkeletonRowText.scores(game, hidden: false, missing: true).0)
        XCTAssertEqual(SportSkeletonRowText.status(game, now: SportPagesFixture.now, channel: nil, hidden: false).text, "Finished")
    }

    // MARK: Round 50 phase 2: events, differences

    func testGoalDifferenceCarriesItsSign() {
        XCTAssertEqual(SportSkeletonText.difference("21"), "+21")
        XCTAssertEqual(SportSkeletonText.difference("0"), "0")
        XCTAssertEqual(SportSkeletonText.difference("-6"), "\u{2212}6")
        XCTAssertTrue(SportSkeletonText.isDifference(key: "GD", label: "GD"))
        XCTAssertFalse(SportSkeletonText.isDifference(key: "%", label: "%"))
    }

    func testTennisRoundsHaveShortLabelsInOrder() {
        XCTAssertEqual(SportEventsSkeletonRules.shortRound("Quarterfinal"), "Quarters")
        XCTAssertEqual(SportEventsSkeletonRules.shortRound("Semifinal"), "Semis")
        XCTAssertEqual(SportEventsSkeletonRules.shortRound("Qualifying Final"), "Qualifying")
        XCTAssertEqual(SportEventsSkeletonRules.shortRound("Round 2"), "R2")
        XCTAssertEqual(SportEventsSkeletonRules.shortRound("Round of 16"), "R16")
        XCTAssertEqual(SportEventsSkeletonRules.shortRound(nil), "Other")
        let order = ["Final", "Qualifying", "Semis", "R2", "R16", "Quarters", "Other", "R1"]
            .sorted { SportEventsSkeletonRules.roundOrder($0) < SportEventsSkeletonRules.roundOrder($1) }
        XCTAssertEqual(order, ["Qualifying", "R1", "R2", "R16", "Quarters", "Semis", "Final", "Other"])
    }

    func testGolfRoundsFromTheEventsRound() throws {
        let page = try SportPagesFixture.events("PGA Tour")
        let event = try XCTUnwrap(SportEventsSkeletonRules.event(page))
        let periods = SportEventsSkeletonRules.golfPeriods(page, event: event, chosen: nil)
        XCTAssertEqual(periods.map { $0.label }, ["R1", "R2", "R3", "R4"])
        XCTAssertEqual(periods.map { $0.state }, [SportPeriod.State.finished, .finished, .finished, .live])
        XCTAssertEqual(periods.first { $0.selected }?.key, "r4")
        XCTAssertEqual(SportEventsSkeletonRules.golfPeriods(page, event: event, chosen: "r2").first { $0.selected }?.key, "r2")
    }

    func testAsBuiltEventsFieldsDecode() throws {
        let page = try SportPagesFixture.events("UFC") { json in
            json["periodEvent"] = "espn:mma/ufc:600061268"
            var events = json["events"] as? [[String: Any]] ?? []
            var bouts = events[0]["bouts"] as? [[String: Any]] ?? []
            bouts[0]["part"] = "early"
            events[0]["bouts"] = bouts
            events[0]["hidden"] = true
            json["events"] = events
        }
        XCTAssertEqual(page.periodEvent, "espn:mma/ufc:600061268")
        XCTAssertEqual(SportEventsSkeletonRules.event(page)?.id, "espn:mma/ufc:600061268", "the strip's event wins")
        XCTAssertEqual(page.events[0].bouts[0].card, "early")
        XCTAssertTrue(page.events[0].hidden)
        XCTAssertEqual(SportFightSkeletonRules.cards(page.events[0]).early.count, 1)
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

    /// Round 50: an "Also today" cricket status splits into two short lines, never "Resumes Sat 10:30 am" on one.
    func testCricketOtherStatusIsShort() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let json = #"{"id":"c1","teams":[{"name":"Victoria"},{"name":"Tasmania"}],"scores":[null,null],"status":"break","nextStart":\#((now.timeIntervalSince1970 + 2 * 86_400) * 1000),"channels":[]}"#
        let other = try JSONDecoder().decode(CricketOther.self, from: Data(json.utf8))
        let status = CricketSkeletonRules.otherStatus(other, channel: "Kayo", now: now, calendar: calendar)
        XCTAssertEqual(status.text, "Resumes")
        XCTAssertFalse(status.detail?.contains("Resumes") ?? true)
        XCTAssertLessThanOrEqual(status.detail?.count ?? 0, 13)
    }

    /// Round 50 phase 3: each screen's shape (rules 29, 31, 44, 47).
    func testShapes() {
        XCTAssertEqual(SportShape.of(regular: true, width: 1210, height: 834), .padLandscape)
        XCTAssertEqual(SportShape.of(regular: true, width: 834, height: 1194), .padPortrait)
        XCTAssertEqual(SportShape.of(regular: false, width: 393, height: 852), .phone)
        let games = Array(0..<16)
        let key: (Int) -> SportSkeletonText.PickKey = { SportSkeletonText.PickKey(start: Double($0), followed: false, phase: .upcoming) }
        XCTAssertEqual(SportShape.padLandscape.trim(games, key: key).shown.count, 9, "nine and All 16")
        XCTAssertEqual(SportShape.padPortrait.trim(games, key: key).shown.count, 9)
        let phone = SportShape.phone.trim(games, key: key)
        XCTAssertEqual(phone.shown.count, 16, "the iPhone never trims")
        XCTAssertFalse(phone.trimmed)
        XCTAssertEqual(SportShape.padPortrait.fullList(games).map(\.count), [8, 8], "portrait: 8 + 8")
        XCTAssertEqual(SportShape.padLandscape.fullList(games).map(\.count), [6, 6, 4])
        XCTAssertEqual(SportShape.tv.fullList(games).map(\.count), [6, 6, 4])
        XCTAssertEqual(SportShape.phone.fullList(games).map(\.count), [16], "one card")
        let table = Array(0..<20)
        XCTAssertEqual(SportShape.padPortrait.table(table).map(\.count), [10, 10])
        XCTAssertEqual(SportShape.phone.table(table).map(\.count), [10], "top ten, then All 20 teams")
        XCTAssertEqual(SportShape.tv.table(table).map(\.count), [20])
        XCTAssertTrue(SportShape.phone.scrolls)
        XCTAssertFalse(SportShape.padPortrait.scrolls)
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
}
