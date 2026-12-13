import XCTest
@testable import PigTV

/// D-44 batch 5 (Apple 119): what the Recordings tab draws: the featured recording, the cards, Coming up, and the
/// teams of a game recording.
final class RecordingsHomeTests: XCTestCase {
    private func recording(_ json: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(json.utf8))
    }
    private func schedule(_ json: String) throws -> ScheduledRecording {
        try JSONDecoder().decode(ScheduledRecording.self, from: Data(json.utf8))
    }

    func testFeaturedIsTheNewestPartlyWatchedThenTheNewestUnwatched() throws {
        let live = try recording(#"{"id":5,"title":"Live","started_at":5000,"status":"recording"}"#)
        let new = try recording(#"{"id":4,"title":"New","started_at":4000,"status":"completed","duration_sec":1800}"#)
        let partly = try recording(#"{"id":3,"title":"Partly","started_at":3000,"status":"completed","duration_sec":1800}"#)
        let failed = try recording(#"{"id":2,"title":"Failed","started_at":6000,"status":"failed"}"#)
        let shelf = RecordingsHome.shelf([partly, failed, new, live])
        XCTAssertEqual(shelf.map(\.id), [5, 4, 3], "recording now first, then newest; never a failed one")
        let progress: (Recording) -> RecordingProgress = { $0.id == 3 ? RecordingProgress(fraction: 0.5, watched: false) : .none }
        XCTAssertEqual(RecordingsHome.featured(shelf, progress: progress)?.id, 3, "Continue wins")
        XCTAssertEqual(RecordingsHome.featured(shelf, progress: { _ in .none })?.id, 4, "else the newest finished")
        XCTAssertEqual(RecordingsHome.cards(shelf, featured: partly).map(\.id), [5, 4])
        XCTAssertEqual(RecordingsHome.shelf([new, live], hidden: ["recording:4"]).map(\.id), [5], "one waiting on its Undo is gone")
    }

    #if os(tvOS)
    /// 1.4.2 (TestFlight 1.4.1 item 12): Latest lists every recording, the hero's too, so its rows match "All 3
    /// recordings". Before, the Apple TV's Latest got `RecordingsHome.cards` (the shelf less the hero): two rows.
    func testLatestListsEveryRecordingTheHerosToo() throws {
        let a = try recording(#"{"id":3,"title":"A","started_at":3000,"status":"completed","duration_sec":1800}"#)
        let b = try recording(#"{"id":2,"title":"B","started_at":2000,"status":"completed","duration_sec":1800}"#)
        let c = try recording(#"{"id":1,"title":"C","started_at":1000,"status":"completed","duration_sec":1800}"#)
        let shelf = RecordingsHome.shelf([a, b, c])
        let hero = try XCTUnwrap(RecordingsHome.featured(shelf) { _ in .none })
        let latest = RecordingsTV.latest(shelf)
        XCTAssertEqual(latest.map(\.id), [3, 2, 1], "every recording, newest first")
        XCTAssertTrue(latest.contains { $0.id == hero.id }, "the hero's recording is a row too")
        XCTAssertEqual(latest.count, shelf.count, "the rows match the count")
        let source = try SourceFiles.text("RecordingsView.swift")
        XCTAssertFalse(source.contains("RecordingsHome.cards(tvShelf"), "Latest is not the shelf less the hero")
        XCTAssertTrue(source.contains("RecordingsTVLatest(items: RecordingsTV.latest(tvShelf)"))
    }
    #endif

    /// 1.4.2 (TestFlight 1.4.1 item 9): a game set to record when it is listed (a game rule, no schedule yet: Arsenal v
    /// AFC Bournemouth, rule 3) is in Coming up as "Waiting for a channel" at the game's time, and leaves it once its
    /// schedule exists. Before, Coming up listed schedules only.
    func testComingUpListsAGameWaitingForItsChannel() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ms = now.timeIntervalSince1970 * 1000
        func rule(_ json: String) throws -> RecordingRule { try JSONDecoder().decode(RecordingRule.self, from: Data(json.utf8)) }
        let arsenal = try rule(#"{"id":3,"kind":"game","match":"Arsenal v AFC Bournemouth","enabled":true,"upcoming":0,"waiting":true,"gameId":"espn:soccer/eng.1:740001","gameStart":\#(ms + 7_200_000),"gameEnd":null}"#)
        let jets = try rule(#"{"id":4,"kind":"game","match":"Cardinals v Jets","enabled":true,"upcoming":0,"waiting":true,"gameId":"espn:football/nfl:401","gameStart":\#(ms + 90_000_000)}"#)
        let off = try rule(#"{"id":5,"kind":"game","match":"Off v Rule","enabled":false,"upcoming":0,"waiting":true,"gameStart":\#(ms + 7_200_000)}"#)
        let begun = try rule(#"{"id":6,"kind":"game","match":"Begun v Game","enabled":true,"upcoming":0,"waiting":true,"gameStart":\#(ms - 60_000)}"#)
        let older = try rule(#"{"id":7,"kind":"game","match":"Older v Server","enabled":true,"upcoming":0}"#)
        let team = try rule(#"{"id":8,"kind":"team","match":"Collingwood","enabled":true,"upcoming":0}"#)
        let later = try schedule(#"{"id":1,"title":"Later","program_start":\#(ms + 50_000_000),"program_end":\#(ms + 51_000_000),"status":"scheduled"}"#)
        let rules = [arsenal, jets, off, begun, older, team]

        let pending = PendingGames.rows(rules, schedules: [later], now: now)
        XCTAssertEqual(pending.map(\.title), ["Arsenal v AFC Bournemouth", "Cardinals v Jets"])
        let row = try XCTUnwrap(pending.first)
        XCTAssertEqual(row.id, -3, "never a schedule's id")
        XCTAssertEqual(row.program_start, ms + 7_200_000, "the game's time")
        XCTAssertEqual(row.statusLabel, "Waiting for a channel")
        XCTAssertTrue(row.isWaitingForChannel)
        XCTAssertFalse(row.isActive)
        XCTAssertNil(row.markState, "no ring: nothing is set to record yet")
        XCTAssertEqual(PendingGames.rule(of: row, in: rules), arsenal, "Cancel removes the rule")
        XCTAssertNil(ScheduledRows.ruleChip(row, rules: rules), "a one-game rule is not \"Every … game\"")

        // Coming up (the tab and the Scheduled page): the games among the schedules, by time.
        XCTAssertEqual(RecordingsHome.comingUp([later], pending: pending).map(\.id), [-3, 1, -4])
        XCTAssertEqual(ScheduledRows.upcoming([later], pending: pending).map(\.id), [-3, 1, -4])
        XCTAssertEqual(PendingGames.rows(rules, schedules: [], hidden: ["rule:3"], now: now).map(\.id), [-4], "waiting on its Undo")

        // Its schedule made (the listing joined it): the ordinary row takes over.
        let made = try schedule(#"{"id":9,"title":"Arsenal v AFC Bournemouth","channel_name":"Stan Sport","program_start":\#(ms + 7_200_000),"program_end":\#(ms + 14_400_000),"status":"scheduled","rule_id":3,"gameId":"espn:soccer/eng.1:740001"}"#)
        XCTAssertEqual(PendingGames.rows(rules, schedules: [made], now: now).map(\.id), [-4])
        var counted = arsenal; counted.upcoming = 1
        XCTAssertEqual(PendingGames.rows([counted], schedules: [], now: now), [])

        // Codex round 1 (server 1043): only what the server says is waiting: a cancelled game, a schedule the viewer
        // cancelled (never made again), and a 1042 server (no `waiting`) show nothing.
        var cancelled = arsenal; cancelled.waiting = false
        XCTAssertEqual(PendingGames.rows([cancelled], schedules: [], now: now), [])
        var unsaid = arsenal; unsaid.waiting = nil
        XCTAssertEqual(PendingGames.rows([unsaid], schedules: [], now: now), [])
        // Coming up's count says which are waiting (the iPhone card's label)
        XCTAssertEqual(PendingGames.counts([later] + pending), "1 scheduled, 2 waiting for a channel")
        XCTAssertEqual(PendingGames.counts([later]), "1 scheduled")
        XCTAssertEqual(PendingGames.counts(pending), "2 waiting for a channel")
        // Codex round 2: rules unread, an empty Coming up never says "Nothing scheduled"
        XCTAssertEqual(PendingGames.emptyWords(rulesFailed: false), "Nothing scheduled")
        XCTAssertEqual(PendingGames.emptyWords(rulesFailed: true), "Games waiting for a channel couldn't be checked")
    }

    func testComingUpIsWhatIsStillToStartSoonestFirstWithItsClashes() throws {
        let later = try schedule(#"{"id":1,"title":"Later","program_start":9000,"program_end":9500,"status":"scheduled"}"#)
        let sooner = try schedule(#"{"id":2,"title":"Sooner","program_start":1000,"program_end":1500,"status":"waiting","conflictsWith":[1]}"#)
        let now = try schedule(#"{"id":3,"title":"Now","program_start":500,"program_end":1500,"status":"recording"}"#)
        let done = try schedule(#"{"id":4,"title":"Done","program_start":100,"program_end":200,"status":"failed"}"#)
        let items = RecordingsHome.comingUp([later, now, done, sooner])
        XCTAssertEqual(items.map(\.id), [2, 1])
        XCTAssertTrue(RecordingsHome.clashes(sooner))
        XCTAssertFalse(RecordingsHome.clashes(later))
        XCTAssertEqual(RecordingsHome.comingUp([later, sooner], hidden: ["schedule:2"]).map(\.id), [1])
    }

    func testWhenSaysTodayTomorrowAWeekdayOrADate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        calendar.locale = Locale(identifier: "en_AU")
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 21, minute: 40))!
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }
        XCTAssertEqual(RecordingsHome.day(at(3, 22), now: now, calendar: calendar), "Today")
        XCTAssertEqual(RecordingsHome.day(at(4, 21), now: now, calendar: calendar), "Tomorrow")
        XCTAssertEqual(RecordingsHome.day(at(7, 23), now: now, calendar: calendar), "Sat")
        XCTAssertTrue(RecordingsHome.day(at(12, 5), now: now, calendar: calendar).contains("12"), "a date beyond the week")
    }

    func testAGameTitleFindsItsTeamsLogosInTheLoadedSportData() throws {
        XCTAssertEqual(RecordingTeams.sides("AFL: Collingwood v Carlton · Round 3")?.0, "Collingwood")
        XCTAssertEqual(RecordingTeams.sides("Kansas City Chiefs vs Buffalo Bills")?.1, "Buffalo Bills")
        XCTAssertNil(RecordingTeams.sides("Four Corners"))
        let game = try JSONDecoder().decode(SportsGame.self, from: Data(#"""
        {"id":"g1","league":"EPL","title":"Liverpool v Manchester City","start":1,"status":"scheduled","freshness":"fresh",
         "progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
         "competitors":[{"id":"a","name":"Manchester City","logo":"/api/logo/mci"},{"id":"b","name":"Liverpool","logo":"https://example.com/liv.png"}]}
        """#.utf8))
        let teams = RecordingTeams.match(title: "Liverpool v Man City", games: [game])
        XCTAssertEqual(teams?.map(\.name), ["Liverpool", "Manchester City"], "in the title's order")
        XCTAssertEqual(teams?.map(\.logo), [nil, "/api/logo/mci"], "only cached same-server logos")
        XCTAssertEqual(RecordingTeams.match(title: "Packers v Lions", games: [game])?.map(\.name), ["Packers", "Lions"],
                       "no card: the title's two sides, as monogram discs")
        XCTAssertNil(RecordingTeams.match(title: "Gruen", games: [game]))
    }

    private func game(_ id: String, _ sides: [(String, String?)]) throws -> SportsGame {
        let competitors = sides.enumerated().map { index, side -> String in
            let logo = side.1.map { ",\"logo\":\"" + $0 + "\"" } ?? ""
            return "{\"id\":\"c\(index)\(id)\",\"name\":\"" + side.0 + "\"" + logo + "}"
        }.joined(separator: ",")
        return try JSONDecoder().decode(SportsGame.self, from: Data(#"""
        {"id":"\#(id)","league":"NFL","title":"game","start":1,"status":"scheduled","freshness":"fresh",
         "progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
         "competitors":[\#(competitors)]}
        """#.utf8))
    }

    /// A18: the recording's linked game (#345 `gameId`) gives its logos even when the title names the sides otherwise.
    func testALinkedGameGivesItsLogosWhateverTheTitleSays() throws {
        let linked = try game("g9", [("Philadelphia Eagles", "/api/logo/phi"), ("Arizona Cardinals", "/api/logo/ari")])
        let teams = RecordingTeams.match(title: "NFL: Cards v Birds", games: [linked], gameId: "g9")
        XCTAssertEqual(teams?.map(\.logo), ["/api/logo/phi", "/api/logo/ari"], "the linked game's logos")
        let ordered = RecordingTeams.match(title: "Arizona v Philadelphia", games: [linked], gameId: "g9")
        XCTAssertEqual(ordered?.map(\.name), ["Arizona Cardinals", "Philadelphia Eagles"], "in the title's order")
        XCTAssertEqual(ordered?.map(\.logo), ["/api/logo/ari", "/api/logo/phi"])
        let item = try recording(#"{"id":1,"title":"Cards v Birds","status":"completed","gameId":"g9"}"#)
        XCTAssertEqual(RecordingTeams.match(item, games: [linked])?.map(\.logo), ["/api/logo/phi", "/api/logo/ari"])
    }

    /// 1.3.1 (recording 214, Arsenal v Real Madrid): the server's `teams` give both sides and their logos first, before
    /// a loaded linked game and the known teams; before, only a team the Sport data knew (Arsenal) had a logo.
    func testTheServersTeamsGiveBothSidesAndLogosFirst() throws {
        let item = try recording(#"""
        {"id":214,"title":"Arsenal v Real Madrid","status":"completed","gameId":"espn:soccer/uefa.champions:401915367",
         "teams":[{"name":"Real Madrid","logo":"/api/logo/rma"},{"name":"Arsenal","logo":"/api/logo/ars"}]}
        """#)
        let known = [RecordTeam(name: "Arsenal", logo: "/api/logo/ars-known")]
        let teams = RecordingTeams.match(item, games: [], known: known)
        XCTAssertEqual(teams?.map(\.name), ["Arsenal", "Real Madrid"], "in the title's order")
        XCTAssertEqual(teams?.map(\.logo), ["/api/logo/ars", "/api/logo/rma"], "the server's logos, with no game loaded")
        let linked = try game("espn:soccer/uefa.champions:401915367", [("Arsenal", "/api/logo/ars-card"), ("Real Madrid", nil)])
        XCTAssertEqual(RecordingTeams.match(item, games: [linked], known: known)?.map(\.logo), ["/api/logo/ars", "/api/logo/rma"],
                       "before the loaded linked game")
        let mixed = try recording(#"""
        {"id":2,"title":"Arsenal v Real Madrid","status":"completed",
         "teams":[{"name":"Arsenal","logo":null},{"name":"Real Madrid","logo":"https://example.com/rma.png"}]}
        """#)
        XCTAssertEqual(RecordingTeams.match(mixed, games: [], known: known)?.map(\.logo), ["/api/logo/ars-known", nil],
                       "only cached same-server logos; a side without one takes a known team's")
        let none = try recording(#"{"id":3,"title":"Arsenal v Real Madrid","status":"completed","teams":null}"#)
        XCTAssertNil(none.teams)
        let bad = try recording(#"{"id":4,"title":"Arsenal v Real Madrid","status":"completed","teams":"Arsenal"}"#)
        XCTAssertEqual(bad.teams?.sides, [], "a malformed field never fails the recording")
        XCTAssertEqual(RecordingTeams.match(bad, games: [], known: known)?.map(\.logo), ["/api/logo/ars-known", nil], "as before")
        let cached = try JSONDecoder().decode(Recording.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(cached.teams, item.teams, "kept through the recordings cache")
    }

    /// Codex 1.3.1 (medium): a linked recording whose guide title names no sides still draws the server's two teams, in
    /// the server's order; without them such a title is still no game.
    func testTheServersTeamsDrawWhateverTheTitleSays() throws {
        let item = try recording(#"""
        {"id":215,"title":"Saturday Footy","status":"completed","gameId":"espn:australian-football/afl:9",
         "teams":[{"name":"Brisbane Lions","logo":"/api/logo/bri"},{"name":"Geelong Cats","logo":null}]}
        """#)
        let teams = RecordingTeams.match(item, games: [], known: [])
        XCTAssertEqual(teams?.map(\.name), ["Brisbane Lions", "Geelong Cats"])
        XCTAssertEqual(teams?.map(\.logo), ["/api/logo/bri", nil])
        let plain = try recording(#"{"id":216,"title":"Saturday Footy","status":"completed"}"#)
        XCTAssertNil(RecordingTeams.match(plain, games: [], known: []))
    }

    /// A18: a recording whose game has left the front page's answer takes each side's logo from a team the Sport data
    /// knows by that name (a follow, another game's side); only a whole-word match, never a look-alike's logo.
    func testAGoneGameTakesItsSidesLogosFromTheKnownTeams() throws {
        let other = try game("g1", [("Arizona Cardinals", "/api/logo/ari"), ("Dallas Cowboys", "https://example.com/dal.png")])
        let follow = try JSONDecoder().decode(SportFront.Follow.self, from: Data(#"{"league":"NFL","name":"Philadelphia Eagles","logo":"/api/logo/phi"}"#.utf8))
        let known = RecordingTeams.known(games: [other], follows: [follow])
        XCTAssertEqual(known.map(\.name), ["Philadelphia Eagles", "Arizona Cardinals"], "the follows first; no uncached logo")
        let teams = RecordingTeams.match(title: "Arizona v Philadelphia", games: [other], known: known)
        XCTAssertEqual(teams?.map(\.name), ["Arizona", "Philadelphia"], "no whole game: the title's sides")
        XCTAssertEqual(teams?.map(\.logo), ["/api/logo/ari", "/api/logo/phi"], "each side's known logo")
        let city = [RecordTeam(name: "Melbourne City", logo: "/api/logo/mel")]
        XCTAssertNil(RecordingTeams.logo(for: "Manchester City", in: city), "a shared last word is not the same team")
        XCTAssertNil(RecordingTeams.logo(for: "Ari", in: [RecordTeam(name: "Arizona", logo: "/api/logo/ari")]),
                     "part of a word is not the team")
        XCTAssertEqual(RecordingTeams.match(title: "Packers v Lions", games: [other], known: known)?.map(\.logo), [nil, nil])
    }

    /// Codex round 1 (medium): a side whose words fit teams with different logos takes none (the monogram), whatever
    /// loaded first; the team named exactly still wins.
    func testAnAmbiguousSideTakesNoKnownLogo() {
        let known = [RecordTeam(name: "San Francisco Giants", logo: "/api/logo/sfg"), RecordTeam(name: "New York Giants", logo: "/api/logo/nyg")]
        XCTAssertNil(RecordingTeams.logo(for: "Giants", in: known))
        XCTAssertNil(RecordingTeams.logo(for: "Giants", in: known.reversed()))
        XCTAssertEqual(RecordingTeams.logo(for: "New York Giants", in: known), "/api/logo/nyg")
        XCTAssertEqual(RecordingTeams.logo(for: "Giants", in: known + [RecordTeam(name: "Giants", logo: "/api/logo/gws")]), "/api/logo/gws",
                       "named exactly")
        XCTAssertEqual(RecordingTeams.logo(for: "Cowboys", in: known + [RecordTeam(name: "Dallas Cowboys", logo: "/api/logo/dal")]), "/api/logo/dal")
    }

    /// Codex fix check of 508: a followed name two teams share (two sports, two logos) keeps both through `known`, so
    /// the badge is the monogram whatever the follow order; an exact name with two logos takes none either.
    func testAFollowedNameTwoTeamsShareKeepsBothLogos() throws {
        let decode = { (json: String) in try JSONDecoder().decode(SportFront.Follow.self, from: Data(json.utf8)) }
        let follows = [try decode(#"{"league":"NFL","name":"Giants","logo":"/api/logo/nyg"}"#),
                       try decode(#"{"league":"AFL","name":"Giants","logo":"/api/logo/gws"}"#)]
        for order in [follows, follows.reversed()] {
            let known = RecordingTeams.known(games: [], follows: order)
            XCTAssertEqual(known.count, 2, "both logos kept")
            XCTAssertNil(RecordingTeams.logo(for: "Giants", in: known))
            XCTAssertNil(RecordingTeams.logo(for: "New York Giants", in: known))
        }
    }

    /// Apple 120: Scheduled lists every active schedule soonest first, names the rule a schedule came from, and sums up
    /// the rules and what needs attention for the iPhone's tiles.
    func testScheduledListsUpcomingRuleChipsAndAttention() throws {
        let series = try schedule(#"{"id":1,"title":"Four Corners","program_start":9000,"program_end":9500,"status":"scheduled","rule_id":7}"#)
        let game = try schedule(#"{"id":2,"title":"Pies v Blues","program_start":500,"program_end":1500,"status":"recording","rule_id":8}"#)
        let lost = try schedule(#"{"id":3,"title":"Lost","program_start":9000,"program_end":9500,"status":"scheduled","rule_id":99}"#)
        let missed = try schedule(#"{"id":4,"title":"Gruen","program_start":100,"program_end":200,"status":"missed"}"#)
        let failed = try recording(#"{"id":5,"title":"Packers v Bears","started_at":100,"status":"failed"}"#)
        XCTAssertEqual(ScheduledRows.upcoming([series, missed, lost, game]).map(\.id), [2, 1, 3])
        let rules = try JSONDecoder().decode([RecordingRule].self, from: Data(#"""
        [{"id":7,"kind":"series","match":"Four Corners","enabled":true},{"id":8,"kind":"team","match":"Collingwood","enabled":false}]
        """#.utf8))
        XCTAssertEqual(ScheduledRows.ruleChip(series, rules: rules), "Series")
        XCTAssertEqual(ScheduledRows.ruleChip(game, rules: rules), "Every Collingwood game")
        XCTAssertEqual(ScheduledRows.ruleChip(lost, rules: rules), "From a rule")
        XCTAssertNil(ScheduledRows.ruleChip(missed, rules: rules))
        XCTAssertEqual(ScheduledRows.rulesSummary(rules), "1 on · 1 off")
        let attention = ScheduledRows.attention(recordings: [failed], schedules: [series, missed])
        XCTAssertEqual(attention.map(\.id), ["schedule-4", "recording-5"])
        XCTAssertEqual(ScheduledRows.attentionSummary(attention), "1 missed · 1 failed")
        XCTAssertEqual(ScheduledRows.attention(recordings: [failed], schedules: [missed], hidden: ["recording:5"]).map(\.id), ["schedule-4"])
    }

    /// Apple 121: View recording's eyebrow, where it was left, its facts and its state.
    func testViewRecordingSaysWhereItWasLeftAndItsFacts() throws {
        let game = try recording(#"{"id":24,"title":"AFL: Collingwood v Carlton","channel_name":"Fox Footy 504","started_at":1762000000000,"status":"completed","duration_sec":9000,"file_size_bytes":5153960755,"is_partial":1}"#)
        XCTAssertTrue(RecordingFacts.eyebrow(game).hasSuffix("· FOX FOOTY 504"), RecordingFacts.eyebrow(game))
        XCTAssertEqual(RecordingFacts.position(game, progress: RecordingProgress(fraction: 0.5, watched: false)), "1:15:00 of 2:30:00")
        XCTAssertNil(RecordingFacts.position(game, progress: .none))
        let facts = RecordingFacts.facts(game)
        XCTAssertEqual(facts.map(\.0), ["Length", "Channel", "Partial"])
        XCTAssertTrue(facts[0].1.hasPrefix("2 h 30 min · "), facts[0].1)
        XCTAssertEqual(RecordingFacts.state(game), "Recorded")
        let live = try recording(#"{"id":2,"title":"Live","status":"recording"}"#)
        XCTAssertEqual(RecordingFacts.state(live), "Recording now")
        XCTAssertEqual(RecordingFacts.facts(live).map(\.0), ["Channel"])
    }
}

#if os(tvOS)
import SwiftUI

/// #313 item 6: the empty Recordings page's column is one screen high at least (#311), but content taller than that
/// (large text) keeps its height. Before, the height was fixed at one screen and taller content overflowed it.
private final class HeightBox { var height: CGFloat = 0 }

@MainActor
final class OneScreenHighTests: XCTestCase {
    private func height<V: View>(of content: V, screen: CGFloat, trailing: CGFloat) async throws -> CGFloat {
        let box = HeightBox()
        let view = ScrollView {
            content
                .modifier(OneScreenHigh(active: true, trailing: trailing))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { box.height = $0 }
        }
        .frame(width: 600, height: screen)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 600, height: screen)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.rootViewController = nil; window.isHidden = true }
        var last: CGFloat = -1
        // Settled: the same height twice in a row (the screen is measured after the first layout).
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(30))
            if box.height > 0, box.height == last { break }
            last = box.height
        }
        return box.height
    }

    func testAShortColumnFillsOneScreen() async throws {
        let short = VStack(spacing: 0) { Color.red.frame(height: 100); Color.blue.frame(maxHeight: .infinity) }
        let height = try await height(of: short, screen: 400, trailing: 20)
        XCTAssertEqual(height, 380, accuracy: 0.5, "the screen less the bottom padding")
    }

    func testATallerColumnKeepsItsHeight() async throws {
        let tall = VStack(spacing: 0) { Color.red.frame(height: 900); Color.blue.frame(maxHeight: .infinity) }
        let height = try await height(of: tall, screen: 400, trailing: 20)
        XCTAssertGreaterThanOrEqual(height, 900, "never cut to one screen")
    }
}
#endif
