import XCTest
@testable import PigTV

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

    func testTheFlagDecodes() throws {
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
        XCTAssertEqual(SettingsSportHome.rowLabel(entry, number: 2), "2, Cricket")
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

    // MARK: Mock 10: Choose competitions

    func testChooseCompetitionsListsTheCatalogueWithTheFollowedOnesOn() {
        let follows = SportFollows(sports: [.init(sport: "Football", leagues: ["Champions League", "Premier League"])])
        let rows = SettingsSportHome.competitionRows("Football", catalog: catalog, follows: follows)
        XCTAssertEqual(rows.map(\.league), ["Premier League", "A-League", "League Cup", "Champions League"], "the catalogue's order")
        XCTAssertEqual(rows.map(\.on), [true, false, false, true])
        XCTAssertEqual(SettingsSportHome.competitionRows("Football", catalog: catalog, follows: follows, search: "league").map(\.league),
                       ["Premier League", "A-League", "League Cup", "Champions League"])
        XCTAssertEqual(SettingsSportHome.competitionRows("Football", catalog: catalog, follows: follows, search: "cup").map(\.league), ["League Cup"])
        XCTAssertEqual(SettingsSportHome.competitionRows("Cricket", catalog: catalog, follows: follows, search: "intern").map(\.league), ["Cricket"],
                       "the label is searched too")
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

    /// Codex R1 (H3): with no competition of the sport followed the server books all of them for its team rules.
    func testStoppingASportTurnsOffThisAccountsTeamRulesForIt() {
        let rules = [
            RecordingRule(id: 1, kind: "team", match: "Arsenal", enabled: true, sport: "Football", createdByName: "mark"),
            RecordingRule(id: 2, kind: "team", match: "Liverpool", sport: "Football"),
            RecordingRule(id: 3, kind: "team", match: "Chelsea", enabled: false, sport: "Football", createdByName: "mark"),
            RecordingRule(id: 4, kind: "team", match: "Spurs", enabled: true, sport: "Football", createdByName: "sam"),
            RecordingRule(id: 5, kind: "team", match: "Australia", enabled: true, sport: "Cricket", createdByName: "mark"),
            RecordingRule(id: 6, kind: "series", match: "Football Tonight", enabled: true, createdByName: "mark")
        ]
        XCTAssertEqual(SettingsSportHome.rulesWidened(by: "Football", rules: rules, me: "mark").map(\.id), [1, 2],
                       "on, the sport's team rules, this account's (or unsaid); never another account's")
        XCTAssertEqual(SettingsSportHome.rulesWidened(by: "Football", rules: rules, me: nil).map(\.id), [2])
        XCTAssertEqual(SettingsSportHome.stoppedFollowing("Football"), "Stopped following Football")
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
        XCTAssertEqual(RecordingRule.coverage(sport: "Football"), "Your football competitions")
        XCTAssertEqual(RecordingRule.coverage(sport: nil), "Your competitions")
        let rule = try decode(RecordingRule.self, #"{"id":7,"kind":"team","match":"Arsenal","sport":"Rugby league"}"#)
        XCTAssertEqual(rule.coverage, "Your rugby league competitions")
        XCTAssertNotEqual(rule.coverage, "All competitions")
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

    private func model(_ http: LocalHTTPServer, teamIds: Bool) throws -> SportFollowSettingsModel {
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
            let model = try model(http, teamIds: flag)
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

        let unfollowed = await model.unfollowNow("Football", "Arsenal")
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

    /// A rules owner for the fixture model: its store holds the rules (the fixture changes them in place).
    private final class Owner: RecordingRuleOwner {
        let recordingStore = RecordingsStore()
        func reloadRules() async {}
        func changeRule(_ choose: () -> RuleChange?) async throws -> Bool { false }
        func settlePendingRemoval(_ key: String) {}
    }

    private func fixtureModel(rules: [RecordingRule], owner: Owner) throws -> SportFollowSettingsModel {
        let client = APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", info: try info(teamIds: true), accountID: 1)
        let model = SportFollowSettingsModel(client: client, defaults: UserDefaults(suiteName: "SettingsSportHomeModelTests.\(UUID().uuidString)")!)
        model.ruleOwner = owner
        model.setFixture(SportFollowFixtures.follows, catalog: SportFollowFixtures.catalog, rules: rules, teamIds: true)
        return model
    }

    /// Codex R1 (H1, H3): two quick offs on a two-competition sport end with the sport stopped (one Undo), never a silent
    /// no-op; its team rules go off with it, and Undo brings back both.
    func testTwoQuickOffsStopTheSportAndItsRulesWithOneUndo() async throws {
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
        XCTAssertEqual(stopped.rules, [7], "this account's rule goes off; another account's is left")
        XCTAssertEqual(owner.recordingStore.rules.map(\.isOn), [false, true])
        XCTAssertFalse(model.recordsAll("Football", "Arsenal"))

        await model.restoreSport(stopped)
        XCTAssertEqual(model.follows?.sports.map(\.sport), ["Football", "Cricket"], "back in its place")
        XCTAssertEqual(owner.recordingStore.rules.map(\.isOn), [true, true], "and its rule back on")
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
    #endif
}
