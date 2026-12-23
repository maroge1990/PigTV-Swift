import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// 1.16.0 (SPEC-sport-home.md Mocks 8-11, Q1/Q2/Q4): Settings › Sport on the Apple TV and the iPad, its pop-ups, and the
/// server's `sportTeamIds` (ESPN team ids on follows and team rules).
final class SettingsSportHomeTests: XCTestCase {
    private let catalog = SportCatalog(sports: [
        .init(sport: "Football", leagues: [.init(league: "Premier League"), .init(league: "A-League"), .init(league: "League Cup"),
                                           .init(league: "Champions League")]),
        .init(sport: "Cricket", leagues: [.init(league: "Cricket", label: "International (men)"), .init(league: "BBL")]),
        .init(sport: "Tennis", leagues: [.init(league: "ATP Tour")])
    ])

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: Decoding (an older server leaves the new fields out)

    func testTeamIdsDecodeWhenPresentAndAreEmptyWhenAbsent() throws {
        let follows = try decode(SportFollows.self, #"""
        {"spoilerFree":false,"sports":[
          {"sport":"Football","leagues":["A-League"],"teams":["Sydney FC"],
           "teamIds":[{"name":"Sydney FC","espnId":"8200","league":"A-League"},{"name":"Sydney FC","espnId":8201,"league":"League Cup"},{"name":7}]},
          {"sport":"Cricket","leagues":["Cricket"],"teams":["Australia"]}]}
        """#)
        XCTAssertEqual(follows.sports[0].teamIds, [SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League"),
                                                   SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")],
                       "a number id reads as its digits; an entry that does not decode is skipped")
        XCTAssertEqual(follows.sports[1].teamIds, [], "absent: none")
    }

    func testARulesEspnIdIsOptional() throws {
        let with = try decode(RecordingRule.self, #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","espnId":"359"}"#)
        let without = try decode(RecordingRule.self, #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football"}"#)
        XCTAssertEqual(with.espnId, "359")
        XCTAssertNil(without.espnId)
    }

    @MainActor func testTheFlagDecodes() throws {
        let on = try decode(ServerInfo.self, #"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{"sportTeamIds":true}}"#)
        let off = try decode(ServerInfo.self, #"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{}}"#)
        XCTAssertEqual(on.features.sportTeamIds, true)
        XCTAssertNil(off.features.sportTeamIds)
    }

    func testTheSearchAnswerDecodesTeamsAndPeople() throws {
        let answer = try decode(SportNameSearch.self, #"""
        {"query":"syd","results":[
          {"name":"Sydney FC","espnId":"8200","league":"A-League","sport":"Football","logo":"/api/logo/espn-8200","kind":"team"},
          {"name":"Sydney FC","espnId":"8201","league":"League Cup","sport":"Football","logo":null,"kind":"team"},
          {"name":"Sydney Sixers","espnId":null,"league":"BBL","sport":"Cricket","kind":"team"},
          {"name":"Alex de Minaur","espnId":null,"league":"ATP Tour","sport":"Tennis","logo":null,"kind":"person"},
          {"espnId":"1"}]}
        """#)
        XCTAssertEqual(answer.results.map(\.name), ["Sydney FC", "Sydney FC", "Sydney Sixers", "Alex de Minaur"], "server order; a bad row is skipped")
        XCTAssertEqual(Set(answer.results.map(\.id)).count, 4, "the same name in two leagues is two rows")
        XCTAssertEqual(answer.results[2].id, "name:Sydney Sixers|BBL", "no ESPN id: name and league")
        XCTAssertEqual(answer.results[3].kind, "person")
        XCTAssertTrue(SportNameSearch.asks(" ab "))
        XCTAssertFalse(SportNameSearch.asks("a"), "at least 2 characters")
        XCTAssertFalse(SportNameSearch.asks(String(repeating: "a", count: 61)), "at most 60")
    }

    // MARK: The PUT (only with the flag; ids only for names still followed)

    private func sportsSent(_ patch: SportFollowsPatch) throws -> [[String: Any]] {
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any]
        return json?["sports"] as? [[String: Any]] ?? []
    }

    func testThePutCarriesTeamIdsOnlyWithTheFlag() throws {
        let before = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"], teams: ["Arsenal"],
                                                 teamIds: [SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")])])
        var after = before
        after.sports[0].teams.append("Chelsea")
        after.sports[0].teamIds.append(SportTeamID(name: "Liverpool", espnId: "364", league: "Premier League"))
        let with = try sportsSent(try XCTUnwrap(SportFollowsPatch.between(before, after, teamIds: true)))
        let ids = try XCTUnwrap(with.first?["teamIds"] as? [[String: Any]])
        XCTAssertEqual(ids.map { $0["espnId"] as? String }, ["359"], "Liverpool is not followed: its id is never sent (the server 400s)")
        let without = try sportsSent(try XCTUnwrap(SportFollowsPatch.between(before, after)))
        XCTAssertNil(without.first?["teamIds"], "an older server refuses fields it does not know")
        XCTAssertEqual(without.first?["teams"] as? [String], ["Arsenal", "Chelsea"])
    }

    func testANameSavedWithoutIdsKeepsTheOtherNamesIds() {
        let arsenal = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
        let spurs = SportTeamID(name: "Tottenham", espnId: "367", league: "Premier League")
        let state = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"], teams: ["Arsenal", "Tottenham"],
                                                teamIds: [arsenal, spurs])])
        let added = SportFollowLogic.addName(state, "Football", "Chelsea").state
        XCTAssertEqual(added.sports[0].teamIds, [arsenal, spurs], "a name added by hand keeps everyone's ids")
        let removed = SportFollowLogic.removeNames(added, "Football", ["tottenham"])
        XCTAssertEqual(removed.sports[0].teamIds, [arsenal], "a removed name's ids go with it; the others stay")
        XCTAssertEqual(removed.sports[0].teams, ["Arsenal", "Chelsea"])
    }

    func testARuleSendsItsEspnIdAndLeagueOnlyWhenGiven() throws {
        func keys(_ body: RuleBody) throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any] ?? [:]
        }
        let with = try keys(RuleBody(kind: "team", match: "Arsenal", sport: "Football", espnId: "359", league: "Premier League"))
        XCTAssertEqual(with["espnId"] as? String, "359")
        XCTAssertEqual(with["league"] as? String, "Premier League")
        let without = try keys(RuleBody(kind: "team", match: "Arsenal", sport: "Football"))
        XCTAssertNil(without["espnId"])
        XCTAssertNil(without["league"])
    }

    // MARK: Mock 8: My competitions and My favourites

    func testASportRowListsItsCompetitionsByLabelInOrder() {
        let entry = SportFollows.Entry(sport: "Cricket", leagues: ["BBL", "Cricket"])
        XCTAssertEqual(SettingsSportHome.competitions(entry, catalog: catalog), "BBL, International (men)")
    }

    func testFavouritesAreEveryFollowedNameInTheAccountsSportOrderWithTheirRing() throws {
        let logo = try decode(SportFront.Follow.self,
                              #"{"league":"Premier League","name":"Arsenal","logo":"/api/logo/espn-359","state":"next","gameId":null,"start":null,"sport":"Football"}"#)
        let follows = SportFollows(sports: [
            .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"]),
            .init(sport: "Football", leagues: ["Premier League"], teams: ["Liverpool", "Arsenal"]),
            .init(sport: "Tennis", leagues: ["ATP Tour"], teams: ["Alex de Minaur"])
        ])
        let all = SettingsSportHome.favourites(follows, logos: [logo]) { sport, name, _ in sport == "Football" && name == "Arsenal" }
        XCTAssertEqual(all.map(\.name), ["Australia", "Liverpool", "Arsenal", "Alex de Minaur"])
        XCTAssertEqual(all.map(\.sport), ["Cricket", "Football", "Football", "Tennis"])
        XCTAssertEqual(all.map(\.records), [false, false, true, false], "Q1: the ring only where Record all games is on")
        XCTAssertEqual(all[2].logo, "/api/logo/espn-359")
        XCTAssertNil(all[3].logo, "no art: the name alone")
    }

    /// Codex R1 (M6): an older server keeps a way to add favourites in Settings: the sport's own name picker.
    func testAddFavouriteOpensTheSearchOrAnOlderServersNamePicker() {
        let one = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"])])
        let two = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"]), .init(sport: "Cricket", leagues: ["Cricket"])])
        XCTAssertEqual(SettingsSportHome.addFavourite(teamIds: true, follows: two), .search)
        XCTAssertEqual(SettingsSportHome.addFavourite(teamIds: false, follows: one), .names(sport: "Football"), "one sport: its names")
        XCTAssertEqual(SettingsSportHome.addFavourite(teamIds: false, follows: two), .chooseSport(["Football", "Cricket"]),
                       "two: choose the sport first, in the account's order")
        XCTAssertEqual(SettingsSportHome.addFavourite(teamIds: false, follows: SportFollows()), .none)
    }

    // MARK: Codex R1 (H2): a favourite's rule by identity

    private let sydneyA = SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League")
    private let sydneyB = SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")

    private func teamRule(_ id: Int, _ name: String, espnId: String?, on: Bool = true) -> RecordingRule {
        RecordingRule(id: id, kind: "team", match: name, enabled: on, sport: "Football", espnId: espnId)
    }

    func testAFavouritesRuleIsItsOwnTeamsNeverTheOtherSydneyFCs() {
        let cupRule = teamRule(1, "Sydney FC", espnId: "8201")
        let nameRule = teamRule(2, "Sydney FC", espnId: nil)
        // Only the other team's rule: never this card's (the old first-by-name pick took it).
        XCTAssertNil(SettingsSportHome.teamRule([cupRule], sport: "Football", name: "Sydney FC", team: sydneyA))
        XCTAssertEqual(SettingsSportHome.teamRule([cupRule], sport: "Football", name: "Sydney FC", team: sydneyB)?.id, 1)
        // Its own id first, else the name rule from before ids.
        XCTAssertEqual(SettingsSportHome.teamRule([nameRule, cupRule], sport: "Football", name: "Sydney FC", team: sydneyB)?.id, 1)
        XCTAssertEqual(SettingsSportHome.teamRule([cupRule, nameRule], sport: "Football", name: "Sydney FC", team: sydneyA)?.id, 2)
        XCTAssertEqual(SettingsSportHome.teamRule([nameRule], sport: "Football", name: "sydney fc", team: nil)?.id, 2)
        XCTAssertNil(SettingsSportHome.teamRule([cupRule], sport: "Football", name: "Sydney FC", team: nil),
                     "a name with no id never takes a team's rule")
        XCTAssertNil(SettingsSportHome.teamRule([cupRule], sport: "Cricket", name: "Sydney FC", team: sydneyB), "another sport's")
    }

    func testANameWithTwoTeamsIsTwoCardsEachWithItsCompetitionAndRing() {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC", "Arsenal"],
                                                  teamIds: [sydneyA, sydneyB])])
        let rules = [teamRule(1, "Sydney FC", espnId: "8201")]
        let cards = SettingsSportHome.favourites(follows, logos: [], label: { "\($0)!" }) { sport, name, team in
            SettingsSportHome.teamRule(rules, sport: sport, name: name, team: team)?.isOn == true
        }
        XCTAssertEqual(cards.map(\.name), ["Sydney FC", "Sydney FC", "Arsenal"])
        XCTAssertEqual(cards.map(\.teamID), [sydneyA, sydneyB, nil])
        XCTAssertEqual(cards.map(\.competition), ["A-League!", "League Cup!", nil], "the competition tells them apart")
        XCTAssertEqual(cards.map(\.records), [false, true, false], "the ring is the League Cup one's only")
        XCTAssertEqual(Set(cards.map(\.id)).count, 3)
        XCTAssertEqual(cards[1].identifier, "settings.sport.favourite.Football.Sydney FC.League Cup")
        XCTAssertEqual(cards[2].identifier, "settings.sport.favourite.Football.Arsenal", "one card: its name as before")
    }

    func testUnfollowingOneSydneyFCKeepsTheOther() throws {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC"],
                                                  teamIds: [sydneyA, sydneyB])])
        let one = try XCTUnwrap(SettingsSportHome.removingTeam(follows, sport: "Football", name: "Sydney FC", team: sydneyB))
        XCTAssertEqual(one.state.sports[0].teams, ["Sydney FC"])
        XCTAssertEqual(one.state.sports[0].teamIds, [sydneyA], "only that card's team goes")
        XCTAssertEqual(one.removed, .init(sport: "Football", name: "Sydney FC", ids: [sydneyB]))
        XCTAssertTrue(SettingsSportHome.isGone(one.removed, in: one.state))
        XCTAssertNil(SettingsSportHome.removingTeam(one.state, sport: "Football", name: "Sydney FC", team: sydneyB), "already gone")
        let both = try XCTUnwrap(SettingsSportHome.removingTeam(one.state, sport: "Football", name: "Sydney FC", team: sydneyA))
        XCTAssertEqual(both.state.sports[0].teams, [], "its last team: the name goes")
        XCTAssertEqual(SettingsSportHome.restoring(both.state, both.removed), one.state)
    }

    // MARK: #428 (1.19.0): one card per club

    private let arsenalLeague = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
    private let arsenalCup = SportTeamID(name: "Arsenal", espnId: "359", league: "League Cup")
    private let arsenalEurope = SportTeamID(name: "Arsenal", espnId: "359", league: "Champions League")

    /// Fails before 1.19.0: one card per stored id (ESPN id + competition) drew Arsenal three times.
    func testAClubInThreeCompetitionsIsOneCard() {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League", "League Cup", "Champions League"],
                                                  teams: ["Arsenal"], teamIds: [arsenalLeague, arsenalCup, arsenalEurope])])
        let cards = SettingsSportHome.favourites(follows, logos: []) { _, _, _ in false }
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.teamIDs, [arsenalLeague, arsenalCup, arsenalEurope], "every competition's id is the card's")
        XCTAssertEqual(cards.first?.teamID, arsenalLeague)
        XCTAssertNil(cards.first?.competition, "one card of the name: no competition to tell it apart")
        XCTAssertEqual(cards.first?.identifier, "settings.sport.favourite.Football.Arsenal")
        XCTAssertEqual(SettingsSportHome.clubCount(follows.sports[0], name: "Arsenal"), 1)
    }

    func testTwoDifferentSydneyFCsWithOneNameAreStillTwoCards() {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC"],
                                                  teamIds: [sydneyA, sydneyB])])
        let cards = SettingsSportHome.favourites(follows, logos: []) { _, _, _ in false }
        XCTAssertEqual(cards.map(\.teamIDs), [[sydneyA], [sydneyB]])
        XCTAssertEqual(cards.map(\.competition), ["A-League", "League Cup"])
        XCTAssertEqual(SettingsSportHome.clubCount(follows.sports[0], name: "Sydney FC"), 2)
    }

    func testOutsideTheSharedSportsOneIdInTwoLeaguesIsTwoClubs() {
        let nba = SportTeamID(name: "Fives", espnId: "5", league: "NBA")
        let wnba = SportTeamID(name: "Fives", espnId: "5", league: "WNBA")
        XCTAssertEqual(SettingsSportHome.clubs([nba, wnba], sport: "Basketball"), [[nba], [wnba]])
        XCTAssertEqual(SettingsSportHome.clubs([arsenalLeague, sydneyA, arsenalCup], sport: "Football"),
                       [[arsenalLeague, arsenalCup], [sydneyA]], "in the order followed")
    }

    /// Favourite off on the one card takes every competition's id of the club (and the name with its last), never the
    /// other club of the name; Undo puts them all back.
    func testFavouriteOffTakesEveryCompetitionOfTheClub() throws {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League", "League Cup", "A-League"],
                                                  teams: ["Arsenal", "Sydney FC"],
                                                  teamIds: [arsenalLeague, arsenalCup, sydneyA, sydneyB])])
        let off = try XCTUnwrap(SettingsSportHome.removingTeam(follows, sport: "Football", name: "Arsenal", team: arsenalLeague))
        XCTAssertEqual(off.state.sports[0].teams, ["Sydney FC"], "the club's last id gone: the name goes")
        XCTAssertEqual(off.state.sports[0].teamIds, [sydneyA, sydneyB])
        XCTAssertEqual(off.removed.ids, [arsenalLeague, arsenalCup])
        XCTAssertEqual(Set(SettingsSportHome.restoring(off.state, off.removed).sports[0].teamIds), Set(follows.sports[0].teamIds),
                       "Undo puts every one back")
        let one = try XCTUnwrap(SettingsSportHome.removingTeam(follows, sport: "Football", name: "Sydney FC", team: sydneyA))
        XCTAssertEqual(one.state.sports[0].ids(of: "Sydney FC"), [sydneyB], "the other Sydney FC stays")
    }

    /// A club's name rule is not "shared" with its own other competitions (they are the same card).
    func testAClubsOwnCompetitionsNeverShareItsNameRule() {
        let entry = SportFollows.Entry(sport: "Football", leagues: ["Premier League", "League Cup"], teams: ["Arsenal"],
                                       teamIds: [arsenalLeague, arsenalCup])
        let nameRule = RecordingRule(id: 2, kind: "team", match: "Arsenal", enabled: true, sport: "Football")
        XCTAssertNil(SettingsSportHome.sharingCards([nameRule], entry: entry, name: "Arsenal", team: arsenalLeague))
    }

    // MARK: #431 (1.19.0): the card's logo and one display name per club

    func testTheFollowsCarryALogoAndShortNameThatAreNeverSentBack() throws {
        let follows = try decode(SportFollows.self, #"""
        {"spoilerFree":false,"sports":[{"sport":"Australian football","leagues":["AFL"],"teams":["Sydney Swans"],
          "teamIds":[{"name":"Sydney Swans","espnId":"18","league":"AFL","logo":"/api/logo/espn-18","shortName":"Swans"},
                     {"name":"Sydney Swans","espnId":"19","league":"AFLW","logo":7,"shortName":" "}]}]}
        """#)
        let ids = follows.sports[0].teamIds
        XCTAssertEqual(ids[0].logo, "/api/logo/espn-18")
        XCTAssertEqual(ids[0].shortName, "Swans")
        XCTAssertNil(ids[1].logo, "not a string: none, and the id still reads")
        XCTAssertNil(ids[1].shortName, "blank: none")
        XCTAssertEqual(ids[0], SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL"), "not part of the id's identity")
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ids[0].sent)) as? [String: Any]
        XCTAssertEqual(Set(sent?.keys.map { $0 } ?? []), ["name", "espnId", "league"], "the PUT takes name, espnId and league only")
    }

    /// Fails before the 1.19.0 Codex R1 fix (low): `SportTeamID`'s encoding was the PUT's (name, espnId, league), and the
    /// last-copy cache encodes the follows with it, so an offline restart lost every badge and short name. The cache now
    /// keeps them, and the PUT body (`SportFollowsPatch`) still sends only the three keys.
    func testTheCacheKeepsTheLogoAndShortNameAndThePutSendsOnlyThreeKeys() throws {
        let swans = SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL", logo: "/api/logo/espn-18", shortName: "Swans")
        let follows = SportFollows(sports: [.init(sport: "Australian football", leagues: ["AFL"], teams: ["Sydney Swans"], teamIds: [swans])])
        let cached = try JSONDecoder().decode(SportFollows.self, from: JSONEncoder().encode(follows))
        XCTAssertEqual(cached.sports[0].teamIds.first?.logo, "/api/logo/espn-18", "the cache keeps the badge")
        XCTAssertEqual(cached.sports[0].teamIds.first?.shortName, "Swans", "the cache keeps the short name")
        let bare = SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL")
        let bareJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bare)) as? [String: Any]
        XCTAssertEqual(Set(bareJSON?.keys.map { $0 } ?? []), ["name", "espnId", "league"], "none: no key (not null)")

        let patch = try XCTUnwrap(SportFollowsPatch.between(SportFollows(), follows, teamIds: true))
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any]
        let put = (body?["sports"] as? [[String: Any]])?.first?["teamIds"] as? [[String: Any]]
        XCTAssertEqual(put?.count, 1)
        XCTAssertEqual(Set(put?.first?.keys.map { $0 } ?? []), ["name", "espnId", "league"], "the PUT takes name, espnId and league only")
        XCTAssertEqual(put?.first?["espnId"] as? String, "18")
    }

    /// Fails before 1.19.0: a new follow had no logo (only the front page's follows, by exact name, gave one) and showed
    /// the stored name, whichever source added it.
    func testTheCardTakesItsClubsLogoAndShortNameFromTheFollows() throws {
        let frontPage = try decode(SportFront.Follow.self,
                                   #"{"league":"AFL","name":"Sydney Swans","logo":"/api/logo/front-swans","state":"next","gameId":null,"start":null,"sport":"Australian football"}"#)
        let swans = SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL", logo: "/api/logo/espn-18", shortName: "Swans")
        let follows = SportFollows(sports: [.init(sport: "Australian football", leagues: ["AFL"], teams: ["Sydney Swans", "Collingwood"],
                                                  teamIds: [swans])])
        let cards = SettingsSportHome.favourites(follows, logos: [frontPage]) { _, _, _ in false }
        XCTAssertEqual(cards[0].logo, "/api/logo/espn-18", "the follows' roster badge comes first")
        XCTAssertEqual(cards[0].title, "Swans", "ESPN's short name")
        XCTAssertEqual(cards[0].name, "Sydney Swans", "the stored identity is unchanged")
        XCTAssertEqual(cards[1].title, "Collingwood", "no short name: the stored name")
        XCTAssertNil(cards[1].logo)
        var older = follows
        older.sports[0].teamIds = [SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL")]
        XCTAssertEqual(SettingsSportHome.favourites(older, logos: [frontPage]) { _, _, _ in false }[0].logo, "/api/logo/front-swans",
                       "an older server: the front page's, as before")
    }

    /// Fails before the 1.19.0 Codex R1 fix (medium): favourites were grouped by club only within one stored name, and
    /// Add favourite can keep one ESPN id under two names in two Football competitions, so that club had two cards and
    /// Favourite off on one left the other followed. A club is one card across the sport; its Favourite off takes every
    /// name and id of it (Undo puts them all back); two clubs that share a name stay two cards.
    func testOneClubUnderTwoStoredNamesIsOneCardAndFavouriteOffTakesBoth() throws {
        let arsenal = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
        let arsenalCup = SportTeamID(name: "Arsenal FC", espnId: "359", league: "FA Cup")
        let sydneyA = SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League")
        let sydneyB = SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")
        let follows = SportFollows(sports: [
            .init(sport: "Football", leagues: ["Premier League", "FA Cup", "A-League", "League Cup"],
                  teams: ["Arsenal", "Sydney FC", "Arsenal FC"], teamIds: [arsenal, sydneyA, sydneyB, arsenalCup]),
            .init(sport: "Basketball", leagues: ["NBA", "WNBA"], teams: ["Cavaliers", "Fever"],
                  teamIds: [SportTeamID(name: "Cavaliers", espnId: "5", league: "NBA"), SportTeamID(name: "Fever", espnId: "5", league: "WNBA")])
        ])
        let cards = SettingsSportHome.favourites(follows, logos: []) { _, _, _ in false }
        XCTAssertEqual(cards.map(\.name), ["Arsenal", "Sydney FC", "Sydney FC", "Cavaliers", "Fever"],
                       "one Arsenal card; the two Sydney FCs and NBA 5 / WNBA 5 are different clubs")
        XCTAssertEqual(cards[0].teamIDs, [arsenal, arsenalCup], "the card carries the club's id under its other name")
        XCTAssertNil(cards[0].competition, "one club of the name: no competition")
        XCTAssertEqual(cards[1].teamIDs, [sydneyA])
        XCTAssertEqual(cards[2].teamIDs, [sydneyB])

        let off = try XCTUnwrap(SettingsSportHome.removingTeam(follows, sport: "Football", name: "Arsenal", team: arsenal))
        XCTAssertEqual(off.state.entry("Football")?.teams, ["Sydney FC"], "both names of the club go")
        XCTAssertEqual(off.state.entry("Football")?.teamIds, [sydneyA, sydneyB])
        XCTAssertEqual(off.removed.name, "Arsenal")
        XCTAssertEqual(off.removed.parts.map(\.name), ["Arsenal", "Arsenal FC"])
        XCTAssertTrue(SettingsSportHome.isGone(off.removed, in: off.state))
        let back = SettingsSportHome.restoring(off.state, off.removed)
        XCTAssertEqual(back.entry("Football")?.teams, ["Sydney FC", "Arsenal", "Arsenal FC"], "Undo puts both names back")
        XCTAssertEqual(Set(back.entry("Football")?.teamIds ?? []), Set([arsenal, arsenalCup, sydneyA, sydneyB]))
        XCTAssertEqual(SettingsSportHome.favourites(back, logos: []) { _, _, _ in false }.filter { $0.sport == "Football" }.count, 3)

        let fever = try XCTUnwrap(SettingsSportHome.removingTeam(follows, sport: "Basketball", name: "Cavaliers",
                                                                 team: SportTeamID(name: "Cavaliers", espnId: "5", league: "NBA")))
        XCTAssertEqual(fever.state.entry("Basketball")?.teams, ["Fever"], "WNBA 5 is another club: it stays")
        XCTAssertTrue(fever.removed.others.isEmpty)
    }

    /// The Add favourite result's logo is kept, so the card shows it right after adding (before the follows carry it).
    func testANewFavouriteShowsItsSearchResultsLogoAtOnce() {
        let result = SportNameSearch.Result(name: "Sydney Swans", espnId: "18", league: "AFL", sport: "Australian football",
                                            logo: "/api/logo/espn-18")
        let added = SportFollows(sports: [.init(sport: "Australian football", leagues: ["AFL"], teams: ["Sydney Swans"],
                                                teamIds: [SportTeamID(name: "Sydney Swans", espnId: "18", league: "AFL")])])
        let kept = [SettingsSportHome.keptLogoKey(result): "/api/logo/espn-18"]
        XCTAssertEqual(SettingsSportHome.favourites(added, logos: [], kept: kept) { _, _, _ in false }.first?.logo, "/api/logo/espn-18")
        XCTAssertNil(SettingsSportHome.favourites(added, logos: []) { _, _, _ in false }.first?.logo)
        let cup = SportNameSearch.Result(name: "Arsenal", espnId: "359", league: "FA Cup", sport: "Football")
        XCTAssertEqual(SettingsSportHome.keptLogoKey(cup), SettingsSportHome.keptLogoKey(sport: "Football", team: arsenalLeague, name: "Arsenal"),
                       "a football club's logo is filed under the club, whichever competition it was added from")
        let person = SportNameSearch.Result(name: "Oscar Piastri", espnId: nil, league: "F1", sport: "Motorsport")
        XCTAssertEqual(SettingsSportHome.keptLogoKey(person), "Motorsport|name:oscar piastri")
    }

    // MARK: #435 (1.19.0): "My sports", and each favourite's sport under its name

    /// Fails before 1.19.0: the heading read "My competitions" and a card's small line was its competition (or none).
    func testTheHeadingIsMySportsAndEachCardShowsItsSport() {
        XCTAssertEqual(SettingsSportHome.mySports, "My sports")
        let follows = SportFollows(sports: [
            .init(sport: "Australian football", leagues: ["AFL"], teams: ["Sydney Swans"]),
            .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"]),
            .init(sport: "Football", leagues: ["Premier League", "A-League", "League Cup"], teams: ["Arsenal", "Sydney FC"],
                  teamIds: [arsenalLeague, arsenalCup, sydneyA, sydneyB])
        ])
        let cards = SettingsSportHome.favourites(follows, logos: []) { _, _, _ in false }
        XCTAssertEqual(cards.map(\.line), ["Australian football", "Cricket", "Football", "Football · A-League", "Football · League Cup"],
                       "the sport; no league line, except to tell one name's two clubs apart")
    }

    // MARK: #436 (1.19.0, Board D2): My sports is the sport tiles

    private let wideCatalog = SportCatalog(sports: [
        .init(sport: "Australian football", leagues: [.init(league: "AFL"), .init(league: "AFLW")]),
        .init(sport: "Football", leagues: [.init(league: "Premier League"), .init(league: "A-League"), .init(league: "League Cup")]),
        .init(sport: "Cricket", leagues: [.init(league: "Cricket", label: "International (men)"), .init(league: "BBL")]),
        .init(sport: "Motorsport", leagues: [.init(league: "F1", label: "Formula 1"), .init(league: "MotoGP")])
    ])

    /// #447 (1.20.1, Mark): the page is My sports, My favourites, then Scores at the bottom, on the Apple TV and the iPad.
    /// Fails on 1.20.0: Scores came first (the order was written into each platform's view; `sections` did not exist).
    func testTheSportPageIsMySportsThenMyFavouritesThenScores() {
        XCTAssertEqual(SettingsSportHome.sections, [.mySports, .myFavourites, .scores])
        XCTAssertEqual(Set(SettingsSportHome.sections), Set(SettingsSportHome.PageSection.allCases), "every section, once")
        XCTAssertEqual(SettingsSportHome.sections.count, SettingsSportHome.PageSection.allCases.count)
    }

    /// Fails before 1.19.0: there were no tiles (followed sports were rows, the others behind "+ Add sport"). Fails before
    /// #438 (1.20.0, D1): the tiles were all in the catalogue's order, so the account's (the Sport home's) order showed
    /// nowhere; the followed tiles now lead in that order, the others follow in the catalogue's.
    func testFollowedTilesLeadInTheAccountsOrderThenTheCataloguesFourToARow() {
        XCTAssertEqual(SettingsSportHome.tileColumns, 4, "the D2 tweak: four to a row on the Apple TV and the iPad")
        let follows = SportFollows(sports: [.init(sport: "Cricket", leagues: ["BBL"]), .init(sport: "Netball", leagues: ["Super Netball"]),
                                            .init(sport: "Australian football", leagues: ["AFL"])])
        let tiles = SettingsSportHome.tiles(catalog: wideCatalog, follows: follows)
        XCTAssertEqual(tiles.map(\.sport), ["Cricket", "Netball", "Australian football", "Football", "Motorsport"],
                       "the followed in the account's order (one the catalogue does not list yet among them), then the rest")
        XCTAssertEqual(tiles.map(\.followed), [true, true, true, false, false])
        XCTAssertEqual(SettingsSportHome.followedOrder(tiles), ["Cricket", "Netball", "Australian football"])
        XCTAssertNil(tiles[3].names, "a tile not followed has no line")
        XCTAssertNil(tiles[3].line { _ in true })
        XCTAssertEqual(tiles[2].identifier, "settings.sport.tile.Australian football")
        XCTAssertEqual(SettingsSportHome.tiles(catalog: wideCatalog, follows: nil).map(\.followed), [false, false, false, false])
        XCTAssertEqual(SettingsSportHome.tiles(catalog: wideCatalog, follows: nil).map(\.sport),
                       ["Australian football", "Football", "Cricket", "Motorsport"], "nothing followed: the catalogue's order")
    }

    /// #438: a lifted tile's move (or a dropped order while it saves) is shown in place of the account's order; the tiles
    /// not followed stay after the followed, in the catalogue's order. A newly followed sport joins the followed group's end.
    func testAMovesOrderIsShownAndANewFollowJoinsTheEndOfTheFollowed() {
        let follows = SportFollows(sports: [.init(sport: "Cricket", leagues: ["BBL"]), .init(sport: "Australian football", leagues: ["AFL"])])
        let moved = SettingsSportHome.tiles(catalog: wideCatalog, follows: follows, order: ["Australian football", "Cricket"])
        XCTAssertEqual(moved.map(\.sport), ["Australian football", "Cricket", "Football", "Motorsport"])
        let followed = SportFollowLogic.addSport(follows, "Motorsport", catalog: wideCatalog)
        XCTAssertEqual(SettingsSportHome.followedOrder(SettingsSportHome.tiles(catalog: wideCatalog, follows: followed)),
                       ["Cricket", "Australian football", "Motorsport"], "the new follow is the last followed tile")
        XCTAssertEqual(SettingsSportHome.tiles(catalog: wideCatalog, follows: followed).last?.sport, "Football")
    }

    /// The followed tile's one grey line: the competitions' names when they fit on one line, else "N of M competitions"
    /// (the full line, the D2 tweak).
    func testAFollowedTilesLineIsTheNamesWhenTheyFitElseTheCount() throws {
        let follows = SportFollows(sports: [.init(sport: "Motorsport", leagues: ["F1"]),
                                            .init(sport: "Football", leagues: ["Premier League", "League Cup"])])
        let tiles = SettingsSportHome.tiles(catalog: wideCatalog, follows: follows)
        let f1 = try XCTUnwrap(tiles.first { $0.sport == "Motorsport" })
        XCTAssertEqual(f1.line { $0.count <= 20 }, "Formula 1", "the catalogue's label")
        let football = try XCTUnwrap(tiles.first { $0.sport == "Football" })
        XCTAssertEqual(football.names, "Premier League, League Cup")
        XCTAssertEqual(football.line { $0.count <= 20 }, "2 of 3 competitions", "too long for one line: the count")
        XCTAssertEqual(football.line { _ in true }, "Premier League, League Cup")
        let unread = SportFollows.Entry(sport: "Netball", leagues: ["Super Netball", "ANZ"])
        XCTAssertEqual(SettingsSportHome.tileCount(unread, catalog: wideCatalog), "2 competitions", "no catalogue: the count alone")
        XCTAssertEqual(SettingsSportHome.tileCount(.init(sport: "Netball", leagues: ["Super Netball"]), catalog: SportCatalog()),
                       "1 competition")
    }

    /// Fails before #438 (1.20.0, D1): a followed tile's press stopped following it and its hold opened Choose
    /// competitions. Now its press opens its pop-up (Following, then its competitions) and its hold lifts it to move; a
    /// tile not followed is followed by a press, and its hold does nothing.
    func testAPressOpensAFollowedSportsPopUpOrFollowsAndAHoldLiftsOnlyAFollowedTile() {
        let follows = SportFollows(sports: [.init(sport: "Cricket", leagues: ["BBL"])])
        XCTAssertEqual(SettingsSportHome.tilePress("Cricket", follows: follows, catalog: wideCatalog, canEdit: true), .open("Cricket"))
        XCTAssertEqual(SettingsSportHome.tilePress("Football", follows: follows, catalog: wideCatalog, canEdit: true),
                       .follow("Football", opensCompetitions: true))
        XCTAssertEqual(SettingsSportHome.tilePress("Football", follows: follows, catalog: wideCatalog, canEdit: false), .ignored,
                       "nothing can be changed")
        XCTAssertEqual(SettingsSportHome.tilePress("Football", follows: nil, catalog: wideCatalog, canEdit: true), .ignored,
                       "the follows not read")
        XCTAssertEqual(SettingsSportHome.tileHold("Cricket", follows: follows), .lift("Cricket"))
        XCTAssertEqual(SettingsSportHome.tileHold("Football", follows: follows), .nothing, "a tile not followed can't be lifted")
        let followed = SportFollowLogic.addSport(follows, "Football", catalog: wideCatalog)
        XCTAssertEqual(followed.entry("Football")?.leagues, ["Premier League"], "a new sport starts with its first competition on")
        let stopped = SportFollowLogic.removeSport(follows, "Cricket")
        XCTAssertEqual(SettingsSportHome.restoringSport(stopped, .init(entry: follows.sports[0], index: 0)), follows,
                       "Undo puts it back as it was")
        XCTAssertEqual(SettingsSportHome.stoppedFollowing("Cricket"), "Stopped following Cricket")
    }

    /// Apple TV: the release that ends a hold is not a press; a later press, or one on another tile, is.
    func testAHoldNeverAlsoFiresThePress() {
        let follows = SportFollows(sports: [.init(sport: "Cricket", leagues: ["BBL"])])
        let now = Date(timeIntervalSince1970: 1_000)
        var guardState = SettingsSportHome.TileHoldGuard()
        XCTAssertTrue(guardState.press("Cricket", now: now), "a plain press acts")
        XCTAssertEqual(guardState.hold("Cricket", follows: follows, now: now), .lift("Cricket"))
        XCTAssertFalse(guardState.press("Cricket", now: now.addingTimeInterval(0.4)), "the hold's own release")
        XCTAssertTrue(guardState.press("Cricket", now: now.addingTimeInterval(2)), "the next press acts")
        XCTAssertEqual(guardState.hold("Football", follows: follows, now: now), .nothing, "a hold on a sport not followed")
        XCTAssertFalse(guardState.press("Football", now: now.addingTimeInterval(0.6)), "and its release does not follow it")
        _ = guardState.hold("Cricket", follows: follows, now: now)
        XCTAssertTrue(guardState.press("Football", now: now.addingTimeInterval(0.5)), "another tile's press acts")
        _ = guardState.hold("Cricket", follows: follows, now: now)
        guardState.reset()
        XCTAssertTrue(guardState.press("Cricket", now: now.addingTimeInterval(1)), "the pop-up closed: nothing is held")
        _ = guardState.hold("Cricket", follows: follows, now: now)
        XCTAssertTrue(guardState.press("Cricket", now: now.addingTimeInterval(SettingsSportHome.TileHoldGuard.releaseWindow + 1)),
                      "a press long after (its release never came as a press) acts")
    }

    /// Choose competitions from a tile: the sport's last competition can't be switched off (unfollow from the tile), even
    /// when only the save finds it was the last.
    func testTheLastCompetitionCannotBeSwitchedOffInThePopUp() throws {
        let one = SportFollows(sports: [.init(sport: "Cricket", leagues: ["Cricket"])])
        let rows = SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: one)
        XCTAssertEqual(rows.map { SettingsSportHome.canSwitch($0, entry: one.entry("Cricket")) }, [false, true],
                       "the last one on is locked; one off can go on")
        let two = SportFollows(sports: [.init(sport: "Cricket", leagues: ["Cricket", "BBL"])])
        let twoRows = SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: two)
        XCTAssertEqual(twoRows.map { SettingsSportHome.canSwitch($0, entry: two.entry("Cricket")) }, [true, true])
        XCTAssertNil(SettingsSportHome.competitionChange(one, sport: "Cricket", league: "Cricket", on: false, keepsLast: true),
                     "never the sport stopped from the pop-up")
        let removed = try XCTUnwrap(SettingsSportHome.competitionChange(two, sport: "Cricket", league: "BBL", on: false, keepsLast: true))
        XCTAssertEqual(removed.change, .remove)
        XCTAssertEqual(SettingsSportHome.lastCompetitionHint("Cricket"), "To stop following Cricket, switch Following off.",
                       "#438: the pop-up's Following switch stops the sport (the tile's press opens the pop-up)")
    }

    /// 1.19.0 (Mac gate, SettingsSportPopUpsUITests): Choose competitions put focus on its first row, which is disabled
    /// when it is the sport's last competition, so on the Apple TV nothing in the card had focus. Focus goes to the first
    /// row that can be switched. Fails before: there was no such rule (the first row, locked, was asked for).
    func testChooseCompetitionsFocusesTheFirstRowThatCanBeSwitched() {
        let one = SportFollows(sports: [.init(sport: "Cricket", leagues: ["Cricket"])])
        let rows = SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: one)
        XCTAssertEqual(rows.first?.league, "Cricket", "the locked last competition is the first row")
        XCTAssertEqual(SettingsSportHome.firstFocusable(rows, entry: one.entry("Cricket"), canEdit: true), rows[1].league)
        let two = SportFollows(sports: [.init(sport: "Cricket", leagues: ["Cricket", "BBL"])])
        let twoRows = SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: two)
        XCTAssertEqual(SettingsSportHome.firstFocusable(twoRows, entry: two.entry("Cricket"), canEdit: true), "Cricket")
        XCTAssertEqual(SettingsSportHome.firstFocusable(rows, entry: one.entry("Cricket"), canEdit: false), "Cricket",
                       "nothing can be switched (read-only): the first row, as before")
        XCTAssertNil(SettingsSportHome.firstFocusable([], entry: nil, canEdit: true))
    }

    /// #438 (1.20.0) with 706: the sport pop-up's focus starts on its Following switch (always switchable when the account
    /// can edit), even when the first competition is the locked last one; read-only, 706's rule (the first row).
    func testTheSportPopUpFocusStartsOnFollowing() {
        let one = SportFollows(sports: [.init(sport: "Cricket", leagues: ["Cricket"])])
        let rows = SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: one)
        XCTAssertEqual(SettingsSportHome.popUpStartFocus(rows, entry: one.entry("Cricket"), canEdit: true), .following)
        XCTAssertEqual(SettingsSportHome.popUpStartFocus([], entry: nil, canEdit: true), .following, "no competitions: Following")
        XCTAssertEqual(SettingsSportHome.popUpStartFocus(rows, entry: one.entry("Cricket"), canEdit: false), .competition("Cricket"),
                       "read-only: 706's first row")
        XCTAssertNil(SettingsSportHome.popUpStartFocus([], entry: nil, canEdit: false))
    }

    // MARK: Codex R2 (H2, M3, M4)

    func testAnIdRuleCountsWhateverItsNameAndANameRuleOnlyWithoutOne() {
        let alias = teamRule(3, "Sydney", espnId: "8200")
        let nameRule = teamRule(2, "Sydney FC", espnId: nil)
        XCTAssertEqual(SettingsSportHome.teamRule([nameRule, alias], sport: "Football", name: "Sydney FC", team: sydneyA)?.id, 3,
                       "the server keeps one rule per sport and id: one saved under another name is still the card's")
        XCTAssertEqual(SettingsSportHome.teamRule([nameRule, alias], sport: "Football", name: "Sydney FC", team: sydneyB)?.id, 2)
    }

    func testANameRuleCoveringTwoCardsIsShared() {
        let entry = SportFollows.Entry(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC"], teamIds: [sydneyA, sydneyB])
        let nameRule = teamRule(2, "Sydney FC", espnId: nil)
        XCTAssertEqual(SettingsSportHome.sharingCards([nameRule], entry: entry, name: "Sydney FC", team: sydneyA), [sydneyB])
        XCTAssertEqual(SettingsSportHome.sharingCards([nameRule], entry: entry, name: "Sydney FC", team: sydneyB), [sydneyA])
        let own = teamRule(3, "Sydney FC", espnId: "8201")
        XCTAssertNil(SettingsSportHome.sharingCards([nameRule, own], entry: entry, name: "Sydney FC", team: sydneyA),
                     "the other card has its own rule: the name rule is this card's alone")
        XCTAssertNil(SettingsSportHome.sharingCards([own], entry: entry, name: "Sydney FC", team: sydneyB), "an id rule is never shared")
    }

    func testACardDrawnWithNoIdIsStaleOnceItsNameHasIds() {
        let named = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League"], teams: ["Sydney FC"])])
        let chosen = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League"], teams: ["Sydney FC"], teamIds: [sydneyA, sydneyB])])
        XCTAssertFalse(SettingsSportHome.nameCardIsStale(named, sport: "Football", name: "Sydney FC", team: nil))
        XCTAssertTrue(SettingsSportHome.nameCardIsStale(chosen, sport: "Football", name: "Sydney FC", team: nil))
        XCTAssertFalse(SettingsSportHome.nameCardIsStale(chosen, sport: "Football", name: "Sydney FC", team: sydneyA))
    }

    func testASearchRowFindsItsTeamUnderTheStoredName() throws {
        let stored = SportTeamID(name: "Man United", espnId: "360", league: "Premier League")
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"], teams: ["Man United"], teamIds: [stored])])
        let row = SportNameSearch.Result(name: "Manchester United", espnId: "360", league: "Premier League", sport: "Football")
        XCTAssertTrue(SettingsSportHome.isFavourite(row, in: follows), "the same team, whatever the row calls it")
        XCTAssertEqual(SettingsSportHome.adding(follows, row, catalog: catalog).state, follows, "never a second name for it")
        let off = try XCTUnwrap(SettingsSportHome.removingResult(follows, row))
        XCTAssertEqual(off.state.sports[0].teams, [], "off takes the stored name")
        XCTAssertEqual(off.removed.name, "Man United")
    }

    // MARK: Mock 10: Choose competitions

    func testChooseCompetitionsListsTheCatalogueWithTheFollowedOnesOn() {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["Champions League", "Premier League"])])
        let rows = SettingsSportHome.competitionRows("Football", catalog: catalog, follows: follows)
        XCTAssertEqual(rows.map(\.league), ["Premier League", "A-League", "League Cup", "Champions League"], "the catalogue's order")
        XCTAssertEqual(rows.map(\.on), [true, false, false, true])
        XCTAssertEqual(SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: follows).map(\.label),
                       ["International (men)", "BBL"], "#438 (D1): every competition, no search")
    }

    /// #438 (1.20.0, D1): a sport followed from its tile opens its competitions pop-up at once when the catalogue has more
    /// than one for it; a one-competition sport just follows. The server's catalogue (sportCatalog.js) as it is today.
    func testANewFollowOpensItsCompetitionsOnlyWhenTheSportHasMoreThanOne() {
        let counts: [(String, Int)] = [("Australian football", 2), ("Football", 9), ("Cricket", 6), ("Rugby league", 2),
                                       ("Rugby union", 3), ("Basketball", 3), ("American football", 1), ("Ice hockey", 1),
                                       ("Baseball", 1), ("Motorsport", 5), ("Tennis", 3), ("Golf", 5), ("Combat", 1),
                                       ("Netball", 1)]
        let server = SportCatalog(sports: counts.map { pair -> SportCatalog.Sport in
            SportCatalog.Sport(sport: pair.0, leagues: (0..<pair.1).map { SportCatalog.League(league: "\(pair.0) \($0)") })
        })
        let opens = counts.map { $0.0 }.filter { SettingsSportHome.opensCompetitions($0, catalog: server) }
        XCTAssertEqual(opens, ["Australian football", "Football", "Cricket", "Rugby league", "Rugby union", "Basketball",
                               "Motorsport", "Tennis", "Golf"])
        let none = SportFollows(sports: [])
        XCTAssertEqual(SettingsSportHome.tilePress("Netball", follows: none, catalog: server, canEdit: true),
                       .follow("Netball", opensCompetitions: false), "one competition: it just follows")
        XCTAssertEqual(SettingsSportHome.tilePress("Golf", follows: none, catalog: server, canEdit: true),
                       .follow("Golf", opensCompetitions: true))
        XCTAssertFalse(SettingsSportHome.opensCompetitions("Squash", catalog: server), "not in the catalogue: nothing to choose")
    }

    /// Codex R1 (H1): decided on the follows as they are when the save runs, never as the pop-up drew them.
    func testTheLastCompetitionOffStopsFollowingTheSport() throws {
        let cricket = SportFollows.Entry(sport: "Cricket", leagues: ["Cricket"])
        let two = SportFollows(sports: [cricket, .init(sport: "Football", leagues: ["Premier League", "A-League"], teams: ["Arsenal"])])
        let added = try XCTUnwrap(SettingsSportHome.competitionChange(two, sport: "Football", league: "League Cup", on: true))
        XCTAssertEqual(added.change, .add)
        XCTAssertEqual(added.state.entry("Football")?.leagues, ["Premier League", "A-League", "League Cup"])
        let removed = try XCTUnwrap(SettingsSportHome.competitionChange(two, sport: "Football", league: "A-League", on: false))
        XCTAssertEqual(removed.change, .remove)
        XCTAssertEqual(removed.state.entry("Football")?.teams, ["Arsenal"], "its names stay")
        let last = try XCTUnwrap(SettingsSportHome.competitionChange(removed.state, sport: "Football", league: "Premier League", on: false))
        XCTAssertEqual(last.change, .stopSport(.init(entry: try XCTUnwrap(removed.state.entry("Football")), index: 1)),
                       "a sport keeps at least one league: the sport stops, as it was then, for Undo")
        XCTAssertNil(last.state.entry("Football"))
        XCTAssertNil(SettingsSportHome.competitionChange(two, sport: "Football", league: "League Cup", on: false), "not followed: nothing")
        XCTAssertNil(SettingsSportHome.competitionChange(two, sport: "Tennis", league: "ATP Tour", on: true), "no such sport followed")
    }

    /// Codex fix check: Record on never switches a card's shared name rule back on for it alone (the card gets a rule of
    /// its own); a card with no id, or an older server, switches the rule back on.
    func testRecordOnGivesACardItsOwnRuleRatherThanTheSharedNameRule() {
        let nameOff = teamRule(2, "Sydney FC", espnId: nil, on: false)
        let idOff = teamRule(3, "Sydney FC", espnId: "8200", on: false)
        XCTAssertEqual(SettingsSportHome.recordOn(nameOff, team: sydneyA, sendsId: true), .add(sydneyA))
        XCTAssertEqual(SettingsSportHome.recordOn(nameOff, team: nil, sendsId: true), .enable(2))
        XCTAssertEqual(SettingsSportHome.recordOn(nameOff, team: sydneyA, sendsId: false), .enable(2), "an older server: by name")
        XCTAssertEqual(SettingsSportHome.recordOn(idOff, team: sydneyA, sendsId: true), .enable(3))
        XCTAssertNil(SettingsSportHome.recordOn(teamRule(4, "Sydney FC", espnId: nil), team: sydneyA, sendsId: true), "on already")
        XCTAssertEqual(SettingsSportHome.recordOn(nil, team: sydneyA, sendsId: true), .add(sydneyA))
        XCTAssertEqual(SettingsSportHome.recordOn(nil, team: sydneyA, sendsId: false), .add(nil))
    }

    /// Codex fix check (#408): an enabled name rule under another name the app knows for the team ("Man United" beside
    /// the chosen "Manchester United") still records it: no Undo.
    func testANameRuleUnderAnAliasStillRecordsTheChosenTeam() throws {
        let chosen = RecordingRule(id: 1, kind: "team", match: "Manchester United", enabled: true, sport: "Football", espnId: "360")
        let alias = RecordingRule(id: 2, kind: "team", match: "Man United", enabled: true, sport: "Football")
        let team = SportTeamID(name: "Manchester United", espnId: "360", league: "Premier League")
        let game = try decode(SportsGame.self, #"""
        {"id":"espn:soccer/eng.1:9","league":"Premier League","title":"Man United v Arsenal","start":0,"status":"scheduled",
         "freshness":"fresh","progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
         "competitors":[{"id":"360","name":"Man United","logo":null,"abbreviation":"MUN"},{"id":"359","name":"Arsenal","logo":null}]}
        """#)
        let entry = SportFollows.Entry(sport: "Football", leagues: ["Premier League"], teams: ["Manchester United"], teamIds: [team])
        let aliases = SettingsSportHome.aliases(of: team, entry: entry, games: [game])
        XCTAssertEqual(aliases, ["Manchester United", "Man United", "MUN"], "its names in the follows and the games' sides with its id")
        XCTAssertTrue(SettingsSportHome.stillRecords(after: chosen, rules: [chosen, alias], sport: "Football", name: "Manchester United",
                                                     team: team, aliases: aliases))
        XCTAssertFalse(SettingsSportHome.stillRecords(after: chosen, rules: [chosen, alias], sport: "Football", name: "Manchester United",
                                                      team: team), "without the alias the app cannot tell")
        var off = alias
        off.enabled = false
        XCTAssertFalse(SettingsSportHome.stillRecords(after: chosen, rules: [chosen, off], sport: "Football", name: "Manchester United",
                                                      team: team, aliases: aliases), "a switched-off alias rule records nothing")
        XCTAssertEqual(SettingsSportHome.aliases(of: nil, entry: entry, games: [game]), [], "a card with no id: none")
    }

    // MARK: Server 1099/1100: per-league ids, dormant rules

    private let cavaliers = SportTeamID(name: "Cleveland Cavaliers", espnId: "5", league: "NBA")
    private let fever = SportTeamID(name: "Indiana Fever", espnId: "5", league: "WNBA")

    func testTeamRulesDecodeEspnLeagueAndDormantAndOlderServersOmitThem() throws {
        let rules = try decode([RecordingRule].self, #"""
        [{"id":1,"kind":"team","match":"Cleveland Cavaliers","sport":"Basketball","enabled":true,"espnId":"5","espnLeague":"NBA","dormant":true},
         {"id":2,"kind":"team","match":"Arsenal","sport":"Football","enabled":true}]
        """#)
        XCTAssertEqual(rules[0].espnLeague, "NBA")
        XCTAssertEqual(rules[0].dormant, true)
        XCTAssertNil(rules[1].espnLeague)
        XCTAssertNil(rules[1].dormant)
    }

    /// Server 1099/1100: outside Football, Cricket and Rugby union an ESPN id is its league's only: the Cavaliers (NBA 5)
    /// and the Fever (WNBA 5) never share a rule or a ring.
    func testOneIdInTwoLeaguesIsTwoTeamsOutsideTheSharedSports() {
        let nba = RecordingRule(id: 1, kind: "team", match: "Cleveland Cavaliers", enabled: true, sport: "Basketball",
                                espnId: "5", espnLeague: "NBA")
        let wnba = RecordingRule(id: 2, kind: "team", match: "Indiana Fever", enabled: false, sport: "Basketball",
                                 espnId: "5", espnLeague: "WNBA")
        for rules in [[nba, wnba], [wnba, nba]] {
            XCTAssertEqual(SettingsSportHome.teamRule(rules, sport: "Basketball", name: "Cleveland Cavaliers", team: cavaliers)?.id, 1)
            XCTAssertEqual(SettingsSportHome.teamRule(rules, sport: "Basketball", name: "Indiana Fever", team: fever)?.id, 2)
        }
        XCTAssertNil(SettingsSportHome.teamRule([nba], sport: "Basketball", name: "Indiana Fever", team: fever),
                     "the NBA 5 rule is not the Fever's")
        let entry = SportFollows.Entry(sport: "Basketball", leagues: ["NBA", "WNBA"], teams: ["Cleveland Cavaliers", "Indiana Fever"],
                                       teamIds: [cavaliers, fever])
        let cards = SettingsSportHome.favourites(SportFollows(sports: [entry]), logos: []) { sport, name, team in
            SettingsSportHome.teamRule([nba], sport: sport, name: name, team: team)?.isOn == true
        }
        XCTAssertEqual(cards.map(\.name), ["Cleveland Cavaliers", "Indiana Fever"])
        XCTAssertEqual(cards.map(\.records), [true, false], "one ring")
        XCTAssertFalse(SettingsSportHome.sameTeam(fever, espnId: "5", league: "NBA", sport: "Basketball"))
        // Football numbers a club once across its competitions: one rule still.
        let cup = SportTeamID(name: "Arsenal", espnId: "359", league: "Champions League")
        let arsenal = RecordingRule(id: 3, kind: "team", match: "Arsenal", enabled: true, sport: "Football", espnId: "359",
                                    espnLeague: "Premier League")
        XCTAssertEqual(SettingsSportHome.teamRule([arsenal], sport: "Football", name: "Arsenal", team: cup)?.id, 3)
    }

    /// Server 1099: a dormant rule (its maker follows none of its sport) is no rule: no ring, Record on asks (the server
    /// hands it over, on), and it never counts as still recording.
    func testADormantRuleIsNoRule() {
        var dormant = teamRule(1, "Sydney FC", espnId: "8200")
        dormant.dormant = true
        var dormantName = teamRule(2, "Sydney FC", espnId: nil)
        dormantName.dormant = true
        XCTAssertNil(SettingsSportHome.teamRule([dormant, dormantName], sport: "Football", name: "Sydney FC", team: sydneyA))
        XCTAssertNil(SettingsSportHome.teamRule([dormantName], sport: "Football", name: "Sydney FC", team: nil))
        let found = SettingsSportHome.teamRule([dormant], sport: "Football", name: "Sydney FC", team: sydneyA)
        XCTAssertEqual(SettingsSportHome.recordOn(found, team: sydneyA, sendsId: true), .add(sydneyA))
        let mine = teamRule(3, "Sydney FC", espnId: "8200")
        XCTAssertFalse(SettingsSportHome.stillRecords(after: mine, rules: [mine, dormant, dormantName], sport: "Football",
                                                      name: "Sydney FC", team: sydneyA))
    }

    /// Codex fix check: the server matches a name rule on a side's ESPN short name too: a name rule "Man City" still
    /// records the chosen Manchester City.
    func testANameRuleUnderTheShortNameStillRecordsTheChosenTeam() throws {
        let chosen = RecordingRule(id: 1, kind: "team", match: "Manchester City", enabled: true, sport: "Football", espnId: "382")
        let short = RecordingRule(id: 2, kind: "team", match: "Man City", enabled: true, sport: "Football")
        let team = SportTeamID(name: "Manchester City", espnId: "382", league: "Premier League")
        let game = try decode(SportsGame.self, #"""
        {"id":"espn:soccer/eng.1:10","league":"Premier League","title":"Manchester City v Arsenal","start":0,"status":"scheduled",
         "freshness":"fresh","progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
         "competitors":[{"id":"382","name":"Manchester City","logo":null,"shortName":"Man City"},{"id":"359","name":"Arsenal","logo":null}]}
        """#)
        let entry = SportFollows.Entry(sport: "Football", leagues: ["Premier League"], teams: ["Manchester City"], teamIds: [team])
        let aliases = SettingsSportHome.aliases(of: team, entry: entry, games: [game])
        XCTAssertEqual(aliases, ["Manchester City", "Man City"])
        XCTAssertTrue(SettingsSportHome.stillRecords(after: chosen, rules: [chosen, short], sport: "Football", name: "Manchester City",
                                                     team: team, aliases: aliases))
    }

    /// Server 1099 (low): a side's id is an ESPN id only in ESPN's games, and the card's only in its id space.
    func testAliasesCountOnlyESPNSidesInTheCardsIdSpace() throws {
        func game(_ id: String, _ league: String, _ side: String) throws -> SportsGame {
            try decode(SportsGame.self, #"""
            {"id":"\#(id)","league":"\#(league)","title":"x","start":0,"status":"scheduled",
             "freshness":"fresh","progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
             "competitors":[{"id":"5","name":"\#(side)","logo":null},{"id":"9","name":"Other","logo":null}]}
            """#)
        }
        let games = [try game("espn:basketball/nba:1", "NBA", "Cavs"), try game("espn:basketball/wnba:2", "WNBA", "Fever"),
                     try game("nrl:2026:3", "NBA", "Not ESPN")]
        let entry = SportFollows.Entry(sport: "Basketball", leagues: ["NBA", "WNBA"], teams: ["Cleveland Cavaliers", "Indiana Fever"],
                                       teamIds: [cavaliers, fever])
        XCTAssertEqual(SettingsSportHome.aliases(of: cavaliers, entry: entry, games: games), ["Cleveland Cavaliers", "Cavs"])
        XCTAssertEqual(SettingsSportHome.aliases(of: fever, entry: entry, games: games), ["Indiana Fever", "Fever"])
    }

    /// Codex fix check: Record off is offered only when the card is then off.
    func testRecordOffIsOnlyForACardThatIsThenOff() {
        let own = teamRule(3, "Sydney FC", espnId: "8200")
        let nameRule = teamRule(2, "Sydney FC", espnId: nil)
        XCTAssertTrue(SettingsSportHome.stillRecords(after: own, rules: [own, nameRule], sport: "Football", name: "Sydney FC", team: sydneyA),
                      "the name rule would still record it")
        XCTAssertFalse(SettingsSportHome.stillRecords(after: own, rules: [own], sport: "Football", name: "Sydney FC", team: sydneyA))
        XCTAssertEqual(SettingsSportHome.stoppedFollowing("Football"), "Stopped following Football")
        XCTAssertEqual(SettingsSportHome.stoppedRecording("Sydney FC"), "Stopped recording Sydney FC games")
    }

    func testUndoPutsBackANameWithItsIdsAndASportInItsPlace() {
        let id = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
        let football = SportFollows.Entry(sport: "Football", leagues: ["Premier League"], teams: ["Liverpool", "Arsenal"], teamIds: [id])
        let cricket = SportFollows.Entry(sport: "Cricket", leagues: ["Cricket"])
        let state = SportFollows(sports: [football, cricket])
        let unfollowed = SportFollowLogic.removeNames(state, "Football", ["Arsenal"])
        let back = SettingsSportHome.restoring(unfollowed, .init(sport: "Football", name: "Arsenal", ids: [id]))
        XCTAssertEqual(back.sports[0].teams, ["Liverpool", "Arsenal"])
        XCTAssertEqual(back.sports[0].teamIds, [id])
        XCTAssertEqual(SettingsSportHome.restoring(back, .init(sport: "Football", name: "Arsenal", ids: [id])), back, "once")
        let stopped = SportFollowLogic.removeSport(state, "Football")
        XCTAssertEqual(SettingsSportHome.restoringSport(stopped, .init(entry: football, index: 0)), state, "first again, as it was")
    }

    // MARK: Mock 11: Add favourite (identity espnId + league, or name + league)

    private let sydneyALeague = SportNameSearch.Result(name: "Sydney FC", espnId: "8200", league: "A-League", sport: "Football")
    private let sydneyCup = SportNameSearch.Result(name: "Sydney FC", espnId: "8201", league: "League Cup", sport: "Football")

    func testTwoSydneyFCsAreTwoFavourites() throws {
        let start = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League"])])
        let one = SettingsSportHome.adding(start, sydneyALeague, catalog: catalog)
        XCTAssertNil(one.error)
        XCTAssertTrue(SettingsSportHome.isFavourite(sydneyALeague, in: one.state))
        XCTAssertFalse(SettingsSportHome.isFavourite(sydneyCup, in: one.state), "the other Sydney FC is another row")
        let both = SettingsSportHome.adding(one.state, sydneyCup, catalog: catalog).state
        XCTAssertEqual(both.sports[0].teams, ["Sydney FC"], "one name")
        XCTAssertEqual(both.sports[0].teamIds.map(\.espnId), ["8200", "8201"], "two ids")
        XCTAssertEqual(both.sports[0].leagues, ["A-League", "League Cup"], "its competition is added when not followed")
        let cupOff = SettingsSportHome.removing(both, sydneyCup)
        XCTAssertEqual(cupOff.sports[0].teams, ["Sydney FC"], "the A-League one is still a favourite")
        XCTAssertTrue(SettingsSportHome.isFavourite(sydneyALeague, in: cupOff))
        XCTAssertFalse(SettingsSportHome.isFavourite(sydneyCup, in: cupOff))
        let none = SettingsSportHome.removing(cupOff, sydneyALeague)
        XCTAssertEqual(none.sports[0].teams, [], "its last id gone: the name goes")
        XCTAssertEqual(none.sports[0].teamIds, [])
    }

    func testAFavouriteInAnUnfollowedSportFollowsTheSportWithThatCompetition() {
        let start = SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League"])])
        let person = SportNameSearch.Result(name: "Alex de Minaur", espnId: nil, league: "ATP Tour", sport: "Tennis", kind: "person")
        let next = SettingsSportHome.adding(start, person, catalog: catalog)
        XCTAssertNil(next.error)
        XCTAssertEqual(next.state.entry("Tennis"), .init(sport: "Tennis", leagues: ["ATP Tour"], teams: ["Alex de Minaur"]),
                       "no ESPN id: the name alone")
        XCTAssertTrue(SettingsSportHome.isFavourite(person, in: next.state))
        let unknown = SportNameSearch.Result(name: "Someone", espnId: nil, league: "PGA Tour", sport: "Golf")
        XCTAssertNotNil(SettingsSportHome.adding(start, unknown, catalog: catalog).error, "a sport the catalogue does not have")
    }

    func testANameFollowedBeforeIdsIsOnInEveryRow() {
        let old = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League"], teams: ["Sydney FC"])])
        XCTAssertTrue(SettingsSportHome.isFavourite(sydneyALeague, in: old))
        XCTAssertTrue(SettingsSportHome.isFavourite(sydneyCup, in: old), "matched by name, as before")
        XCTAssertEqual(SettingsSportHome.removing(old, sydneyCup).sports[0].teams, [], "off: the name goes")
    }

    /// Codex R1 (M4): Undo of an off restores exactly what went: a name followed before ids comes back with no id (not the
    /// row's), and no competition is added.
    func testAddFavouriteUndoRestoresExactlyWhatWent() throws {
        let old = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League"], teams: ["Sydney FC"])])
        let off = try XCTUnwrap(SettingsSportHome.removingResult(old, sydneyCup))
        XCTAssertEqual(off.removed, .init(sport: "Football", name: "Sydney FC", ids: []))
        XCTAssertEqual(SettingsSportHome.restoring(off.state, off.removed), old,
                       "back as it was: no League Cup id, no League Cup competition")
        let both = SportFollows(sports: [.init(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC"],
                                               teamIds: [SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League"),
                                                         SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")])])
        let cup = try XCTUnwrap(SettingsSportHome.removingResult(both, sydneyCup))
        XCTAssertEqual(cup.removed.ids.map(\.espnId), ["8201"], "only the row's id")
        XCTAssertEqual(SettingsSportHome.restoring(cup.state, cup.removed), both)
        XCTAssertNil(SettingsSportHome.removingResult(cup.state, sydneyCup), "not followed: nothing to undo")
    }

    // MARK: Mock 9: the team pop-up's Next recording

    private func schedule(_ id: Int, rule: Int, start: Double, status: String = "scheduled", game: String? = nil) throws -> ScheduledRecording {
        try decode(ScheduledRecording.self, #"{"id":\#(id),"title":"Booked \#(id)","channel_name":"Optus Sport 1","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"\#(status)","rule_id":\#(rule)\#(game.map { #","gameId":"\#($0)""# } ?? "")}"#)
    }

    func testNextRecordingIsTheRulesSoonestBookingStillToCome() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = Date(timeIntervalSince1970: 1_772_000_000) // 25 Feb 2026
        let ms = now.timeIntervalSince1970 * 1000
        let day = 86_400_000.0
        let rule = try decode(RecordingRule.self, #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":true}"#)
        let game = try decode(SportsGame.self, #"""
        {"id":"espn:soccer/eng.1:1","league":"Premier League","title":"Arsenal v Liverpool","start":\#(ms + 2 * day),"status":"scheduled",
         "freshness":"fresh","progress":{},"availability":"available","broadcastStatus":"confirmed","channels":[],"events":[],"canWatch":false,
         "competitors":[{"id":"359","name":"Arsenal","logo":null},{"id":"364","name":"Liverpool","logo":null}]}
        """#)
        let schedules = [
            try schedule(1, rule: 7, start: ms - 3 * 3_600_000),                     // ended
            try schedule(2, rule: 8, start: ms + day),                                 // another rule's
            try schedule(3, rule: 7, start: ms + 3 * day),
            try schedule(4, rule: 7, start: ms + 2 * day, game: game.id),
            try schedule(5, rule: 7, start: ms + day / 2, status: "cancelled"),
            try schedule(6, rule: 7, start: ms + day / 4)                              // being cancelled here
        ]
        let next = try XCTUnwrap(SettingsSportHome.nextRecording(rule: rule, schedules: schedules, hidden: { $0.id == 6 }, games: [game],
                                                                 label: { $0 }, now: now, calendar: calendar))
        XCTAssertEqual(next.scheduleID, 4)
        XCTAssertEqual(next.title, "Arsenal v Liverpool")
        let when = SportHomeRules.when(ms + 2 * day, calendar: calendar)
        XCTAssertEqual(next.line, "Premier League · \(when.day) \(when.time)")
        XCTAssertEqual(next.mark, .willRecord, "Q1: the rose ring, not a red dot")

        let plain = try XCTUnwrap(SettingsSportHome.nextRecording(rule: rule, schedules: [try schedule(3, rule: 7, start: ms + 3 * day)],
                                                                  hidden: { _ in false }, games: [], label: { $0 }, now: now, calendar: calendar))
        XCTAssertEqual(plain.title, "Booked 3", "no game on the Sport page: the booking's own title")
        XCTAssertFalse(plain.line.contains("·"), "and no competition")

        var off = rule
        off.enabled = false
        XCTAssertNil(SettingsSportHome.nextRecording(rule: off, schedules: schedules, hidden: { _ in false }, games: [], label: { $0 }, now: now))
        XCTAssertNil(SettingsSportHome.nextRecording(rule: nil, schedules: schedules, hidden: { _ in false }, games: [], label: { $0 }, now: now))
        XCTAssertNil(SettingsSportHome.nextRecording(rule: rule, schedules: [schedules[0], schedules[1]], hidden: { _ in false }, games: [],
                                                     label: { $0 }, now: now), "nothing booked: the section is left out")
    }

    // MARK: Wording and the menu

    func testATeamRulesCoverageIsTheSportsOwnCompetitions() throws {
        XCTAssertEqual(RecordingRule.coverage(sport: "Football"), "Your Football competitions")
        XCTAssertEqual(RecordingRule.coverage(sport: nil), "Your competitions")
        let rule = try decode(RecordingRule.self, #"{"id":7,"kind":"team","match":"Arsenal","sport":"Rugby league"}"#)
        XCTAssertEqual(rule.coverage, "Your Rugby league competitions")
        XCTAssertNotEqual(rule.coverage, "All competitions")
        // #440 (fails before 1.20.0: "Your australian football competitions"): the sport keeps its own capitals.
        XCTAssertEqual(RecordingRule.coverage(sport: "Australian Football"), "Your Australian Football competitions")
        XCTAssertEqual(SettingsSportHome.unfollowed("Arsenal"), "Unfollowed Arsenal")
        XCTAssertEqual(SettingsSportHome.stoppedRecording("Arsenal"), "Stopped recording Arsenal games")
    }
}

/// The models behind the page: the flag, the PUT, and Add favourite's search.
@MainActor
final class SettingsSportHomeModelTests: XCTestCase {
    private func info(teamIds: Bool) throws -> ServerInfo {
        try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{"library":true,"sportFollows":true,"recordingRules":true\#(teamIds ? #","sportTeamIds":true"# : "")}}"#.utf8))
    }

    private func makeModel(_ http: LocalHTTPServer, teamIds: Bool) throws -> SportFollowSettingsModel {
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: teamIds), accountID: 1)
        return SportFollowSettingsModel(client: client, defaults: UserDefaults(suiteName: "SettingsSportHomeModelTests.\(UUID().uuidString)")!)
    }

    private func server(puts: Locked<[Data]>) throws -> LocalHTTPServer {
        let stored = Locked(#"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"],"teamIds":[{"name":"Arsenal","espnId":"359","league":"Premier League"}]}]}"#)
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/sports/catalog"):
                return .json(#"{"sports":[{"sport":"Football","leagues":["Premier League","A-League"]}]}"#)
            case ("GET", "/api/sports/follows"):
                return .json(stored.value)
            case ("PUT", "/api/sports/follows"):
                puts.value.append(request.body)
                return .json(stored.value)
            case ("GET", "/api/sports/names"):
                return .json(#"{"league":"Premier League","kind":"team","names":["Arsenal","Chelsea"]}"#)
            case ("GET", "/api/sports/suggestions"):
                return .json(#"{"suggestions":[]}"#)
            default:
                return .notFound
            }
        }
    }

    private func teamIds(_ body: Data) -> [String]? {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let ids = (json?["sports"] as? [[String: Any]])?.first?["teamIds"] as? [[String: Any]]
        return ids?.compactMap { $0["espnId"] as? String }
    }

    func testANameSavedKeepsTheStoredIdsWithTheFlagAndSendsNoneWithout() async throws {
        for flag in [true, false] {
            let puts = Locked<[Data]>([])
            let http = try server(puts: puts)
            defer { http.stop() }
            let model = try makeModel(http, teamIds: flag)
            await model.load()
            XCTAssertEqual(model.hasTeamIds, flag)
            XCTAssertEqual(model.teamID("Football", "Arsenal")?.espnId, flag ? "359" : nil, "a rule carries the id only with the flag")
            await model.save({ SportFollowLogic.addName($0, "Football", "Chelsea").state })
            let body = try XCTUnwrap(puts.value.last)
            XCTAssertEqual(teamIds(body), flag ? ["359"] : nil, flag ? "Arsenal keeps its id when Chelsea is added" : "an older server gets no teamIds")
        }
    }

    func testSearchWaitsForTheTypingToRestAndDropsAnOlderAnswer() async throws {
        let asked = Locked<[String]>([])
        let search = SportNameSearchModel { query in
            asked.value.append(query)
            // "syd" answers slowly, and not even a cancel hurries it: a stale answer must be dropped by the model.
            if query == "syd" {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done.resume() }
                }
            }
            return [SportNameSearch.Result(name: query, espnId: nil, league: "A-League", sport: "Football")]
        }
        search.debounce = .milliseconds(80)
        search.query("s")
        XCTAssertTrue(search.results.isEmpty)
        XCTAssertFalse(search.searching, "one character asks nothing")
        search.query("sy")
        search.query("syd")
        await search.settled()
        XCTAssertEqual(asked.value, ["syd"], "only the query the typing rested on is asked")
        XCTAssertEqual(search.results.map(\.name), ["syd"])

        search.query("sydn")
        await search.settled()
        search.query("syd")
        try await Task.sleep(for: .milliseconds(150)) // asked; its answer is on its way
        search.query("sydne")
        await search.settled()
        XCTAssertEqual(search.results.map(\.name), ["sydne"])
        try await Task.sleep(for: .milliseconds(400)) // the older answer arrives now
        XCTAssertEqual(search.results.map(\.name), ["sydne"], "an older answer arriving late is dropped")
        XCTAssertEqual(search.answered, "sydne")
        XCTAssertEqual(asked.value, ["syd", "sydn", "syd", "sydne"])

        search.query("x")
        XCTAssertTrue(search.results.isEmpty, "a shorter query clears the list")
        XCTAssertEqual(search.answered, "")
    }

    /// Codex R1 (M5): once the query changes, the rows of the last one go at once (they would act on names the field no
    /// longer asks for), and stay gone while the new question is held.
    func testANewQueryClearsTheOldRowsUntilItsOwnAnswer() async throws {
        let release = Locked(false)
        let search = SportNameSearchModel { query in
            if query == "sydn" {
                while !release.value { try await Task.sleep(for: .milliseconds(10)) }
            }
            return [SportNameSearch.Result(name: query, espnId: nil, league: "A-League", sport: "Football")]
        }
        search.debounce = .milliseconds(20)
        search.query("syd")
        await search.settled()
        XCTAssertEqual(search.results.map(\.name), ["syd"])
        search.query("syd ")
        XCTAssertEqual(search.results.map(\.name), ["syd"], "the same trimmed query keeps its rows")
        search.query("sydn")
        XCTAssertTrue(search.results.isEmpty, "the old rows are gone as soon as the query changes")
        XCTAssertTrue(search.searching)
        try await Task.sleep(for: .milliseconds(150)) // "sydn" is asked and held
        XCTAssertTrue(search.results.isEmpty, "still none while the new answer is held")
        release.value = true
        await search.settled()
        XCTAssertEqual(search.results.map(\.name), ["sydn"])
    }

    #if DEBUG
    func testTheFixtureFavouriteSwitchFollowsAndUnfollowsAtOnce() async throws {
        let client = APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", info: try info(teamIds: true), accountID: 1)
        let model = SportFollowSettingsModel(client: client, defaults: UserDefaults(suiteName: "SettingsSportHomeModelTests.\(UUID().uuidString)")!)
        model.setFixture(SportFollowFixtures.follows, catalog: SportFollowFixtures.catalog, teamIds: true)
        let villa = try XCTUnwrap(SportFollowFixtures.searchResults.first { $0.name == "Aston Villa" })
        XCTAssertFalse(model.isFavourite(villa))
        let on = await model.setFavourite(villa, on: true)
        XCTAssertTrue(on)
        XCTAssertTrue(model.isFavourite(villa))
        XCTAssertEqual(model.entry("Football")?.ids(of: "Aston Villa").map(\.espnId), ["362"])
        let off = await model.unfavourite(villa)
        XCTAssertEqual(off, .init(sport: "Football", name: "Aston Villa", ids: [SportTeamID(name: "Aston Villa", espnId: "362", league: "Premier League")]))
        XCTAssertFalse(model.isFavourite(villa))
        let again = await model.unfavourite(villa)
        XCTAssertNil(again, "M4: no Undo for an off that changed nothing")

        // the card of Arsenal's ESPN team (a card drawn without the id is stale once the name has one: Codex R2 M3)
        let arsenal = try XCTUnwrap(model.entry("Football")?.ids(of: "Arsenal").first)
        let unfollowed = await model.unfollowNow("Football", "Arsenal", team: arsenal)
        let removed = try XCTUnwrap(unfollowed)
        XCTAssertEqual(removed.ids.map(\.espnId), ["359"])
        XCTAssertFalse(model.entry("Football")?.teams.contains("Arsenal") ?? true, "Q4: at once, no question")
        await model.restore(removed)
        XCTAssertEqual(model.entry("Football")?.ids(of: "Arsenal").map(\.espnId), ["359"], "Undo puts it back with its id")

        let stoppedSport = await model.setCompetition("Cricket", "Cricket", on: false, me: "mark")
        guard case .some(.stopSport(let stopped)) = stoppedSport else { return XCTFail("the last competition stops the sport") }
        XCTAssertNil(model.entry("Cricket"))
        await model.restoreSport(stopped)
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"])
    }

    /// A rules owner for the fixture model: its store holds the rules (the fixture changes them in place); a removal with
    /// Undo takes the rule out at once.
    private final class Owner: RecordingRuleOwner {
        let recordingStore = RecordingsStore()
        var removed: [Int] = []
        func reloadRules() async {}
        func changeRule(_ choose: () -> RuleChange?) async throws -> Bool { false }
        func settlePendingRemoval(_ key: String) {}
        func removeRuleWithUndo(_ rule: RecordingRule, message: String, presenter: AppPresenter) -> Bool {
            removed.append(rule.id)
            recordingStore.rules.removeAll { $0.id == rule.id }
            return true
        }
    }

    private func fixtureModel(rules: [RecordingRule], owner: Owner) throws -> SportFollowSettingsModel {
        let client = APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", info: try info(teamIds: true), accountID: 1)
        let model = SportFollowSettingsModel(client: client, defaults: UserDefaults(suiteName: "SettingsSportHomeModelTests.\(UUID().uuidString)")!)
        model.ruleOwner = owner
        model.setFixture(SportFollowFixtures.follows, catalog: SportFollowFixtures.catalog, rules: rules, teamIds: true)
        return model
    }

    /// Codex R1 (H1): two quick offs on a two-competition sport end with the sport stopped (one Undo), never a silent
    /// no-op. Codex fix check: its team rules are left alone (the server books nothing for them meanwhile).
    func testTwoQuickOffsStopTheSportWithOneUndoAndLeaveItsRules() async throws {
        let owner = Owner()
        let rules = [RecordingRule(id: 7, kind: "team", match: "Arsenal", enabled: true, sport: "Football", createdByName: "mark"),
                     RecordingRule(id: 8, kind: "team", match: "Spurs", enabled: true, sport: "Football", createdByName: "sam")]
        let model = try fixtureModel(rules: rules, owner: owner)
        let before = try XCTUnwrap(model.entry("Football"))
        XCTAssertEqual(before.leagues, ["Premier League", "Champions League"])
        async let first = model.setCompetition("Football", "Premier League", on: false, me: "mark")
        async let second = model.setCompetition("Football", "Champions League", on: false, me: "mark")
        let changes = [await first, await second]
        XCTAssertNil(model.entry("Football"), "the second off found the last competition: the sport stopped")
        let stops = changes.compactMap { change -> SettingsSportHome.RemovedSport? in
            if case .some(.stopSport(let removed)) = change { return removed }
            return nil
        }
        XCTAssertEqual(stops.count, 1, "one Undo")
        XCTAssertTrue(changes.contains(.some(.remove)))
        let stopped = try XCTUnwrap(stops.first)
        XCTAssertEqual(stopped.entry.leagues.count, 1, "the entry as the save found it")
        XCTAssertEqual(stopped.index, 0)
        XCTAssertEqual(owner.recordingStore.rules.map(\.isOn), [true, true], "no rule is switched by the app")

        let back = await model.restoreSport(stopped)
        XCTAssertTrue(back)
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"], "back in its place")
    }

    /// #436 (Board D2): a tile's press follows a sport with its first competition, or stops a followed one at once (no
    /// question; its team rules left alone), and Undo puts it back in its place.
    func testATilesPressFollowsOrStopsAtOnceAndUndoPutsItBack() async throws {
        let owner = Owner()
        let rules = [RecordingRule(id: 7, kind: "team", match: "Australia", enabled: true, sport: "Cricket", createdByName: "mark")]
        let model = try fixtureModel(rules: rules, owner: owner)
        let followed = await model.followSportNow("Rugby league")
        XCTAssertTrue(followed)
        XCTAssertEqual(model.entry("Rugby league")?.leagues, ["NRL"], "its first competition on")
        let stopped = await model.stopFollowingNow("Cricket")
        let removed = try XCTUnwrap(stopped)
        XCTAssertNil(model.entry("Cricket"))
        XCTAssertEqual(removed.index, 1)
        XCTAssertEqual(owner.recordingStore.rules.map(\.isOn), [true], "no rule is switched by the app")
        let again = await model.stopFollowingNow("Cricket")
        XCTAssertNil(again, "already stopped: no second Undo")
        let back = await model.restoreSport(removed)
        XCTAssertTrue(back)
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket", "Rugby league"], "back in its place")
    }

    /// Fails before the 1.19.0 Codex R1 fix (medium): a tile pressed on a sport whose stop's Undo was still open followed
    /// it afresh with only its first competition, and the Undo then found the sport followed and did nothing, so its
    /// competitions, favourites and ids were lost. While that Undo is open the press restores the stopped entry.
    func testATilePressWhileItsStopsUndoIsOpenRestoresTheEntry() {
        let catalog = SportFollowFixtures.catalog
        let entry = SportFollowFixtures.follows.sports[0]
        let stopped = SettingsSportHome.RemovedSport(entry: entry, index: 0)
        let state = SportFollowLogic.removeSport(SportFollowFixtures.follows, "Football")
        let pressed = SettingsSportHome.followingSport(state, "Football", stopped: stopped, catalog: catalog)
        XCTAssertEqual(pressed, SportFollowFixtures.follows, "the entry as it was, at its place")
        XCTAssertEqual(SettingsSportHome.restoringSport(pressed, stopped), pressed, "the Undo afterwards changes nothing")
        let fresh = SettingsSportHome.followingSport(state, "Football", stopped: nil, catalog: catalog)
        XCTAssertEqual(fresh.entry("Football")?.leagues, ["Premier League"], "no open Undo: the first competition, as before")
        XCTAssertEqual(SettingsSportHome.followingSport(state, "Rugby league", stopped: stopped, catalog: catalog).entry("Rugby league")?.leagues,
                       ["NRL"], "another sport's Undo is not this tile's")
    }

    /// The model: stop Football (Undo open), press its tile, and Football is back with both competitions, Arsenal and
    /// Liverpool and Arsenal's id; the Undo then does nothing. Once the toast has ended, a press follows afresh.
    func testTheModelsTilePressRestoresTheStoppedSportWhileItsUndoIsOpen() async throws {
        let owner = Owner()
        let model = try fixtureModel(rules: [], owner: owner)
        let original = try XCTUnwrap(model.entry("Football"))
        let stopped = await model.stopFollowingNow("Football")
        let removed = try XCTUnwrap(stopped)
        model.keepStopped(removed)
        let followed = await model.followSportNow("Football")
        XCTAssertTrue(followed)
        XCTAssertEqual(model.entry("Football"), original, "competitions, favourites and ids back")
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"], "at its place")
        XCTAssertTrue(model.stoppedSports.isEmpty, "restored: the snapshot goes")
        let undone = await model.restoreSport(removed)
        XCTAssertTrue(undone)
        XCTAssertEqual(model.entry("Football"), original, "Undo afterwards: nothing harmful")

        let again = await model.stopFollowingNow("Football")
        model.keepStopped(try XCTUnwrap(again))
        model.forgetStopped(try XCTUnwrap(again))
        _ = await model.followSportNow("Football")
        XCTAssertEqual(model.entry("Football")?.leagues, ["Premier League"], "the toast ended: a fresh follow, as before")
    }

    private let sydneyA = SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League")
    private let sydneyB = SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")

    private func sydneyModel(rules: [RecordingRule], owner: Owner, ids: Bool = true) throws -> SportFollowSettingsModel {
        let model = try fixtureModel(rules: rules, owner: owner)
        model.setFixture(SportFollows(sports: [.init(sport: "Football", leagues: ["A-League", "League Cup"], teams: ["Sydney FC"],
                                                     teamIds: ids ? [sydneyA, sydneyB] : [])]),
                         catalog: SportFollowFixtures.catalog, rules: rules, teamIds: true)
        return model
    }

    /// Codex fix check: a name rule covering two cards of one name is one setting: both rings show it, Record off on
    /// either turns it off (both rings go); Record on afterwards gives that card a rule of its own.
    func testASharedNameRuleIsOneSettingForEveryCardOfTheName() async throws {
        let owner = Owner()
        let model = try sydneyModel(rules: [RecordingRule(id: 7, kind: "team", match: "Sydney FC", enabled: true, sport: "Football",
                                                          createdByName: "mark")], owner: owner)
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: sydneyA))
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: sydneyB))
        XCTAssertFalse(model.recordingOffIsLocked("Football", "Sydney FC", team: sydneyB, me: "mark"))
        XCTAssertTrue(model.stopRecordingWithUndo("Football", "Sydney FC", team: sydneyB, presenter: AppPresenter()),
                      "the shared rule is turned off, with Undo")
        XCTAssertEqual(owner.removed, [7])
        XCTAssertFalse(model.recordsAll("Football", "Sydney FC", team: sydneyA), "every card of the name goes off")
        XCTAssertFalse(model.recordsAll("Football", "Sydney FC", team: sydneyB))
        await model.startRecording("Football", "Sydney FC", team: sydneyA)
        XCTAssertEqual(owner.recordingStore.rules.map(\.espnId), ["8200"], "a rule of its own")
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: sydneyA))
        XCTAssertFalse(model.recordsAll("Football", "Sydney FC", team: sydneyB))
    }

    /// Codex fix check: one club followed in two competitions has one recording control (one rule per sport and id on the
    /// server). #428 (1.19.0): and it is one card (it was two).
    func testOneClubInTwoCompetitionsSharesOneRecordingControl() async throws {
        let owner = Owner()
        let league = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
        let cup = SportTeamID(name: "Arsenal", espnId: "359", league: "Champions League")
        let model = try fixtureModel(rules: [], owner: owner)
        model.setFixture(SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League", "Champions League"],
                                                     teams: ["Arsenal"], teamIds: [league, cup])]),
                         catalog: SportFollowFixtures.catalog, rules: [], teamIds: true)
        XCTAssertEqual(model.favourites(logos: []).map(\.teamIDs), [[league, cup]], "one card with both competitions")
        await model.startRecording("Football", "Arsenal", team: cup)
        XCTAssertEqual(owner.recordingStore.rules.count, 1)
        XCTAssertTrue(model.recordsAll("Football", "Arsenal", team: league), "the other card shows the same rule")
        await model.startRecording("Football", "Arsenal", team: league)
        XCTAssertEqual(owner.recordingStore.rules.count, 1, "never a second rule for the same id")
        XCTAssertTrue(model.stopRecordingWithUndo("Football", "Arsenal", team: league, presenter: AppPresenter()))
        XCTAssertFalse(model.recordsAll("Football", "Arsenal", team: league))
        XCTAssertFalse(model.recordsAll("Football", "Arsenal", team: cup), "both cards are off")
    }

    /// Fails before the 1.19.0 Codex R2 fix (medium): one club followed under two stored names is one card (round 1), but
    /// its recording state came from the first name only, so an enabled name rule saved under the other name (which the
    /// server still books) showed as Record all games off, and the switch offered a new rule instead of managing it. The
    /// card's rule is now resolved over the club's stored names: its ring is on and Record off removes that rule.
    func testANameRuleUnderAMergedCardsOtherNameIsTheCardsRule() throws {
        let owner = Owner()
        let league = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")
        let cup = SportTeamID(name: "Arsenal FC", espnId: "359", league: "Champions League")
        let rules = [RecordingRule(id: 9, kind: "team", match: "Arsenal FC", enabled: true, sport: "Football", createdByName: "mark")]
        let model = try fixtureModel(rules: rules, owner: owner)
        model.setFixture(SportFollows(sports: [.init(sport: "Football", leagues: ["Premier League", "Champions League"],
                                                     teams: ["Arsenal", "Arsenal FC"], teamIds: [league, cup])]),
                         catalog: SportFollowFixtures.catalog, rules: rules, teamIds: true)
        let cards = model.favourites(logos: [])
        XCTAssertEqual(cards.map(\.name), ["Arsenal"], "one card for the club")
        let card = try XCTUnwrap(cards.first)
        XCTAssertTrue(card.records, "the rule under the other name records it: the ring is on")
        XCTAssertEqual(model.teamRule("Football", "Arsenal", team: card.teamID)?.id, 9)
        XCTAssertNil(model.sharingCards("Football", "Arsenal", team: card.teamID), "the card's own rule, not a shared one")
        XCTAssertTrue(model.stopRecordingWithUndo("Football", "Arsenal", team: card.teamID, presenter: AppPresenter()))
        XCTAssertEqual(owner.removed, [9], "Record off manages that rule")
        XCTAssertFalse(model.recordsAll("Football", "Arsenal", team: card.teamID))
        // A name that is also another club keeps its name rule to itself (the two Sydney FCs).
        let sydney = SettingsSportHome.storedAliases(of: sydneyA, entry: .init(sport: "Football", leagues: ["A-League"],
                                                                             teams: ["Sydney", "Sydney FC"],
                                                                             teamIds: [SportTeamID(name: "Sydney", espnId: "8200", league: "A-League"),
                                                                                       sydneyA, sydneyB]),
                                                     name: "Sydney")
        XCTAssertEqual(sydney, [], "Sydney FC is two clubs: not an alias of one")
    }

    /// Fails before the 1.19.0 Codex R2 fix check (medium): the aliases were told apart by `personKey` (accents folded),
    /// but rules are matched by `same` (accents kept), so "Atletico Madrid" stored beside "Atlético Madrid" was dropped
    /// and a name rule under it, which the server books, showed as Record all games off on the merged card.
    func testAMergedCardKeepsASpellingThatDiffersOnlyByAnAccent() throws {
        let owner = Owner()
        let accented = SportTeamID(name: "Atlético Madrid", espnId: "1068", league: "Champions League")
        let plain = SportTeamID(name: "Atletico Madrid", espnId: "1068", league: "Champions League")
        let rules = [RecordingRule(id: 11, kind: "team", match: "Atletico Madrid", enabled: true, sport: "Football", createdByName: "mark")]
        let model = try fixtureModel(rules: rules, owner: owner)
        model.setFixture(SportFollows(sports: [.init(sport: "Football", leagues: ["Champions League"],
                                                     teams: ["Atlético Madrid", "Atletico Madrid"], teamIds: [accented, plain])]),
                         catalog: SportFollowFixtures.catalog, rules: rules, teamIds: true)
        let card = try XCTUnwrap(model.favourites(logos: []).first)
        XCTAssertEqual(card.name, "Atlético Madrid")
        XCTAssertTrue(card.records, "the rule under the other spelling is on")
        XCTAssertEqual(model.teamRule("Football", "Atlético Madrid", team: card.teamID)?.id, 11)
    }

    /// Codex fix check: Record off does nothing (no Undo) while another rule would still record the card.
    func testRecordOffIsNotOfferedWhileAnotherRuleStillRecordsTheCard() throws {
        let owner = Owner()
        let model = try sydneyModel(rules: [RecordingRule(id: 7, kind: "team", match: "Sydney FC", enabled: true, sport: "Football", espnId: "8200"),
                                            RecordingRule(id: 8, kind: "team", match: "Sydney FC", enabled: true, sport: "Football")],
                                    owner: owner)
        XCTAssertFalse(model.stopRecordingWithUndo("Football", "Sydney FC", team: sydneyA, presenter: AppPresenter()))
        XCTAssertEqual(owner.removed, [])
        XCTAssertEqual(model.message, SettingsSportHome.stillRecording("Sydney FC"))
    }

    func testAnotherAccountsSharedNameRuleIsLeftToThem() throws {
        let owner = Owner()
        let model = try sydneyModel(rules: [RecordingRule(id: 7, kind: "team", match: "Sydney FC", enabled: true, sport: "Football",
                                                          createdByName: "sam")], owner: owner)
        XCTAssertTrue(model.recordingOffIsLocked("Football", "Sydney FC", team: sydneyA, me: "mark"))
        XCTAssertFalse(model.recordingOffIsLocked("Football", "Sydney FC", team: sydneyA, me: "sam"))
    }

    /// Codex R2 (M3): a card drawn with no id does nothing once its name has ids (another device chose them).
    func testANoIdCardDoesNothingOnceItsNameHasIds() async throws {
        let owner = Owner()
        let model = try sydneyModel(rules: [], owner: owner)
        let before = model.follows
        let removed = await model.unfollowNow("Football", "Sydney FC", team: nil)
        XCTAssertNil(removed)
        XCTAssertEqual(model.follows, before, "neither Sydney FC was unfollowed")
        XCTAssertEqual(model.message, SportFollowSettingsModel.teamChanged)
        await model.startRecording("Football", "Sydney FC", team: nil)
        XCTAssertTrue(owner.recordingStore.rules.isEmpty, "nor a rule made for both")
        let still = try sydneyModel(rules: [], owner: owner, ids: false)
        let gone = await still.unfollowNow("Football", "Sydney FC", team: nil)
        XCTAssertNotNil(gone, "still no ids: it acts")
    }

    /// Codex R1 (H2): the card's rule is its own team's, for the ring, Record on and off.
    func testRecordAllGamesActsOnTheCardsOwnTeam() async throws {
        let owner = Owner()
        let a = SportTeamID(name: "Sydney FC", espnId: "8200", league: "A-League")
        let b = SportTeamID(name: "Sydney FC", espnId: "8201", league: "League Cup")
        let model = try fixtureModel(rules: [RecordingRule(id: 7, kind: "team", match: "Sydney FC", enabled: true, sport: "Football",
                                                           createdByName: "mark", espnId: "8201")], owner: owner)
        XCTAssertFalse(model.recordsAll("Football", "Sydney FC", team: a), "the other Sydney FC's rule is not this card's")
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: b))
        await model.startRecording("Football", "Sydney FC", team: a)
        XCTAssertEqual(owner.recordingStore.rules.map(\.espnId), ["8201", "8200"], "a rule of its own, with its id")
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: a))
    }
    /// Server 1100: NBA 5 and WNBA 5 rules in one answer: each card's Record on and off touch its own rule only.
    func testNBAAndWNBAFivesRecordOnAndOffTouchOnlyTheirOwnRule() async throws {
        let owner = Owner()
        let cavaliers = SportTeamID(name: "Cleveland Cavaliers", espnId: "5", league: "NBA")
        let fever = SportTeamID(name: "Indiana Fever", espnId: "5", league: "WNBA")
        let rules = [RecordingRule(id: 7, kind: "team", match: "Cleveland Cavaliers", enabled: true, sport: "Basketball",
                                   createdByName: "mark", espnId: "5", espnLeague: "NBA"),
                     RecordingRule(id: 8, kind: "team", match: "Indiana Fever", enabled: false, sport: "Basketball",
                                   createdByName: "mark", espnId: "5", espnLeague: "WNBA")]
        let model = try fixtureModel(rules: rules, owner: owner)
        model.setFixture(SportFollows(sports: [.init(sport: "Basketball", leagues: ["NBA", "WNBA"],
                                                     teams: ["Cleveland Cavaliers", "Indiana Fever"], teamIds: [cavaliers, fever])]),
                         catalog: SportCatalog(sports: [.init(sport: "Basketball", leagues: [.init(league: "NBA"), .init(league: "WNBA")])]),
                         rules: rules, teamIds: true)
        XCTAssertTrue(model.recordsAll("Basketball", "Cleveland Cavaliers", team: cavaliers))
        XCTAssertFalse(model.recordsAll("Basketball", "Indiana Fever", team: fever), "the NBA rule is not the Fever's")
        await model.startRecording("Basketball", "Indiana Fever", team: fever)
        XCTAssertEqual(owner.recordingStore.rules.map(\.id), [7, 8], "its own rule switched on, no new one")
        XCTAssertEqual(owner.recordingStore.rules.map(\.isOn), [true, true])
        XCTAssertTrue(model.stopRecordingWithUndo("Basketball", "Cleveland Cavaliers", team: cavaliers, presenter: AppPresenter()))
        XCTAssertEqual(owner.removed, [7], "the Cavaliers' rule only")
        XCTAssertFalse(model.recordsAll("Basketball", "Cleveland Cavaliers", team: cavaliers))
        XCTAssertTrue(model.recordsAll("Basketball", "Indiana Fever", team: fever))
    }

    /// Server 1099: another account's dormant rule is no rule for the card; Record on takes it over, on.
    func testAnotherAccountsDormantRuleShowsOffAndRecordOnTakesItOver() async throws {
        let owner = Owner()
        let model = try sydneyModel(rules: [RecordingRule(id: 7, kind: "team", match: "Sydney FC", enabled: true, sport: "Football",
                                                          createdByName: "sam", espnId: "8200", dormant: true)], owner: owner)
        XCTAssertFalse(model.recordsAll("Football", "Sydney FC", team: sydneyA), "no ring")
        await model.startRecording("Football", "Sydney FC", team: sydneyA)
        XCTAssertEqual(owner.recordingStore.rules.map(\.id), [7], "taken over, not a second rule")
        XCTAssertEqual(owner.recordingStore.rules.first?.dormant, false)
        XCTAssertEqual(owner.recordingStore.rules.first?.createdByName, "tester")
        XCTAssertTrue(model.recordsAll("Football", "Sydney FC", team: sydneyA))
    }
    #endif
}

/// Codex fix check (server: a team rule whose maker follows none of its sport's competitions books nothing, Q2): a sport's
/// last competition off is the plain follows PUT, and its Undo the PUT that restores it: no rule keys, no rule request.
@MainActor
final class SettingsSportStopTests: XCTestCase {
    private final class Server: @unchecked Sendable {
        let follows = Locked(#"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"]},{"sport":"Cricket","leagues":["Cricket"],"teams":[]}]}"#)
        let puts = Locked<[[String: Any]]>([])
        let log = Locked<[String]>([])
        /// Whether the Arsenal team rule is on.
        let ruleOn = Locked(true)
        let rulesStatus = Locked(200)
        /// While true, the suggestions read (one of the refreshes after a PUT) waits.
        let suggestionsHeld = Locked(false)
        /// The follows PUT's status: not 200 refuses the change (nothing stored).
        let putStatus = Locked(200)
        /// While true, the follows PUT is stored but its answer is lost (the connection closes with none).
        let putAnswerLost = Locked(false)
    }

    private func http(_ server: Server) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            server.log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("GET", "/api/sports/catalog"):
                return .json(#"{"sports":[{"sport":"Football","leagues":["Premier League","A-League"]},{"sport":"Cricket","leagues":["Cricket"]}]}"#)
            case ("GET", "/api/sports/follows"):
                return .json(server.follows.value)
            case ("PUT", "/api/sports/follows"):
                guard server.putStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: server.putStatus.value) }
                let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
                server.puts.value.append(body)
                var stored = (try? JSONSerialization.jsonObject(with: Data(server.follows.value.utf8))) as? [String: Any] ?? [:]
                if let sports = body["sports"] { stored["sports"] = sports }
                // Server 1022 (C-U "Follows order"): the order alone reorders what the server holds.
                if let order = body["order"] as? [String], let sports = stored["sports"] as? [[String: Any]] {
                    let rank = { (entry: [String: Any]) in order.firstIndex(of: entry["sport"] as? String ?? "") ?? order.count }
                    stored["sports"] = sports.sorted { rank($0) < rank($1) }
                }
                let data = (try? JSONSerialization.data(withJSONObject: stored)) ?? Data()
                server.follows.value = String(decoding: data, as: UTF8.self)
                var saved = LocalHTTPServer.Response.json(server.follows.value)
                saved.drop = server.putAnswerLost.value
                return saved
            case ("GET", "/api/sports/suggestions"):
                var answer = LocalHTTPServer.Response.json(#"{"suggestions":[]}"#)
                answer.held = server.suggestionsHeld
                return answer
            case ("GET", "/api/recordings/rules"):
                guard server.rulesStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: server.rulesStatus.value) }
                return .json(#"[{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":\#(server.ruleOn.value),"createdByName":"mark"}]"#)
            case ("GET", let path) where path.hasPrefix("/api/recordings"):
                return .json("[]")
            default:
                return .notFound
            }
        }
    }

    private lazy var defaults = UserDefaults(suiteName: "pigtv.settingsSportStop.\(UUID().uuidString)")!

    private func info(teamIds: Bool) throws -> ServerInfo {
        try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{"library":true,"sportFollows":true,"recordingRules":true\#(teamIds ? #","sportTeamIds":true"# : "")}}"#.utf8))
    }

    private func stopAndUndo(teamIds: Bool, ruleOn: Bool = true) async throws -> Server {
        let server = Server()
        server.ruleOn.value = ruleOn
        let http = try http(server)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: teamIds), accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        _ = await model.load()
        await browse.reloadRules()
        XCTAssertEqual(model.recordsAll("Football", "Arsenal"), ruleOn)
        server.log.value = []
        let change = await model.setCompetition("Football", "Premier League", on: false, me: "mark")
        guard case .some(.stopSport(let removed)) = change else {
            XCTFail("the sport did not stop: \(model.message)")
            return server
        }
        XCTAssertNil(model.entry("Football"))
        let back = await model.restoreSport(removed)
        XCTAssertTrue(back)
        XCTAssertNotNil(model.entry("Football"))
        return server
    }

    func testStoppingASportAndItsUndoAreThePlainFollowsPutWithNoRuleStep() async throws {
        // With the flag (the server books nothing for a dormant rule); without it, only while no team rule records.
        for (flag, ruleOn) in [(true, true), (false, false)] {
            let server = try await stopAndUndo(teamIds: flag, ruleOn: ruleOn)
            XCTAssertEqual(server.puts.value.count, 2, "the stop and its Undo: one PUT each")
            for body in server.puts.value {
                XCTAssertNil(body["stopTeamRules"], "no rule keys (flag \(flag))")
                XCTAssertNil(body["resumeRules"])
                XCTAssertNotNil(body["sports"])
            }
            let sent = server.puts.value.map { ($0["sports"] as? [[String: Any]])?.compactMap { $0["sport"] as? String } ?? [] }
            XCTAssertEqual(sent, [["Cricket"], ["Football", "Cricket"]], "the sport goes, then comes back in its place")
            XCTAssertFalse(server.log.value.contains { $0.hasPrefix("PUT /api/recordings") || $0.hasPrefix("POST /api/recordings")
                || $0.hasPrefix("DELETE /api/recordings") }, "no rule is changed by the app: \(server.log.value)")
        }
    }

    private func loadedModel(_ http: LocalHTTPServer) async throws -> SportFollowSettingsModel {
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: true), accountID: 1)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        _ = await model.load()
        XCTAssertEqual(model.entry("Football")?.teams, ["Arsenal"])
        return model
    }

    /// Fails before the 1.19.0 Codex R2 fix (high): the stop's PUT showed the tile Off and then waited for the names and
    /// suggestions, and only after those did the page keep the Undo snapshot. A press as soon as the tile was Off found
    /// none and followed Football afresh (its first competition, no Arsenal); the stop's Undo was then dismissed, so
    /// Arsenal was gone. The snapshot is kept as the server confirms the stop, before the tile shows Off.
    func testAPressAsSoonAsTheTileIsOffRestoresTheStoppedSport() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await loadedModel(http)
        server.suggestionsHeld.value = true
        let stop = Task { await model.stopFollowingNow("Football") }
        var waited = 0
        while model.entry("Football") != nil, waited < 500 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        XCTAssertNil(model.entry("Football"), "the tile is Off")
        XCTAssertNotNil(model.stoppedSports["Football"], "the snapshot is kept before the refreshes after the PUT")
        let press = Task { await model.followSportNow("Football") }
        try await Task.sleep(for: .milliseconds(100))
        server.suggestionsHeld.value = false
        let removed = await stop.value
        let followed = await press.value
        XCTAssertNotNil(removed)
        XCTAssertTrue(followed)
        XCTAssertEqual(model.entry("Football")?.teams, ["Arsenal"], "the stopped entry is back, not a fresh follow")
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"], "at its place")
        XCTAssertTrue(model.stoppedSports.isEmpty, "restored: the snapshot goes")
    }

    /// Fails before the 1.19.0 Codex R2 fix check (high): a stop the server kept but whose answer was lost is confirmed
    /// by the read that follows, yet that path showed the tile Off without keeping the snapshot, so the toast (offered
    /// only while the snapshot is kept) never came and the next press followed Football afresh, losing Arsenal. The
    /// recovery read keeps it as the answer would have.
    func testAStopConfirmedByTheRecoveryReadKeepsItsUndo() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await loadedModel(http)
        server.putAnswerLost.value = true
        let stopped = await model.stopFollowingNow("Football")
        let removed = try XCTUnwrap(stopped, "the read again found the sport stopped")
        XCTAssertNil(model.entry("Football"))
        XCTAssertEqual(model.stoppedSports["Football"], removed, "kept: the Undo toast is offered")
        server.putAnswerLost.value = false
        let followed = await model.followSportNow("Football")
        XCTAssertTrue(followed)
        XCTAssertEqual(model.entry("Football")?.teams, ["Arsenal"], "the press brings the stopped entry back")
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"], "at its place")
    }

    /// #438 (1.20.0, D1): a tile's move dropped on the Apple TV or the iPad is one `PUT sports/follows` with the order
    /// alone, the save the Sport home's order comes from (the server's `sportOrder` is the follows' order, rule 48), and
    /// the tiles then lead in that order; Back sends nothing.
    func testADroppedMoveIsOneOrderSaveAndBackSendsNothing() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await loadedModel(http)
        server.puts.value = []
        let order = model.follows?.sports.map(\.sport) ?? []
        XCTAssertEqual(order, ["Football", "Cricket"])

        var back = SportTileReorder(order: order)
        XCTAssertTrue(back.begin("Cricket"))
        XCTAssertTrue(back.move(.left))
        XCTAssertEqual(back.cancel(), order, "Back: the order before the lift")
        XCTAssertTrue(server.puts.value.isEmpty, "Back: nothing sent")

        var reorder = SportTileReorder(order: order)
        XCTAssertTrue(reorder.begin("Cricket"))
        XCTAssertEqual(reorder.press(), .release, "the hold's own release is not the drop")
        XCTAssertTrue(reorder.move(.left))
        guard case .drop(let save?) = reorder.press() else { return XCTFail("the drop has no order to save") }
        await model.setSportOrder(save)
        XCTAssertEqual(server.puts.value.count, 1, "one save")
        XCTAssertEqual(server.puts.value.first?["order"] as? [String], ["Cricket", "Football"])
        XCTAssertNil(server.puts.value.first?["sports"], "the order alone, never the whole list")
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Cricket", "Football"], "the server's answer, shown")
        XCTAssertEqual(model.entry("Football")?.teams, ["Arsenal"], "each sport keeps its names")
        XCTAssertEqual(SettingsSportHome.followedOrder(SettingsSportHome.tiles(catalog: model.catalog, follows: model.follows)),
                       ["Cricket", "Football"], "the tiles lead in the saved order")
    }

    /// Fails before #439 (1.20.0): a stop whose PUT answer was lost but which the recovery read confirmed kept its Undo
    /// (1.19.0) yet left the save's "Not saved" line beside the "Stopped following Football · Undo" toast. The confirmed
    /// stop clears it; a stop the server refused keeps it.
    func testAStopConfirmedByTheRecoveryReadClearsNotSaved() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await loadedModel(http)
        server.putAnswerLost.value = true
        let stopped = await model.stopFollowingNow("Football")
        XCTAssertNotNil(stopped, "the read again found the sport stopped")
        XCTAssertNil(model.entry("Football"))
        XCTAssertEqual(model.message, "", "no stale Not saved beside the Undo toast")

        server.putAnswerLost.value = false
        server.putStatus.value = 500
        let refused = await model.stopFollowingNow("Cricket")
        XCTAssertNil(refused, "the server refused the stop")
        XCTAssertNotNil(model.entry("Cricket"))
        XCTAssertTrue(model.message.hasPrefix("Not saved"), "a stop that was not saved still says so: \(model.message)")
    }

    func testOnlyANotSavedLineGoesOnceAStopIsConfirmed() {
        XCTAssertEqual(SettingsSportHome.messageAfterConfirmedStop("Not saved: the change was cancelled."), "")
        XCTAssertEqual(SettingsSportHome.messageAfterConfirmedStop(""), "")
        XCTAssertEqual(SettingsSportHome.messageAfterConfirmedStop("Scores are hidden."), "Scores are hidden.")
    }

    /// Fails before the 1.19.0 Codex R2 fix (medium): the presenter ends the toast as Undo is pressed, and an Undo that
    /// was not saved (the sport still stopped on the server) left its snapshot with no toast timer to clear it, so a
    /// later ordinary press revived Football's old competitions and Arsenal (and their rules). The Undo now uses the
    /// snapshot up: the later press is a fresh follow.
    func testARefusedUndoLeavesNothingForALaterTilePress() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await loadedModel(http)
        let stopped = await model.stopFollowingNow("Football")
        let removed = try XCTUnwrap(stopped)
        XCTAssertEqual(model.stoppedSports["Football"], removed, "kept while the Undo is open")
        server.putStatus.value = 500
        let back = await model.restoreSport(removed)
        XCTAssertFalse(back, "the Undo was not saved")
        XCTAssertNil(model.entry("Football"), "still stopped on the server")
        XCTAssertTrue(model.stoppedSports.isEmpty, "the Undo used the snapshot up")
        server.putStatus.value = 200
        let followed = await model.followSportNow("Football")
        XCTAssertTrue(followed)
        XCTAssertEqual(model.entry("Football")?.leagues, ["Premier League"], "a fresh follow: the first competition")
        XCTAssertEqual(model.entry("Football")?.teams, [], "no favourite revived")
    }

    /// Fails before the iPhone review's fix (high): Undo of a tile's follow stopped the sport whatever it had become, so one
    /// followed on another device, or given a team since, lost everything it held.
    func testUndoOfAFollowOnlyStopsWhatThatPressAdded() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let both = server.follows.value
        server.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Cricket","leagues":["Cricket"],"teams":[]}]}"#
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: true), accountID: 1)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        _ = await model.load()
        XCTAssertNil(model.entry("Football"))
        server.follows.value = both // another device follows it, with Arsenal
        let late = await model.followSportAdding("Football")
        XCTAssertTrue(late.followed)
        XCTAssertNil(late.added, "no Undo")
        XCTAssertEqual(model.entry("Football")?.teams, ["Arsenal"], "as the other device left it")

        let removed = await model.stopFollowingNow("Football")
        model.forgetStopped(try XCTUnwrap(removed))
        let fresh = await model.followSportAdding("Football")
        let added = try XCTUnwrap(fresh.added)
        var changed = added
        changed.teams = ["Arsenal"]
        let kept = await model.stopFollowingNow("Football", only: changed)
        XCTAssertNil(kept, "changed since: left alone")
        XCTAssertNotNil(model.entry("Football"))
        let undone = await model.stopFollowingNow("Football", only: added)
        XCTAssertNotNil(undone)
        XCTAssertNil(model.entry("Football"))
        model.forgetStopped(try XCTUnwrap(undone))

        // Fails before the review's second round: with its answer lost, whatever the next read found was taken as added here.
        server.putAnswerLost.value = true
        let unsure = await model.followSportAdding("Football")
        XCTAssertTrue(unsure.followed, "the read again found it")
        XCTAssertNil(unsure.added, "perhaps another device's: no Undo")
    }

    /// Codex fix check (#408): an older server (no `sportTeamIds`) books every competition for a team rule whose maker
    /// follows none of its sport's: there the sport is not stopped while one records, and the page says why.
    func testAnOlderServerKeepsASportWhileItsTeamsRecord() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: false), accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        _ = await model.load()
        await browse.reloadRules()
        server.log.value = []
        let change = await model.setCompetition("Football", "Premier League", on: false, me: "mark")
        XCTAssertNil(change)
        XCTAssertNotNil(model.entry("Football"), "still followed")
        XCTAssertEqual(model.message, "Update the PigTV server to stop following Football while its teams record.")
        XCTAssertTrue(server.puts.value.isEmpty, "nothing sent")
    }

    /// Codex fix check: the rules are read fresh and unfiltered before the stop: a rule behind an open Undo (hidden from
    /// the page) still keeps the sport, whoever made it.
    func testAnOlderServerCountsARuleBehindAnOpenUndo() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: false), accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        _ = await model.load()
        await browse.reloadRules()
        let rule = try XCTUnwrap(browse.recordingStore.rules.first)
        browse.recordingStore.pendingRemovals.insert(RecordingsHome.key(rule))
        XCTAssertFalse(model.recordsAll("Football", "Arsenal"), "hidden from the page")
        let change = await model.setCompetition("Football", "Premier League", on: false, me: "someone else")
        XCTAssertNil(change)
        XCTAssertNotNil(model.entry("Football"), "still followed")
        XCTAssertEqual(model.message, SettingsSportHome.updateToStop("Football"))
        XCTAssertTrue(server.puts.value.isEmpty, "nothing sent")
    }

    /// Codex fix check: a rule switched on elsewhere since the page read the rules (only the fresh read has it) keeps the
    /// sport too.
    func testAnOlderServerCountsARuleOnlyTheFreshReadHas() async throws {
        let server = Server()
        server.ruleOn.value = false
        let http = try http(server)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: false), accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        _ = await model.load()
        await browse.reloadRules()
        XCTAssertFalse(model.recordsAll("Football", "Arsenal"))
        server.ruleOn.value = true
        let change = await model.setCompetition("Football", "Premier League", on: false, me: "mark")
        XCTAssertNil(change)
        XCTAssertNotNil(model.entry("Football"), "still followed")
        XCTAssertEqual(model.message, SettingsSportHome.updateToStop("Football"))
        XCTAssertTrue(server.puts.value.isEmpty, "nothing sent")
    }

    /// Independent review (low): there, rules that cannot be read keep the sport too, and say so (not the update line).
    func testAnOlderServerSaysItCouldNotCheckWhenTheRulesCannotBeRead() async throws {
        let server = Server()
        server.rulesStatus.value = 500
        let http = try http(server)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: try info(teamIds: false), accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        _ = await model.load()
        await browse.reloadRules()
        XCTAssertFalse(model.rulesKnown)
        let change = await model.setCompetition("Football", "Premier League", on: false, me: "mark")
        XCTAssertNil(change)
        XCTAssertNotNil(model.entry("Football"), "still followed")
        XCTAssertEqual(model.message, "Couldn't check your recordings. Try again.")
        XCTAssertTrue(server.puts.value.isEmpty, "nothing sent")
    }
}

/// Codex fix check (#408): Record on never says it records while the rule it made (or took over) is off: a server before
/// 1098 answers an id rule that took over a switched-off name rule as off; the app switches it on first.
@MainActor
final class SettingsSportRecordOnTests: XCTestCase {
    private final class Server: @unchecked Sendable {
        let rule = Locked(#"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":false,"createdByName":"mark","espnId":null}"#)
        let putStatus = Locked(200)
        let rulesStatus = Locked(200)
        let rulesDelay = Locked<TimeInterval>(0)
        /// Set: what the POST answers instead (the rule is stored as it).
        let postAnswer = Locked<String?>(nil)
        let log = Locked<[String]>([])
    }

    private func http(_ server: Server) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            server.log.value.append("\(request.method) \(request.path)")
            switch (request.method, request.path) {
            case ("GET", "/api/sports/catalog"):
                return .json(#"{"sports":[{"sport":"Football","leagues":["Premier League"]}]}"#)
            case ("GET", "/api/sports/follows"):
                return .json(#"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"],"teamIds":[{"name":"Arsenal","espnId":"359","league":"Premier League"}]}]}"#)
            case ("GET", "/api/sports/suggestions"):
                return .json(#"{"suggestions":[]}"#)
            case ("GET", "/api/recordings/rules"):
                guard server.rulesStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: server.rulesStatus.value) }
                var held = LocalHTTPServer.Response.json("[" + server.rule.value + "]")
                held.delay = server.rulesDelay.value
                return held
            case ("POST", "/api/recordings/rules"):
                if let answer = server.postAnswer.value {
                    server.rule.value = answer
                    return .json(answer)
                }
                // An older server: the name rule is taken over for the id, and stays off.
                server.rule.value = #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":false,"createdByName":"mark","espnId":"359"}"#
                return .json(server.rule.value)
            case ("PUT", "/api/recordings/rules/7"):
                guard server.putStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: server.putStatus.value) }
                server.rule.value = #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":true,"createdByName":"mark","espnId":"359"}"#
                return .json(server.rule.value)
            case ("GET", let path) where path.hasPrefix("/api/recordings"):
                return .json("[]")
            default:
                return .notFound
            }
        }
    }

    private lazy var defaults = UserDefaults(suiteName: "pigtv.settingsSportRecordOn.\(UUID().uuidString)")!

    private func makeModel(_ http: LocalHTTPServer) async throws -> SportFollowSettingsModel {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{"sportFollows":true,"recordingRules":true,"sportTeamIds":true}}"#.utf8))
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.removalLog = PendingRemovalLog(defaults: defaults)
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = browse
        owner = browse
        _ = await model.load()
        await browse.reloadRules()
        return model
    }

    private var owner: BrowseModel?
    private let arsenal = SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")

    func testATakenOverRuleThatAnswersOffIsSwitchedOnBeforeTheAppSaysItRecords() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await makeModel(http)
        XCTAssertFalse(model.recordsAll("Football", "Arsenal", team: arsenal))
        await model.startRecording("Football", "Arsenal", team: arsenal)
        XCTAssertTrue(server.log.value.contains("POST /api/recordings/rules"))
        XCTAssertTrue(server.log.value.contains("PUT /api/recordings/rules/7"), "the rule answered off is switched on: \(server.log.value)")
        XCTAssertTrue(model.recordsAll("Football", "Arsenal", team: arsenal))
        XCTAssertEqual(model.message, "Recording every Arsenal game.")
    }

    /// Codex fix check: the POST's answer (id, enabled) decides, so a disabled answer is switched on by its id and the
    /// PUT's answer confirmed even when the list read after it fails.
    func testADisabledAnswerIsSwitchedOnByItsIdWhenTheListCannotBeRead() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await makeModel(http)
        server.rulesStatus.value = 500
        await model.startRecording("Football", "Arsenal", team: arsenal)
        XCTAssertTrue(server.log.value.contains("POST /api/recordings/rules"))
        XCTAssertTrue(server.log.value.contains("PUT /api/recordings/rules/7"), "switched on by the answered id: \(server.log.value)")
        XCTAssertEqual(model.message, "Recording every Arsenal game.")
    }

    /// Codex fix check: a rule answered dormant books nothing: not "Recording", even while the list cannot be read.
    func testADormantAnswerIsNotSavedWhileTheListCannotBeRead() async throws {
        let server = Server()
        server.postAnswer.value = #"{"id":7,"kind":"team","match":"Arsenal","sport":"Football","enabled":true,"dormant":true,"createdByName":"mark","espnId":"359"}"#
        let http = try http(server)
        defer { http.stop() }
        let model = try await makeModel(http)
        server.rulesStatus.value = 500
        await model.startRecording("Football", "Arsenal", team: arsenal)
        XCTAssertTrue(server.log.value.contains("POST /api/recordings/rules"))
        XCTAssertEqual(model.message, "Not saved: follow a Football competition to record Arsenal.")
    }

    /// Codex fix check: the PUT switching on an add answered off goes in the same change, before the list is read again
    /// (here that read is held).
    func testTheEnablingPutGoesBeforeTheListIsReadAgain() async throws {
        let server = Server()
        let http = try http(server)
        defer { http.stop() }
        let model = try await makeModel(http)
        server.rulesDelay.value = 0.5
        await model.startRecording("Football", "Arsenal", team: arsenal)
        let log = server.log.value
        let post = try XCTUnwrap(log.firstIndex(of: "POST /api/recordings/rules"))
        let put = try XCTUnwrap(log.firstIndex(of: "PUT /api/recordings/rules/7"))
        let read = log.indices.first { $0 > post && log[$0] == "GET /api/recordings/rules" }
        XCTAssertLessThan(put, read ?? Int.max, "the PUT before the list read: \(log)")
        XCTAssertEqual(model.message, "Recording every Arsenal game.")
    }

    func testARuleThatStaysOffIsNotSavedRatherThanRecording() async throws {
        let server = Server()
        server.putStatus.value = 500
        let http = try http(server)
        defer { http.stop() }
        let model = try await makeModel(http)
        await model.startRecording("Football", "Arsenal", team: arsenal)
        XCTAssertFalse(model.recordsAll("Football", "Arsenal", team: arsenal))
        XCTAssertTrue(model.message.hasPrefix("Not saved"), model.message)
        XCTAssertNotEqual(model.message, "Recording every Arsenal game.")
    }
}
