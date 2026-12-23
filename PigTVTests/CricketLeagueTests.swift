import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

// D-43 (Apple 99, part D, mock-up V2-Cricket-1; Apple 98's Codex medium): the Cricket page under a sport page's banner
// shows the selected league. With two followed cricket leagues (International (men) and WBBL, `sport-pages-d43.json`),
// the internationals show the 3rd Test as the lead with its tour, and the WBBL its own matches, the Test then among the
// other leagues'; a Sheffield Shield match (a catalogue league not followed here) is never an international's. Before
// Apple 99 both leagues showed the same page.
final class CricketLeagueTests: XCTestCase {
    private let labels = ["Cricket": "International (men)", "WBBL": "WBBL", "Sheffield Shield": "Sheffield Shield", "BBL": "BBL"]

    private func page() throws -> CricketPage { try SportPagesFixture.part(["cricket"]) }
    private func scope(_ league: String) throws -> CricketLeagueScope {
        CricketLeagueScope(league: league, leagues: ["Cricket", "WBBL"], labels: labels, games: try SportPagesFixture.front().games)
    }

    func testTheInternationalsLeadWithTheTestAndItsTour() throws {
        let shown = CricketLeagueFilter.apply(try page(), scope: try scope("Cricket"))
        XCTAssertEqual(shown.lead?.id, "1525661")
        XCTAssertEqual(shown.series?.name, "Australia in South Africa")
        XCTAssertEqual(Set(shown.mine.compactMap(\.competition)), ["West Indies in Bangladesh", "India in New Zealand"],
                       "other tours: the only International group followed")
        XCTAssertFalse(shown.mine.contains { ["WBBL", "Sheffield Shield"].contains($0.competition ?? "") })
    }

    // #212 (Mark, 4 Nov 2026): "if you have only 'mens international' selected that should be all that you see". Before
    // Apple 144 the page added the other followed leagues' matches (here the WBBL's four) as "Your other cricket today".
    func testALeaguesPageShowsOnlyThatLeague() throws {
        let page = try page()
        let international = CricketLeagueFilter.apply(page, scope: try scope("Cricket"))
        let shown = Set(international.mine.map(\.id) + [international.lead?.id].compactMap { $0 })
        XCTAssertTrue(shown.isDisjoint(with: ["1543947", "1543948", "1543949", "1543950"]), "no WBBL match on the internationals' page")
        let mirror = Mirror(reflecting: international).children.compactMap(\.label)
        XCTAssertFalse(mirror.contains("others"), "the page has no other leagues' section to fill")
        let wbbl = CricketLeagueFilter.apply(page, scope: try scope("WBBL"))
        XCTAssertFalse(wbbl.mine.contains { $0.id == "1525661" }, "and no Test on the WBBL's")
    }

    func testSwitchingToTheWBBLChangesTheMatches() throws {
        let page = try page()
        let international = CricketLeagueFilter.apply(page, scope: try scope("Cricket"))
        let wbbl = CricketLeagueFilter.apply(page, scope: try scope("WBBL"))
        XCTAssertNil(wbbl.lead, "the Test is not the WBBL's")
        XCTAssertNil(wbbl.series)
        XCTAssertEqual(Set(wbbl.mine.map(\.id)), ["1543947", "1543948", "1543949", "1543950"])
        XCTAssertFalse(wbbl.mine.contains { $0.id == "1525661" }, "the Test is not on the WBBL's page (#212)")
        XCTAssertTrue(Set(wbbl.mine.map(\.id)).isDisjoint(with: Set(international.mine.map(\.id) + [international.lead?.id ?? ""])))
        XCTAssertFalse(wbbl.isEmpty)
    }

    func testALeagueWithNothingFallsBackToItsCRGames() throws {
        let scope = CricketLeagueScope(league: "BBL", leagues: ["Cricket", "BBL"], labels: labels, games: [])
        XCTAssertTrue(CricketLeagueFilter.apply(try page(), scope: scope).isEmpty)
    }

