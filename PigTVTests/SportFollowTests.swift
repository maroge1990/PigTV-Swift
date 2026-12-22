import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// #200 (C-U, D-41): Settings › Sport's rules, ported from the web's SportFollowModel.
final class SportFollowLogicTests: XCTestCase {
    private typealias L = SportFollowLogic

    private let catalog = SportCatalog(sports: [
        .init(sport: "Football", leagues: [.init(league: "Premier League", heading: "Domestic leagues"),
                                           .init(league: "League Cup", heading: "Cups")]),
        .init(sport: "Rugby league", leagues: [.init(league: "NRL")])
    ])
    private let state = SportFollows(spoilerFree: false, sports: [
        .init(sport: "Football", leagues: ["Premier League", "Champions League"], teams: ["Arsenal", "Real Madrid"]),
        .init(sport: "Cricket", leagues: ["Cricket"], teams: [])
    ])

    func testAddingASportTakesItsFirstLeague() {
        let one = L.addSport(state, "Rugby league", catalog: catalog)
        XCTAssertEqual(one.sports.last, .init(sport: "Rugby league", leagues: ["NRL"]), "a one-league sport is added with that league")
        let many = L.addSport(SportFollows(), "Football", catalog: catalog)
        XCTAssertEqual(many.sports, [.init(sport: "Football", leagues: ["Premier League"])], "a sport needs one league: its first")
        XCTAssertEqual(L.addSport(state, "Football", catalog: catalog), state, "a sport followed already is not added twice")
        XCTAssertEqual(L.addSport(state, "Curling", catalog: catalog), state, "nor one outside the catalogue")
    }

    func testAddingALeagueOnce() {
        let next = L.addLeague(state, "Football", "League Cup")
        XCTAssertEqual(next.entry("Football")?.leagues, ["Premier League", "Champions League", "League Cup"])
        XCTAssertEqual(L.addLeague(next, "Football", "League Cup"), next)
    }

    func testRemovingALeague() {
        let last = L.removeLeague(state, "Cricket", "Cricket")
        XCTAssertEqual(last.error, "A sport needs at least one league: remove the sport instead.")
        XCTAssertEqual(last.state, state, "the last league is refused")
        let names: [String: [String]] = ["Premier League": ["Arsenal", "Chelsea"], "Champions League": ["arsenal", "Real Madrid"]]
        let removed = L.removeLeague(state, "Football", "Champions League") { names[$0] }
        XCTAssertEqual(removed.state.entry("Football")?.leagues, ["Premier League"])
        XCTAssertEqual(removed.orphans, ["Real Madrid"], "a name only that league offers goes with it; Arsenal plays on (any case)")
        let unknown = L.removeLeague(state, "Football", "Champions League") { $0 == "Champions League" ? ["Real Madrid"] : nil }
        XCTAssertEqual(unknown.orphans, [], "a league whose names are not known yet is never taken to lack a team")
        XCTAssertNil(unknown.error)
    }

    func testRemovingNamesAndSports() {
        XCTAssertEqual(L.removeNames(state, "Football", ["ARSENAL"]).entry("Football")?.teams, ["Real Madrid"])
        XCTAssertEqual(L.removeSport(state, "Football").sports.map(\.sport), ["Cricket"])
    }

