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

    // 1.11.1 (item 7, Mark): the iPad's International cricket page shows only the top international game, as the Sport
    // home's row does (`SportFrontBannerRules.inRow`). Before, `CricketLeagueScope` had no such rule, so every match the
    // server named for the league (an associate nations' game too) was on the page.
    private func other(_ id: String, _ a: String, _ b: String) throws -> CricketOther {
        let json = #"{"id":"\#(id)","league":"Cricket","competition":"ICC","teams":[{"name":"\#(a)"},{"name":"\#(b)"}],"status":"scheduled"}"#
        return try JSONDecoder().decode(CricketOther.self, from: Data(json.utf8))
    }

    func testTheIPadsInternationalPageLeavesOutGamesTheRowLeavesOut() throws {
        let page = CricketPage(available: true, others: [try other("1", "India", "England"), try other("2", "Canada", "Italy"),
                                                         try other("3", "Canada", "Ireland"), try other("4", "Jersey", "Uganda"),
                                                         try other("5", "Italy", "Namibia")])
        let leagues = ["Cricket"]
        let all = CricketLeagueFilter.apply(page, scope: CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels))
        XCTAssertEqual(all.mine.map(\.id), ["1", "2", "3", "4", "5"], "the Apple TV and the iPhone: every match, as before")
        let top = CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels, topFlightOnly: true,
                                     cardInRow: ["4": true], followedNames: ["canada"])
        XCTAssertEqual(CricketLeagueFilter.apply(page, scope: top).mine.map(\.id), ["1", "2", "3", "4"],
                       "two full members; a followed side (Canada, in 2 and 3); a server inRow (4); not Italy v Namibia")
        let names = CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels, topFlightOnly: true)
        XCTAssertEqual(CricketLeagueFilter.apply(page, scope: names).mine.map(\.id), ["1"], "no card, no follow: two full members only")
        let jersey = CricketLeagueScope(league: "Cricket", leagues: leagues, labels: labels, topFlightOnly: true,
                                        cardInRow: ["2": false, "4": true])
        XCTAssertEqual(CricketLeagueFilter.apply(page, scope: jersey).mine.map(\.id), ["1", "4"], "a card's inRow beats the names")
    }

    func testTheServersInRowDecidesOnTheIPadsPageAndTheLeadFollowsIt() throws {
        func scope(_ edit: @escaping (inout [String: Any]) -> Void) throws -> CricketLeagueScope {
            let front: SportFront = try SportPagesFixture.part(["front"]) { front in
                var games = front["games"] as? [[String: Any]] ?? []
                if let index = games.firstIndex(where: { $0["league"] as? String == "Cricket" }) { edit(&games[index]); front["games"] = games }
            }
            return CricketLeagueScope(league: "Cricket", leagues: ["Cricket", "WBBL"], labels: labels, games: front.games,
                                      follows: [], topFlightOnly: true)
        }
        let page = try page()
        let out = try scope { $0["inRow"] = false; $0["followed"] = false }
        XCTAssertNil(CricketLeagueFilter.apply(page, scope: out).lead, "the server's inRow false leaves the Test out, and its tour")
        XCTAssertNil(CricketLeagueFilter.apply(page, scope: out).series)
        let kept = try scope { $0["inRow"] = true; $0["competitors"] = [["id": "a", "name": "Canada"], ["id": "b", "name": "Italy"]] }
        XCTAssertEqual(CricketLeagueFilter.apply(page, scope: kept).lead?.id, "1525661", "the server's inRow true wins over the names")
    }

    // Codex round 2 / fix check 1: a kept lead's Tour row and strip follow the filter. A Test's day strip stays whole; a match
    // strip is windowed again from the kept matches (five, as the server does) with a valid selection.
    private func scope(_ top: Bool, out: [String]) -> CricketLeagueScope {
        CricketLeagueScope(league: "Cricket", leagues: ["Cricket"], labels: labels, topFlightOnly: top,
                           cardInRow: Dictionary(uniqueKeysWithValues: out.map { ($0, false) }))
    }
    private func chips(_ keys: [String], selected: String, upcoming: Bool = false) -> [SportPeriod] {
        keys.map { SportPeriod(key: $0, label: $0, state: $0 >= "1525660" && upcoming ? .upcoming : .finished, selected: $0 == selected) }
    }

    func testTheTourAndTheStripFollowTheFilter() throws {
        var page = try page()
        page.skeleton = SportSkeletonFields(periods: chips(["1525657", "1525658", "1525659", "1525660", "1525661"], selected: "1525661"))
        let off = CricketLeagueFilter.apply(page, scope: scope(false, out: ["1525658", "1525659"]))
        XCTAssertTrue(off.series?.matches.contains { $0.id == "1525658" } == true, "Apple TV and iPhone: the whole tour")
        XCTAssertEqual(off.periods?.map(\.key), ["1525657", "1525658", "1525659", "1525660", "1525661"])
        let shown = CricketLeagueFilter.apply(page, scope: scope(true, out: ["1525658", "1525659"]))
        XCTAssertEqual(shown.lead?.id, "1525661")
        XCTAssertEqual(shown.series?.matches.map(\.id), ["1525655", "1525656", "1525657", "1525660", "1525661"], "the Tour row")
        XCTAssertEqual(shown.periods?.map(\.key), ["1525655", "1525656", "1525657", "1525660", "1525661"],
                       "the window refills to five from the eligible matches")
        XCTAssertEqual(shown.periods?.first(where: \.selected)?.key, "1525661")
    }

    func testAFilteredSelectedChipSelectsAKeptNeighbour() throws {
        var page = try page()
        // no match live: 1525660 is the first not finished, as the server's default would pick
        var series = try XCTUnwrap(page.series)
        series.matches = series.matches.map { match in
            var match = match
            match.status = match.id == "1525660" || match.id == "1525661" ? .scheduled : .done
            match.current = false
            return match
        }
        page.series = series
        page.skeleton = SportSkeletonFields(periods: chips(["1525657", "1525658", "1525659", "1525660", "1525661"], selected: "1525659", upcoming: true))
        let shown = CricketLeagueFilter.apply(page, scope: scope(true, out: ["1525659"]))
        XCTAssertFalse(shown.periods?.contains { $0.key == "1525659" } == true)
        XCTAssertEqual(shown.periods?.count, 5)
        XCTAssertEqual(shown.periods?.filter(\.selected).map(\.key), ["1525660"], "one valid selection, the kept neighbour")
    }

    func testATestsDayStripStaysWhole() throws {
        var page = try page()
        let days = [SportPeriod(key: "day1", label: "Day 1", state: .finished), SportPeriod(key: "day2", label: "Day 2", state: .live, selected: true)]
        page.skeleton = SportSkeletonFields(periods: days)
        let shown = CricketLeagueFilter.apply(page, scope: scope(true, out: ["1525658"]))
        XCTAssertEqual(shown.periods?.map(\.key), ["day1", "day2"])
        XCTAssertEqual(shown.periods?.first(where: \.selected)?.key, "day2")
    }

    // Codex round 1: the filter is for an iPad and the International / Women's groups only, on every route; a domestic league
    // keeps every game even when the server marks one `inRow: false`.
    func testTheTopFlightFilterIsIPadAndInternationalOnly() throws {
        XCTAssertTrue(CricketLeagueFilter.topFlightOnly(league: "Cricket", pad: true))
        XCTAssertTrue(CricketLeagueFilter.topFlightOnly(league: "Women's Cricket", pad: true))
        XCTAssertFalse(CricketLeagueFilter.topFlightOnly(league: "Cricket", pad: false), "Apple TV and iPhone")
        XCTAssertFalse(CricketLeagueFilter.topFlightOnly(league: "WBBL", pad: true), "a domestic league")
        let front: SportFront = try SportPagesFixture.part(["front"]) { front in
            var games = front["games"] as? [[String: Any]] ?? []
            if let index = games.firstIndex(where: { $0["league"] as? String == "WBBL" }) { games[index]["inRow"] = false; front["games"] = games }
        }
        let flag = CricketLeagueFilter.topFlightOnly(league: "WBBL", pad: true)
        XCTAssertEqual(SportPageRules.games(league: "WBBL", in: front, topFlightOnly: flag).count, 1)
    }

    func testTheIPadsInternationalFallbackGamesLeaveOutTheRowsExclusions() throws {
        func front(_ names: (String, String), inRow: Bool?) throws -> SportFront {
            try SportPagesFixture.part(["front"]) { front in
                var games = front["games"] as? [[String: Any]] ?? []
                guard let index = games.firstIndex(where: { $0["league"] as? String == "Cricket" }) else { return }
                games[index]["competitors"] = [["id": "a", "name": names.0], ["id": "b", "name": names.1]]
                games[index]["followed"] = false
                if let inRow { games[index]["inRow"] = inRow }
                front["games"] = games
            }
        }
        let associates = try front(("Canada", "Italy"), inRow: nil)
        XCTAssertEqual(SportPageRules.games(league: "Cricket", in: associates).count, 1, "every game, as before")
        XCTAssertTrue(SportPageRules.games(league: "Cricket", in: associates, topFlightOnly: true).isEmpty)
        XCTAssertEqual(SportPageRules.games(league: "Cricket", in: try front(("India", "England"), inRow: nil), topFlightOnly: true).count, 1)
        XCTAssertEqual(SportPageRules.games(league: "Cricket", in: try front(("Canada", "Italy"), inRow: true), topFlightOnly: true).count, 1)
    }
}