    func testTheCRCardNamesTheMatchsLeague() throws {
        let scope = try scope("WBBL")
        XCTAssertEqual(CricketLeagueFilter.league(ofMatch: "1543947", competition: "Something else", scope: scope), "WBBL")
        XCTAssertEqual(CricketLeagueFilter.league(ofMatch: "9", competition: "Sheffield Shield", scope: scope), "Sheffield Shield")
        XCTAssertEqual(CricketLeagueFilter.league(ofMatch: "9", competition: "England in India", scope: scope), "Cricket")
    }

    // Apple 99's Codex round (medium): with both International groups followed, a tour match with no C-R card leads
    // neither, whichever group comes first; it is among the others on both pages. Before Apple 100 the first group took it.
    func testAMatchOfNoKnownLeagueLeadsNoLeague() throws {
        let page = try page()
        for leagues in [["Cricket", "Women's Cricket"], ["Women's Cricket", "Cricket"]] {
            for league in leagues {
                let shown = CricketLeagueFilter.apply(page, scope: CricketLeagueScope(league: league, leagues: leagues, labels: labels))
                XCTAssertNil(shown.lead, "\(league) first in \(leagues): the Test is neither group's")
                XCTAssertFalse(shown.mine.contains { $0.id == "1525661" }, "\(league): the Test is on neither page (#212)")
                XCTAssertTrue(shown.mine.isEmpty, "\(league): no tour is claimed")
            }
        }
    }

    // #210 (C-S since 0436): the match's own `league` decides, before the C-R card, the competition or the one
    // International group: with both groups followed, the Test that led neither now leads the one the server names.
    func testTheMatchsOwnLeagueDecides() throws {
        var page = try page()
        page.lead?.league = "Women's Cricket"
        if let index = page.others.firstIndex(where: { $0.competition == "WBBL" }) { page.others[index].league = "Cricket" }
        let leagues = ["Cricket", "Women's Cricket"]
        let women = CricketLeagueFilter.apply(page, scope: CricketLeagueScope(league: "Women's Cricket", leagues: leagues, labels: labels))
        XCTAssertEqual(women.lead?.id, "1525661", "the server named its league")
        let men = CricketLeagueFilter.apply(page, scope: CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels))
        XCTAssertNil(men.lead)
        XCTAssertFalse(men.mine.contains { $0.id == "1525661" })
        XCTAssertEqual(men.mine.map(\.competition), ["WBBL"], "the field beats the competition's name")
        let json = #"{"id":"1","league":"BBL","competition":"Big Bash League","teams":[],"status":"live"}"#
        XCTAssertEqual(try JSONDecoder().decode(CricketOther.self, from: Data(json.utf8)).league, "BBL")
    }

    func testTheScoreboardHasAnInningsPerColumn() throws {
        let lead = try XCTUnwrap(try page().lead)
        let board = CricketPageText.scoreboard(lead)
        XCTAssertEqual(board.headers, ["1st inns", "2nd inns", "Overs"])
        XCTAssertEqual(board.rows.count, 2)
        XCTAssertEqual(board.rows[0].prefix(2).map { $0 }, ["329", "294/5"])
        XCTAssertNotNil(board.rows[0][2], "the open innings' overs")
        XCTAssertNil(board.rows[1][1], "one innings: nothing in the second column")
    }

    private func other(_ id: String, _ a: String, _ b: String) throws -> CricketOther {
        let json = #"{"id":"\#(id)","league":"Cricket","competition":"ICC","teams":[{"name":"\#(a)"},{"name":"\#(b)"}],"status":"scheduled"}"#
        return try JSONDecoder().decode(CricketOther.self, from: Data(json.utf8))
    }

    func testTheInternationalPageListsEveryMatch() throws {
        let page = CricketPage(available: true, others: [try other("1", "India", "England"), try other("2", "Canada", "Italy"),
                                                         try other("3", "Canada", "Ireland"), try other("4", "Jersey", "Uganda"),
                                                         try other("5", "Italy", "Namibia")])
        let leagues = ["Cricket"]
        let all = CricketLeagueFilter.apply(page, scope: CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels))
        XCTAssertEqual(all.mine.map(\.id), ["1", "2", "3", "4", "5"], "every match the server names for the league, an associate nations' game too")
    }
}