    /// A league dragged on its sport's page (Mark, 14 Nov 2026: drag like the sports, no Move up / Move down): the leagues
    /// take the order the page showed after the drop; one added meanwhile keeps its place after them.
    func testADragOrdersALeaguesSportAndKeepsOneAddedMeanwhile() {
        let shown = L.moved(["Premier League", "Champions League"], from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(L.orderLeagues(state, "Football", shown).entry("Football")?.leagues, ["Champions League", "Premier League"])
        let meanwhile = L.addLeague(state, "Football", "League Cup")
        XCTAssertEqual(L.orderLeagues(meanwhile, "Football", shown).entry("Football")?.leagues,
                       ["Champions League", "Premier League", "League Cup"])
        XCTAssertEqual(L.orderLeagues(state, "Football", shown).entry("Cricket"), state.entry("Cricket"), "other sports untouched")
        XCTAssertEqual(L.orderLeagues(state, "Tennis", shown), state, "a sport not followed: unchanged")
    }

    func testAddingANameKeepsTheLimits() {
        XCTAssertEqual(L.addName(state, "Football", "  Chelsea   FC ").state.entry("Football")?.teams, ["Arsenal", "Real Madrid", "Chelsea FC"])
        XCTAssertEqual(L.addName(state, "Football", "arsenal").error, "arsenal is followed already.")
        var full = state
        full.sports[0].teams = (1...20).map { "Team \($0)" }
        XCTAssertEqual(L.addName(full, "Football", "Chelsea").error, "At most 20 in one sport.")
        XCTAssertEqual(L.addName(state, "Football", String(repeating: "x", count: 81)).error, "A followed name is too long")
        XCTAssertNil(L.addName(state, "Football", String(repeating: "x", count: 80)).error)
    }

    func testANameMustBeOfferedOnceTheLeaguesNamesAreKnown() {
        XCTAssertEqual(L.choose("chelsea", sport: "Football", offered: ["Arsenal", "Chelsea"]).name, "Chelsea", "the list's own spelling")
        XCTAssertEqual(L.choose("Leeds", sport: "Football", offered: ["Arsenal"]).error, "Leeds is not in the leagues you follow in Football.")
        XCTAssertEqual(L.choose(" ", sport: "Football", offered: ["Arsenal"]).error, "That is not in the leagues you follow in Football.")
        XCTAssertEqual(L.choose("Leeds  United", sport: "Football", offered: []).name, "Leeds United", "before any names are known, as typed")
    }

    func testOfferedNamesAndTheSearch() {
        let names: [String: [String]] = ["Premier League": ["Chelsea", "Arsenal"], "Champions League": ["arsenal", "Barcelona"]]
        let offered = L.offered(state.sports[0]) { names[$0] }
        XCTAssertEqual(offered, ["Arsenal", "Barcelona", "Chelsea"], "each once (any case), in name order")
        XCTAssertEqual(L.matches("", offered: offered, following: ["ARSENAL"]), ["Barcelona", "Chelsea"], "followed names are not offered")
        XCTAssertEqual(L.matches("bar", offered: offered, following: []), ["Barcelona"])
        XCTAssertEqual(L.matches("", offered: (1...50).map { "Team \($0)" }, following: []).count, 30)
    }

    func testTheRuleOnAName() {
        let rules = [RecordingRule(id: 1, kind: "sport", match: "Arsenal"),
                     RecordingRule(id: 2, kind: "team", match: "Arsenal", sport: "Cricket"),
                     RecordingRule(id: 3, kind: "team", match: "arsenal", enabled: false, sport: "Football")]
        XCTAssertEqual(L.ruleFor(rules, sport: "Football", name: "Arsenal")?.id, 3, "kind team, the sport, the name in any case")
        XCTAssertNil(L.ruleFor(rules, sport: "Football", name: "Chelsea"))
    }

    func testTheMessagesAndQuestions() {
        XCTAssertEqual(L.after("Unfollowed Arsenal.", .init()), "Unfollowed Arsenal.")
        XCTAssertEqual(L.after("Unfollowed Arsenal.", .init(failed: ["Arsenal"])),
                       "Unfollowed Arsenal. But every Arsenal game is still being recorded: stop it in Recordings › Recording rules.")
        XCTAssertEqual(L.after("Stopped following Football.", .init(unknown: true)),
                       "Stopped following Football. The recording rules could not be read, so any \"Record every game\" on it is still on: check Recordings › Recording rules.")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let s = SportSuggestions.Suggestion(sport: "Football", team: "Arsenal", league: "League Cup", label: "League Cup", start: 1_793_750_400_000)
        XCTAssertEqual(L.suggestionText(s, calendar: utc), "League Cup has Arsenal games too (the first Wed 4 Nov).")
        XCTAssertEqual(L.stopFollowingQuestion(state.sports[0]).title, "Stop following Football and Arsenal, Real Madrid?")
        XCTAssertEqual(L.stopFollowingQuestion(state.sports[1]).title, "Stop following Cricket?")
        XCTAssertEqual(L.removeLeagueQuestion(orphans: ["Real Madrid"], sport: "Football", label: "Champions League").message,
                       "Real Madrid plays in no other league you follow in Football, so it will be unfollowed too.")
        XCTAssertEqual(L.removeLeagueQuestion(orphans: ["A", "B"], sport: "Football", label: "X").message,
                       "A, B play in no other league you follow in Football, so they will be unfollowed too.")
        let keep = L.keepRecordingQuestion("Arsenal")
        XCTAssertEqual(keep.title, "Keep recording every Arsenal game?")
        XCTAssertTrue(keep.dismissAnswer, "Menu keeps the rule")
        XCTAssertEqual(L.stopRecordingQuestion("Arsenal").title, "Stop recording every Arsenal game?")
        XCTAssertFalse(L.stopRecordingQuestion("Arsenal").dismissAnswer)
    }

    func testHeadingsAndPeople() {
        XCTAssertEqual(L.namesHeading("Football", people: false), "Teams")
        XCTAssertEqual(L.namesHeading("Tennis", people: true), "Players")
        XCTAssertEqual(L.namesHeading("Golf", people: true), "Players")
        XCTAssertEqual(L.namesHeading("Combat", people: true), "Fighters")
        XCTAssertEqual(L.namesHeading("Motorsport", people: true), "Drivers")
        XCTAssertEqual(L.followTitle("Motorsport", people: true), "Follow a driver…")
        XCTAssertEqual(L.followTitle("Football", people: false), "Follow a team…")
        let tennis = SportFollows.Entry(sport: "Tennis", leagues: ["ATP Tour"])
        XCTAssertTrue(L.followsPeople(tennis, kinds: [:]), "before the names answer, the server's fixed list")
        XCTAssertFalse(L.followsPeople(tennis, kinds: ["ATP Tour": "team"]), "the names answer says")
        XCTAssertEqual(L.summary(state.sports[0], catalog: SportCatalog(sports: [.init(sport: "Football", leagues: [.init(league: "Premier League", label: "EPL")])])),
                       "EPL, Champions League · Arsenal, Real Madrid")
    }
}

/// #200: the settings model against a fake account on a local server.
@MainActor
final class SportFollowSettingsModelTests: XCTestCase {
    /// One account's follows: PUT replaces them (or is refused), GET answers them; rules as C-M.
    private final class Account: @unchecked Sendable {
        let follows = Locked(#"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"]}]}"#)
        let followsStatus = Locked(200)
        let putStatus = Locked(200)
        /// The answer to the first PUT waits this long.
        let firstPutHeld = Locked(false)
        let puts = Locked<[Data]>([])
        let rules = Locked(#"[{"id":3,"kind":"team","match":"Arsenal","sport":"Football","enabled":true,"createdByName":"tester"}]"#)
        let rulesStatus = Locked(200)
        /// Set: what the rule POST answers instead.
        let postAnswer = Locked<String?>(nil)
        let deleteStatus = Locked(200)
        /// A PUT is kept but answers 500, and the follows can no longer be read (its answer was lost).
        let commitThenFail = Locked(false)
        /// With `commitThenFail`: the follows can still be read.
        let stillReadable = Locked(false)
        /// The catalogue's answer waits this long.
        let catalogDelay = Locked<TimeInterval>(0)
    }

    private static let catalogJSON = #"{"sports":[{"sport":"Football","leagues":[{"league":"Premier League","label":"Premier League","heading":null},{"league":"League Cup","label":"League Cup","heading":"Cups"},{"league":"Europa League","label":"Europa League","heading":"Europe"}]}]}"#

    /// The server's PUT (C-U): a whole list replaces what is stored; `{ order }` (server 1022) reorders the stored sports.
    nonisolated private static func applied(_ body: Data, to stored: String) -> String {
        guard let patch = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              var state = try? JSONSerialization.jsonObject(with: Data(stored.utf8)) as? [String: Any]
        else { return String(decoding: body, as: UTF8.self) }
        // 1.6.1 (A2): `{ spoilerFree }` or `{ sports }` changes only that field, as the server's setFollows does
        guard let order = patch["order"] as? [String], let sports = state["sports"] as? [[String: Any]] else {
            for key in ["spoilerFree", "sports"] { if let value = patch[key] { state[key] = value } }
            guard let data = try? JSONSerialization.data(withJSONObject: state) else { return stored }
            return String(decoding: data, as: UTF8.self)
        }
        let named = order.compactMap { name in sports.first { $0["sport"] as? String == name } }
        state["sports"] = named + sports.filter { s in !order.contains(s["sport"] as? String ?? "") }
        guard let data = try? JSONSerialization.data(withJSONObject: state) else { return stored }
        return String(decoding: data, as: UTF8.self)
    }

    private func server(_ account: Account) throws -> LocalHTTPServer {
        let catalog = Self.catalogJSON
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/sports/catalog"):
                var r = LocalHTTPServer.Response.json(catalog)
                r.delay = account.catalogDelay.value
                return r
            case ("GET", "/api/sports/follows"):
                return account.followsStatus.value == 200 ? .json(account.follows.value) : .json(#"{"error":"x"}"#, status: account.followsStatus.value)
            case ("PUT", "/api/sports/follows"):
                account.puts.value.append(request.body)
                if account.commitThenFail.value {
                    account.follows.value = String(decoding: request.body, as: UTF8.self)
                    if !account.stillReadable.value { account.followsStatus.value = 500 }
                    var r = LocalHTTPServer.Response.json(#"{"error":"lost"}"#, status: 500)
                    r.held = account.firstPutHeld
                    return r
                }
                guard account.putStatus.value == 200 else { return .json(#"{"error":"bad"}"#, status: account.putStatus.value) }
                account.follows.value = Self.applied(request.body, to: account.follows.value)
                var r = LocalHTTPServer.Response.json(account.follows.value)
                if account.puts.value.count == 1 { r.held = account.firstPutHeld }
                return r
            case ("GET", "/api/sports/names"):
                return .json(#"{"league":"Premier League","kind":"team","names":["Arsenal","Chelsea"]}"#)
            case ("GET", "/api/sports/suggestions"):
                return .json(#"{"suggestions":[]}"#)
            case ("GET", "/api/recordings/rules"):
                return account.rulesStatus.value == 200 ? .json(account.rules.value) : .json(#"{"error":"x"}"#, status: 500)
            case ("DELETE", "/api/recordings/rules/3"):
                guard account.deleteStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: account.deleteStatus.value) }
                return .json(#"{"success":true,"cancelled":0}"#)
            case ("POST", "/api/recordings/rules") where account.postAnswer.value != nil:
                return .json(account.postAnswer.value ?? "")
            case ("POST", "/api/recordings/rules"), ("PUT", "/api/recordings/rules/3"):
                return .json(#"{"id":3,"kind":"team","match":"Arsenal","sport":"Football","enabled":true}"#)
            default:
                return .notFound
            }
        }
    }

    /// #278: the rules' owner each model is given (it holds the owner weakly, as `BrowseModel.sportFollows` does).
    private var owners: [BrowseModel] = []

    private func model(_ http: LocalHTTPServer, defaults: UserDefaults? = nil, teamIds: Bool = false) throws -> SportFollowSettingsModel {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFollows":true,"recordingRules":true\#(teamIds ? #","sportTeamIds":true"# : "")}}"#.utf8))
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1)
        let model = SportFollowSettingsModel(client: client,
                                             defaults: defaults ?? UserDefaults(suiteName: "SportFollowSettingsModelTests.\(UUID().uuidString)")!)
        let owner = BrowseModel(client: client, accountID: 1)
        owners.append(owner)
        model.ruleOwner = owner
        return model
    }

    private func leagues(_ body: Data) -> [String] {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        return ((json?["sports"] as? [[String: Any]])?.first?["leagues"] as? [String]) ?? []
    }

    /// Until the server has the first change (its answer is still on the way): on a busy Mac a fixed wait let the second
    /// change go first (#444).
    private func firstPutSent(_ account: Account) async throws {
        let end = Date().addingTimeInterval(10)
        while account.puts.value.isEmpty && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(account.puts.value.count, 1, "the first change was sent")
    }

    /// The first change is answered only once the second is waiting behind it.
    private func releaseFirstPut(_ account: Account, whenQueuedIn model: SportFollowSettingsModel) async throws {
        let end = Date().addingTimeInterval(10)
        while model.pending < 2 && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.pending, 2, "the second change waits for the first")
        XCTAssertEqual(account.puts.value.count, 1, "and is not sent before it is answered")
        account.firstPutHeld.value = false
    }

    func testTwoQuickChangesAreSentInOrderAndTheSecondBuildsOnTheFirst() async throws {
        let account = Account()
        account.firstPutHeld.value = true
        defer { account.firstPutHeld.value = false }
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League"])
        async let first: Void = model.addLeague("Football", "League Cup")
        try await firstPutSent(account)
        async let second: Void = model.addLeague("Football", "Europa League")
        try await releaseFirstPut(account, whenQueuedIn: model)
        await first
        await second
        XCTAssertEqual(account.puts.value.count, 2)
        XCTAssertEqual(leagues(account.puts.value[1]), ["Premier League", "League Cup", "Europa League"],
                       "the second change was built from the first one's answer, not the list both started from")
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League", "League Cup", "Europa League"])
        XCTAssertEqual(model.message, "Added Europa League.")
    }

    /// 1.3.1: Follow from Search on a team whose league is not followed: one PUT through the same queued save, with the
    /// league added after the sport's and the name after its teams.
    func testFollowingATeamFromSearchAddsItsLeagueInOneSave() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        let followed = await model.followTeam("Barcelona", sport: "Football", league: "Europa League")
        XCTAssertTrue(followed)
        XCTAssertEqual(account.puts.value.count, 1)
        XCTAssertEqual(leagues(account.puts.value[0]), ["Premier League", "Europa League"])
        XCTAssertEqual(model.follows?.entry("Football")?.teams, ["Arsenal", "Barcelona"])
        XCTAssertEqual(model.message, "Following Barcelona.")
        let again = await model.followTeam("barcelona", sport: "Football", league: "Europa League")
        XCTAssertTrue(again, "followed already: still followed")
        XCTAssertEqual(account.puts.value.count, 1, "and nothing is sent")
    }

    /// #250: "Removed <league>." stayed until the next save or a relaunch (the model lives as long as the app).
    func testWhatAChangeDidClearsAfterAWhileButNotSavedStays() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        model.doneLingers = .milliseconds(200)
        await model.load()
        await model.addLeague("Football", "League Cup")
        XCTAssertEqual(model.message, "Added League Cup.")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(model.message, "", "the line goes on its own")
        account.putStatus.value = 400
        await model.addLeague("Football", "Europa League")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(model.message.hasPrefix("Not saved: "), "a refusal stays until the next change: \(model.message)")
    }

    /// #368: Settings' Sport row builds its sub text from `follows`, which only the Sport page's `load` filled, so the row
    /// was empty until that page had been opened. Settings now reads the follows alone when it opens, and asks nothing
    /// when they are already held.
    func testTheFollowsAreReadWhenSettingsOpensWithoutTheSportPageAndOnlyOnce() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        XCTAssertNil(SettingsMenu.sportSummary(model.follows), "before anything is read the row has no sub text")
        await model.loadFollowsIfNeeded()
        XCTAssertEqual(SettingsMenu.sportSummary(model.follows), "1 sport · 1 follow", "the row has its sub text without the page")
        XCTAssertEqual(http.requests(path: "/api/sports/follows", method: "GET").count, 1)
        XCTAssertTrue(http.requests(path: "/api/sports/names", method: "GET").isEmpty, "only the follows: no names, rules or suggestions")
        await model.loadFollowsIfNeeded()
        XCTAssertEqual(http.requests(path: "/api/sports/follows", method: "GET").count, 1, "held follows are not asked for again")
    }

    /// 1.6.1 (A2): a follow change sends `{ sports }` alone and Hide scores sends `{ spoilerFree }` alone, so a Hide
    /// scores saved on another device between this one's read and its save is kept.
    func testAChangeSendsOnlyWhatItChanged() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        await model.addLeague("Football", "League Cup")
        await model.setSpoilerFree(true)
        XCTAssertEqual(account.puts.value.count, 2)
        let keys = account.puts.value.map { body in
            (((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?.keys).map { Set($0) } ?? []
        }
        XCTAssertEqual(keys, [["sports"], ["spoilerFree"]])
        XCTAssertEqual(model.follows?.spoilerFree, true)
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League", "League Cup"])
    }

    func testThePatchNamesOnlyWhatChanged() {
        let one = SportFollows(spoilerFree: false, sports: [.init(sport: "Football", leagues: ["Premier League"])])
        var hidden = one
        hidden.spoilerFree = true
        var more = one
        more.sports[0].teams = ["Arsenal"]
        var both = more
        both.spoilerFree = true
        XCTAssertEqual(SportFollowsPatch.between(one, hidden), SportFollowsPatch(spoilerFree: true, sports: nil))
        XCTAssertEqual(SportFollowsPatch.between(one, more), SportFollowsPatch(spoilerFree: nil, sports: more.sports))
        XCTAssertEqual(SportFollowsPatch.between(one, both), SportFollowsPatch(spoilerFree: true, sports: more.sports))
        XCTAssertNil(SportFollowsPatch.between(one, one), "nothing changed: nothing to send")
        let body = String(decoding: try! JSONEncoder().encode(SportFollowsPatch.between(one, hidden)!), as: UTF8.self)
        XCTAssertEqual(body, #"{"spoilerFree":true}"#, "a nil field is left out, never sent as null")
    }

    /// Codex round 1 on 1.6.1 (high): a stale device presses Follow on a team another device already followed. The read
    /// before the save already holds it, so nothing is sent: a Hide scores saved between that read and a PUT is kept.
    func testAFollowWhoseSportWentMeanwhileSaysSo() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        model.showDone("Following Arsenal.") // an earlier Follow line still showing
        account.follows.value = #"{"spoilerFree":false,"sports":[]}"#
        let followed = await model.follow("Football", "Chelsea")
        XCTAssertFalse(followed)
        XCTAssertEqual(model.message, SportFollowSettingsModel.sportGone("Football"), "never the earlier success line")
    }

    func testAFollowTheServerAlreadyHoldsSendsNothing() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal","Chelsea"]}]}"#
        let followed = await model.follow("Football", "Chelsea")
        XCTAssertTrue(followed)
        XCTAssertEqual(account.puts.value.count, 0, "no PUT for a change the server already holds")
    }

    /// 1.6.1 (A1, Codex fix check 2 on 530): the read just before a save fails: nothing is sent, "Not saved" says so,
    /// and the retry builds on what the server holds then (a change another device made meanwhile is kept).
    func testAFailedReadBeforeTheSaveSendsNothingAndTheRetryKeepsTheServersChange() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.followsStatus.value = 500
        await model.addLeague("Football", "League Cup")
        XCTAssertEqual(account.puts.value.count, 0, "no PUT without a fresh read")
        XCTAssertTrue(model.message.hasPrefix("Not saved: "), model.message)
        XCTAssertEqual(SportFollowSettingsModel.followLine(followed: false, message: model.message), model.message)
        // meanwhile another device follows the Europa League; the server can be read again
        account.follows.value = #"{"spoilerFree":true,"sports":[{"sport":"Football","leagues":["Premier League","Europa League"],"teams":["Arsenal"]}]}"#
        account.followsStatus.value = 200
        await model.addLeague("Football", "League Cup")
        XCTAssertEqual(account.puts.value.count, 1)
        XCTAssertEqual(leagues(account.puts.value[0]), ["Premier League", "Europa League", "League Cup"])
        XCTAssertEqual(model.follows?.spoilerFree, true, "the other device's Hide scores is kept")
    }

