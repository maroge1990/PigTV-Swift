import Foundation
#if canImport(PigKit)
@testable import PigBase
@testable import PigState
@testable import SearchCore
@testable import SportCore
#endif

// #52 (the Apple half): the server's golden API answers (`../PigTV/test/golden`, made by its contract-golden test from the
// real handlers) decoded with the client's own models, so a shape the client cannot decode fails here as well as there.
// The folder is found beside this repository (`../PigTV/test/golden`) or at PIGTV_GOLDEN_DIR; without it the checks are
// skipped with a note (CI checks out this repository alone). Each file whose shape the client models is decoded with
// the model the app uses for that route, and a few of its values are read back.

private struct GoldenFailure: Error, CustomStringConvertible {
    let description: String
}

@MainActor
enum GoldenChecks {
    /// The files the client models (by name, without `.json`), and the ones it does not, with why.
    static let notModelled: [String: String] = [
        "info-fallback": "no `version`: ServerInfo requires it (the client rejects this answer; reported to the lead)",
        "playback-resolve-200": "resolve is decoded by the playback path's own tests (RealPlaybackTests)",
        "playback-resolve-404": "an error body, read as text (C-B)",
        "playback-resolve-409": "the conflict body, read by the playback path",
        "playback-resolve-error": "an error body, read as text (C-B)",
        "recordings-watch-409": "an error body",
        "sports-page-events-400": "an error body",
    ]

    static func folder() -> URL? {
        let env = ProcessInfo.processInfo.environment
        let fromEnv = (env["PIGTV_GOLDEN_DIR"] ?? env["SIMULATOR_PIGTV_GOLDEN_DIR"]).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let beside = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("PigTV/test/golden")
        // #351: the test bundle's copy (its "Golden answers" build phase copies ../PigTV/test/golden in when it is there),
        // so a test runner without the source tree (Xcode Cloud) reads them too.
        let bundled = Bundle.allBundles.lazy.compactMap { $0.url(forResource: "golden", withExtension: nil) }.first
        for candidate in [fromEnv, bundled, beside].compactMap({ $0 }) where FileManager.default.fileExists(atPath: candidate.appendingPathComponent("routes.json").path) {
            return candidate
        }
        return nil
    }

    /// Runs the checks; returns how many passed (0 and a printed note when the folder is not there).
    /// Set by Tools/test-contracts.sh (the gate's contract run): there a run without the golden answers, or one that
    /// checks none, fails instead of passing with the decode checks skipped (Codex fix check on the gate inputs, medium).
    static var required: Bool { ProcessInfo.processInfo.environment["PIGTV_GOLDEN_REQUIRED"] == "1" }

    static func run() throws -> Int {
        guard let dir = folder() else {
            if required { throw GoldenFailure(description: "golden answers not found (PIGTV_GOLDEN_DIR or ../PigTV/test/golden) and PIGTV_GOLDEN_REQUIRED=1") }
            print("Golden answers not found (../PigTV/test/golden or PIGTV_GOLDEN_DIR): golden decode checks skipped.")
            return 0
        }
        let count = try run(in: dir)
        if required && count == 0 { throw GoldenFailure(description: "no golden check ran and PIGTV_GOLDEN_REQUIRED=1") }
        return count
    }

    private static func run(in dir: URL) throws -> Int {
        var count = 0
        func data(_ name: String) throws -> Data {
            do { return try Data(contentsOf: dir.appendingPathComponent("\(name).json")) }
            catch { throw GoldenFailure(description: "golden \(name).json is missing") }
        }
        func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            do { let value = try JSONDecoder().decode(T.self, from: data(name)); count += 1; return value }
            catch let failure as GoldenFailure { throw failure }
            catch { throw GoldenFailure(description: "golden \(name).json does not decode as \(T.self): \(error)") }
        }
        func expect(_ condition: Bool, _ message: String) throws {
            guard condition else { throw GoldenFailure(description: "golden: \(message)") }
            count += 1
        }

        // Every file routes.json lists is either decoded below or named in `notModelled`.
        let routes = try JSONSerialization.jsonObject(with: data("routes")) as? [String: Any] ?? [:]
        var decoded: Set<String> = []
        func mark(_ name: String) { decoded.insert(name) }

