import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import SportCore
@testable import SportUI

/// The sport pages' content on the real page in a window, on the fixtures the UI suites use. Each test names the UI test
/// whose checks it repeats (docs of the plan: the screen-test map); the remote's own moves stay in PigTVUITests.
@MainActor
final class SportPagesJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    // MARK: The page, on the fixtures

    /// Every time in the fixture moved by the same amount, so its "now" is the real clock.
    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12 { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    private static func json(_ name: String) throws -> [String: Any] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data(name)) as? [String: Any], name)
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        return try XCTUnwrap(shifted(json, by: delta) as? [String: Any], name)
    }

    private static func decode<T: Decodable>(_ value: Any?, _ type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: XCTUnwrap(value)))
    }

    private struct Options {
        var spoilers = false
        var f1: F1? = nil
        var nfl: NFL? = nil
        var state: String? = nil
        /// Changes to the fixture before it is decoded.
        var change: (inout [String: Any]) -> Void = { _ in }

        enum F1 { case weekend, live }
        enum NFL { case asSent, sixteenGames }
    }

    /// `sport`'s page on sport-pages-d43.json (the server's own answers).
    @discardableResult
    private func open(_ sport: String, _ options: Options = Options()) async throws -> (HostedScreen, BrowseModel) {
        var pages = try Self.json("sport-pages-d43.json")
        if options.nfl != nil, var front = pages["front"] as? [String: Any], var sports = front["sports"] as? [[String: Any]] {
            sports.append(["league": "NFL", "sport": "American football", "live": 0, "line": "next"])
            front["sports"] = sports
            pages["front"] = front
        }
        options.change(&pages)
        let leagues = pages["leagues"] as? [String: Any] ?? [:]
        let events = pages["events"] as? [String: Any] ?? [:]
        let app = AppModel()
        app.injectHomeFixture(sportFront: true, cricket: true, pageLeagues: leagues.keys.sorted(), events: true)
        let browse = try XCTUnwrap(app.browse)
        let front: SportFront = try Self.decode(pages["front"])
        browse.sportFront.setFixture(front)
        browse.sportFront.setLabels(["F1": "Formula 1", "NASCAR": "NASCAR Cup", "Cricket": "International (men)",
                                     "EPL": "Premier League"])
        for (league, value) in leagues { browse.leaguePages.setFixture(try Self.decode(value), league: league) }
        for (league, value) in events { browse.eventPages.setFixture(try Self.decode(value), league: league) }
        browse.cricketPage.setFixture(try Self.decode(pages["cricket"]))
        browse.nflPage.setFixture(try options.nfl.map(Self.nfl) ?? NFLPage(available: false))
        var teams: [String: [String]] = [:]
        for follow in front.follows { teams[follow.league, default: []].append(follow.name) }
        let f1 = options.f1.map { F1PageFixtures.page(live: $0 == .live, guide: browse.guide) } ?? F1Page(available: false)
        browse.f1Page.setFixture(f1, preferences: SportPagePreferences(spoilerFree: options.spoilers,
                                                                       sports: front.sports.map(\.league), teams: teams))
        if let state = options.state {
            browse.f1Page.setFixtureState(state)
            for league in leagues.keys { browse.leaguePages.setFixtureState(state, league: league) }
        }
        return (try await show(sport, app: app, browse: browse), browse)
    }

    private func show(_ sport: String, app: AppModel, browse: BrowseModel) async throws -> HostedScreen {
        browse.sportNavigation.path = [SportRoute(sport: sport)]
        #if os(tvOS)
        let screen = try HostedScreen(SportFrontView(app: app, browse: browse).buttonStyle(PigSecondaryButtonStyle()))
        #else
        let screen = try HostedScreen(SportFrontView(app: app, browse: browse))
        #endif
        self.screen = screen
        try await screen.find("sport.page.\(sport)", "\(sport)'s page")
        return screen
    }

    private static func nfl(_ kind: Options.NFL) throws -> NFLPage {
        var nfl = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("nfl-page-0379.json")) as? [String: Any])
        if kind == .sixteenGames {
            var weeks = try XCTUnwrap(nfl["weeks"] as? [[String: Any]])
            let index = try XCTUnwrap(weeks.firstIndex { $0["current"] as? Bool == true })
            var games = try XCTUnwrap(weeks[index]["games"] as? [[String: Any]])
            for n in 0..<2 {
                var extra = games[games.count - 1 - n]
                extra["id"] = "extra\(n)"
                games.append(extra)
            }
            weeks[index]["games"] = games
            nfl["weeks"] = weeks
        }
        return try decode(nfl)
    }

    // MARK: SportPagesUITests

    /// testMotorsportShowsF1sWeekendAndNASCARsRace.
    func testMotorsportShowsF1sWeekendThenNASCARsRace() async throws {
        let (screen, browse) = try await open("Motorsport", Options(f1: .weekend))
        try await screen.find("sport.page.league.F1")
        let pill = try await screen.find("sport.page.pill.0")
        XCTAssertTrue(pill.label.hasPrefix("Formula 1"), "the catalogue's label: \(pill.label)")
        XCTAssertFalse(screen.exists("sport.banner"), "no banner on a sport page")
        try await screen.find("sport.strip.chip.race", "the session chips")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.strip.chip.").count, 5)
        #if os(tvOS)
        for part in ["f1.results", "f1.standings.drivers", "f1.standings.constructors"] { XCTAssertTrue(screen.exists(part), part) }
        #endif
        let nascar = try await screen.find("sport.page.pill.1")
        XCTAssertTrue(nascar.press(), "the pill does nothing")
        try await screen.find("sport.page.league.NASCAR")
        XCTAssertEqual(browse.sportNavigation.leagues["Motorsport"], "NASCAR", "the page and its full list share the league")
        try await screen.find("sport.race.entries", "the entry list")
        XCTAssertFalse(screen.exists("sport.race.standings"), "no Standings card that only explains their absence")
        XCTAssertFalse(screen.exists("sport.strip.chip.race"), "F1's sessions stayed under NASCAR")
    }

    /// testF1SpoilerFreeAndALiveRace, first half.
    func testF1HidesTheResultsWhenSpoilerFree() async throws {
        let (screen, _) = try await open("Motorsport", Options(spoilers: true, f1: .weekend))
        try await screen.find("sport.strip.chip.race", "the session chips")
        try await screen.until("the results say they are hidden") { screen.says("Scores hidden") }
        XCTAssertFalse(screen.says("Kimi Antonelli"), "a driver's name is left on screen")
    }

    /// testF1SpoilerFreeAndALiveRace, second half: one session on now, its word inside its own chip, no capital badge.
    func testALiveF1RaceIsOneLiveChip() async throws {
        let (screen, _) = try await open("Motorsport", Options(f1: .live))
        try await screen.find("sport.strip.chip.race")
        let live = screen.elements.filter { $0.identifier.hasPrefix("sport.strip.chip.") && $0.label.contains("Live") }
        XCTAssertEqual(Set(live.map(\.identifier)).count, 1, "the session on now: \(live)")
        XCTAssertFalse(screen.words.contains("LIVE"), "a LIVE badge in capitals")
        let chip = try XCTUnwrap(live.first).frame
        for word in screen.elements where word.label == "Live" {
            XCTAssertTrue(chip.contains(word.frame), "“Live” outside the live session's chip at \(word.frame)")
        }
        #if os(tvOS)
        XCTAssertTrue(screen.says("Kimi Antonelli"), "results and standings shown")
        #endif
    }

    #if os(tvOS)
    /// testFootballShowsTheWeekStripTwoColumnsAndTheTable.
    func testFootballShowsItsWeekAndTheChipChangesIt() async throws {
        let (screen, _) = try await open("Football")
        try await screen.find("sport.fixture.grid.1:15", "opens on the selected week")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.strip.chip.").count, 5, "five chips")
        func plainHeading() throws {
            let heading = try XCTUnwrap(screen.element("sport.fixture.heading")).label
            XCTAssertFalse(heading.contains("to come") || heading.contains("finished"), "counts in the heading: \(heading)")
        }
        try plainHeading()
        XCTAssertEqual(screen.identifiers(startingWith: "sport.fixture.game.").count, 10)
        XCTAssertFalse(screen.exists("sport.fixture.all"), "ten games fit: no All row")
        XCTAssertTrue(screen.exists("sport.fixture.table.all"), "the table")
        let chip = try await screen.find("sport.strip.chip.1:14")
        XCTAssertTrue(chip.press(), "the week's chip does nothing")
        try await screen.find("sport.fixture.grid.1:14", "week 14")
        XCTAssertFalse(screen.exists("sport.fixture.grid.1:15"), "week 15 stayed")
        try plainHeading()
    }

    /// testTheNFLWeekShowsNineAndAllAndAConference, first half.
    func testASixteenGameNFLWeekShowsNineAndAll() async throws {
        let (screen, _) = try await open("American football", Options(nfl: .sixteenGames))
        try await screen.find("sport.fixture.grid.8", "opens on week 8")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.fixture.game.").count, 9, "nine games")
        XCTAssertEqual(screen.element("sport.fixture.all")?.label.contains("All 16 games"), true, "\(String(describing: screen.element("sport.fixture.all")))")
        XCTAssertTrue(screen.exists("sport.fixture.conference.NFC"), "NFC by seed")
        XCTAssertTrue(screen.exists("sport.fixture.group.AFC"), "AFC one row away")
        let chip = try await screen.find("sport.strip.chip.7", "week 7 to switch to")
        XCTAssertTrue(chip.press())
        try await screen.find("sport.fixture.grid.7", "week 7")
        try await screen.until("week 7's finals") { screen.says("24") }
    }

    /// testTheNFLWeekShowsNineAndAllAndAConference, second half.
    func testTheNFLHidesScoresAndStandingsWhenSpoilerFree() async throws {
        let (screen, _) = try await open("American football", Options(spoilers: true, nfl: .asSent))
        try await screen.find("sport.fixture.standings.hidden", "standings hidden")
        XCTAssertFalse(screen.words.contains("27"), "a score with spoiler-free on")
    }

    /// testAFixtureLeagueShowsItsRoundAndStandings.
    func testTheAFLShowsItsRoundAndTheChipChangesIt() async throws {
        let (screen, _) = try await open("Australian football")
        try await screen.find("sport.fixture.grid.1:21", "opens on the current round")
        XCTAssertTrue(screen.exists("sport.fixture.game.1134005"), "Collingwood's live game")
        XCTAssertTrue(screen.exists("sport.fixture.table.all"), "one table")
        let chip = try await screen.find("sport.strip.chip.1:20")
        XCTAssertTrue(chip.press())
        try await screen.find("sport.fixture.grid.1:20", "the last round")
        XCTAssertFalse(screen.exists("sport.fixture.grid.1:21"))
    }
    #endif

    /// testALeagueLoadingAndFailedKeepTheHeader.
    func testALeagueLoadingKeepsTheHeaderOverItsBlocks() async throws {
        let (screen, _) = try await open("Football", Options(state: "loading"))
        try await screen.find("sport.league.loading", "the skeleton's blocks")
        XCTAssertTrue(screen.exists("sport.page.title"), "the title stays real")
    }

    func testALeagueThatFailedOffersOneTryAgain() async throws {
        let (screen, _) = try await open("Football", Options(state: "failed"))
        try await screen.find("sport.fixture.error.message", "the error")
        XCTAssertEqual(screen.elements.filter { $0.isButton && $0.label == "Try again" }.count, 1, "one Try again")
        XCTAssertTrue(screen.exists("sport.page.title"), "the title stays real")
    }

    /// testAFailedRefreshShowsItsAgeAndTryAgain, its three launches.
    func testAFailedRefreshKeepsTheLeagueWithItsNotice() async throws {
        let (screen, _) = try await open("Football", Options(state: "stale"))
        try await screen.find("sport.fixture.stale", "the stale notice")
        XCTAssertTrue(screen.exists("sport.strip"), "the page stays")
    }

    func testAFailedRefreshOfAnEmptyLeagueKeepsTheOffSeason() async throws {
        let (screen, _) = try await open("Football", Options(state: "emptyStale"))
        try await screen.find("sport.fixture.stale", "the empty page's stale notice")
        XCTAssertTrue(screen.exists("sport.fixture.empty"), "the off-season stays")
        XCTAssertNotNil(screen.button("Try again"))
    }

    func testAFailedRefreshOfALiveF1WeekendSaysSo() async throws {
        let (screen, _) = try await open("Motorsport", Options(f1: .live, state: "stale"))
        try await screen.find("f1.stale", "the F1 weekend's stale notice")
    }

    /// testCricketsTwoLeaguesShowTheirOwnMatches.
    func testEachCricketLeagueShowsItsOwnMatches() async throws {
        let (screen, _) = try await open("Cricket")
        try await screen.find("sport.page.league.Cricket")
        XCTAssertEqual(screen.element("sport.page.pill.0")?.label.hasPrefix("International (men)"), true)
        try await screen.find("cricket.lead.1525661", "the Test leads the internationals")
        let wbbl = try await screen.find("sport.page.pill.1")
        XCTAssertTrue(wbbl.press())
        try await screen.find("sport.page.league.WBBL")
        try await screen.until("the Test left the WBBL's page") { !screen.exists("cricket.lead.1525661") }
        try await screen.find("cricket.other.1543947", "the WBBL's matches")
    }

    #if os(tvOS)
    /// testUFCShowsTheMainCardAndThePrelims.
    func testUFCShowsTheMainCardAndThePrelims() async throws {
        let (screen, _) = try await open("Combat")
        try await screen.find("sport.fight.main")
        XCTAssertTrue(screen.exists("sport.fight.prelims"))
        let bout = try await screen.find("sport.bout.401914101")
        XCTAssertTrue(bout.label.contains("R3 3:20"), bout.label)
        XCTAssertFalse(bout.isButton, "a display-only row is not a button")
        XCTAssertTrue(screen.exists("sport.fight.facts"), "the event's facts at the side")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.strip.chip.").count, 2, "the week's two events")
    }

    /// testUFCHidesResultsWhenSpoilerFree.
    func testUFCHidesResultsWhenSpoilerFree() async throws {
        let (screen, _) = try await open("Combat", Options(spoilers: true))
        let bout = try await screen.find("sport.bout.401914101")
        XCTAssertFalse(bout.label.contains("R3"), bout.label)
        XCTAssertTrue(bout.label.contains("–"), bout.label)
    }

    /// testTennisRoundsAndTheDraw, its two launches.
    func testTennisShowsItsRoundsAndTheDraw() async throws {
        let (screen, _) = try await open("Tennis")
        try await screen.find("sport.tennis.heading")
        XCTAssertTrue(screen.exists("sport.tennis.round.current"), "the selected round")
        XCTAssertTrue(screen.exists("sport.tennis.draw"), "the draw")
        let chips = screen.elements.filter { $0.identifier.hasPrefix("sport.strip.chip.") }
        XCTAssertGreaterThanOrEqual(chips.count, 2)
        for chip in chips { XCTAssertFalse(chip.label.contains("…"), "a chip label is never cut: \(chip.label)") }
    }

    func testTennisHidesTheDrawWhenSpoilerFree() async throws {
        let (screen, _) = try await open("Tennis", Options(spoilers: true))
        try await screen.find("sport.tennis.draw.hidden", "spoiler-free hides the draw")
    }

    /// testGolfLeaderboardNineAndAllPlayers, without the remote's way to the All row and Menu back.
    func testGolfShowsNinePlayersAndAll() async throws {
        let (screen, _) = try await open("Golf", Options(change: { Self.golfField(&$0, size: 78) }))
        try await screen.find("sport.golf.leaderboard")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.strip.chip.r").count, 4, "R1 to R4")
        XCTAssertTrue(screen.exists("sport.golf.player.Min Woo Lee"), "the followed player is in the nine")
        XCTAssertEqual(screen.identifiers(startingWith: "sport.golf.player.").count, 9)
        XCTAssertTrue(screen.exists("sport.alsoThisWeek"))
        let all = try await screen.find("sport.golf.all")
        XCTAssertTrue(all.label.contains("All 78 players"), all.label)
    }

    private static func golfField(_ json: inout [String: Any], size: Int) {
        guard var events = json["events"] as? [String: Any], var page = events["PGA Tour"] as? [String: Any],
              var list = page["events"] as? [[String: Any]], var board = list.first?["leaderboard"] as? [[String: Any]] else { return }
        for n in board.count..<size {
            board.append(["pos": "T\(20 + n / 3)", "name": "Player \(n + 1)", "toPar": "-\(max(0, 12 - n / 6))", "rounds": [70, 69, 71, NSNull()]])
        }
        list[0]["leaderboard"] = board
        page["events"] = list
        events["PGA Tour"] = page
        json["events"] = events
    }

    // MARK: SportFitUITests (Apple TV)

    /// testTheFormula1PageFitsTheScreen on the Apple TV: title, chips and side column end inside the screen.
    func testTheFormula1PageFitsTheTelevision() async throws {
        let (screen, _) = try await open("Motorsport", Options(f1: .weekend))
        try await screen.find("f1.standings.constructors")
        let bounds = screen.window.frame.insetBy(dx: -0.5, dy: -0.5)
        let title = try await screen.find("sport.page.title").frame
        XCTAssertTrue(title.minX >= bounds.minX && title.maxX <= bounds.maxX, "the title: \(title)")
        let chips = screen.elements.filter { $0.identifier.hasPrefix("sport.strip.chip.") }
        XCTAssertGreaterThanOrEqual(chips.count, 5)
        for chip in chips { XCTAssertLessThanOrEqual(chip.frame.maxX, bounds.maxX, "\(chip) runs off screen") }
        let side = try await screen.find("f1.standings.constructors").frame
        XCTAssertGreaterThan(side.width, 0)
        XCTAssertLessThanOrEqual(side.maxX, bounds.maxX, "the side column: \(side)")
        XCTAssertLessThanOrEqual(side.maxY, bounds.maxY, "the side column: \(side)")
    }
    #endif

    // MARK: SportBannerUITests

    /// `sport`'s page on sport-front-0427.json: leagues without a page of their own, so their games are cards.
    private func openFront(_ sport: String) async throws -> (HostedScreen, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        browse.sportFront.setFixture(try Self.decode(Self.json("sport-front-0427.json")))
        browse.f1Page.setFixture(F1PageFixtures.page(live: false, guide: browse.guide))
        browse.nflPage.setFixture(NFLPage(available: false))
        return (try await show(sport, app: app, browse: browse), browse)
    }

    /// testASportPageOpensWithItsLeaguePills.
    func testASportPageOpensOnTheLiveFollowsLeagueAndThePillFlipsIt() async throws {
        let (screen, _) = try await openFront("Football")
        XCTAssertFalse(screen.exists("sport.banner"), "no banner")
        XCTAssertEqual(screen.element("sport.page.title")?.label, "Football")
        let epl = try await screen.find("sport.page.pill.0")
        XCTAssertTrue(epl.label.hasPrefix("EPL") && epl.label.hasSuffix("live"), "a league playing now: \(epl.label)")
        let champions = try await screen.find("sport.page.pill.1")
        XCTAssertTrue(champions.label.hasPrefix("Champions League"), champions.label)
        XCTAssertFalse(screen.exists("sport.page.pill.2"))
        try await screen.find("sport.page.league.EPL", "opens on the league of the follow live")
        XCTAssertTrue(champions.press())
        try await screen.find("sport.page.league.Champions League", "the league flipped")
        XCTAssertFalse(screen.exists("sport.page.league.EPL"))
        try await screen.find("sport.front.game.espn:soccer/uefa.champions:1", "its games as cards")
    }

    /// testAOneLeagueSportHasItsTitleAndNoPills.
    func testAOneLeagueSportHasItsNameAndOnePill() async throws {
        let (screen, _) = try await openFront("Motorsport")
        XCTAssertEqual(screen.element("sport.page.title")?.label, "Motorsport")
        #if os(tvOS)
        XCTAssertTrue(screen.exists("sport.page.pill.0"), "round 50: one league, one pill")
        #endif
        XCTAssertFalse(screen.exists("sport.page.pill.1"))
        XCTAssertFalse(screen.exists("sport.banner"), "no banner")
        try await screen.find("sport.page.league.F1", "the F1 page under the title")
        XCTAssertFalse(screen.exists("f1.following"), "the F1 page's own header")
        #if os(tvOS)
        try await screen.find("f1.standings.drivers")
        XCTAssertTrue(screen.exists("f1.weekend"), "the weekend's name heads its sessions")
        #endif
    }

    /// testAQuietSportShowsItsGamesAndATennisPageItsOwnContent.
    func testAQuietSportShowsItsNextGame() async throws {
        let (screen, _) = try await openFront("Basketball")
        try await screen.find("sport.page.league.NBA", "opens on the league with the next game")
        try await screen.find("sport.front.game.espn:basketball/nba:2", "the league's next game, as a card")
    }

    func testASportWithNothingOnIsNeverABlankPage() async throws {
        let (screen, _) = try await openFront("Tennis")
        try await screen.until("the tennis page's own content") {
            screen.elements.contains { e in
                ["sport.events.", "sport.page.league."].contains { e.identifier.hasPrefix($0) }
                    || ["sport.page.offSeason", "sport.league.empty"].contains(e.identifier)
            }
        }
    }

    // MARK: CricketPageUITests

    #if os(tvOS)
    /// testTheCricketPageOpensAndWatchLivePlays, up to the press: that Watch reaches the player stays a UI journey.
    func testALiveTestShowsItsDayInningsAndWatch() async throws {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true, cricket: true)
        let browse = try XCTUnwrap(app.browse)
        browse.sportFront.setFixture(try Self.decode(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json"))))
        browse.f1Page.setFixture(F1Page(available: false), preferences: SportPagePreferences(sports: ["Cricket"], teams: ["Cricket": ["Australia"]]))
        browse.nflPage.setFixture(NFLPage(available: false))
        var cricket = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("cricket-page-0387-live.json")) as? [String: Any])
        // As the UI test: the lead's first channel is on air now.
        var lead = try XCTUnwrap(cricket["lead"] as? [String: Any])
        var channels = try XCTUnwrap(lead["channels"] as? [[String: Any]])
        let now = Date().timeIntervalSince1970 * 1000
        channels[0]["start"] = now - 3_600_000
        channels[0]["end"] = now + 3 * 3_600_000
        lead["channels"] = channels
        cricket["lead"] = lead
        browse.cricketPage.setFixture(try Self.decode(cricket))
        let screen = try await show("Cricket", app: app, browse: browse)
        let title = try await screen.find("cricket.lead.title")
        XCTAssertTrue(title.label.hasPrefix("3rd Test"), title.label)
        XCTAssertTrue(screen.exists("sport.page.pill.0"))
        XCTAssertFalse(screen.exists("sport.page.pill.1"))
        XCTAssertEqual(screen.element("sport.strip.chip.day4")?.label.contains("Live"), true)
        XCTAssertTrue(screen.exists("sport.strip.chip.day5"))
        let innings = try await screen.find("cricket.lead.score.0").label
        XCTAssertTrue(innings.contains("329") && innings.contains("294/5"), "South Africa's innings, by column: \(innings)")
        XCTAssertTrue(screen.says("Rickelton 101* · Mulder 115*"), "the crease")
        XCTAssertFalse(screen.exists("cricket.following"), "a header of its own")
        XCTAssertTrue(screen.exists("cricket.series.1525661"), "the series, the current match")
        let watch = try await screen.find("cricket.action.watch", "Watch live")
        XCTAssertTrue(watch.isButton && watch.isEnabled)
        XCTAssertFalse(screen.exists("cricket.action.channels"), "no Other channels on the Apple TV")
    }
    #endif
}