    /// 1.6.1 (A1): the Guide's search says why a Follow did not take, as the Search tab does.
    func testTheFollowLineSaysWhyAFollowFailed() {
        XCTAssertNil(SportFollowSettingsModel.followLine(followed: true, message: "Following Arsenal."))
        XCTAssertEqual(SportFollowSettingsModel.followLine(followed: false, message: "Not saved: offline."), "Not saved: offline.")
        XCTAssertEqual(SportFollowSettingsModel.followLine(followed: false, message: ""), SportFollowSettingsModel.cannotChange)
    }

    func testARefusedSaveSaysSoAndReadsTheFollowsAgain() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.putStatus.value = 400
        let reads = http.requests(path: "/api/sports/follows", method: "GET").count
        await model.addLeague("Football", "League Cup")
        XCTAssertTrue(model.message.hasPrefix("Not saved: "), model.message)
        // Build 2: read once just before the save (its list is built from that), and again after the refusal
        XCTAssertEqual(http.requests(path: "/api/sports/follows", method: "GET").count, reads + 2, "what the server has is read again")
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League"])
    }

    /// Apple 92 Codex round 1 (high): a change the server kept but whose answer was lost, with the re-read failing too,
    /// never lets a queued change replace the list from the old copy.
    func testALostAnswerThatCannotBeReadAgainStopsQueuedChanges() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        var asked = 0
        model.onSpoilerFreeChange = { asked += 1 }
        await model.load()
        account.commitThenFail.value = true
        account.firstPutHeld.value = true
        defer { account.firstPutHeld.value = false }
        async let first: Void = model.addLeague("Football", "League Cup")
        try await firstPutSent(account)
        async let second: Void = model.addLeague("Football", "Europa League")
        try await releaseFirstPut(account, whenQueuedIn: model)
        await first
        await second
        XCTAssertEqual(account.puts.value.count, 1, "the queued change was not sent from the old list")
        XCTAssertEqual(leagues(Data(account.follows.value.utf8)), ["Premier League", "League Cup"], "the kept change stands")
        XCTAssertFalse(model.canEdit)
        XCTAssertEqual(asked, 1, "the sport pages ask for Hide scores again")
        account.commitThenFail.value = false
        account.followsStatus.value = 200
        await model.load()
        XCTAssertTrue(model.canEdit, "a load that reads the server again allows changes")
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League", "League Cup"])
    }

