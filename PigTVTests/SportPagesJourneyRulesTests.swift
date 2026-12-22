import SwiftUI
import XCTest
@testable import PigKit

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
}