        let info = try decode(ServerInfo.self, "info"); mark("info")
        try expect(info.features.sportPageLeagues?.items == ["AFL", "NBA"] && info.features.sportPageEvents == true,
                   "info: sportPageLeagues is a list of leagues, sportPageEvents a flag")
        let page = try decode(GuidePage.self, "library-guide"); mark("library-guide")
        try expect(!page.channels.isEmpty, "library-guide: channels")
        let recordings = try decode([Recording].self, "recordings"); mark("recordings")
        try expect(!recordings.isEmpty, "recordings: a list")
        _ = try decode(RecordingRule.self, "recordings-rule-series"); mark("recordings-rule-series")
        _ = try decode([RecordingRule].self, "recordings-rules"); mark("recordings-rules")
        // #450 (server 3.15.0): a team rule with its team's next game
        let nextRules = try decode([RecordingRule].self, "recordings-rules-next"); mark("recordings-rules-next")
        try expect(nextRules.contains { $0.nextGame != nil }, "recordings-rules-next: a team rule's nextGame decodes")
        // Codex R1 (test gap): every field as the golden has it, so a lenient decoder that drops one fails: the game's id,
        // a positive start (ms) and `booked` the golden's own Bool.
        let rawRules = try JSONSerialization.jsonObject(with: data("recordings-rules-next")) as? [[String: Any]] ?? []
        let rawNext = rawRules.compactMap { rule -> (id: Int, next: [String: Any])? in
            guard let id = rule["id"] as? Int, let next = rule["nextGame"] as? [String: Any] else { return nil }
            return (id, next)
        }
        try expect(!rawNext.isEmpty, "recordings-rules-next: the golden has a team rule's nextGame")
        for (id, raw) in rawNext {
            let game = nextRules.first { $0.id == id }?.nextGame
            let rawBooked = raw["booked"] as? NSNumber
            try expect(rawBooked.map { CFGetTypeID($0) == CFBooleanGetTypeID() } == true,
                       "recordings-rules-next: rule \(id)'s nextGame.booked is a Bool in the golden")
            try expect(game?.gameId != nil && game?.gameId == raw["gameId"] as? String,
                       "recordings-rules-next: rule \(id)'s nextGame.gameId decodes")
            try expect((game?.start ?? 0) > 0 && game?.start == (raw["start"] as? NSNumber)?.doubleValue,
                       "recordings-rules-next: rule \(id)'s nextGame.start decodes, a positive time")
            try expect(game?.booked == rawBooked?.boolValue,
                       "recordings-rules-next: rule \(id)'s nextGame.booked decodes as the golden's")
        }
        try expect(nextRules.contains { $0.nextGame == RecordingRule.NextGame(gameId: "espn:football/nfl:405", start: 1_793_472_900_000,
                                                                              booked: false) },
                   "recordings-rules-next: the golden's NFL game (espn:football/nfl:405, booked false)")
        for name in ["recordings-schedule", "recordings-schedule-clash", "recordings-schedule-existing", "recordings-scheduled-cancel"] {
            _ = try decode(ScheduledRecording.self, name); mark(name)
        }
        _ = try decode([ScheduledRecording].self, "recordings-scheduled"); mark("recordings-scheduled")
        _ = try decode(RecordingWatch.self, "recordings-watch-200"); mark("recordings-watch-200")
        _ = try decode(RecordingPreparing.self, "recordings-watch-202"); mark("recordings-watch-202")

        let catalog = try decode(SportCatalog.self, "sports-catalog"); mark("sports-catalog")
        try expect(SportLabels.labels(catalog)["EPL"] != nil, "sports-catalog: labels by league")
        _ = try decode(SportEventsResponse.self, "sports-events"); mark("sports-events")
        let follows = try decode(SportFollows.self, "sports-follows"); mark("sports-follows")
        // 1.16.0: a sport's `teamIds` when the server keeps them (absent: none), each name's ESPN team.
        try expect(follows.sports.allSatisfy { entry in entry.teamIds.allSatisfy { id in entry.teams.contains(id.name) && !id.espnId.isEmpty } },
                   "sports-follows: every teamIds entry names a followed team")
        _ = try decode(SportFollows.self, "sports-follows-put"); mark("sports-follows-put")
        _ = try decode(SportNames.self, "sports-names"); mark("sports-names")
        _ = try decode(SportSuggestions.self, "sports-suggestions"); mark("sports-suggestions")
        _ = try decode(SportPagePreferences.self, "sports-pages-preferences"); mark("sports-pages-preferences")
        let front = try decode(SportFront.self, "sports-front"); mark("sports-front")
        try expect(!front.games.isEmpty && !front.follows.isEmpty, "sports-front: games and follows")
        // 1.4.0 (C-Z): the banners, an event with its opponent, ground and stage
        let banners = try decode(SportBanners.self, "sports-front-banners"); mark("sports-front-banners")
        try expect(banners.banners.contains { $0.events.contains { $0.opponent != nil && $0.homeAway != nil && $0.stage != nil } },
                   "sports-front-banners: an event with its opponent, ground and stage")
        try expect(front.games.contains { $0.stage?.value == "Round 20" }, "sports-front: a card with its stage (1.4.0)")
        let f1 = try decode(F1Page.self, "sports-page-f1"); mark("sports-page-f1")
        try expect(f1.available && f1.weekend != nil && !(f1.weekend?.sessions.isEmpty ?? true), "sports-page-f1: the weekend's sessions")
        let cricket = try decode(CricketPage.self, "sports-page-cricket"); mark("sports-page-cricket")
        try expect(cricket.available && cricket.lead != nil, "sports-page-cricket: the lead")
        let nfl = try decode(NFLPage.self, "sports-page-nfl"); mark("sports-page-nfl")
        try expect(nfl.available && !nfl.weeks.isEmpty, "sports-page-nfl: the weeks")
        let afl = try decode(LeaguePage.self, "sports-page-league-afl"); mark("sports-page-league-afl")
        try expect(afl.available && afl.rounds.count == 2 && afl.rounds[1].current && afl.following == "17"
                   && afl.teams["17"]?.name == "Collingwood" && afl.standings.first?.columns.first?.label == "P",
                   "sports-page-league-afl: rounds, teams by id, the followed team, standings")
        let fixture = FixtureText.league(afl, league: "AFL", following: [], spoilerFree: false)
        try expect(fixture.rounds.count == 2 && fixture.views.count == 1, "sports-page-league-afl: as a fixture league")

