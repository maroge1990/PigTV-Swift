import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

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

    /// 1.4.2 (TestFlight 1.4.1 item 11, Mark): the Sport pages lose their counts and summaries (group A: "1 live · 3
    /// finished · 6 to come", "… · all 16 games", "loading round 12…", "after round N", the F1 weekend's place and round)
    /// and their explanations and hints (group B). Headings, empty states, chip live counts and spoiler labels stay.
    func testTheSportPagesCarryNoCountsSummariesOrHints() throws {
        let gone = [
            "countsNote(", "fullListNote(", "weekendNote(", "tableNote(", "standingsNote",
            "\"loading \\(", "\"after round \\(", "\"After round \\(", "\"after \\($0.label",
            "\"all \\(", "Not in ESPN's free", "The feed gives the winner, not the finishing order",
            "The entry list appears once the feed has it.", "Hold Select to move a sport", "On every device signed in as you.",
            "while the app stays open.",
        ]
        let files = ["SportSkeletonModels.swift", "SportFixtureSkeleton.swift", "SportEventsSkeleton.swift", "SportFightSkeleton.swift",
                     "SportF1Skeleton.swift", "SportMotorModels.swift", "SportMotorViews.swift", "F1PageModels.swift",
                     "CricketPageView.swift", "SportFollowSettingsView.swift", "SportPages.swift"]
        for file in files {
            let source = try SourceFiles.text(file)
            for words in gone { XCTAssertFalse(source.contains(words), "\(file) still has \(words)") }
        }
        // Group C stays: a chip's live count, an empty state, the frozen table's label.
        XCTAssertEqual(SportSkeletonText.chipStatus(SportPeriod(key: "w", label: "Week 15", state: .live, live: 3), now: Date()).text, "3 live")
        let fixture = try SourceFiles.text("SportFixtureSkeleton.swift")
        XCTAssertTrue(fixture.contains("case .frozen(let label): return scoresMissing ? .missing : .shown(note: label)"))
        let motor = try SourceFiles.text("SportMotorViews.swift")
        XCTAssertTrue(motor.contains("No race yet this season."))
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

    /// 1.3.1: the TV's "All games" lists (fixture and events) draw three columns of one width with one gap between
    /// each, across the main and side columns' width. Before, the main area's halves and the side column measured
    /// 551 | 24 | 551 | 64 | 570 on the Apple TV.
    func testTheFullListsThreeColumnsAreEqualWithEqualGaps() {
        let total = SportSkeletonMetrics.mainWidth + SportSkeletonMetrics.gutter + SportSkeletonMetrics.sideWidth
        let drawn = 3 * SportSkeletonMetrics.fullListWidth + 2 * SportSkeletonMetrics.columnGap
        XCTAssertLessThanOrEqual(drawn, total, "the three columns and two gaps fit the width")
        XCTAssertLessThan(total - drawn, 3, "and fill it, to the point")
        #if os(tvOS)
        XCTAssertEqual(SportSkeletonMetrics.fullListWidth, 570)
        XCTAssertNotEqual(SportSkeletonMetrics.fullListWidth, (SportSkeletonMetrics.mainWidth - SportSkeletonMetrics.columnGap) / 2,
                          "not the main area's half (551)")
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

    /// TestFlight 504 (Mark): Australian football (AFL and AFLW in the catalogue) reads "AFL" on its chip and heading.
    func testAustralianFootballIsTitledAFL() throws {
        let front = try SportFrontLayoutTests.front()
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football"), "AFL")
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football", in: front, labels: ["AFL": "Australian Football League"]), "AFL")
        XCTAssertEqual(SportFrontBannerRules.chip("Australian football", in: front).title, "AFL")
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

    /// H1 (C-AA): an older C-V server (or a cached answer) sends a later round's players by name under a spoiler; the
    /// client masks them (and every set and winner) itself, keeping the draw's first round named.
    func testLaterTennisRoundsAreNamelessWhileHidden() throws {
        let page = try SportPagesFixture.events("WTA Tour") { json in
            json["spoiler"] = ["hidden": true, "reason": "unwatched"]
        }
        let event = try XCTUnwrap(page.events.first)
        let final = try XCTUnwrap(event.matches.first { $0.round == "Final" })
        XCTAssertTrue(final.players.contains { $0.name != nil }, "the older answer names them")
        let clean = try XCTUnwrap(SportEventsSkeletonRules.sanitised(page, hidden: false).events.first)
        XCTAssertTrue(try XCTUnwrap(clean.matches.first { $0.id == final.id }).players.allSatisfy { $0.name == nil && $0.seed == nil && $0.winner == nil })
        // Round 2 H1: "Round 2" heads this draw's list but is not known to open it: nameless too.
        XCTAssertTrue(try XCTUnwrap(clean.matches.first { $0.round == "Round 2" && $0.draw == "Women's Singles" }).players.allSatisfy { $0.name == nil })
        let other = try XCTUnwrap(SportEventsSkeletonRules.sanitised(page, hidden: false).events.last)
        let opening = try XCTUnwrap(other.matches.first { $0.round == "Round 1" && $0.draw == "Women's Singles" })
        XCTAssertEqual(opening.players.map(\.name), ["Mananchaya Sawangkaew", nil], "Round 1 by name: the seeded player only")
        XCTAssertTrue(clean.matches.allSatisfy { $0.sets == nil })
        // The account's switch alone does it too; nothing hidden leaves the answer as it is.
        XCTAssertEqual(SportEventsSkeletonRules.sanitised(try SportPagesFixture.events("WTA Tour"), hidden: true).events.first?
            .matches.first { $0.id == final.id }?.players.first?.name, nil)
        XCTAssertEqual(SportEventsSkeletonRules.sanitised(try SportPagesFixture.events("WTA Tour"), hidden: false), try SportPagesFixture.events("WTA Tour"))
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

    /// H3: tennis, golf and UFC pages have the event's Watch (live) and Record (before it) again, from its C-R card.
    func testAnEventPageHasWatchLiveAndRecordBefore() throws {
        let front = try SportPagesFixture.front()
        for league in ["UFC", "PGA Tour", "WTA Tour"] {
            let page = try SportPagesFixture.events(league)
            let card = try XCTUnwrap(page.events.lazy.compactMap { front.game($0.id) }.first, league)
            let start = try XCTUnwrap(SportFrontText.event(card)?.best.map { SportFrontText.event(card)!.start(on: $0) })
            XCTAssertEqual(SportEventsSkeletonRules.eventAction(card, now: start.addingTimeInterval(600)), "Watch", league)
            XCTAssertEqual(SportEventsSkeletonRules.eventAction(card, now: start.addingTimeInterval(-3_600)), "Record", league)
        }
    }

    /// M1: the side, the full table and the off-season's table take one decision: hidden stays hidden and a frozen table
    /// shows with its label wherever it is drawn (before, the full table and the off-season ignored both).
    func testEveryTableTakesTheOneTableDecision() throws {
        let frozen = try JSONDecoder().decode(SportSkeletonFields.self, from: Data(#"{"spoiler":{"hidden":true,"reason":"unwatched"},"standings":{"hidden":false,"frozen":{"asOf":1765000000000,"label":"after round 12"}}}"#.utf8))
        let hiddenPage = try JSONDecoder().decode(SportSkeletonFields.self, from: Data(#"{"spoiler":{"hidden":true,"reason":"unwatched"}}"#.utf8))
        typealias R = SportFixtureSkeletonRules
        XCTAssertEqual(R.sideTable(frozen, accountHidden: false, scoresMissing: false, note: "after week 14"), .shown(note: "after round 12"))
        XCTAssertEqual(R.sideTable(frozen, accountHidden: true, scoresMissing: false, note: "after week 14"), .hidden)
        XCTAssertEqual(R.sideTable(hiddenPage, accountHidden: false, scoresMissing: false, note: "last season"), .hidden)
        XCTAssertEqual(R.sideTable(SportSkeletonFields(), accountHidden: false, scoresMissing: false, note: "last season"), .shown(note: "last season"))
        XCTAssertEqual(R.sideTable(SportSkeletonFields(), accountHidden: false, scoresMissing: true, note: nil), .missing)
    }

    /// M9: the NFL's "All 16 teams" opens the conference shown, not the default (switched away from first).
    func testTheFullTableOpensTheConferenceShown() throws {
        let route = SportListRoute(league: "NFL", kind: .table, group: "AFC")
        let all = [SportFixtureSkeletonRules.Conference(name: "NFC", rows: []), SportFixtureSkeletonRules.Conference(name: "AFC", rows: [])]
        XCTAssertEqual(SportFixtureSkeletonRules.conference(all, chosen: route.group, focus: "NFC")?.name, "AFC")
        XCTAssertNotEqual(route, SportListRoute(league: "NFL", kind: .table), "the route keeps its conference")
    }

    /// M10: a league of several groups keeps its group choice and every row (a 24-team table is not cut to 20).
    func testAMultiGroupTableKeepsTheGroupAndEveryRow() throws {
        func rows(_ n: Int, followed: Int? = nil) -> [FixtureLeague.Row] {
            (1...n).map { FixtureLeague.Row(id: "\($0)", rank: $0, abbr: "T\($0)", name: "Team \($0)", logo: nil, values: ["\($0)"],
                                            followed: $0 == followed) }
        }
        let a = FixtureLeague.Table(title: "Group A", columns: ["Pts"], rows: rows(24))
        let b = FixtureLeague.Table(title: "Group B", columns: ["Pts"], rows: rows(4, followed: 2))
        XCTAssertEqual(SportFixtureSkeletonRules.group([a, b], chosen: nil)?.title, "Group B", "the followed team's group first")
        XCTAssertEqual(SportFixtureSkeletonRules.group([a, b], chosen: "Group A")?.title, "Group A")
        XCTAssertEqual(SportFixtureSkeletonRules.table(a).rows.count, 24)
    }

    /// M2: with the account's switch off, F1 honours `results.hidden`, `standings.hidden` and `standings.frozen`, and
    /// cricket `series.hidden`, each with the reason's words.
    func testF1AndCricketHonourWhatTheServerWithholds() throws {
        func f1(_ json: String) throws -> F1Page { try JSONDecoder().decode(F1Page.self, from: Data(json.utf8)) }
        let withheld = try f1(#"{"available":true,"spoiler":{"hidden":true,"reason":"unwatched"},"results":{"kind":"race","title":"Last race","rows":[],"hidden":true},"standings":{"afterRound":null,"drivers":[],"constructors":[],"hidden":true}}"#)
        XCTAssertEqual(SportF1SkeletonRules.resultsHidden(withheld, accountHidden: false), "Hidden until you’ve watched")
        XCTAssertEqual(SportF1SkeletonRules.standings(withheld, accountHidden: false), .hidden)
        let frozen = try f1(#"{"available":true,"spoiler":{"hidden":true,"reason":"unwatched"},"results":{"kind":"race","title":"Last race","rows":[],"hidden":true},"standings":{"afterRound":12,"drivers":[],"constructors":[],"hidden":false,"frozen":{"asOf":1765000000000,"label":"after round 12"}}}"#)
        XCTAssertEqual(SportF1SkeletonRules.standings(frozen, accountHidden: false), .frozen("after round 12"))
        XCTAssertEqual(SportF1SkeletonRules.standings(frozen, accountHidden: true), .hidden)
        let open = try f1(#"{"available":true,"results":{"kind":"race","title":"Last race","rows":[]}}"#)
        XCTAssertNil(SportF1SkeletonRules.resultsHidden(open, accountHidden: false))
        XCTAssertEqual(SportF1SkeletonRules.resultsHidden(open, accountHidden: true), "Scores hidden")
        let series = try JSONDecoder().decode(CricketSeries.self, from: Data(#"{"id":"1","name":"Tour","matches":[],"hidden":true}"#.utf8))
        XCTAssertTrue(series.hidden)
        XCTAssertEqual(SportSkeletonFields.hiddenText("spoilerFree"), "Scores hidden")
    }

    /// 1.11.1 (item 8, Mark): the iPad's F1 page: the Constructors heading is level with Last race and Drivers, which sit
    /// below the strip and `gapAbove`. Before, the side column began at the strip's top (no `sideTop`, so the heading's y
    /// was 0 against the others' 66).
    func testTheConstructorsHeadingIsLevelWithLastRaceAndDriversOnTheIPad() {
        typealias R = SportF1SkeletonRules
        let strip = SportPadPageLayout.chipHeight, gap = Double(SportSkeletonMetrics.gapAbove)
        let main = R.mainHeadingTop(stripHeight: strip, gapAbove: gap)
        XCTAssertEqual(main, strip + gap)
        XCTAssertEqual(R.sideTop(padLandscape: true, stripHeight: strip, gapAbove: gap), main, "the three headings are level")
        XCTAssertEqual(R.sideTop(padLandscape: false, stripHeight: strip, gapAbove: gap), 0,
                       "portrait (below the main area), the Apple TV and the iPhone: no offset")
    }

    /// M3: under `unwatched` only the game's own recording hides it (other scores stay); `spoilerFree`/`unknown` hide
    /// all; a server-redacted played game shows dashes; no scores feed: "Live" with the channel, never a stale clock.
    func testEachRowDecidesItsOwnVisibility() {
        func side(_ score: String?) -> FixtureLeague.Side { .init(id: "1", abbr: "A", name: "A", score: score, followed: false) }
        var game = FixtureLeague.Game(id: "g", start: 0, status: "live", detail: "62'", situation: "3rd & 4", home: side("1"),
                                      away: side("0"), channels: [])
        let unwatched = SportSkeletonFields.Spoiler(hidden: true, reason: "unwatched")
        XCTAssertFalse(SportSkeletonRowText.hidden(game, accountHidden: false, spoiler: unwatched), "an unrelated game keeps its score")
        game.rec = .partial
        XCTAssertTrue(SportSkeletonRowText.hidden(game, accountHidden: false, spoiler: unwatched))
        game.rec = nil
        XCTAssertTrue(SportSkeletonRowText.hidden(game, accountHidden: false, spoiler: .init(hidden: true, reason: "unknown")))
        XCTAssertTrue(SportSkeletonRowText.hidden(game, accountHidden: true, spoiler: nil))
        let missing = SportSkeletonRowText.status(game, now: Date(), channel: "Optus Sport 1", hidden: false, missing: true)
        XCTAssertEqual(missing.text, "Live")
        XCTAssertEqual(missing.detail, "Optus Sport 1", "no stale live detail")
        var redacted = game
        redacted.status = "done"; redacted.home.score = nil; redacted.away.score = nil
        XCTAssertTrue(SportSkeletonRowText.scores(redacted, hidden: false, missing: false) == ("–", "–"))
    }

    /// M4: a C-AA UFC answer's chips are the card's parts (keys early | prelims | main) of `periodEvent`; choosing one
    /// shows its bouts (before, the chips were compared with event ids and nothing changed).
    func testUFCPartChipsShowTheirBouts() throws {
        let page = try SportPagesFixture.events("UFC") { json in
            let events = json["events"] as? [[String: Any]] ?? []
            json["periodEvent"] = events.last?["id"]
            json["periods"] = [["key": "prelims", "label": "Prelims", "state": "upcoming", "live": 0, "selected": false],
                               ["key": "main", "label": "Main card", "state": "upcoming", "live": 0, "selected": true]]
        }
        let event = try XCTUnwrap(SportFightSkeletonRules.event(page, periods: page.skeleton.periods ?? []))
        XCTAssertEqual(event.id, page.periodEvent, "the event is periodEvent, not a chip key")
        let chosen = SportFightSkeletonRules.periods(page, chosen: "prelims")
        XCTAssertEqual(SportFightSkeletonRules.part(page, periods: chosen), "prelims")
        let columns = SportFightSkeletonRules.columns(event, part: "prelims")
        XCTAssertEqual(columns.first?.title, "Prelims")
        XCTAssertEqual(columns.first?.bouts.map(\.id), event.bouts.filter { $0.card == "prelims" }.map(\.id))
        XCTAssertFalse(columns.first?.bouts.isEmpty ?? true)
    }

    /// M6: tennis rounds by their raw C-AA keys in draw order (two draws' "Quarterfinal" are one round, keyed as the
    /// server keys it); the full list keeps the round.
    func testTennisRoundsUseRawKeysInDrawOrder() throws {
        let page = try SportPagesFixture.events("WTA Tour")
        let event = try XCTUnwrap(page.events.first)
        let periods = SportEventsSkeletonRules.tennisPeriods(page, event: event, chosen: "Quarterfinal")
        XCTAssertEqual(periods.map(\.key), ["Round 2", "Quarterfinal", "Final"], "raw keys, the draw's order")
        XCTAssertEqual(periods.map(\.label), ["R2", "Quarters", "Final"])
        let rounds = SportEventsSkeletonRules.tennisRounds(event, periods: periods)
        XCTAssertEqual(rounds.key, "Quarterfinal")
        XCTAssertFalse(rounds.current.isEmpty)
        XCTAssertEqual(rounds.previousLabel, "R2")
        XCTAssertTrue(SportEventsSkeletonRules.fullMatches(event, round: "Quarterfinal").allSatisfy { $0.round == "Quarterfinal" })
    }

    /// M7: a full list longer than the screen holds scrolls in even columns, every row in one (the last reachable).
    func testALongFullListScrollsAndKeepsItsLastRow() {
        let items = Array(1...30)
        for shape in [SportShape.tv, .padLandscape, .padPortrait] {
            XCTAssertTrue(shape.fullListScrolls(items.count))
            let columns = shape.fullList(items)
            XCTAssertEqual(columns.flatMap { $0 }, items, "\(shape): every row, the last included")
            XCTAssertLessThanOrEqual(columns.count, shape == .padPortrait ? 2 : 3)
        }
        XCTAssertFalse(SportShape.tv.fullListScrolls(16))
        XCTAssertFalse(SportShape.phone.fullListScrolls(30))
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

    /// M5: cricket's strip is the contract's (keys `dayN`, marks kept) with the chosen chip selected; "Also today" keeps
    /// four and "All N matches" on fixed layouts, every match on the iPhone.
    func testCricketUsesTheContractStripAndListsEveryMatch() throws {
        let server = [SportPeriod(key: "day3", label: "Day 3", state: .finished, start: nil, selected: false, rec: .partial),
                      SportPeriod(key: "day4", label: "Day 4", state: .live, start: nil, selected: true)]
        let page = try SportPagesFixture.part(["cricket"]) as CricketPage
        let lead = try XCTUnwrap(page.lead)
        let periods = CricketSkeletonRules.periods(lead, series: page.series, server: server, chosen: "day3")
        XCTAssertEqual(periods.map(\.key), ["day3", "day4"])
        XCTAssertEqual(periods.first?.rec, .partial, "the marks stay")
        XCTAssertEqual(periods.first(where: \.selected)?.key, "day3")
        XCTAssertTrue(CricketSkeletonRules.periods(lead, series: page.series).allSatisfy { !$0.key.hasPrefix("d") || $0.key.hasPrefix("day") })
        let six = Array(repeating: try XCTUnwrap(page.others.first), count: 6)
        XCTAssertEqual(CricketSkeletonRules.others(six, phone: false).shown.count, 4)
        XCTAssertEqual(CricketSkeletonRules.others(six, phone: false).more, 6)
        XCTAssertEqual(CricketSkeletonRules.others(six, phone: true).shown.count, 6)
        XCTAssertNil(CricketSkeletonRules.others(six, phone: true).more)
    }

    // MARK: Codex round 2

    /// Round 2 H1: a draw sent from its quarter-finals on (a later-round-only payload) names nobody while results are
    /// hidden: the first round present is not the draw's opening round (before, the quarter-finalists kept their names).
    func testALaterRoundOnlyDrawIsNamelessWhileHidden() throws {
        let page = try SportPagesFixture.events("WTA Tour") { json in
            json["spoiler"] = ["hidden": true, "reason": "spoilerFree"]
            var events = json["events"] as? [[String: Any]] ?? []
            events[0]["matches"] = (events[0]["matches"] as? [[String: Any]] ?? []).filter { ($0["round"] as? String) != "Round 2" }
            events[0]["draws"] = [["name": "Women's Singles", "rounds": [["name": "Quarterfinal", "matchIds": []]]]]
            json["events"] = events
        }
        let event = try XCTUnwrap(page.events.first)
        XCTAssertTrue(event.matches.contains { $0.players.contains { $0.name != nil } }, "the payload names them")
        let clean = try XCTUnwrap(SportEventsSkeletonRules.sanitised(page, hidden: false).events.first)
        XCTAssertTrue(clean.matches.allSatisfy { $0.players.allSatisfy { $0.name == nil && $0.seed == nil } },
                      "no round here is known to be the draw's opening round")
    }

    /// Round 2 H1: the server's `resultsWithheld` on an event hides its results with no spoiler flag at all (the account
    /// and the page show results): no sets, no winner, later rounds nameless; an opening round keeps its names.
    func testAWithheldEventHidesItsResultsWithNoSpoilerFlags() throws {
        let page = try SportPagesFixture.events("WTA Tour") { json in
            json["spoiler"] = nil
            var events = json["events"] as? [[String: Any]] ?? []
            for index in events.indices { events[index]["hidden"] = nil; events[index]["resultsWithheld"] = true }
            json["events"] = events
        }
        let clean = SportEventsSkeletonRules.sanitised(page, hidden: false)
        let matches = clean.events.flatMap(\.matches)
        XCTAssertFalse(matches.isEmpty)
        XCTAssertTrue(matches.allSatisfy { $0.sets == nil && $0.players.allSatisfy { $0.winner == nil } })
        XCTAssertTrue(matches.filter { $0.round == "Final" || $0.round == "Quarterfinal" || $0.round == "Round 2" }
            .allSatisfy { $0.players.allSatisfy { $0.name == nil } })
        // The server's rule after review: a main-draw Round 1 name only for the seeded (or DA/WC/SE/PR), never Q/LL, never
        // someone in a qualifying round here (a pair: either partner); qualifying's first round keeps every name.
        let singles = try XCTUnwrap(matches.first { $0.round == "Round 1" && $0.draw == "Women's Singles" })
        XCTAssertEqual(singles.players.map(\.name), ["Mananchaya Sawangkaew", nil], "seeded kept, unseeded TBD")
        let doubles = try XCTUnwrap(matches.first { $0.round == "Round 1" && $0.draw == "Women's Doubles" })
        XCTAssertTrue(doubles.players.allSatisfy { $0.name == nil }, "the seeded pair has a qualifier (Kobori): TBD; the other unseeded")
        XCTAssertTrue(try XCTUnwrap(matches.first { $0.round == "Qualifying 1st Round" }).players.allSatisfy { $0.name != nil })
        XCTAssertTrue(matches.filter { $0.round == "Qualifying Final" }.allSatisfy { $0.players.allSatisfy { $0.name == nil } })
        typealias P = TennisMatch.Player
        func keeps(_ p: P, _ round: String = "Round 1") -> Bool { SportEventsSkeletonRules.keepsName(p, round: round, qualifiers: ["Q One"]) }
        XCTAssertTrue(keeps(P(name: "A", seed: nil, country: nil, winner: nil, entry: "WC")), "a wildcard")
        XCTAssertFalse(keeps(P(name: "A", seed: 3, country: nil, winner: nil, entry: "LL")), "a lucky loser, even seeded")
        XCTAssertFalse(keeps(P(name: "Q One", seed: 2, country: nil, winner: nil)), "played qualifying here")
        XCTAssertTrue(keeps(P(name: "A", seed: 1, country: nil, winner: nil), "Round Robin"))
        XCTAssertFalse(keeps(P(name: "A", seed: 1, country: nil, winner: nil), "Round of 128"), "not known to open the draw")
        for name in ["Round 1", "1st Round", "First Round", "Qualifying 1st Round", "Round Robin"] {
            XCTAssertTrue(SportEventsSkeletonRules.isOpeningRound(name), name)
        }
        for name in ["Round 2", "Round of 128", "Quarterfinal", "Qualifying Final", "Final"] {
            XCTAssertFalse(SportEventsSkeletonRules.isOpeningRound(name), name)
        }
        XCTAssertFalse(SportEventsSkeletonRules.isOpeningRound(nil))
    }

    /// Round 2 H2: the event page is final while its front card still says live (its airing window open): the header
    /// never tunes the card's channel (the coverage after it). With a recording it plays that (by the event's id);
    /// without one there is no Watch. Once the card catches up (finished) the recording stays.
    func testAFinalEventPageWithALiveCardWatchesItsRecordingNotTheChannel() throws {
        let front = try SportPagesFixture.front()
        let page = try SportPagesFixture.events("UFC") { json in
            var events = json["events"] as? [[String: Any]] ?? []
            events[0]["status"] = "final"
            json["events"] = events
        }
        let event = try XCTUnwrap(page.events.first)
        let done = SportEventsSkeletonRules.phase(event.status) == .finished
        XCTAssertTrue(done)
        let card = try XCTUnwrap(front.game(event.id))
        let live = try XCTUnwrap(SportFrontText.event(card))
        let now = live.start(on: try XCTUnwrap(live.best)).addingTimeInterval(600)
        XCTAssertEqual(SportEventsSkeletonRules.eventAction(card, now: now), "Watch", "the card alone would tune it")
        let recording = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":41,"title":"UFC","status":"completed","is_partial":0,"duration_sec":10800,"gameId":"\#(event.id)"}"#.utf8))
        XCTAssertNil(SportEventsSkeletonRules.eventAction(card: card, eventID: event.id, eventDone: done, now: now, recordings: []),
                     "no recording: no Watch")
        XCTAssertEqual(SportEventsSkeletonRules.eventAction(card: card, eventID: event.id, eventDone: done, now: now, recordings: [recording]),
                       .init(word: "Watch", press: .recording(event.id)))
        let caughtFront: SportFront = try SportPagesFixture.part(["front"]) { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == event.id { games[index]["status"] = "finished" }
            json["games"] = games
        }
        let caughtUp = try XCTUnwrap(caughtFront.game(event.id))
        XCTAssertTrue(caughtUp.terminal)
        XCTAssertEqual(SportEventsSkeletonRules.eventAction(card: caughtUp, eventID: event.id, eventDone: false, now: now, recordings: [recording])?.press,
                       .recording(event.id), "the card finished: the recording stays")
        // Not over on either side: the card's Watch, as before.
        XCTAssertEqual(SportEventsSkeletonRules.eventAction(card: card, eventID: event.id, eventDone: false, now: now, recordings: [])?.press,
                       .card(card))
    }

    /// Round 2 M8: a suspended fixture (`done`, detail "Suspended") reads "Suspended", never "Finished"; shown, the score
    /// when it stopped and no loser; hidden, no result placeholders; spoken the same way.
    func testASuspendedFixtureKeepsItsNoResultState() {
        func side(_ name: String, _ score: String?) -> FixtureLeague.Side { .init(id: name, abbr: name, name: name, score: score, followed: false) }
        let game = FixtureLeague.Game(id: "s", start: SportPagesFixture.now.timeIntervalSince1970 * 1000, status: "done",
                                      detail: "Suspended", situation: nil, home: side("Burnley", "1"), away: side("Fulham", "0"),
                                      channels: [])
        let now = SportPagesFixture.now
        let status = SportSkeletonRowText.status(game, now: now, channel: nil, hidden: false, calendar: SportPagesFixture.utc)
        XCTAssertEqual(status.text, "Suspended")
        XCTAssertEqual(status.tone, .finished)
        XCTAssertTrue(SportSkeletonRowText.scores(game, hidden: false, missing: false) == ("1", "0"), "shown: the score when it stopped")
        XCTAssertNil(SportSkeletonRowText.loser(game, hidden: false), "no result: nobody dimmed")
        XCTAssertTrue(SportSkeletonRowText.scores(game, hidden: true, missing: false) == (nil, nil), "hidden: no result placeholders")
        XCTAssertEqual(SportSkeletonRowText.status(game, now: now, channel: nil, hidden: true, calendar: SportPagesFixture.utc).text, "Suspended")
        let shown = SportSkeletonRowText.spoken(game, awayFirst: false, hidden: false, missing: false, now: now, channel: nil,
                                                calendar: SportPagesFixture.utc)
        XCTAssertTrue(shown.hasPrefix("Burnley 1, Fulham 0, Suspended"), shown)
        let hidden = SportSkeletonRowText.spoken(game, awayFirst: false, hidden: true, missing: false, now: now, channel: nil,
                                                 calendar: SportPagesFixture.utc)
        XCTAssertTrue(hidden.hasPrefix("Burnley, Fulham, Suspended"), hidden)
        XCTAssertFalse(hidden.contains("Finished") || hidden.contains("score hidden"), hidden)
    }

    /// Round 2 M3: a full list keeps the event it was opened on through a refresh that moved the page's focus to
    /// another event, and says so once that event leaves the answer (before, it drew the other event's list).
    func testAFullListKeepsItsEventThroughARefresh() throws {
        let page = try SportPagesFixture.events("UFC")
        XCTAssertEqual(page.events.count, 2)
        let opened = page.events[1].id
        var moved = page
        moved.periodEvent = page.events[0].id
        XCTAssertEqual(SportEventsSkeletonRules.listEvent(moved, eventID: opened), .event(page.events[1]))
        var gone = page
        gone.events = [page.events[0]]
        XCTAssertEqual(SportEventsSkeletonRules.listEvent(gone, eventID: opened), .unavailable)
        XCTAssertEqual(SportEventsSkeletonRules.listEvent(gone, eventID: nil), SportEventsSkeletonRules.event(gone).map { .event($0) })
    }

    /// Round 2 M2: a Test's day chips are status (not buttons); a tour's match chip resolves to its front card, so a
    /// live or scheduled match presses as its card (before: no card and no event, so nothing happened).
    func testCricketDayChipsAreStatusAndMatchChipsOpenTheirCard() throws {
        let page = try SportPagesFixture.part(["cricket"]) as CricketPage
        let lead = try XCTUnwrap(page.lead)
        let days = CricketSkeletonRules.periods(lead, series: page.series, server: nil, chosen: nil)
        XCTAssertTrue(days.contains { $0.key == "day4" })
        XCTAssertFalse(CricketSkeletonRules.chipsAct(days), "a Test's days are status only")
        let front = try SportPagesFixture.front()
        let card = try XCTUnwrap(front.games.first { $0.family == .cricket && !$0.terminal })
        let withCard = try SportPagesFixture.part(["cricket"]) { json in
            var series = json["series"] as? [String: Any] ?? [:]
            var matches = series["matches"] as? [[String: Any]] ?? []
            if let index = matches.firstIndex(where: { "\($0["id"] ?? "")" == "1525661" }) { matches[index]["card"] = card.id }
            series["matches"] = matches
            json["series"] = series
        } as CricketPage
        let chip = SportPeriod(key: "1525661", label: "3rd Test", state: .live, start: nil, selected: false)
        XCTAssertTrue(CricketSkeletonRules.chipsAct([chip]), "a tour's match chips act")
        let press = try XCTUnwrap(CricketSkeletonRules.seriesPress(chip, series: withCard.series, front: front,
                                                                   now: SportPagesFixture.now))
        XCTAssertEqual(press.card, card)
        XCTAssertFalse(press.finished)
        XCTAssertEqual(SportCardActions.route(card: press.card, event: nil, cardID: press.cardID, finished: press.finished), .card(card),
                       "it presses as its card (Watch live, Record before)")
    }

    /// Round 2 M1: a chip pressed selects nothing until its answer is committed; a selected period the answer has no
    /// round for is loading, retry after a failed request, or empty, never the current round's games under it. The NFL
    /// keeps the server's week key.
    func testAPeriodIsSelectedFromTheCommittedAnswer() throws {
        var fixture = FixtureLeague(league: "EPL", rounds: [
            .init(key: "w14", label: "Week 14", current: true, games: [], note: nil)
        ], views: [], awayFirst: false)
        fixture.skeleton.periods = [SportPeriod(key: "w14", label: "Week 14", state: .finished, start: nil, selected: true),
                                    SportPeriod(key: "w15", label: "Week 15", state: .upcoming, start: nil, selected: false)]
        XCTAssertEqual(SportFixtureSkeletonRules.chosen(fixture, committed: nil, local: "w15"), nil, "the shown answer's, not the chip pressed")
        let asked = SportFixtureSkeletonRules.periods(fixture, chosen: "w15")
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(fixture, periods: asked, inFlight: true), .loading)
        // Validation: the server answered with week 15 selected but its round left out (an upstream timeout): a retry,
        // never "No games in this round" and never week 14's games under it.
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(fixture, periods: asked, inFlight: false), .retry)
        let shown = SportFixtureSkeletonRules.periods(fixture, chosen: "w14")
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(fixture, periods: shown, inFlight: false), .games(fixture.rounds[0]),
                       "a round sent empty is confirmed empty: No games in this round")

        let json = #"{"available":true,"weeks":[{"number":15,"key":"2:15","label":"Week 15","current":true,"games":[]}]}"#
        let page = try JSONDecoder().decode(NFLPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.weeks.first?.key, "2:15")
        XCTAssertEqual(FixtureText.nfl(page, following: [], spoilerFree: false).rounds.first?.key, "2:15")
    }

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

    /// Round 2 M8 (validation): an in-play suspension arrives as `break` with detail "Suspended"; spoiler-free must not
    /// turn it into "Live" (row and VoiceOver), shown or hidden.
    func testAnInPlaySuspensionIsSuspendedShownAndHidden() {
        XCTAssertEqual(FixtureText.detail("Suspended", status: "break", spoilerFree: true), "Suspended")
        XCTAssertEqual(FixtureText.detail("Suspended", status: "break", spoilerFree: false), "Suspended")
        func side(_ name: String, _ score: String?) -> FixtureLeague.Side { .init(id: name, abbr: name, name: name, score: score, followed: false) }
        for spoilerFree in [false, true] {
            let game = FixtureLeague.Game(id: "b", start: SportPagesFixture.now.timeIntervalSince1970 * 1000, status: "break",
                                          detail: FixtureText.detail("Suspended", status: "break", spoilerFree: spoilerFree),
                                          situation: nil, home: side("Burnley", spoilerFree ? nil : "1"),
                                          away: side("Fulham", spoilerFree ? nil : "0"), channels: [])
            let status = SportSkeletonRowText.status(game, now: SportPagesFixture.now, channel: "Optus Sport 1", hidden: spoilerFree,
                                                     calendar: SportPagesFixture.utc)
            XCTAssertEqual(status.text, "Suspended", "spoiler-free \(spoilerFree)")
            XCTAssertNotEqual(status.tone, .live)
            let spoken = SportSkeletonRowText.spoken(game, awayFirst: false, hidden: spoilerFree, missing: false, now: SportPagesFixture.now,
                                                     channel: "Optus Sport 1", calendar: SportPagesFixture.utc)
            XCTAssertTrue(spoken.contains("Suspended") && !spoken.contains("Live"), spoken)
        }
    }

    /// Round 2 M2 (validation): a finished tour match's chip is always a button, whatever recordings were cached: in
    /// or outside the front feed's window, with or without a finished card. Its press looks the recording up fresh.
    func testAFinishedTourChipIsAlwaysAButtonThatLooksUpFresh() throws {
        let now = SportPagesFixture.now
        let page = try SportPagesFixture.part(["cricket"]) { json in
            var series = json["series"] as? [String: Any] ?? [:]
            var matches = series["matches"] as? [[String: Any]] ?? []
            for index in matches.indices { matches[index]["card"] = "espn:cricket:old\(index)" }
            series["matches"] = matches
            json["series"] = series
        } as CricketPage
        let front = try SportPagesFixture.front()
        let done = try XCTUnwrap(page.series?.matches.first { $0.status == .done })
        let chip = SportPeriod(key: done.id, label: "1st Test", state: .finished, start: nil, selected: false)
        let press = try XCTUnwrap(CricketSkeletonRules.seriesPress(chip, series: page.series, front: front, now: now),
                                  "no card in the window: still a button")
        XCTAssertNil(press.card)
        XCTAssertTrue(press.finished)
        XCTAssertEqual(CricketSkeletonRules.actingChips([chip], series: page.series, front: front, now: now), [done.id])

        // A finished front card (the fixture's first game made finished): a button too, pressed as a finished game.
        let finishedFront = try SportPagesFixture.part(["front"]) { json in
            var games = json["games"] as? [[String: Any]] ?? []
            if !games.isEmpty { games[0]["status"] = "finished" }
            json["games"] = games
        } as SportFront
        let card = try XCTUnwrap(finishedFront.games.first { $0.terminal })
        let carded = try SportPagesFixture.part(["cricket"]) { json in
            var series = json["series"] as? [String: Any] ?? [:]
            var matches = series["matches"] as? [[String: Any]] ?? []
            for index in matches.indices { matches[index]["card"] = card.id }
            series["matches"] = matches
            json["series"] = series
        } as CricketPage
        let cardPress = try XCTUnwrap(CricketSkeletonRules.seriesPress(chip, series: carded.series, front: finishedFront, now: now))
        XCTAssertTrue(cardPress.finished)
        XCTAssertEqual(SportCardActions.route(card: cardPress.card, event: nil, cardID: cardPress.cardID, finished: true),
                       .recording(card.id))
    }

    /// Round 2 M2 (validation): a finished chip's press is never silent. The fresh list without its recording says
    /// "No recording of this match."; a failed lookup says so with Try again; a recording added while the page is open
    /// plays on the next press (the lookup is made at the press, from no snapshot).
    func testAFinishedTourChipPressSaysWhyNothingPlayed() throws {
        let gameId = "espn:cricket:old0"
        XCTAssertEqual(SportCardRules.finishedResult(SportCardRules.finished(gameId: gameId, recordings: [])), .noRecording)
        XCTAssertEqual(CricketSkeletonRules.chipNotice(.noRecording, key: "m1"),
                       CricketSkeletonRules.ChipNotice(key: "m1", text: "No recording of this match.", retry: false))
        XCTAssertEqual(SportCardRules.finishedResult(nil), .failed, "the lookup failed")
        XCTAssertEqual(CricketSkeletonRules.chipNotice(.failed, key: "m1"),
                       CricketSkeletonRules.ChipNotice(key: "m1", text: "Recordings didn’t load.", retry: true))
        let added = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":9,"title":"1st Test","status":"completed","is_partial":0,"duration_sec":3600,"gameId":"\#(gameId)"}"#.utf8))
        let choice = SportCardRules.finished(gameId: gameId, recordings: [added])
        XCTAssertEqual(choice, .playRecording(9))
        XCTAssertEqual(SportCardRules.finishedResult(choice), .played)
        XCTAssertNil(CricketSkeletonRules.chipNotice(.played, key: "m1"), "played: nothing to say")
    }

    /// Round 2 M1 (validation): an answer that selects a server period with no round for it is the round's Try again,
    /// never off-season; a round sent with no games is "No games in this round"; a true off-season answer is off-season.
    func testASelectedPeriodMissingFromTheAnswerIsARetryNotOffSeason() {
        let periods = [SportPeriod(key: "w14", label: "Week 14", state: .finished, start: nil, selected: false),
                       SportPeriod(key: "w15", label: "Week 15", state: .upcoming, start: nil, selected: true)]
        var none = FixtureLeague(league: "EPL", rounds: [], views: [], awayFirst: false)
        none.skeleton.periods = periods
        XCTAssertEqual(SportFixtureSkeletonRules.main(none, committed: "w15", empty: true), .page)
        XCTAssertEqual(SportFixtureSkeletonRules.main(none, committed: nil, empty: true), .page, "the answer's own selection")
        let shown = SportFixtureSkeletonRules.periods(none, chosen: "w15")
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(none, periods: shown, inFlight: false), .retry)
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(none, periods: shown, inFlight: true), .loading)
        var marked = none
        marked.skeleton.offSeason = .init(startsAt: nil, label: "Back in August")
        XCTAssertEqual(SportFixtureSkeletonRules.main(marked, committed: "w15", empty: true), .page, "a missing round is a retry")

        var sent = FixtureLeague(league: "EPL", rounds: [.init(key: "w15", label: "Week 15", current: true, games: [], note: nil)],
                                 views: [], awayFirst: false)
        sent.skeleton.periods = periods
        XCTAssertEqual(SportFixtureSkeletonRules.main(sent, committed: "w15", empty: false), .page)
        XCTAssertEqual(SportFixtureSkeletonRules.roundView(sent, periods: SportFixtureSkeletonRules.periods(sent, chosen: "w15"),
                                                           inFlight: false), .games(sent.rounds[0]), "No games in this round")

        let quiet = FixtureLeague(league: "EPL", rounds: [], views: [], awayFirst: false)
        XCTAssertEqual(SportFixtureSkeletonRules.main(quiet, committed: nil, empty: true), .offSeason)
        var unselected = quiet
        unselected.skeleton.periods = periods.map { var p = $0; p.selected = false; return p }
        XCTAssertEqual(SportFixtureSkeletonRules.main(unselected, committed: nil, empty: true), .offSeason)
        var closed = sent
        closed.skeleton.offSeason = .init(startsAt: nil, label: "Back in August")
        XCTAssertEqual(SportFixtureSkeletonRules.main(closed, committed: "w15", empty: false), .offSeason)
    }

    /// A13: the focused standings row is scrolled into view: the first to the top, the last to the bottom, any other
    /// to the middle (so the rows around it show); an id the table does not hold moves nothing.
    func testTheFocusedStandingsRowIsKeptOnScreen() {
        let ids = ["a", "b", "c", "d"]
        XCTAssertEqual(SportTableScroll.anchor("a", in: ids), .top)
        XCTAssertEqual(SportTableScroll.anchor("c", in: ids), .center)
        XCTAssertEqual(SportTableScroll.anchor("d", in: ids), .bottom)
        XCTAssertNil(SportTableScroll.anchor("z", in: ids))
    }
}