    /// Apple 93 Codex round 2 (high): a load that overlapped such a save (its catalogue still on the way) does not reopen
    /// changes with the follows it read before the save.
    func testALoadOverlappingALostAnswerDoesNotReopenChanges() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.catalogDelay.value = 1.0
        async let reopened: Bool = model.load()
        try await Task.sleep(for: .milliseconds(300)) // its follows are read; its catalogue is not
        account.commitThenFail.value = true
        await model.addLeague("Football", "League Cup")
        _ = await reopened
        XCTAssertFalse(model.canEdit, "the overlapping load kept the save's read-only state")
        await model.addLeague("Football", "Europa League")
        XCTAssertEqual(account.puts.value.count, 1, "no change was sent from the old list")
        XCTAssertEqual(leagues(Data(account.follows.value.utf8)), ["Premier League", "League Cup"])
    }

    func testOfflineShowsTheLastCopyAndCannotBeChanged() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let store = UserDefaults(suiteName: "SportFollowSettingsModelTests.\(UUID().uuidString)")!
        let online = try model(http, defaults: store)
        await online.load()
        XCTAssertFalse(online.offline)
        account.followsStatus.value = 503
        let later = try model(http, defaults: store)
        await later.load()
        XCTAssertTrue(later.offline, "the follows could not be read")
        XCTAssertEqual(later.follows?.entry("Football")?.teams, ["Arsenal"], "this account's last copy is shown")
        XCTAssertFalse(later.canEdit)
        await later.addLeague("Football", "League Cup")
        XCTAssertTrue(account.puts.value.isEmpty, "nothing is sent from the copy")
        let fresh = try model(http)
        await fresh.load()
        XCTAssertTrue(fresh.loadFailed, "no copy on this device: the failure is said")
        XCTAssertNil(fresh.follows)
        XCTAssertNotEqual(later.cacheKey, try model(try LocalHTTPServer { _ in .notFound }).cacheKey, "the copy is per server")
    }

    func testUnfollowingKeepsTheRuleUnlessStopIsChosen() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        XCTAssertTrue(model.rulesKnown)
        var asked: [String] = []
        await model.unfollow("Football", "Arsenal") { asked.append($0.title); return true }
        XCTAssertEqual(asked, ["Keep recording every Arsenal game?"])
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty, "kept: not deleted")
        XCTAssertEqual(model.follows?.entry("Football")?.teams, [])
        XCTAssertEqual(model.message, "Unfollowed Arsenal.")

        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"]}]}"#
        await model.load()
        await model.unfollow("Football", "Arsenal") { _ in false }
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1, "Stop recording deletes it")

        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"]}]}"#
        await model.load()
        account.rulesStatus.value = 500
        await model.unfollow("Football", "Arsenal") { _ in XCTFail("nothing to ask about"); return false }
        XCTAssertTrue(model.message.contains("The recording rules could not be read"), model.message)
    }

    /// Codex high (1.3.1): Search's Unfollow deleted a "Record every game" rule before a follows save that then failed, so
    /// the team stayed followed and stopped recording. Now the rule goes only after the save has taken the name out.
    func testSearchUnfollowKeepsTheRuleWhenTheFollowsSaveFails() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.putStatus.value = 500
        var asked: [String] = []
        let result = await model.unfollowTeam("Football", "Arsenal") { asked.append($0.title); return false }
        XCTAssertFalse(result.done)
        XCTAssertEqual(asked, ["Keep recording every Arsenal game?"], "the choice is asked before anything is sent")
        XCTAssertEqual(http.requests(path: "/api/sports/follows", method: "PUT").count, 1)
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty, "not unfollowed: the rule stays")
        XCTAssertEqual(model.follows?.entry("Football")?.teams, ["Arsenal"])
        XCTAssertTrue(model.message.hasPrefix("Not saved"), model.message)
    }

    func testSearchUnfollowDeletesTheChosenRuleOnlyAfterTheSave() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        let result = await model.unfollowTeam("Football", "Arsenal") { _ in false }
        XCTAssertEqual(result, .init(done: true), "nothing to warn of")
        let order = http.requests.map { "\($0.method) \($0.path)" }
        let put = try XCTUnwrap(order.firstIndex(of: "PUT /api/sports/follows"))
        let delete = try XCTUnwrap(order.firstIndex(of: "DELETE /api/recordings/rules/3"))
        XCTAssertLessThan(put, delete, "the rule is deleted after the follows were saved")
        XCTAssertEqual(model.follows?.entry("Football")?.teams, [])
        XCTAssertEqual(model.follows?.entry("Football")?.leagues, ["Premier League"], "the league stays followed")
        XCTAssertEqual(model.message, "Unfollowed Arsenal.")
    }

    /// Codex medium (1.3.1): an offline copy cannot be changed from Search: nothing is asked, sent or deleted, and the
    /// reason is given (Search reads the follows again before its next try).
    func testSearchCannotChangeAnOfflineCopy() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.followsStatus.value = 500
        await model.load()
        XCTAssertTrue(model.offline)
        let unfollowed = await model.unfollowTeam("Football", "Arsenal") { _ in XCTFail("nothing to ask"); return false }
        XCTAssertFalse(unfollowed.done)
        let followed = await model.followTeam("Chelsea", sport: "Football", league: "Premier League")
        XCTAssertFalse(followed)
        XCTAssertTrue(http.requests(path: "/api/sports/follows", method: "PUT").isEmpty)
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty)
        XCTAssertEqual(model.message, SportFollowSettingsModel.cannotChange)
    }

    /// Codex (1.3.1): an Unfollow the server kept although its answer was lost: the retry is still an Unfollow (it never
    /// follows the team again), and the rule chosen then is stopped. The same for a Follow.
    func testSearchRetryAfterALostAnswerKeepsItsMeaning() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        account.commitThenFail.value = true
        let lost = await model.setFollowed(false, team: "Arsenal", league: "Premier League") { _ in false }
        XCTAssertNotNil(lost, "not known to be saved")
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty)
        account.commitThenFail.value = false
        account.followsStatus.value = 200
        let again = await model.setFollowed(false, team: "Arsenal", league: "Premier League") { _ in false }
        XCTAssertNil(again)
        XCTAssertEqual(model.follows?.entry("Football")?.teams, [], "not followed again")
        XCTAssertEqual(account.puts.value.count, 1, "already so: nothing more is saved")
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1)

        account.commitThenFail.value = true
        let lostFollow = await model.setFollowed(true, team: "Chelsea", league: "Premier League") { _ in true }
        XCTAssertNotNil(lostFollow)
        account.commitThenFail.value = false
        account.followsStatus.value = 200
        let followed = await model.setFollowed(true, team: "Chelsea", league: "Premier League") { _ in true }
        XCTAssertNil(followed)
        XCTAssertEqual(model.follows?.entry("Football")?.teams, ["Chelsea"], "not unfollowed")
    }

    /// Codex (1.3.1): unfollowed, but its "Record every game" could not be stopped or read: Search says so.
    func testSearchSaysWhenARuleCouldNotBeStopped() async throws {
        for unreadable in [false, true] {
            let account = Account()
            let http = try server(account)
            defer { http.stop() }
            let model = try model(http)
            await model.load()
            if unreadable { account.rulesStatus.value = 500 } else { account.deleteStatus.value = 500 }
            let line = await model.setFollowed(false, team: "Arsenal", league: "Premier League") { _ in false }
            XCTAssertEqual(model.follows?.entry("Football")?.teams, [])
            let said = try XCTUnwrap(line, "unreadable: \(unreadable)")
            XCTAssertTrue(said.hasPrefix("Unfollowed Arsenal. "), said)
        }
    }

    /// Codex (1.3.1): the retry's own read fails while the copy already shows the team gone: no proof, so no rule is
    /// deleted (another device may have followed the team again).
    func testSearchRetryDeletesNoRuleWhenItsReadFails() async throws {
        let account = Account()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":[]}]}"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        let line = await model.setFollowed(false, team: "Arsenal", league: "Premier League") { _ in
            account.followsStatus.value = 500 // the server goes away while the question is open
            return false
        }
        XCTAssertNotNil(line)
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty)
    }

    /// Codex (1.3.1): the Unfollow's answer is lost but the list read again shows it was kept: the rule chosen then goes.
    func testSearchUnfollowStopsTheRuleWhenTheListReadAgainShowsItWasKept() async throws {
        let account = Account()
        account.commitThenFail.value = true
        account.stillReadable.value = true
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        let line = await model.setFollowed(false, team: "Arsenal", league: "Premier League") { _ in false }
        XCTAssertNil(line)
        XCTAssertEqual(model.follows?.entry("Football")?.teams, [])
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1)
    }

    /// Codex (1.3.1): a rule under another spelling is asked about and stopped although the follows name nothing any more
    /// (the first try's answer was lost).
    func testSearchRetryFindsARuleUnderAnotherSpelling() async throws {
        let account = Account()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":[]}]}"#
        account.rules.value = #"[{"id":3,"kind":"team","match":"Atletico Madrid","sport":"Football","enabled":true,"createdByName":"tester"}]"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        var asked: [String] = []
        let line = await model.setFollowed(false, team: "Atlético Madrid", league: "Premier League") { asked.append($0.title); return false }
        XCTAssertNil(line)
        XCTAssertEqual(asked, ["Keep recording every Atletico Madrid game?"])
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1)
        XCTAssertTrue(account.puts.value.isEmpty)
    }

    /// Codex (1.3.1): both spellings the server stores of one team go in one Unfollow.
    func testSearchUnfollowTakesEveryStoredSpelling() async throws {
        let account = Account()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Atletico Madrid","Arsenal","Atlético Madrid"]}]}"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        let line = await model.setFollowed(false, team: "Atlético Madrid", league: "Premier League") { _ in true }
        XCTAssertNil(line)
        XCTAssertEqual(model.follows?.entry("Football")?.teams, ["Arsenal"])
        XCTAssertEqual(account.puts.value.count, 1)
    }

    /// Codex (1.3.1): the first read failed and nothing is kept: a press reads the follows again, says so while that
    /// fails, and goes through once the server answers.
    func testSearchFollowReadsTheFollowsAgainAfterAFailedFirstRead() async throws {
        let account = Account()
        account.followsStatus.value = 500
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        XCTAssertNil(model.follows)
        let failed = await model.setFollowed(true, team: "Chelsea", league: "Premier League") { _ in true }
        XCTAssertEqual(failed, SportFollowSettingsModel.cannotChange)
        XCTAssertTrue(account.puts.value.isEmpty)
        account.followsStatus.value = 200
        let line = await model.setFollowed(true, team: "Chelsea", league: "Premier League") { _ in true }
        XCTAssertNil(line)
        XCTAssertEqual(model.follows?.entry("Football")?.teams, ["Arsenal", "Chelsea"])
    }

    /// Independent review (medium): with `sportTeamIds`, Record every game sends the team's id only for a name that is
    /// one team; a name followed as two (Sydney FC in two leagues) asks by name, so its rule keeps covering both.
    func testRecordEveryGameSendsAnIdOnlyForANameThatIsOneTeam() async throws {
        let account = Account()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League","League Cup"],"teams":["Arsenal","Sydney FC"],"teamIds":[{"name":"Arsenal","espnId":"359","league":"Premier League"},{"name":"Sydney FC","espnId":"8200","league":"Premier League"},{"name":"Sydney FC","espnId":"8201","league":"League Cup"}]}]}"#
        account.rules.value = "[]"
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http, teamIds: true)
        await model.load()
        await model.setRecording("Football", "Sydney FC", on: true) { _ in false }
        await model.setRecording("Football", "Arsenal", on: true) { _ in false }
        let posts = http.requests(path: "/api/recordings/rules", method: "POST")
            .compactMap { (try? JSONSerialization.jsonObject(with: $0.body)) as? [String: String] }
        XCTAssertEqual(posts.count, 2)
        XCTAssertEqual(posts.first, ["kind": "team", "match": "Sydney FC", "sport": "Football"], "two teams: by name")
        XCTAssertEqual(posts.last, ["kind": "team", "match": "Arsenal", "sport": "Football", "espnId": "359", "league": "Premier League"])
    }

    /// Codex fix check: a name followed as two teams never reuses one team's id rule (switched off here): it asks by name.
    func testRecordEveryGameForTwoTeamsNeverReusesOneTeamsIdRule() async throws {
        let account = Account()
        account.follows.value = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League","League Cup"],"teams":["Sydney FC"],"teamIds":[{"name":"Sydney FC","espnId":"8200","league":"Premier League"},{"name":"Sydney FC","espnId":"8201","league":"League Cup"}]}]}"#
        account.rules.value = #"[{"id":5,"kind":"team","match":"Sydney FC","sport":"Football","enabled":false,"espnId":"8200"}]"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http, teamIds: true)
        await model.load()
        await model.setRecording("Football", "Sydney FC", on: true) { _ in false }
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/5", method: "PUT").isEmpty, "one Sydney FC's rule is not switched on")
        let post = try XCTUnwrap(http.requests(path: "/api/recordings/rules", method: "POST").first)
        let body = try JSONSerialization.jsonObject(with: post.body) as? [String: String]
        XCTAssertEqual(body, ["kind": "team", "match": "Sydney FC", "sport": "Football"], "by name")
        // Both rules, the id rule first (server order): the row shows the name rule, and Off removes it.
        account.rules.value = #"[{"id":5,"kind":"team","match":"Sydney FC","sport":"Football","enabled":false,"espnId":"8200"},{"id":3,"kind":"team","match":"Sydney FC","sport":"Football","enabled":true}]"#
        await model.loadRules()
        XCTAssertEqual(model.rowRule("Football", "Sydney FC")?.id, 3)
        XCTAssertEqual(model.rowRule("Football", "Sydney FC")?.isOn, true, "the switch shows the name rule: on")
        await model.setRecording("Football", "Sydney FC", on: false) { _ in true }
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1, "Off removes the name rule")
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/5", method: "DELETE").isEmpty)
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/5", method: "PUT").isEmpty)
    }

    private static let twoSydneys = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League","League Cup"],"teams":["Sydney FC"],"teamIds":[{"name":"Sydney FC","espnId":"8200","league":"Premier League"},{"name":"Sydney FC","espnId":"8201","league":"League Cup"}]}]}"#

    /// Codex fix check: asked by name, an answer with an ESPN id (one team's rule) is not the row's: not switched on, and
    /// not reported as recording.
    func testRecordEveryGameByNameRefusesAnAnswerWithAnId() async throws {
        let account = Account()
        account.follows.value = Self.twoSydneys
        account.rules.value = "[]"
        account.postAnswer.value = #"{"id":3,"kind":"team","match":"Sydney FC","sport":"Football","enabled":false,"espnId":"8200"}"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http, teamIds: true)
        await model.load()
        await model.setRecording("Football", "Sydney FC", on: true) { _ in false }
        XCTAssertEqual(http.requests(path: "/api/recordings/rules", method: "POST").count, 1)
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "PUT").isEmpty, "the other rule is not switched on")
        XCTAssertEqual(model.message, "Not saved: try again.")
    }

    /// Codex fix check: Off is decided again when its turn comes: a rule that became one team's id rule after the
    /// question is not deleted.
    func testRecordEveryGameOffSkipsARuleThatBecameAnIdRule() async throws {
        let account = Account()
        account.follows.value = Self.twoSydneys
        account.rules.value = #"[{"id":3,"kind":"team","match":"Sydney FC","sport":"Football","enabled":true}]"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http, teamIds: true)
        await model.load()
        XCTAssertEqual(model.rowRule("Football", "Sydney FC")?.id, 3)
        await model.setRecording("Football", "Sydney FC", on: false) { _ in
            account.rules.value = #"[{"id":3,"kind":"team","match":"Sydney FC","sport":"Football","enabled":true,"espnId":"8200"}]"#
            await model.loadRules()
            return true
        }
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty, "no longer the row's rule")
    }

    func testRecordEveryGame() async throws {
        let account = Account()
        account.rules.value = #"[{"id":3,"kind":"team","match":"Arsenal","sport":"Football","enabled":false}]"#
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        await model.setRecording("Football", "Arsenal", on: true) { _ in XCTFail("on never asks"); return false }
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "PUT").count, 1, "a switched-off rule is switched back on")
        XCTAssertTrue(http.requests(path: "/api/recordings/rules", method: "POST").isEmpty)
        account.rules.value = "[]"
        await model.loadRules()
        await model.setRecording("Football", "Arsenal", on: true) { _ in false }
        let post = try XCTUnwrap(http.requests(path: "/api/recordings/rules", method: "POST").first)
        let body = try JSONSerialization.jsonObject(with: post.body) as? [String: String]
        XCTAssertEqual(body, ["kind": "team", "match": "Arsenal", "sport": "Football"])
        XCTAssertEqual(model.message, "Recording every Arsenal game.")
        account.rules.value = #"[{"id":3,"kind":"team","match":"Arsenal","sport":"Football","enabled":true}]"#
        await model.loadRules()
        await model.setRecording("Football", "Arsenal", on: false) { _ in false }
        XCTAssertTrue(http.requests(path: "/api/recordings/rules/3", method: "DELETE").isEmpty, "Cancel keeps it")
        await model.setRecording("Football", "Arsenal", on: false) { $0.title == "Stop recording every Arsenal game?" }
        XCTAssertEqual(http.requests(path: "/api/recordings/rules/3", method: "DELETE").count, 1)
    }

    func testASpoilerFreeChangeMakesTheSportPagesAskAgain() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        var told = 0
        model.onSpoilerFreeChange = { told += 1 }
        await model.load()
        await model.moveSports(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(told, 0)
        await model.setSpoilerFree(true)
        XCTAssertEqual(told, 1)
        XCTAssertEqual(model.follows?.spoilerFree, true)
        XCTAssertEqual(model.message, "Scores are hidden.")
    }

    func testRemovingTheLastLeagueIsRefusedWithoutAsking() async throws {
        let account = Account()
        let http = try server(account)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        await model.removeLeague("Football", "Premier League") { _ in XCTFail("no question"); return true }
        XCTAssertEqual(model.message, "A sport needs at least one league: remove the sport instead.")
        XCTAssertTrue(account.puts.value.isEmpty)
    }
}

