import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigState
@testable import SearchCore
@testable import SearchUI
@testable import SportCore
@testable import SportUI

// #57 (Apple half, D-66): Search asks the server's index. The answer decodes with or without each list and field, groups
// in D-66's order with only non-empty groups, shows four rows a group then "Show all"; typing is debounced and a newer
// query cancels the one before (an older answer is never shown); a 404 (an older server) falls back to the guide's
// search; recent searches are this device's last eight.
@MainActor
final class LibrarySearchTests: XCTestCase {
    private func decode(_ json: String) throws -> LibrarySearchResponse {
        try JSONDecoder().decode(LibrarySearchResponse.self, from: Data(json.utf8))
    }

    private let fullAnswer = #"""
    {"q":"swans",
     "channels":[{"id":"501","sourceId":1,"name":"Fox Footy","logo":"/api/logo/f","number":74,"stableId":"fox"},
                 {"id":"pos_9","sourceId":1,"name":"Fox Footy","stableId":"fox"}],
     "programmes":[{"channel":{"id":"7","sourceId":1,"name":"Seven"},"title":"AFL: Swans v Giants","subtitle":"Round 3",
                    "episode":"S2 E5","start":1800000000000,"end":1800007200000,"live":true,"new":false,"image":"/api/logo/p"},
                   {"channel":{"id":"7","sourceId":1,"name":"Seven"},"title":"Swans Weekly","start":1800010000000,"end":1800011800000}],
     "events":[{"id":42,"title":"Sydney Swans v GWS Giants","league":"AFL","start":1800000000000,"end":1800007200000,
                "channels":[{"id":"7","sourceId":1,"name":"Seven"}]}],
     "teams":[{"id":"afl:syd","name":"Sydney Swans","league":"AFL","logo":"/api/logo/syd","followed":true}],
     "recordings":[{"id":3,"title":"Swans v Blues","status":"completed","channel_name":"Seven"}]}
    """#

    // MARK: Decoding

    func testTheFullAnswerDecodes() throws {
        let answer = try decode(fullAnswer)
        XCTAssertEqual(answer.q, "swans")
        XCTAssertEqual(answer.channels.map(\.name), ["Fox Footy", "Fox Footy"])
        XCTAssertEqual(answer.channels.first?.number, 74)
        XCTAssertEqual(answer.channels.first?.programmes.count, 0, "a channel row without programmes decodes")
        let first = try XCTUnwrap(answer.programmes.first)
        XCTAssertEqual(first.channel.id, "1:7")
        XCTAssertEqual(first.programme.title, "AFL: Swans v Giants")
        XCTAssertEqual(first.programme.startTime, 1_800_000_000_000)
        XCTAssertEqual(first.programme.liveBroadcast, true)
        XCTAssertEqual(first.programme.isNew, false)
        XCTAssertEqual(first.programme.episode, "S2 E5")
        XCTAssertEqual(first.programme.subtitle, "Round 3")
        XCTAssertEqual(first.programme.image, "/api/logo/p")
        XCTAssertNil(answer.programmes[1].programme.episode, "the optional fields may be left out")
        XCTAssertEqual(answer.events.map(\.id), ["42"])
        XCTAssertEqual(answer.teams, [LibrarySearchTeam(id: "afl:syd", name: "Sydney Swans", league: "AFL",
                                                        logo: "/api/logo/syd", followed: true)])
        XCTAssertEqual(answer.recordings.map(\.id), [3])
    }

    func testMissingListsAreEmptyAndABadRowIsSkipped() throws {
        let answer = try decode(#"""
        {"programmes":[{"channel":{"id":"7","sourceId":1,"name":"Seven"},"title":"No end","start":1},
                       {"channel":{"id":"7","sourceId":1,"name":"Seven"},"title":"Backwards","start":5,"end":2},
                       {"channel":{"id":"7","sourceId":1,"name":"Seven"},"title":"Fine","start":1,"end":2}],
         "teams":[{"id":5,"name":"Giants"},{"league":"AFL"}],
         "recordings":"nope"}
        """#)
        XCTAssertEqual(answer.q, "")
        XCTAssertTrue(answer.channels.isEmpty)
        XCTAssertTrue(answer.events.isEmpty)
        XCTAssertTrue(answer.recordings.isEmpty, "an odd list is empty, not a failed answer")
        XCTAssertEqual(answer.programmes.map(\.programme.title), ["Fine"], "rows that do not decode are skipped")
        XCTAssertEqual(answer.teams.map(\.id), ["5"], "a numeric id is read as its digits")
        XCTAssertEqual(answer.teams.first?.followed, false)
        XCTAssertNil(answer.teams.first?.cachedLogo)
        XCTAssertTrue(try decode("{}").channels.isEmpty)
    }

    func testOnlySameServerTeamLogosAreUsed() {
        XCTAssertEqual(LibrarySearchTeam(id: "a", name: "A", league: "AFL", logo: "/api/logo/x").cachedLogo, "/api/logo/x")
        XCTAssertNil(LibrarySearchTeam(id: "a", name: "A", league: "AFL", logo: "https://elsewhere/x.png").cachedLogo)
        XCTAssertNil(LibrarySearchTeam(id: "a", name: "A", league: "AFL", logo: "/api/logo/x?token=1").cachedLogo)
    }

    // MARK: Groups

    func testGroupsAreInD66OrderAndOnlyWhenNotEmpty() throws {
        let results = LibrarySearchResults(try decode(fullAnswer), query: "swans")
        XCTAssertEqual(results.sections, [.teams, .games, .programmes, .channels, .recordings])
        XCTAssertEqual(results.channels.count, 1, "a cross-listed channel is listed once")
        XCTAssertEqual(results.source, .server)
        XCTAssertFalse(results.isEmpty)

        let some = LibrarySearchResults(try decode(#"{"q":"x","recordings":[{"id":1,"title":"X","status":"completed"}]}"#), query: "x")
        XCTAssertEqual(some.sections, [.recordings])
        XCTAssertTrue(LibrarySearchResults(try decode("{}"), query: "x").isEmpty)
        XCTAssertEqual(LibrarySearchSection.teams.title(count: 1), "Team")
        XCTAssertEqual(LibrarySearchSection.games.title(count: 3), "Games")
        XCTAssertEqual(LibrarySearchSection.programmes.title(count: 2, source: .guide), "Programmes · next 24 hours",
                       "the guide's search keeps its heading")
    }

    func testFourRowsThenShowAll() {
        XCTAssertEqual(LibrarySearchLayout.visible(3, expanded: false), 3)
        XCTAssertFalse(LibrarySearchLayout.offersShowAll(4, expanded: false), "four rows fit: no Show all")
        XCTAssertEqual(LibrarySearchLayout.visible(9, expanded: false), 4)
        XCTAssertTrue(LibrarySearchLayout.offersShowAll(5, expanded: false))
        XCTAssertEqual(LibrarySearchLayout.visible(9, expanded: true), 9, "Show all shows every row in place")
        XCTAssertFalse(LibrarySearchLayout.offersShowAll(9, expanded: true))
    }

    func testFollowIsOfferedInAFollowedLeagueOnly() {
        let follows = SportFollows(sports: [.init(sport: "Australian rules", leagues: ["AFL", "AFLW"]),
                                            .init(sport: "Cricket", leagues: ["BBL"])])
        XCTAssertEqual(LibrarySearchFollow.sport(forLeague: "afl", in: follows), "Australian rules")
        XCTAssertEqual(LibrarySearchFollow.sport(forLeague: "BBL", in: follows), "Cricket")
        XCTAssertNil(LibrarySearchFollow.sport(forLeague: "NRL", in: follows), "a league not followed: no Follow")
        XCTAssertNil(LibrarySearchFollow.sport(forLeague: "", in: follows))
        XCTAssertNil(LibrarySearchFollow.sport(forLeague: "AFL", in: nil))
    }

    // MARK: 1.3.1: Select on a team row toggles it

    private let followCatalog = SportCatalog(sports: [
        .init(sport: "Football", leagues: [.init(league: "Premier League"), .init(league: "League Cup")]),
        .init(sport: "Rugby league", leagues: [.init(league: "NRL")])
    ])
    private let followState = SportFollows(spoilerFree: true, sports: [
        .init(sport: "Football", leagues: ["Premier League"], teams: ["Arsenal"])
    ])

    /// Old code: a followed team's Select did nothing (`case (.team, _): break`), and a team outside a followed league had
    /// no action at all (Follow needed `sport(forLeague:)`, which only knows followed leagues).
    func testSelectOnATeamUnfollowsAFollowedOneAndFollowsAnyOther() {
        XCTAssertEqual(LibrarySearchFollow.toggle(name: "arsenal", league: "Premier League", followed: true, follows: followState, catalog: followCatalog),
                       .unfollow(sport: "Football", name: "Arsenal"), "Select on a followed team unfollows it, as stored")
        XCTAssertEqual(LibrarySearchFollow.toggle(name: "X", league: "premier league", followed: false, follows: followState, catalog: followCatalog),
                       .follow(sport: "Football", league: "Premier League"))
        XCTAssertEqual(LibrarySearchFollow.toggle(name: "X", league: "League Cup", followed: false, follows: followState, catalog: followCatalog),
                       .follow(sport: "Football", league: "League Cup"), "a league not followed: Follow adds it")
        XCTAssertEqual(LibrarySearchFollow.toggle(name: "X", league: "nrl", followed: false, follows: followState, catalog: followCatalog),
                       .follow(sport: "Rugby league", league: "NRL"), "a sport not followed: Follow adds it, the catalogue's spelling")
        XCTAssertNil(LibrarySearchFollow.toggle(name: "X", league: "WSL", followed: false, follows: followState, catalog: followCatalog),
                     "a league nobody knows: nothing to do")
        XCTAssertNil(LibrarySearchFollow.toggle(name: "X", league: "NRL", followed: false, follows: nil, catalog: followCatalog),
                     "the follows not known yet: nothing is sent")
        let team = SearchTabItem.team(LibrarySearchTeam(id: "s", name: "Melbourne Storm", league: "NRL"))
        let canFollow = LibrarySearchFollow.toggle(name: "X", league: "NRL", followed: false, follows: followState, catalog: followCatalog) != nil
        XCTAssertEqual(SearchTabList.action(for: team, now: Date(), canFollow: canFollow), .follow)
    }

    /// The star comes from the account's follows once known, so an unfollow made in Search clears it at once (old code
    /// kept the search's `followed`, from before the search, so the star never went).
    func testATeamIsFollowedWhenItsSportFollowsItsName() {
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "arsenal ", league: "Premier League", in: followState, catalog: followCatalog), true)
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "Arsenal", league: "League Cup", in: followState, catalog: followCatalog), true,
                       "one list for the whole sport: followed in every league of it")
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "Chelsea", league: "Premier League", in: followState, catalog: followCatalog), false)
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "Melbourne Storm", league: "NRL", in: followState, catalog: followCatalog), false)
        let unfollowed = SportFollowLogic.removeNames(followState, "Football", ["Arsenal"])
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "Arsenal", league: "Premier League", in: unfollowed, catalog: followCatalog), false)
        XCTAssertNil(LibrarySearchFollow.isFollowed(name: "Arsenal", league: "Premier League", in: nil, catalog: followCatalog),
                     "unknown: the search's own flag stands")
        XCTAssertNil(LibrarySearchFollow.isFollowed(name: "Arsenal", league: "WSL", in: followState, catalog: followCatalog))
    }

    /// Following a team whose league or sport the account does not follow follows them too; unfollowing leaves them.
    /// Codex (1.3.1): names match as the server's `personKey` matches them (Search's `followed`), not trim-and-lowercase:
    /// a roster's "Atlético Madrid" is the stored "Atletico Madrid", so it keeps its star, Select unfollows the stored
    /// spelling and Follow never adds a second one.
    func testATeamsNameMatchesTheFollowsAsTheServerDoes() {
        XCTAssertEqual(SportFollowLogic.personKey("  Atlético Madrid "), "atletico madrid")
        XCTAssertEqual(SportFollowLogic.personKey("Bodø/Glimt"), "bodo glimt")
        XCTAssertEqual(SportFollowLogic.personKey("Jiří Lehečka"), "jiri lehecka")
        XCTAssertEqual(SportFollowLogic.personKey("St. Kilda--Saints"), "st kilda saints")
        XCTAssertEqual(SportFollowLogic.personKey("Brighton & Hove Albion"), "brighton hove albion")
        XCTAssertEqual(SportFollowLogic.personKey("Æsir 1. FC"), "aesir 1 fc")

        let state = SportFollows(sports: [.init(sport: "Football", leagues: ["La Liga"], teams: ["Atletico Madrid"])])
        let catalog = SportCatalog(sports: [.init(sport: "Football", leagues: [.init(league: "La Liga")])])
        XCTAssertEqual(LibrarySearchFollow.isFollowed(name: "Atlético Madrid", league: "La Liga", in: state, catalog: catalog), true)
        XCTAssertEqual(LibrarySearchFollow.toggle(name: "Atlético Madrid", league: "La Liga", followed: true, follows: state, catalog: catalog),
                       .unfollow(sport: "Football", name: "Atletico Madrid"), "the stored spelling is what is unfollowed")
        let again = LibrarySearchFollow.following(state, name: "Atlético Madrid", sport: "Football", league: "La Liga")
        XCTAssertEqual(again.state, state, "no second spelling")
        XCTAssertNotNil(again.error)
        XCTAssertEqual(SportFollowLogic.removeNames(state, "Football", ["Atletico Madrid"]).entry("Football")?.teams, [])
    }

    /// Codex (1.3.1): one row's success never clears another row's warning; its own next press does.
    func testAFollowPressAnswersForItsOwnRowOnly() {
        var notes = SearchFollowNotes()
        notes.set("Unfollowed Arsenal. Still recorded.", for: "arsenal")
        notes.set(nil, for: "chelsea")
        XCTAssertEqual(notes.lines, ["Unfollowed Arsenal. Still recorded."])
        notes.set("Not saved", for: "chelsea")
        XCTAssertEqual(notes.lines.count, 2)
        notes.set(nil, for: "arsenal")
        XCTAssertEqual(notes.lines, ["Not saved"])
    }

    func testFollowingFromSearchAddsTheLeagueAndSport() {
        let cup = LibrarySearchFollow.following(followState, name: "Chelsea", sport: "Football", league: "League Cup")
        XCTAssertNil(cup.error)
        XCTAssertEqual(cup.state.entry("Football"), .init(sport: "Football", leagues: ["Premier League", "League Cup"], teams: ["Arsenal", "Chelsea"]))
        XCTAssertTrue(cup.state.spoilerFree, "the rest of the follows are kept")

        let nrl = LibrarySearchFollow.following(followState, name: "Melbourne  Storm", sport: "Rugby league", league: "NRL")
        XCTAssertNil(nrl.error)
        XCTAssertEqual(nrl.state.sports.map(\.sport), ["Football", "Rugby league"], "a new sport goes at the end")
        XCTAssertEqual(nrl.state.entry("Rugby league"), .init(sport: "Rugby league", leagues: ["NRL"], teams: ["Melbourne Storm"]))

        let same = LibrarySearchFollow.following(followState, name: "Arsenal", sport: "Football", league: "premier league")
        XCTAssertEqual(same.state, followState, "followed already: nothing changes, and the league is not added twice")
        XCTAssertNotNil(same.error)

        var full = followState
        full.sports[0].teams = (1...SportFollowLogic.maxNames).map { "Team \($0)" }
        let over = LibrarySearchFollow.following(full, name: "Chelsea", sport: "Football", league: "League Cup")
        XCTAssertEqual(over.state, full, "a refused name adds no league either")
        XCTAssertNotNil(over.error)

        let unfollowed = SportFollowLogic.removeNames(cup.state, "Football", ["Chelsea"])
        XCTAssertEqual(unfollowed.entry("Football")?.leagues, ["Premier League", "League Cup"], "unfollowing leaves the league followed")
    }

    // MARK: Running a search

    private final class Calls { var fetched: [String] = []; var fallbacks: [String] = []; weak var runner: LibrarySearchRunner? }

    private func waitFor(_ condition: @escaping () -> Bool, timeout: TimeInterval = 15) async {
        let end = Date().addingTimeInterval(timeout)
        while !condition() && Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func guideResults(_ text: String, failed: Bool) -> LibrarySearchResults {
        LibrarySearchResults(guide: GuideSearch.Results(), query: text, serverFailed: failed)
    }

    func testTypingIsDebouncedToOneRequest() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            return LibrarySearchResponse(q: text, teams: [LibrarySearchTeam(id: text, name: text, league: "AFL")])
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .milliseconds(80))
        runner.update("sw")
        runner.update("swa")
        runner.update("swans ")
        XCTAssertTrue(runner.busy)
        await waitFor { runner.searched != nil }
        XCTAssertEqual(calls.fetched, ["swans"], "one request, for the last (trimmed) query")
        XCTAssertEqual(runner.searched, "swans")
        XCTAssertEqual(runner.results?.teams.map(\.id), ["swans"])
        XCTAssertFalse(runner.busy)
    }

    func testAnOlderQuerysAnswerIsNeverShown() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            if text == "sw" {
                // Slow, and deaf to cancellation: the runner must drop it itself.
                await withCheckedContinuation { done in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done.resume() }
                }
            }
            return LibrarySearchResponse(q: text, teams: [LibrarySearchTeam(id: text, name: text, league: "AFL")])
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .zero)
        runner.update("sw")
        await waitFor { calls.fetched == ["sw"] }
        runner.update("swans")
        await waitFor { runner.searched == "swans" }
        XCTAssertEqual(runner.results?.teams.map(\.id), ["swans"])
        try? await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(runner.searched, "swans", "the slow answer for “sw” arrived later and was dropped")
        XCTAssertEqual(runner.results?.teams.map(\.id), ["swans"])
    }

    /// Codex: A's rows stayed (and could be acted on) under B's text, and leaving for a result cancelled B for good.
    func testAnInterruptedSearchResumesAndAnEarlierAnswerIsNotShown() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            if text == "giants" && calls.fetched.filter({ $0 == "giants" }).count == 1 {
                // B's first request is still out when the viewer opens a result.
                await withCheckedContinuation { done in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done.resume() }
                }
            }
            return LibrarySearchResponse(q: text, teams: [LibrarySearchTeam(id: text, name: text, league: "AFL")])
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .zero)
        runner.update("swans")
        await waitFor { runner.searched == "swans" }
        XCTAssertEqual(runner.results(for: "swans")?.teams.map(\.id), ["swans"])
        runner.update("giants")
        await waitFor { calls.fetched == ["swans", "giants"] }
        XCTAssertNil(runner.results(for: "giants"), "A's rows are not shown under B's text")
        XCTAssertNil(runner.results(for: "giants "), "nor under B with a trailing space")
        runner.cancel() // a result's page opened: the page left the screen
        XCTAssertFalse(runner.busy)
        runner.resume("giants") // back before B's first answer came
        await waitFor { runner.searched == "giants" }
        XCTAssertEqual(calls.fetched, ["swans", "giants", "giants"], "B was searched again")
        XCTAssertEqual(runner.results(for: "giants")?.teams.map(\.id), ["giants"])
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(runner.results(for: "giants")?.teams.map(\.id), ["giants"], "the interrupted answer is dropped")
        runner.resume("giants")
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.fetched.count, 3, "a query with its own results is not searched again")
    }

    func testClearingTheQueryClearsTheResultsAndCancels() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in calls.fetched.append(text); return LibrarySearchResponse(q: text) },
                                         fallback: { text, failed in self.guideResults(text, failed: failed) },
                                         debounce: .milliseconds(80))
        runner.update("swans")
        runner.update("s")
        XCTAssertNil(runner.results)
        XCTAssertNil(runner.searched)
        XCTAssertFalse(runner.busy)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(calls.fetched, [], "the pending search was cancelled; one letter is never sent")
    }

    func testA404FallsBackToTheGuideForTheRestOfThePage() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            throw PigTVError.http(404)
        }, fallback: { text, failed in
            calls.fallbacks.append(text)
            return self.guideResults(text, failed: failed)
        }, debounce: .zero)
        XCTAssertFalse(runner.usesGuide)
        runner.update("news")
        await waitFor { runner.searched == "news" }
        XCTAssertEqual(runner.results?.source, .guide)
        XCTAssertEqual(runner.results?.serverFailed, false, "an older server is not a failure")
        XCTAssertTrue(runner.usesGuide)
        runner.update("sport")
        await waitFor { runner.searched == "sport" }
        XCTAssertEqual(calls.fetched, ["news"], "the server is not asked again after a 404")
        XCTAssertEqual(calls.fallbacks, ["news", "sport"])
    }

    func testAnotherFailureShowsTheGuidesResultsMarked() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            throw PigTVError.http(500)
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .zero)
        runner.update("news")
        await waitFor { runner.searched == "news" }
        XCTAssertEqual(runner.results?.source, .guide)
        XCTAssertEqual(runner.results?.serverFailed, true)
        XCTAssertFalse(runner.usesGuide, "the server is asked again next time")
        runner.update("sport")
        await waitFor { runner.searched == "sport" }
        XCTAssertEqual(calls.fetched, ["news", "sport"])
    }

    /// #641: Try again waits for the server's answer; the failure stays till then.
    func testTryAgainAsksTheServerAgain() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            if calls.fetched.count == 1 { throw PigTVError.http(500) }
            XCTAssertEqual(calls.runner?.results(for: "news")?.serverFailed, true)
            return try JSONDecoder().decode(LibrarySearchResponse.self, from: Data(#"{}"#.utf8))
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .zero)
        calls.runner = runner
        runner.update("news")
        await waitFor { runner.searched == "news" }
        await runner.retry("news")
        XCTAssertEqual(calls.fetched, ["news", "news"])
        XCTAssertEqual(runner.results(for: "news")?.source, .server)
        XCTAssertEqual(runner.results(for: "news")?.serverFailed, false)
    }

    /// #643: coming back to Search hours later showed the old answer.
    func testComingBackAfterAWhileSearchesAgain() async {
        let calls = Calls()
        let runner = LibrarySearchRunner(fetch: { text in
            calls.fetched.append(text)
            return LibrarySearchResponse(q: text)
        }, fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .zero)
        runner.update("news")
        await waitFor { runner.searched == "news" && !runner.busy }
        runner.resume("news")
        XCTAssertFalse(runner.busy, "just answered")
        runner.resume("news", now: Date().addingTimeInterval(3600))
        XCTAssertTrue(runner.busy)
        XCTAssertNotNil(runner.results(for: "news"), "behind the rows")
        await waitFor { !runner.busy }
        XCTAssertEqual(calls.fetched, ["news", "news"])
    }

    /// #643: the Apple TV sent a recording still being made to the finished one's player, which the server refuses.
    func testARecordingBeingMadeOpensItsOwnPlayer() throws {
        let app = AppModel()
        app.injectHomeFixture()
        let actions = SearchActions.app(app, browse: try XCTUnwrap(app.browse))
        func recording(_ json: String) throws -> Recording { try JSONDecoder().decode(Recording.self, from: Data(json.utf8)) }
        actions.playRecording(try recording(#"{"id":6,"title":"Final","status":"recording"}"#))
        XCTAssertNil(app.presenter.presented, "nothing to watch yet")
        let watchable = try recording(#"{"id":5,"title":"Final","status":"recording","watch_live":true}"#)
        actions.playRecording(watchable)
        XCTAssertEqual(app.presenter.presented?.id, AppPresentation.recordingPlayer(watchable).id)
    }

    func testNoServerSearchUsesTheGuide() async {
        let runner = LibrarySearchRunner(fetch: nil, fallback: { text, failed in self.guideResults(text, failed: failed) },
                                         debounce: .zero)
        XCTAssertTrue(runner.usesGuide)
        runner.update("news")
        await waitFor { runner.searched == "news" }
        XCTAssertEqual(runner.results?.source, .guide)
    }

    /// The field's words and the page's state are made from `usesGuide`: a server found to have no search redraws them.
    func testAnOlderServerRedrawsWhatSaysWhereTheSearchLooks() async throws {
        let runner = LibrarySearchRunner(fetch: { _ in throw PigTVError.http(404) },
                                         fallback: { text, failed in self.guideResults(text, failed: failed) }, debounce: .milliseconds(1))
        XCTAssertFalse(runner.usesGuide)
        let redraws = await Invalidations.during(observing: [runner], reads: { _ = runner.usesGuide }) {
            runner.update("news")
            for _ in 0..<500 where runner.results == nil { try? await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertTrue(runner.usesGuide)
        XCTAssertGreaterThan(redraws, 0)
    }

    func testOnlyA404IsAnOlderServer() {
        XCTAssertTrue(LibrarySearchRunner.isOlderServer(PigTVError.http(404)))
        XCTAssertFalse(LibrarySearchRunner.isOlderServer(PigTVError.http(400)))
        XCTAssertFalse(LibrarySearchRunner.isOlderServer(PigTVError.decoding))
        XCTAssertFalse(LibrarySearchRunner.isOlderServer(URLError(.notConnectedToInternet)))
    }

    // MARK: Recent searches

    func testRecentSearchesKeepTheLastEightNewestFirst() throws {
        let name = "LibrarySearchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let recent = RecentSearches(defaults: defaults)
        XCTAssertEqual(recent.all, [])
        recent.add("s")
        XCTAssertEqual(recent.all, [], "one letter is not a search")
        for word in ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"] { recent.add(word) }
        XCTAssertEqual(recent.all, ["nine", "eight", "seven", "six", "five", "four", "three", "two"], "eight, newest first")
        XCTAssertEqual(recent.add("  FIVE "), ["FIVE", "nine", "eight", "seven", "six", "four", "three", "two"],
                       "a repeat moves to the front once (case aside), trimmed")
        XCTAssertEqual(recent.remove("nine"), ["FIVE", "eight", "seven", "six", "four", "three", "two"])
        XCTAssertEqual(RecentSearches(defaults: defaults).all.first, "FIVE", "kept on the device")
        recent.clear()
        XCTAssertEqual(recent.all, [])
    }

    func testEveryTabHasItsName() {
        XCTAssertEqual(LibraryView.title(of: "sport"), "Sport")
        XCTAssertEqual(LibraryView.title(of: "guide"), "TV Guide")
        XCTAssertEqual(LibraryView.title(of: "recordings"), "Recordings")
        XCTAssertEqual(LibraryView.title(of: "settings"), "Settings")
    }

    // MARK: The endpoint

    func testTheRequestAsksForTwentyRows() throws {
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"))
        let url = try client.requestURL("library/search", query: [URLQueryItem(name: "q", value: "swans v giants"),
                                                                  URLQueryItem(name: "limit", value: String(LibrarySearchRunner.serverLimit))])
        XCTAssertEqual(url.path, "/api/library/search")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.value),
                       ["swans v giants", "20"])
    }

    // #57: the server's search says what it finds before typing; only the 404 fallback keeps the guide's words.
    func testTheHintBeforeTypingNamesWhatTheSearchFinds() {
        XCTAssertEqual(LibrarySearchSection.hint(guideOnly: false), "Search programmes, channels, teams, games and recordings")
        XCTAssertTrue(LibrarySearchSection.hint(guideOnly: true).contains("next 24 hours"))
    }

    // #57: a followed team says so: in its line on touch (where Following is an icon), beside the row on the TV.
    func testAFollowedTeamSaysFollowing() {
        XCTAssertEqual(SearchRowWords.teamDetail(league: "AFL", followed: true, touch: true), "AFL · Following")
        XCTAssertEqual(SearchRowWords.teamDetail(league: "AFL", followed: true, touch: false), "AFL")
        XCTAssertEqual(SearchRowWords.teamDetail(league: "AFL", followed: false, touch: true), "AFL")
    }

}