        let ufc = try decode(SportEventsPage.self, "sports-page-events-ufc"); mark("sports-page-events-ufc")
        try expect(ufc.kind == "fight" && ufc.events.count == 2 && ufc.events[1].bouts.contains { $0.card == "main" }
                   && ufc.events[0].bouts.first?.result?.clock == "3:20", "events-ufc: bouts with their card and result")
        let nascar = try decode(SportEventsPage.self, "sports-page-events-nascar"); mark("sports-page-events-nascar")
        try expect(nascar.kind == "race" && nascar.lastWinner?.name == "Kyle Larson" && nascar.next?.start != nil
                   && nascar.events.first?.entryList == ["Austin Cindric", "Denny Hamlin"], "events-nascar: entry list, last winner, next")
        let pga = try decode(SportEventsPage.self, "sports-page-events-pga-tour"); mark("sports-page-events-pga-tour")
        try expect(pga.kind == "golf" && pga.events.first?.leaderboard.count == 3 && pga.events.first?.leaderboard[2].pos == nil
                   && pga.events.first?.leaderboard[0].rounds.count == 3, "events-pga-tour: the leaderboard")
        for name in ["sports-page-events-atp-tour", "sports-page-events-wta-tour"] {
            let tennis = try decode(SportEventsPage.self, name); mark(name)
            try expect(tennis.kind == "tennis" && tennis.events.allSatisfy { !$0.matches.isEmpty && !$0.draws.isEmpty },
                       "\(name): matches and draws")
        }
        let majors = try decode(SportEventsPage.self, "sports-page-events-majors"); mark("sports-page-events-majors")
        try expect(majors.available && majors.events.isEmpty, "events-majors: an empty week")

        // #57: the search answer, with the models Search uses. Its lists decode leniently (a bad row is skipped), so each
        // check also proves no row was dropped.
        let search = try decode(LibrarySearchResponse.self, "library-search"); mark("library-search")
        try expect(search.q == "australia" && search.events.count == 2 && search.programmes.count == 3 && search.teams.isEmpty
                   && search.events.allSatisfy { $0.channels.count == 2 }
                   && search.programmes.contains { $0.programme.episode == "S4 E1" }
                   && search.programmes.filter { $0.programme.liveBroadcast == true }.count == 2,
                   "library-search: games with their channels, programmes with LIVE and the episode")
        let searchRecordings = try decode(LibrarySearchResponse.self, "library-search-recordings"); mark("library-search-recordings")
        try expect(searchRecordings.recordings.map(\.id) == [1, 2] && searchRecordings.recordings[1].status == "recording"
                   && searchRecordings.programmes.isEmpty && searchRecordings.events.isEmpty,
                   "library-search-recordings: both recordings, one still recording")
        let searchTeams = try decode(LibrarySearchResponse.self, "library-search-teams"); mark("library-search-teams")
        try expect(searchTeams.teams == [LibrarySearchTeam(id: "17", name: "Collingwood", league: "AFL", followed: true)]
                   && searchTeams.events.first?.league == "AFL" && searchTeams.programmes.first?.channel.rawID == "1010"
                   && searchTeams.programmes.first?.programme.liveBroadcast == true,
                   "library-search-teams: the followed team, its game and the live programme")

        // 1.16.0 (`sportTeamIds`): Add favourite's search, once the server has its golden (an older checkout has none).
        if routes["sports-names-search"] != nil {
            let names = try decode(SportNameSearch.self, "sports-names-search"); mark("sports-names-search")
            try expect(!names.results.isEmpty && names.results.allSatisfy { !$0.name.isEmpty && !$0.league.isEmpty && !$0.sport.isEmpty },
                       "sports-names-search: rows with a name, league and sport")
        }

        let unlisted = Set(routes.keys).subtracting(decoded).subtracting(notModelled.keys)
        try expect(unlisted.isEmpty, "every golden answer is decoded or named as not modelled; new: \(unlisted.sorted())")
        return count
    }
}