extension SportFollowLogicTests {
    /// #256: a drag puts the sports in the order the list showed after the drop, applied to the state its save finds.
    func testADragOrdersTheSportsAndKeepsOneAddedMeanwhile() throws {
        let state = try JSONDecoder().decode(SportFollows.self, from: Data(#"""
        {"spoilerFree":false,"sports":[{"sport":"Football","leagues":["EPL"],"teams":[]},
         {"sport":"Cricket","leagues":["Cricket"],"teams":[]},{"sport":"Motorsport","leagues":["F1"],"teams":[]},
         {"sport":"Tennis","leagues":["ATP Tour"],"teams":[]}]}
        """#.utf8))
        let shown = SportFollowLogic.moved(["Football", "Cricket", "Motorsport"], from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(SportFollowLogic.moved(["A", "B", "C"], from: IndexSet(integer: 0), to: 3), ["B", "C", "A"], "to the end")
        XCTAssertEqual(SportFollowLogic.moved(["A", "B", "C"], from: IndexSet(integer: 0), to: 2), ["B", "A", "C"])
        let next = SportFollowLogic.orderSports(state, shown)
        XCTAssertEqual(next.sports.map(\.sport), ["Motorsport", "Football", "Cricket", "Tennis"],
                       "Tennis, added on another device after the list was drawn, keeps its place after them")
        XCTAssertEqual(SportFollowLogic.orderSports(state, []).sports.map(\.sport), state.sports.map(\.sport))
    }
}
