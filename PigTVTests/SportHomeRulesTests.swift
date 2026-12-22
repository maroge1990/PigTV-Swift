import XCTest
import SwiftUI
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// 1.14.0 (SPEC-sport-home.md, Mock 4, Mock 5 B, Q1, Q2, Q5): the Apple TV and iPad Sport home's three columns as pure
/// rules, over `sport-front-0381.json` at its `now`: the Packers live (followed), the NBA live (a later start), the Chiefs
/// to come, the F1 race to come (followed, no sides), the cricket on air with no status, a finished Packers game. Before
/// 1.14.0 none of these existed (the home was the banner carousel, the live row and the sport chips).
@MainActor
final class SportHomeRulesTests: XCTestCase {
    static let packersLive = "espn:football/nfl:401"
    static let nba = "espn:basketball/nba:1"
    static let chiefs = "espn:football/nfl:406"
    static let f1 = "espn:racing/f1:1"
    static let packersFinished = "espn:football/nfl:405"

    private func front(_ change: (inout [String: Any]) -> Void = { _ in },
                       games edit: (inout [[String: Any]]) -> Void = { _ in }) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        var games = json["games"] as? [[String: Any]] ?? []
        edit(&games)
        json["games"] = games
        change(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private static func edit(_ games: inout [[String: Any]], _ id: String, _ change: (inout [String: Any]) -> Void) {
        for index in games.indices where games[index]["id"] as? String == id { change(&games[index]) }
    }

    private func recording(_ json: String) throws -> Recording { try JSONDecoder().decode(Recording.self, from: Data(json.utf8)) }

    // MARK: Columns

    func testLiveNowPutsFollowedGamesFirstThenTheMostRecentStart() throws {
        let f = try front()
        XCTAssertEqual(SportHomeRules.live(f).map(\.id), [Self.packersLive, Self.nba], "the followed Packers lead")
        let unfollowed = try front(games: { Self.edit(&$0, Self.packersLive) { $0["followed"] = false } })
        XCTAssertEqual(SportHomeRules.live(unfollowed).map(\.id), [Self.nba, Self.packersLive],
                       "without a follow, the most recent start first (the row's order)")
    }

    func testComingUpIsEveryGameToComeSoonestFirstWithNothingLiveOrFinished() throws {
        let f = try front()
        XCTAssertEqual(SportHomeRules.comingUp(f).map(\.id), [Self.chiefs, Self.f1])
    }

    func testComingUpHasNoTwelveHourCutButTheFeedsOwnHorizon() throws {
        let f = try front(games: { Self.edit(&$0, Self.chiefs) { $0["start"] = (($0["start"] as? Double) ?? 0) + 6 * 86_400_000 } })
        XCTAssertEqual(SportHomeRules.comingUp(f).map(\.id), [Self.f1, Self.chiefs], "a game six days on is still listed")
    }

    // Codex 1.14.0 R1 (medium): a quiet league's next-round fixture has no press or hold action, so Coming up leaves it out.
    func testComingUpLeavesOutNextRoundFixtures() throws {
        let f = try front(games: { Self.edit(&$0, Self.chiefs) { $0["nextRound"] = true } })
        XCTAssertEqual(SportHomeRules.comingUp(f).map(\.id), [Self.f1])
    }

    // Codex 1.14.0 R1 (medium): a Top Shelf link to a game past the three cards opens its column's list.
    func testATopShelfLinkLandsOnItsCardElseItsList() throws {
        let f = try front()
        let live = SportHomeRules.live(f), comingUp = SportHomeRules.comingUp(f)
        XCTAssertEqual(SportHomeRules.revealTarget(Self.nba, live: live, comingUp: comingUp), .card(.liveNow))
        XCTAssertEqual(SportHomeRules.revealTarget(Self.f1, live: live, comingUp: comingUp), .card(.comingUp))
        XCTAssertNil(SportHomeRules.revealTarget(Self.packersFinished, live: live, comingUp: comingUp))
        let many = Array(repeating: live[1], count: 3) + [live[0]]
        XCTAssertEqual(SportHomeRules.revealTarget(Self.packersLive, live: many, comingUp: comingUp), .list(.liveNow),
                       "the fourth live game: the live list")
        let fourth = Array(repeating: comingUp[0], count: 3) + [comingUp[1]]
        XCTAssertEqual(SportHomeRules.revealTarget(Self.f1, live: [], comingUp: fourth), .list(.comingUp),
                       "the fourth game: its list")
    }

    // Screenshot check vs Mock 4: Coming up's day reads "Fri 5 Mar" (no comma, day before month) in any region.
    func testComingUpsDayReadsLikeTheMock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = 1_772_713_800_000.0 // Thu 5 Mar 2026 12:30 UTC
        XCTAssertEqual(SportHomeRules.when(start, calendar: calendar).day, "Thu 5 Mar")
    }

    // Codex 1.14.0 R2 (high): the first arrival from the tab bar goes on to the first live game.
    func testFocusArrivingFromTheTabBarGoesOnToTheFirstLiveGame() {
        let first = "sport.home.liveNow.g1"
        XCTAssertEqual(SportHomeRules.arrivalFocus(from: nil, to: "sport.home.catchUp.901", first: first), first)
        XCTAssertNil(SportHomeRules.arrivalFocus(from: nil, to: first, first: first), "already there")
        XCTAssertNil(SportHomeRules.arrivalFocus(from: "sport.home.catchUp.901", to: "sport.home.catchUp.902", first: first),
                     "a move within the page")
        XCTAssertNil(SportHomeRules.arrivalFocus(from: nil, to: "sport.home.catchUp.901", first: nil), "nothing to go to")
    }

    // Codex 1.14.0 R2 (medium): a Catch up card plays its own recording, never another copy of the game.
    func testACatchUpPressPlaysOnlyTheRecordingPressed() throws {
        let rows = try [
            recording(#"{"id":1,"title":"Copy A","status":"completed","gameId":"g","started_at":100}"#),
            recording(#"{"id":2,"title":"Copy B","status":"completed","gameId":"g","started_at":200}"#),
        ]
        XCTAssertEqual(SportHomeRules.playable(rows, recordingId: 1, exact: true).map(\.id), [1])
        XCTAssertEqual(SportHomeRules.playable(rows, recordingId: 3, exact: true).map(\.id), [], "deleted elsewhere: nothing")
        XCTAssertEqual(SportHomeRules.playable(rows, recordingId: 3, exact: false).map(\.id), [1, 2], "a banner: any copy")
    }

    // Codex 1.14.0 R1 (medium): a refresh that empties the open list closes it; a sport that has gone drops its filter.
    func testAnOpenListAfterARefresh() {
        XCTAssertEqual(SportHomeRules.listAfterRefresh(sport: nil, available: ["Football"], count: 2), .keep)
        XCTAssertEqual(SportHomeRules.listAfterRefresh(sport: "Football", available: ["Football"], count: 2), .keep)
        XCTAssertEqual(SportHomeRules.listAfterRefresh(sport: "Cricket", available: ["Football"], count: 2), .allSports)
        XCTAssertEqual(SportHomeRules.listAfterRefresh(sport: "Football", available: [], count: 0), .close)
    }

    func testTheHomeShowsThreeCardsAColumn() {
        XCTAssertEqual(SportHomeRules.shown(Array(1...7)), [1, 2, 3])
        XCTAssertEqual(SportHomeRules.shown([1, 2]), [1, 2], "fewer when there are fewer")
        XCTAssertFalse(SportHomeRules.opens(count: 0), "an empty heading opens nothing")
        XCTAssertTrue(SportHomeRules.opens(count: 1))
    }

    func testCatchUpIsUnwatchedOrPartlyWatchedSportRecordingsNewestFirst() throws {
        let rows = try [
            recording(#"{"id":1,"title":"News","status":"completed","started_at":100}"#),
            recording(#"{"id":2,"title":"Packers v Bears","status":"completed","gameId":"g2","started_at":200}"#),
            recording(#"{"id":3,"title":"Old game","status":"completed","gameId":"g3","started_at":300,"watched":true}"#),
            recording(#"{"id":4,"title":"Part","status":"completed","gameId":"g4","started_at":400,"position_sec":600,"duration_sec":7200}"#),
            recording(#"{"id":5,"title":"On now","status":"recording","gameId":"g5","started_at":500,"watch_live":true}"#),
            recording(#"{"id":6,"title":"On now, no start","status":"recording","gameId":"g6","started_at":600}"#),
            recording(#"{"id":7,"title":"Failed","status":"failed","gameId":"g7","started_at":700}"#),
        ]
        XCTAssertEqual(SportHomeRules.catchUp(rows).map(\.id), [5, 4, 2],
                       "not a game's, watched, not playable from its start or failed: left out")
        XCTAssertEqual(SportHomeRules.catchUp(rows) { $0.id == 4 }.map(\.id), [5, 2], "one waiting on its Undo is left out")
    }

    func testFirstFocusIsTheFirstLiveGameElseCatchUpElseComingUp() throws {
        let f = try front()
        let rows = [try recording(#"{"id":9,"title":"G","status":"completed","gameId":"g"}"#)]
        XCTAssertEqual(SportHomeRules.firstFocus(catchUp: rows, live: SportHomeRules.live(f), comingUp: SportHomeRules.comingUp(f)),
                       "sport.home.liveNow.\(Self.packersLive)")
        XCTAssertEqual(SportHomeRules.firstFocus(catchUp: rows, live: [], comingUp: SportHomeRules.comingUp(f)), "sport.home.catchUp.9")
        XCTAssertEqual(SportHomeRules.firstFocus(catchUp: [], live: [], comingUp: SportHomeRules.comingUp(f)),
                       "sport.home.comingUp.\(Self.chiefs)")
        XCTAssertNil(SportHomeRules.firstFocus(catchUp: [], live: [], comingUp: []))
    }

    // MARK: Marks (Q1 A)

    func testWillRecordIsTheRoseRingAndRecordingNowTheDotNeverWords() throws {
        let f = try front(games: {
            Self.edit(&$0, Self.chiefs) { $0["recording"] = ["scheduleId": 4, "status": "scheduled"] }
            Self.edit(&$0, Self.packersLive) { $0["recording"] = ["scheduleId": 5, "status": "recording"] }
        })
        XCTAssertEqual(SportHomeRules.mark(try XCTUnwrap(f.game(Self.chiefs)), waiting: false), .willRecord)
        XCTAssertEqual(SportHomeRules.mark(try XCTUnwrap(f.game(Self.packersLive)), waiting: false), .recording)
        XCTAssertEqual(SportHomeRules.mark(try XCTUnwrap(f.game(Self.f1)), waiting: true), .willRecord,
                       "a rule waiting for its listing will record")
        XCTAssertNil(SportHomeRules.mark(try XCTUnwrap(f.game(Self.f1)), waiting: false))
        XCTAssertEqual(PigRecordingState.willRecord.shape, .ring)
        XCTAssertEqual(PigRecordingState.colourRole(overVideo: false), "pigAccent", "rose, never red")
    }

    // MARK: Scores and spoilers

    func testLiveCardsShowEachSidesScore() throws {
        let f = try front()
        let scores = try XCTUnwrap(SportHomeRules.scores(try XCTUnwrap(f.game(Self.packersLive)), in: f, hidden: false))
        XCTAssertEqual(scores.map(\.value), ["7", "3"])
    }

    func testNoScoreIsShownWhereTheFrontPageWithholdsIt() throws {
        let f = try front()
        let game = try XCTUnwrap(f.game(Self.packersLive))
        XCTAssertNil(SportHomeRules.scores(game, in: f, hidden: true), "the account hides scores")
        let spoilerFree = try front { $0["spoilerFree"] = true }
        XCTAssertNil(SportHomeRules.scores(try XCTUnwrap(spoilerFree.game(Self.packersLive)), in: spoilerFree, hidden: false),
                     "the answer hides them")
        let noFeed = try front { $0["scores"] = "unavailable" }
        XCTAssertNil(SportHomeRules.scores(try XCTUnwrap(noFeed.game(Self.packersLive)), in: noFeed, hidden: false),
                     "no scores feed: no score at all")
        XCTAssertTrue(SportHomePage.scoresHidden(preference: true, front: f), "the page's decision: the account's choice")
        XCTAssertTrue(SportHomePage.scoresHidden(preference: false, front: spoilerFree), "or the answer's")
        XCTAssertFalse(SportHomePage.scoresHidden(preference: false, front: f))
    }

    func testACricketScoreShowsItsCurrentInningsWithTheOversApart() {
        XCTAssertEqual(SportHomeRules.score("326/4 & 120/2 (35.2 ov)"), .init(value: "120/2", overs: "35.2 ov"))
        XCTAssertEqual(SportHomeRules.score("287/5 (84.2 ov)"), .init(value: "287/5", overs: "84.2 ov"))
        XCTAssertEqual(SportHomeRules.score("24"), .init(value: "24", overs: nil))
        XCTAssertEqual(SportHomeRules.score(""), .init(value: "–", overs: nil), "a side yet to bat")
    }

    // MARK: Cards' words

    func testTopLineIsTheCompetitionAndAStageButNeverALeagueRound() throws {
        let labels = ["NFL": "National Football League"]
        let f = try front(games: {
            Self.edit(&$0, Self.chiefs) { $0["stage"] = "Round 20" }
            Self.edit(&$0, Self.f1) { $0["stage"] = "Quarter-finals" }
        })
        XCTAssertEqual(SportHomeRules.topLine(try XCTUnwrap(f.game(Self.chiefs)), labels: labels),
                       .init(competition: "National Football League", stage: nil))
        XCTAssertEqual(SportHomeRules.topLine(try XCTUnwrap(f.game(Self.f1)), labels: labels).stage, "Quarter-finals")
    }

    func testASingleEventShowsItsTitleAndSession() throws {
        let f = try front()
        let lines = SportHomeRules.eventLines(try XCTUnwrap(f.game(Self.f1)))
        XCTAssertEqual(lines.subtitle, "Race")
        XCTAssertFalse(lines.title.isEmpty)
    }

    func testCatchUpCardTakesTheGamesWordsElseTheRecordingsOwnNeverInvented() throws {
        let f = try front()
        let known = try recording(#"{"id":1,"title":"Packers v Bears","status":"completed","gameId":"espn:football/nfl:405"}"#)
        let card = SportHomeRules.catchUpCard(known, front: f, labels: ["NFL": "NFL"])
        XCTAssertEqual(card.competition, "NFL")
        XCTAssertEqual(card.sides.count, 2, "the game's sides")
        XCTAssertEqual(card.bottom, .unwatched)

        let gone = try recording(#"{"id":2,"title":"Cricket: Australia v England","status":"completed","gameId":"gone","teams":[{"name":"Australia"},{"name":"England"}]}"#)
        let goneCard = SportHomeRules.catchUpCard(gone, front: f, labels: [:])
        XCTAssertNil(goneCard.competition, "#448 item 11: never the recording's title (the match-up) top left")
        XCTAssertEqual(goneCard.sides.map(\.name), ["Australia", "England"])
        XCTAssertNil(goneCard.stage, "no stage without the game")
        XCTAssertEqual(goneCard.fill, .league, "an older server: no colours, the league look as before")

        let bare = try recording(#"{"id":3,"title":"UFC Fight Night","status":"completed","gameId":"gone","channel_name":"Main Event"}"#)
        let bareCard = SportHomeRules.catchUpCard(bare, front: f, labels: [:])
        XCTAssertNil(bareCard.competition)
        XCTAssertEqual(bareCard.title, "UFC Fight Night")
        XCTAssertEqual(bareCard.subtitle, "Main Event")
    }

    /// Item 11 (1.21.0, Mark): a Catch up card still being recorded says so (the Recordings page's red "Recording" with
    /// the rose dot) and its press asks Watch from start or Watch from live, as the Recordings page does. Fails before
    /// 1.21.0: the corner was the length whatever the status, and the press played from the start with no choice.
    func testACatchUpCardStillRecordingSaysSoAndAsksStartOrLive() throws {
        let f = try front()
        let now = try recording(#"{"id":4,"title":"Packers v Bears","status":"recording","watch_live":true,"gameId":"espn:football/nfl:405","duration_sec":3600}"#)
        let card = SportHomeRules.catchUpCard(now, front: f, labels: [:])
        XCTAssertTrue(card.recordingNow)
        XCTAssertEqual(SportHomeRules.catchUpCorner(card), .live(status: "Recording", mark: .recording))
        XCTAssertTrue(SportHomeSpeech.catchUp(card).contains("Recording"), "VoiceOver says it too")
        XCTAssertEqual(SportHomeRules.catchUpLiveChoice(now, asks: true), [.watchFromStart, .watchFromLive])
        XCTAssertEqual(SportHomeRules.catchUpLiveChoice(now, asks: true)?.map(\.title), ["Watch from start", RecordingLiveEdge.title])
        XCTAssertNil(SportHomeRules.catchUpLiveChoice(now, asks: false), "the iPhone and the banners play from the start")

        let done = try recording(#"{"id":5,"title":"Packers v Bears","status":"completed","gameId":"espn:football/nfl:405","duration_sec":3600}"#)
        let doneCard = SportHomeRules.catchUpCard(done, front: f, labels: [:])
        XCTAssertFalse(doneCard.recordingNow)
        XCTAssertEqual(SportHomeRules.catchUpCorner(doneCard), .length(doneCard.length))
        XCTAssertNil(SportHomeRules.catchUpLiveChoice(done, asks: true), "a finished one: Watch as before")
    }

    /// Item 11, Codex R1 (medium): the choice is checked against the recording's fresh copy: one that finished while the
    /// card was up plays as a finished recording (Watch), never "from live" from its beginning. Fails before the fix:
    /// the card always opened the recording player with `fromLive`.
    func testAWatchFromLiveChoiceOnARecordingThatHasFinishedPlaysItAsFinished() throws {
        let now = try recording(#"{"id":4,"title":"Packers v Bears","status":"recording","watch_live":true,"gameId":"espn:football/nfl:405"}"#)
        XCTAssertEqual(SportHomeRules.liveChoicePlay(fromLive: true, fresh: now), .recordingPlayer(fromLive: true))
        XCTAssertEqual(SportHomeRules.liveChoicePlay(fromLive: false, fresh: now), .recordingPlayer(fromLive: false))
        let done = try recording(#"{"id":4,"title":"Packers v Bears","status":"completed","gameId":"espn:football/nfl:405"}"#)
        XCTAssertEqual(SportHomeRules.liveChoicePlay(fromLive: true, fresh: done), .finished, "finished meanwhile: Watch")
        let failed = try recording(#"{"id":4,"title":"Packers v Bears","status":"failed","gameId":"espn:football/nfl:405"}"#)
        XCTAssertEqual(SportHomeRules.liveChoicePlay(fromLive: true, fresh: failed), .gone, "nothing to play: nothing")
        XCTAssertEqual(SportHomeRules.liveChoicePlay(fromLive: true, fresh: nil), .gone, "deleted meanwhile: nothing")
        // Fix check (medium): the list is one asked for the choice, never the app's 55 s one.
        XCTAssertLessThanOrEqual(SportHomeRules.choiceMaxAge, 1)
    }

    /// Fails before 1.20.1 (#448 items 6, 10, 11): once the game had left the front page, `catchUpCard` took nothing from
    /// the recording but its sides' names and logos: `league` was nil (no line art, no league tint), the top left was the
    /// recording's title (the match-up) and the surface the league gradient. Server 3.15.0's row `league`, `sport` and
    /// each side's `color`/`alternateColor` now give the competition, the line art and the T4 team tint.
    func testCatchUpCardWithoutAFrontGameTakesTheRowsLeagueSportAndColours() throws {
        let f = try front()
        let row = try recording(#"""
            {"id":7,"title":"Arsenal v Man United","status":"completed","gameId":"gone","duration_sec":9600,
             "league":"EPL","sport":"Football",
             "teams":[{"name":"Arsenal","logo":null,"color":"ef0107","alternateColor":"ffffff"},
                      {"name":"Man United","color":"da291c","alternateColor":7}]}
            """#)
        XCTAssertEqual(row.teams?.sides.last?.color, "da291c")
        XCTAssertNil(row.teams?.sides.last?.alternateColor, "a colour of another type is left out, never the side")
        let card = SportHomeRules.catchUpCard(row, front: f, labels: ["EPL": "Premier League"])
        XCTAssertEqual(card.competition, "Premier League", "the league's label, never the match-up")
        XCTAssertEqual(card.league, "EPL")
        XCTAssertEqual(card.sport, "Football")
        XCTAssertEqual(card.length, "2 h 40 min", "the top right: the total length")
        XCTAssertEqual(SportHomeRules.lineArt(league: card.league, sport: card.sport, compact: false), "Football")
        guard case .sides = card.fill else { return XCTFail("two team colours tint the recording's card (T4)") }
        XCTAssertEqual(card.fill, SportCardTint.fill(sides: [.init(color: "ef0107", alternateColor: "ffffff"),
                                                            .init(color: "da291c")], league: "EPL"))

        // Only the sport known: it is the top left.
        let sportOnly = try recording(#"{"id":8,"title":"Australian Open","status":"completed","gameId":"gone","sport":"Golf"}"#)
        XCTAssertEqual(SportHomeRules.catchUpCard(sportOnly, front: f, labels: [:]).competition, "Golf")
    }

    func testAPartlyWatchedRecordingSaysTimeLeftAndTotal() throws {
        let part = try recording(#"{"id":4,"title":"Test","status":"completed","gameId":"g","position_sec":7800,"duration_sec":23400}"#)
        guard case .progress(let left, let total, let fraction) = SportHomeRules.bottom(part) else { return XCTFail("progress") }
        XCTAssertEqual(left, "4 h 20 min left")
        XCTAssertEqual(total, "6 h 30 min total")
        XCTAssertEqual(fraction, 7800.0 / 23400.0, accuracy: 0.001)
        XCTAssertEqual(SportHomeRules.duration(3600), "1 h")
        XCTAssertEqual(SportHomeRules.duration(20), "1 min")
    }

    // MARK: All live games (Mock 5 B)

    func testTheListFiltersBySportAndPutsFollowingFirst() throws {
        let f = try front()
        let base = SportFrontBannerRules.tvRow(f).live
        XCTAssertEqual(SportHomeRules.filtered(base, sport: nil, order: .startTime, in: f).map(\.id), [Self.nba, Self.packersLive])
        XCTAssertEqual(SportHomeRules.filtered(base, sport: nil, order: .followingFirst, in: f).map(\.id),
                       [Self.packersLive, Self.nba])
        let sport = SportFrontLayout.sport(of: "NBA", in: f)
        XCTAssertEqual(SportHomeRules.filtered(base, sport: sport, order: .followingFirst, in: f).map(\.id), [Self.nba])
        XCTAssertEqual(SportHomeRules.gamesCount(15), "15 games")
        XCTAssertEqual(SportHomeRules.gamesCount(1), "1 game")
    }

    func testTheListNeverBecomesAPage() {
        XCTAssertNil(SportListCardRules.layout(count: 60), "sport pages keep their page past 45")
        let layout = SportListCardRules.layout(count: 60, unbounded: true)
        XCTAssertEqual(layout?.columns, 3)
        XCTAssertEqual(layout?.scrolls, true)
        XCTAssertEqual(SportListCardRules.layout(count: 15, unbounded: true)?.scrolls, false, "3 x 5 fits unscrolled")
    }

    // MARK: Layout

    /// #448 (Codex R2, medium): a narrow iPad window (split view, Stage Manager) put three fixed-size cards across 335 pt,
    /// about 101 pt each: no room for a team name. Each family now has a least card width (`minimumWidth`: paddings,
    /// badge, gap, a 100 pt name, a two-figure score) and fewer cards go across below it (3, 2, 1), on the home and in
    /// the All live games pop-up; a landscape window too narrow for three lanes stacks them. Every full-screen layout
    /// (13-inch and 11-inch, both orientations) keeps exactly today's columns and card widths, and no type size follows
    /// the width. Fails on 752: `minimumWidth`, `fittingColumns`, `perRow` and the grid's `columns` did not exist (three
    /// across at any width).
    func testANarrowIPadWindowPutsFewerCardsAcrossAndFullScreenIsUnchanged() {
        typealias R = SportLiveGridRules
        XCTAssertEqual(R.home(.pad13).minimumWidth, 258)
        XCTAssertEqual(R.home(.pad11).minimumWidth, 237)
        XCTAssertEqual(R.sizes(.pad13).minimumWidth, 251)
        XCTAssertEqual(R.sizes(.pad11).minimumWidth, 229)
        XCTAssertEqual(R.fittingColumns(width: 335, gap: 16, minimum: 237), 1)
        XCTAssertEqual(R.fittingColumns(width: 500, gap: 16, minimum: 237), 2)
        XCTAssertEqual(R.fittingColumns(width: 794, gap: 16, minimum: 237), 3)
        XCTAssertEqual(R.fittingColumns(width: 100, gap: 16, minimum: 237), 1, "never fewer than one")

        // The pop-up: full screen as today (three across at Board F's widths), narrow windows fewer.
        for (width, height, card) in [(1376.0, 1032.0, 416.0), (1210.0, 834.0, 364.0), (1032.0, 1376.0, 301.0),
                                      (834.0, 1194.0, 238.0), (820.0, 1180.0, 234.0)] {
            let grid = R.pad(screenWidth: width, screenHeight: height, count: 12)
            XCTAssertEqual(grid.columns, 3, "\(width) x \(height): three across, as before")
            XCTAssertEqual(grid.columnWidth, card, "\(width) x \(height): the same card width")
            XCTAssertEqual(grid.rows, 4)
            XCTAssertEqual(grid.sizes, R.sizes(grid.device), "the sizes never follow the width")
        }
        // A grid 500 pt wide (the window less the pop-up's margins and padding): two across; 335: one.
        let five = R.pad(screenWidth: 500 + 2 * R.padMargin + 2 * R.padPadding(.pad11), screenHeight: 1194, count: 12,
                         fillsScreen: false)
        XCTAssertEqual(five.width, 500)
        XCTAssertEqual(five.columns, 2)
        XCTAssertEqual(five.rows, 6)
        XCTAssertGreaterThanOrEqual(five.columnWidth, R.sizes(.pad11).minimumWidth)
        let three = R.pad(screenWidth: 335 + 2 * R.padMargin + 2 * R.padPadding(.pad11), screenHeight: 1194, count: 12,
                          fillsScreen: false)
        XCTAssertEqual(three.columns, 1)
        XCTAssertEqual(three.rows, 12)
        XCTAssertEqual(three.sizes, R.sizes(.pad11))
        XCTAssertEqual(R.tv(count: 12).columns, 3, "the Apple TV as before")

        #if os(iOS)
        // The home: full screen as today. Landscape: three lanes side by side; portrait: stacked, three across.
        let thirteen = SportHomeLayout.make(width: 1328, height: 908, portrait: false, device: .pad13)
        XCTAssertFalse(thirteen.stacked)
        XCTAssertEqual(thirteen.cardWidth, 432)
        let eleven = SportHomeLayout.make(width: 1154, height: 710, portrait: false, device: .pad11)
        XCTAssertFalse(eleven.stacked)
        XCTAssertEqual(eleven.cardWidth, 374)
        for (width, height, device, card) in [(984.0, 1252.0, R.Device.pad13, 317.0), (794.0, 1070.0, R.Device.pad11, 254.0),
                                              (780.0, 1056.0, R.Device.pad11, 249.0)] {
            let layout = SportHomeLayout.make(width: width, height: height, portrait: true, device: device)
            XCTAssertTrue(layout.stacked)
            XCTAssertEqual(layout.perRow, 3, "\(width): three across, as before")
            XCTAssertEqual(layout.across(span: 1), 3)
            XCTAssertEqual(layout.cardWidth, card)
            XCTAssertEqual(layout.metrics.fixed, R.home(device), "the sizes never follow the width")
        }
        // A split view's 500 pt: two across; 335 pt: one. Each card keeps the family's least width.
        let half = SportHomeLayout.make(width: 500, height: 1070, portrait: true, device: .pad11, fillsScreen: false)
        XCTAssertEqual(half.perRow, 2)
        XCTAssertEqual(half.across(span: 1), 2)
        XCTAssertEqual(half.cardWidth, 242)
        let narrow = SportHomeLayout.make(width: 335, height: 1070, portrait: true, device: .pad11, fillsScreen: false)
        XCTAssertEqual(narrow.perRow, 1)
        XCTAssertEqual(narrow.cardWidth, 335)
        XCTAssertTrue(narrow.scrolls, "nine cards one above another: the page scrolls")
        // A landscape window too narrow for three lanes stacks them.
        let short = SportHomeLayout.make(width: 660, height: 420, portrait: false, device: .pad11, fillsScreen: false)
        XCTAssertTrue(short.stacked)
        XCTAssertEqual(short.perRow, 2)
        XCTAssertGreaterThanOrEqual(short.cardWidth, R.home(.pad11).minimumWidth)
        #endif
    }

    /// #448 (Codex fix check): a full-screen iPad mini in portrait (744 x 1133) is narrower than the least card width
    /// (224 pt home cards against 237, 208 pt pop-up cards against 229), yet it is the whole screen: it keeps today's
    /// three across, as every full-screen iPad does. Only a window narrower than its screen (split view, Stage Manager)
    /// puts fewer across; the same widths in such a window still do. Fails on 754: the cut-off was by width alone, so
    /// the mini dropped to two across (`fillsScreen` and `SportWindow` did not exist).
    func testAFullScreenIPadMiniKeepsThreeAcrossOnlyANarrowerWindowPutsFewer() throws {
        typealias R = SportLiveGridRules
        let mini = R.pad(screenWidth: 744, screenHeight: 1133, count: 12)
        XCTAssertEqual(mini.columns, 3, "the full screen: three across, as today")
        XCTAssertEqual(mini.columnWidth, 208)
        XCTAssertEqual(mini.sizes, R.sizes(.pad11))
        XCTAssertEqual(R.pad(screenWidth: 744, screenHeight: 1133, count: 12, fillsScreen: false).columns, 2,
                       "the same width in a narrower window (Stage Manager on a larger iPad): two")
        XCTAssertEqual(R.pad(screenWidth: 335 + 2 * R.padMargin + 2 * R.padPadding(.pad11), screenHeight: 1194, count: 12,
                             fillsScreen: false).columns, 1)
        XCTAssertEqual(R.pad(screenWidth: 1133, screenHeight: 744, count: 12).columns, 3, "the mini in landscape")

        // Full screen or not, by the window against its screen (within a point); no screen known: full.
        XCTAssertTrue(SportWindow.fillsScreen(window: 744, screen: 744))
        XCTAssertTrue(SportWindow.fillsScreen(window: 743.5, screen: 744))
        XCTAssertFalse(SportWindow.fillsScreen(window: 507, screen: 1032), "a split view")
        XCTAssertFalse(SportWindow.fillsScreen(window: 744, screen: 1376), "a Stage Manager window")
        XCTAssertTrue(SportWindow.fillsScreen(window: 335, screen: nil))

        #if os(iOS)
        // The home: the mini's portrait content (744 less 20 a side) three across at 224, as today; the same width in a
        // narrower window two across.
        let home = SportHomeLayout.make(width: 704, height: 1009, portrait: true, device: .pad11)
        XCTAssertEqual(home.perRow, 3)
        XCTAssertEqual(home.cardWidth, 224)
        XCTAssertEqual(home.metrics.fixed, R.home(.pad11))
        XCTAssertEqual(SportHomeLayout.make(width: 704, height: 1009, portrait: true, device: .pad11, fillsScreen: false).perRow, 2)
        XCTAssertFalse(SportHomeLayout.make(width: 1093, height: 609, portrait: false, device: .pad11).stacked,
                       "the mini in landscape: three lanes side by side")
        // And the narrow cases: 500 pt two across, 335 pt one, a short landscape window stacked.
        XCTAssertEqual(SportHomeLayout.make(width: 500, height: 1070, portrait: true, device: .pad11, fillsScreen: false).perRow, 2)
        XCTAssertEqual(SportHomeLayout.make(width: 335, height: 1070, portrait: true, device: .pad11, fillsScreen: false).perRow, 1)
        XCTAssertTrue(SportHomeLayout.make(width: 660, height: 420, portrait: false, device: .pad11, fillsScreen: false).stacked)
        // The views pass whether the window is the screen.
        let page = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(page.contains("fillsScreen: fills)"))
        XCTAssertTrue(page.contains("fillsScreen: SportWindow.fillsScreen(width: Double(proxy.size.width)))"))
        #endif
    }

    func testTheAppleTVPageFitsOneScreenAndTheIPadStacksInPortrait() {
        let tv = SportHomeLayout.make(width: 1760, height: 940, portrait: false)
        XCTAssertFalse(tv.stacked)
        XCTAssertLessThanOrEqual(3 * tv.cardWidth + 2 * tv.gap, 1760)
        // Codex 1.14.0 R2 (medium): a column is heading, gap, then its cards with gaps between, and the bottom margin.
        // #432: then a gap and the lane's button.
        let rows = Double(tv.rows)
        XCTAssertLessThanOrEqual(tv.headingHeight + (rows + 1) * SportHomeLayout.cardGap + rows * tv.cardHeight
                                 + SportHomeLayout.button + SportHomeLayout.bottom, 940)
        let portrait = SportHomeLayout.make(width: 984, height: 1276, portrait: true)
        XCTAssertTrue(portrait.stacked)
        // Three sections of heading, gap, cards, gap, button; two gaps between them; the bottom margin.
        XCTAssertLessThanOrEqual(3 * (portrait.headingHeight + 2 * SportHomeLayout.cardGap + portrait.cardHeight
                                      + SportHomeLayout.button) + 2 * SportHomeLayout.cardGap + SportHomeLayout.bottom, 1276)
    }

    // MARK: Line art (#424 item 5)

    /// Every home card draws its sport's line art (all 14 sports, through the league); a compact live tile draws none.
    /// Fails before 1.19.0: no card drew line art (no `lineArt` rule; `SportHomeCardSurface` drew only the tint).
    func testHomeCardsDrawTheirSportsLineArtAndCompactTilesNone() throws {
        let leagues = ["AFL": "Australian football", "EPL": "Football", "BBL": "Cricket", "NRL": "Rugby league",
                       "Super Rugby": "Rugby union", "NBA": "Basketball", "NFL": "American football", "NHL": "Ice hockey",
                       "MLB": "Baseball", "F1": "Motorsport", "ATP Tour": "Tennis", "PGA Tour": "Golf", "UFC": "Combat",
                       "Super Netball": "Netball"]
        XCTAssertEqual(Set(leagues.values), Set(SportLineArtData.strokes.keys), "all 14 drawings are reachable")
        for (league, sport) in leagues {
            XCTAssertEqual(SportHomeRules.lineArt(league: league, compact: false), sport, league)
            XCTAssertNil(SportHomeRules.lineArt(league: league, compact: true), "\(league): a compact tile draws none")
        }
        XCTAssertNil(SportHomeRules.lineArt(league: nil, compact: false), "a recording whose game has gone: no league")
        XCTAssertNil(SportHomeRules.lineArt(league: "Darts", compact: false), "a sport with no drawing")
        // The page passes the answer's sport (the league itself when the answer names none): the league still decides.
        let f = try front()
        let packers = try XCTUnwrap(f.game(Self.packersLive))
        XCTAssertEqual(SportHomeRules.lineArt(league: packers.league, sport: SportFrontLayout.sport(of: packers.league, in: f),
                                              compact: false), "American football")
        XCTAssertEqual(SportHomeRules.lineArt(league: "EPL", sport: "Cricket", compact: false), "Cricket",
                       "a sport with a drawing wins")
    }

    // MARK: The sparse home (#426 item 7)

    /// Mark's rule: no Catch up -> Live now takes two lanes (up to 6) when more than one lane's worth is live; else Live
    /// now stays one lane and Coming up takes two (up to 6); only games to come is the six-slot Coming up grid. Fails
    /// before 1.19.0: the three lanes were fixed (no `lanes`), so an empty Catch up kept its lane with its words and Live
    /// now stopped at 3.
    func testWithNothingToCatchUpOnLiveNowOrComingUpTakesTwoLanes() {
        typealias Lane = SportHomeRules.Lane
        let dense = [Lane(column: .catchUp, span: 1, limit: 3), Lane(column: .liveNow, span: 1, limit: 3),
                     Lane(column: .comingUp, span: 1, limit: 3)]
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 2, live: 9, comingUp: 9, rows: 3), dense, "something to catch up on")
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 0, comingUp: 0, rows: 3), dense,
                       "nothing at all: the empty state or each lane's words, as before")
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 7, comingUp: 2, rows: 3),
                       [Lane(column: .liveNow, span: 2, limit: 6), Lane(column: .comingUp, span: 1, limit: 3)])
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 4, comingUp: 0, rows: 3),
                       [Lane(column: .liveNow, span: 3, limit: 9)], "only live games: Live now fills the page")
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 3, comingUp: 8, rows: 3),
                       [Lane(column: .liveNow, span: 1, limit: 3), Lane(column: .comingUp, span: 2, limit: 6)],
                       "3 or fewer live: Coming up grows")
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 0, comingUp: 5, rows: 3),
                       [Lane(column: .comingUp, span: 3, limit: 9)], "only games to come: Coming up fills the page")
        // Four rows (13-inch iPad): one lane holds 4, two hold 8.
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 5, comingUp: 1, rows: 4).first,
                       Lane(column: .liveNow, span: 2, limit: 8))
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 4, comingUp: 1, rows: 4).first,
                       Lane(column: .liveNow, span: 1, limit: 4))
        // Mark, 19 Dec 2026: only one lane left fills the page, every slot (fails before: Live now kept its lane with its
        // words and Coming up stopped at 6, or 8 on four rows).
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 0, comingUp: 12, rows: 4), [Lane(column: .comingUp, span: 3, limit: 12)])
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 0, comingUp: 1, rows: 3), [Lane(column: .comingUp, span: 3, limit: 9)])
        XCTAssertEqual(SportHomeRules.lanes(catchUp: 0, live: 10, comingUp: 0, rows: 4), [Lane(column: .liveNow, span: 3, limit: 12)])
        // Every plan is three card widths.
        for plan in [(0, 7, 2), (0, 2, 7), (1, 1, 1), (0, 0, 3), (0, 3, 0)] {
            XCTAssertEqual(SportHomeRules.lanes(catchUp: plan.0, live: plan.1, comingUp: plan.2, rows: 3).map(\.span).reduce(0, +), 3)
        }
    }

    /// A two-lane column fills left to right, then down, up to its cut; portrait rows are three across.
    func testATwoLaneColumnFillsItsGrid() {
        let games = (1...8).map { "g\($0)" }
        XCTAssertEqual(SportHomeRules.grid(games, limit: 6, across: 2), [["g1", "g2"], ["g3", "g4"], ["g5", "g6"]])
        XCTAssertEqual(SportHomeRules.grid(Array(games.prefix(3)), limit: 6, across: 2), [["g1", "g2"], ["g3"]])
        XCTAssertEqual(SportHomeRules.grid(games, limit: 3, across: 1), [["g1"], ["g2"], ["g3"]])
        XCTAssertEqual(SportHomeRules.grid(games, limit: 6, across: 3), [["g1", "g2", "g3"], ["g4", "g5", "g6"]])
        let layout = SportHomeLayout.make(width: 1760, height: 893, portrait: false)
        XCTAssertEqual(layout.laneWidth(span: 2), 2 * layout.cardWidth + layout.gap)
        XCTAssertLessThanOrEqual(layout.laneWidth(span: 2) + layout.gap + layout.laneWidth(span: 1), 1760)
        XCTAssertEqual(layout.across(span: 2), 2)
        XCTAssertEqual(SportHomeLayout.make(width: 984, height: 1276, portrait: true).across(span: 2), 3)
    }

    // MARK: Lane buttons and rows (#432, Boards A and B)

    /// #432 (A2): each lane ends with a full-width button that opens its list; Live now's has no count (the heading has
    /// it). Fails before 1.19.0: there were no buttons (the headings "Catch up 3 ›" opened the lists), so no
    /// `buttonTitle`, `buttonID` or `SportHomeLayout.button` existed and the cards took the button's room.
    func testEachLaneEndsWithItsButton() {
        XCTAssertEqual(SportHomeRules.Column.catchUp.buttonTitle, "All recordings")
        XCTAssertEqual(SportHomeRules.Column.liveNow.buttonTitle, "All live games", "no count on the live button")
        XCTAssertEqual(SportHomeRules.Column.comingUp.buttonTitle, "All coming up", "Mark 19 Dec 04:12Z: matches All recordings and All live games")
        XCTAssertEqual(SportHomeRules.buttonID(.liveNow), "sport.home.button.liveNow")
        XCTAssertFalse(SportHomeRules.opens(count: 0), "an empty lane has its words and no button")
        #if os(tvOS)
        XCTAssertEqual(SportHomeLayout.button, 66, "A2: the pack's 66")
        // The Apple TV's room under the tab bar (today's cards were 261 high in it): cards shorter by the button and a gap.
        let tv = SportHomeLayout.make(width: 1760, height: 893, portrait: false)
        XCTAssertEqual(tv.rows, 3, "A2: three rows on the Apple TV")
        XCTAssertEqual(tv.cardHeight, 233, accuracy: 4, "A2: cards about 236 (were 261)")
        #else
        XCTAssertEqual(SportHomeLayout.button, 44, "B2: 44-high bars")
        #endif
    }

    /// #432 (B2): four rows when the room leaves a four-row card at least `fourRowMinimum` high, from the size alone.
    /// Fails before 1.19.0: `perColumn` was a fixed 3 everywhere (no `rows` rule, no `SportHomeLayout.rows`).
    func testFourRowsOnlyWhereTheRoomAllows() {
        XCTAssertEqual(SportHomeRules.rows(fourRowCardHeight: 185, allowsFour: true), 4, "13-inch landscape")
        XCTAssertEqual(SportHomeRules.rows(fourRowCardHeight: 135, allowsFour: true), 3, "11-inch landscape keeps three")
        XCTAssertEqual(SportHomeRules.rows(fourRowCardHeight: 185, allowsFour: false), 3, "the Apple TV keeps three")
        #if os(iOS)
        // Room inside the margins (24 / 20) and under the content top (100): 13-inch 1376 x 1032, 11-inch 1210 x 834.
        let thirteen = SportHomeLayout.make(width: 1376 - 48, height: 1032 - 100, portrait: false)
        XCTAssertEqual(thirteen.rows, 4)
        XCTAssertEqual(thirteen.cardHeight, 188, accuracy: 4, "B2: cards about 188")
        let eleven = SportHomeLayout.make(width: 1210 - 40, height: 834 - 100, portrait: false)
        XCTAssertEqual(eleven.rows, 3)
        // A stale notice (44) above the columns still leaves the 13-inch its four rows.
        XCTAssertEqual(SportHomeLayout.make(width: 1328, height: 932 - 44, portrait: false).rows, 4)
        XCTAssertEqual(SportHomeLayout.make(width: 984, height: 1276, portrait: true).rows, 3, "portrait: three across")
        #endif
        // The fourth game is on the card on a four-row lane, in the list otherwise.
        let games = (1...5).map { "g\($0)" }
        XCTAssertEqual(SportHomeRules.shown(games, limit: 4), ["g1", "g2", "g3", "g4"])
        XCTAssertEqual(SportHomeRules.shown(games), ["g1", "g2", "g3"])
    }

    /// #432 item 15 (B2): a Live now card's two rows fill its height on the iPad (13-inch: badges 50, names 26, scores
    /// 40). Fails before 1.19.0: the rows took `base` shares (badge 0.16, name 0.11, score 0.14 of 185: 30 / 20 / 26)
    /// and there was no `liveBadge`.
    func testLiveNowRowsFillTheCardOnTheIPad() {
        let card = SportHomeCardMetrics(width: 432, height: 185)
        #if os(iOS)
        XCTAssertEqual(card.liveBadge, 50, accuracy: 1)
        XCTAssertEqual(card.liveName, 26, accuracy: 1)
        XCTAssertEqual(card.liveScore, 40, accuracy: 1)
        // The two rows and the top line fit inside the card's padding.
        XCTAssertLessThanOrEqual(2 * max(card.liveBadge, card.liveScore * 1.2) + card.topLine * 1.25 + 2 * card.padding,
                                 card.height)
        // A narrow portrait card is capped by its width, never below the shared sizes.
        let narrow = SportHomeCardMetrics(width: 317, height: 286)
        XCTAssertLessThanOrEqual(narrow.liveBadge, 317 * 0.16)
        XCTAssertGreaterThanOrEqual(narrow.liveName, narrow.name)
        #else
        XCTAssertEqual(card.liveBadge, card.badge, "A2: the Apple TV's card keeps its sizes")
        XCTAssertEqual(card.liveName, card.name)
        XCTAssertEqual(card.liveScore, card.score)
        #endif
    }

    /// #448 items 8/18 (1.20.1, Board E2): one card family per device, the same fixed set on Live now, Coming up and
    /// Catch up whatever the lane's card size (badge · name · score · corner: Apple TV 60 · 31 · 44 · 23, iPad 13
    /// 56 · 28 · 40 · 16.5, iPad 11 48 · 25 · 34 · 15.5; bar 7 / 6 / 5). Fails before 1.20.1: there was no
    /// `SportLiveGridRules.home`, the home's sizes followed the card (`base`; live rows by `liveRow`), a recording's and a
    /// game to come's rows were drawn smaller than a live card's, and the bar was `base`'s share.
    func testTheHomeCardFamilyIsOneFixedSetPerDevice() {
        let table: [(SportLiveGridRules.Device, [Double], (Double, Double, Double), Double, Double, Double)] = [
            (.tv, [60, 31, 44, 23], (18, 22, 18), 20, 24, 7),
            (.pad13, [56, 28, 40, 16.5], (12, 18, 12), 14, 17.5, 6),
            (.pad11, [48, 25, 34, 15.5], (11, 16, 11), 13, 16.5, 5),
        ]
        for (device, sizes, padding, overs, session, bar) in table {
            let set = SportLiveGridRules.home(device)
            XCTAssertEqual([set.badge, set.name, set.score, set.topLine], sizes, "\(device)")
            XCTAssertTrue(set.spread, "\(device): rows evenly spaced, the same places on every kind")
            for (width, height) in [(575.0, 236.0), (419.0, 188.0), (370.0, 198.0), (317.0, 300.0)] {
                let layout = SportHomeLayout(stacked: false, cardWidth: width, cardHeight: height, gap: 16, headingHeight: 44,
                                             family: set)
                let m = layout.metrics
                XCTAssertEqual(Double(m.liveBadge), sizes[0], "\(device) \(width) x \(height): badge on every kind")
                XCTAssertEqual(Double(m.liveName), sizes[1])
                XCTAssertEqual(Double(m.liveScore), sizes[2])
                XCTAssertEqual(Double(m.topLine), sizes[3], "the corner text")
                XCTAssertEqual([Double(m.padding), Double(m.sidePadding), Double(m.bottomPadding)],
                               [padding.0, padding.1, padding.2])
                XCTAssertEqual(Double(m.overs), overs)
                XCTAssertEqual(Double(m.subtitle), session, "a single event's session line")
                XCTAssertEqual(Double(m.title), sizes[1], "a single event's title at the name size")
                XCTAssertEqual(Double(m.logoHeight), sizes[0], "a competition logo as tall as a badge")
                XCTAssertEqual(Double(m.logoWidth), (sizes[0] * 1.6).rounded(), "up to 1.6 badges wide")
                XCTAssertEqual(Double(m.bar), bar)
                XCTAssertTrue(m.spread)
            }
        }
        XCTAssertEqual(SportHomeLayout.make(width: 1328, height: 932, portrait: false, device: .pad13).metrics.fixed,
                       SportLiveGridRules.home(.pad13))
        XCTAssertNil(SportHomeLayout.make(width: 1328, height: 932, portrait: false).metrics.fixed, "no device: derived")
    }

    /// #448 (Codex R1, medium): in a short window (an iPad's 1/3 split, a short Stage Manager window) every device's card
    /// keeps its family's least height, so both side rows are whole, and the page scrolls; a full screen is unchanged.
    /// Fails on 747: the cards went down to 120 pt, under the 11-inch family's 138 with no gaps, so the second row was
    /// clipped (`minimumHeight`, `rowsFit` and `scrolls` did not exist).
    func testAHomeCardKeepsBothRowsInAShortWindow() {
        XCTAssertFalse(SportLiveGridRules.home(.pad11).rowsFit(height: 120), "the 11-inch card at 120 pt clipped its second row")
        XCTAssertTrue(SportLiveGridRules.home(.pad11).rowsFit(height: 138))
        // Room (width, height) under the tab bar inside the margins: a 1/3 split 500 pt tall (upright), a short landscape
        // window, a very short wide one.
        let windows: [(width: Double, height: Double, portrait: Bool)] = [(335, 400, true), (660, 400, false), (1170, 300, false)]
        for device in SportLiveGridRules.Device.allCases {
            let set = SportLiveGridRules.home(device)
            XCTAssertTrue(set.rowsFit(height: set.minimumHeight), "\(device): both rows fit at the least height")
            XCTAssertGreaterThanOrEqual(set.minimumHeight, 120)
            for window in windows {
                let layout = SportHomeLayout.make(width: window.width, height: window.height, portrait: window.portrait,
                                                  device: device)
                let place = "\(device) \(window.width) x \(window.height)"
                XCTAssertGreaterThanOrEqual(layout.cardHeight, set.minimumHeight, "\(place): never under the family's least")
                XCTAssertTrue(set.rowsFit(height: layout.cardHeight), "\(place): both rows whole")
                XCTAssertTrue(layout.scrolls, "\(place): the page scrolls instead")
            }
            let room = device == .tv ? (1760.0, 893.0) : (1170.0, 734.0)
            let full = SportHomeLayout.make(width: room.0, height: room.1, portrait: false, device: device)
            XCTAssertFalse(full.scrolls, "\(device): a full screen does not scroll")
            XCTAssertTrue(set.rowsFit(height: full.cardHeight))
        }
        XCTAssertEqual(SportHomeLayout.minimumCardHeight(nil), 120, "derived sizes: 120 as before")
    }

    /// #448 (E2): no words on a recording's foot, only the bar: an unwatched recording is an empty track.
    func testARecordingsFootIsTheBarAlone() {
        XCTAssertEqual(SportHomeRules.barFraction(.unwatched), 0)
        XCTAssertEqual(SportHomeRules.barFraction(.progress(left: "1 h left", total: "2 h total", fraction: 0.5)), 0.5)
        XCTAssertEqual(SportHomeRules.barFraction(.progress(left: "", total: "", fraction: 1.4)), 1)
    }

    // MARK: Competition logos (server 3.10.0, C-R)

    func testACardTakesItsCompetitionLogoOnlyAsALogoCachePath() throws {
        let f = try front(games: {
            Self.edit(&$0, Self.f1) { $0["competitionLogo"] = "/api/logo/abc123" }
            Self.edit(&$0, Self.chiefs) { $0["competitionLogo"] = "https://a.espncdn.com/i/leaguelogos/nfl.png" }
            Self.edit(&$0, Self.nba) { $0["competitionLogo"] = 42 }
        })
        XCTAssertEqual(f.game(Self.f1)?.cachedCompetitionLogo, "/api/logo/abc123")
        XCTAssertNil(f.game(Self.chiefs)?.cachedCompetitionLogo, "never a source URL")
        XCTAssertNotNil(f.game(Self.nba), "a malformed logo drops the logo, never the card")
        XCTAssertNil(f.game(Self.nba)?.cachedCompetitionLogo)
        XCTAssertNil(f.game(Self.packersLive)?.cachedCompetitionLogo, "absent from an older server")
    }

    /// #448 item 3 (1.20.1): one fallback chain wherever a Sport home card or My favourites draws a badge: the team logo,
    /// else the competition's logo, else our line art for the sport, never initials. Fails before 1.20.1: `SportBadge`
    /// fell back to a monogram disc (no `SportBadgeRules`, no `SportBadgeFallback`), and My favourites drew nothing.
    func testABadgeWithNoTeamLogoFallsBackToTheCompetitionThenTheLineArtNeverInitials() {
        let full = SportBadgeFallback(competitionLogo: "/api/logo/f1", sport: "Motorsport")
        func choice(_ logo: String?, decoded: Bool = false, failed: Bool = false, _ fallback: SportBadgeFallback?,
                    competition: Bool = false, competitionFailed: Bool = false) -> SportBadgeRules.Choice {
            SportBadgeRules.choice(logo: logo, decoded: decoded, failed: failed, fallback: fallback,
                                   competitionDecoded: competition, competitionFailed: competitionFailed)
        }
        XCTAssertEqual(choice("/api/logo/a", decoded: true, full), .logo)
        XCTAssertEqual(choice("/api/logo/a", full), .nothing, "loading: no flash of the next one")
        XCTAssertEqual(choice("/api/logo/a", failed: true, full, competition: true), .competition, "a failed logo")
        XCTAssertEqual(choice(nil, full, competition: true), .competition, "a driver: the F1 logo")
        XCTAssertEqual(choice(nil, full, competitionFailed: true), .lineArt, "no competition logo: the line art")
        XCTAssertEqual(choice(nil, SportBadgeFallback(competitionLogo: nil, sport: "Golf")), .lineArt, "golf")
        XCTAssertEqual(choice(nil, SportBadgeFallback(competitionLogo: nil, sport: nil)), .nothing, "never initials")
        XCTAssertEqual(choice(nil, nil), .monogram, "the sport pages keep their monogram")
        XCTAssertEqual(full.wide, 1.6, "Board E: up to 1.6 badges wide")
        // The line art as a badge: the whole drawing inside the badge's square.
        for sport in ["Golf", "Motorsport", "Football"] {
            let path = SportLineArtRules.badgePath(sport, side: 56)
            XCTAssertNotNil(path, sport)
            let box = path?.boundingRect ?? .zero
            XCTAssertGreaterThanOrEqual(box.minX, 0, sport)
            XCTAssertGreaterThanOrEqual(box.minY, 0, sport)
            XCTAssertLessThanOrEqual(box.maxX, 56.001, sport)
            XCTAssertLessThanOrEqual(box.maxY, 56.001, sport)
            XCTAssertEqual(max(box.width, box.height), 56 * SportLineArtRules.badgeShare, accuracy: 0.5, sport)
        }
        XCTAssertNil(SportLineArtRules.badgePath("Curling", side: 56), "no drawing: nothing")
    }

    /// #448 item 3: a league's competition logo comes from the front page's cards of that league, never another's.
    func testALeaguesCompetitionLogoComesFromItsCardsOnTheFront() throws {
        let f = try front(games: {
            Self.edit(&$0, Self.f1) { $0["competitionLogo"] = "/api/logo/f1series" }
        })
        let league = try XCTUnwrap(f.game(Self.f1)?.league)
        XCTAssertEqual(SportHomeRules.competitionLogo(league: league, in: f.games), "/api/logo/f1series")
        XCTAssertEqual(SportHomeRules.competitionLogo(league: league.lowercased(), in: f.games), "/api/logo/f1series")
        XCTAssertNil(SportHomeRules.competitionLogo(league: "NBA", in: f.games), "no NBA card carries one")
        XCTAssertNil(SportHomeRules.competitionLogo(league: nil, in: f.games))
    }

    /// #463: a favourite with no badge of its own takes the competition logo its follow carries (C-R
    /// `follows[].competitionLogo`), so an F1 driver has F1's logo with no race on the front page. Fails before
    /// 1.21.0: the follows' logo was never decoded and only the front page's cards were looked at (line art).
    func testAFavouritesCompetitionLogoComesFromTheFollowsBeforeTheCards() throws {
        let follows = try JSONDecoder().decode([SportFront.Follow].self, from: Data(#"""
        [{"league":"F1","name":"Max Verstappen","logo":null,"competitionLogo":"/api/logo/f1series","state":"none","gameId":null,"start":null},
         {"league":"AFL","name":"Fremantle","logo":null,"competitionLogo":"/api/logo/afl","state":"none","gameId":null,"start":null},
         {"league":"AFL","name":"Geelong","logo":null,"state":"none","gameId":null,"start":null},
         {"league":"NBA","name":"Celtics","logo":null,"competitionLogo":"https://a.espncdn.com/nba.png","state":"none","gameId":null,"start":null}]
        """#.utf8))
        XCTAssertEqual(follows.first?.cachedCompetitionLogo, "/api/logo/f1series")
        XCTAssertEqual(SportHomeRules.competitionLogo(league: "F1", name: "Max Verstappen", follows: follows, games: []),
                       "/api/logo/f1series", "no race on the front: the follow's")
        XCTAssertEqual(SportHomeRules.competitionLogo(league: "AFL", name: "Geelong", follows: follows, games: []),
                       "/api/logo/afl", "its follow has none: another follow's of the league")
        XCTAssertNil(SportHomeRules.competitionLogo(league: "NBA", name: "Celtics", follows: follows, games: []),
                     "never a raw address: the line art")
        let f = try front(games: { Self.edit(&$0, Self.f1) { $0["competitionLogo"] = "/api/logo/f1cards" } })
        let league = try XCTUnwrap(f.game(Self.f1)?.league)
        XCTAssertEqual(SportHomeRules.competitionLogo(league: league, name: "Lando Norris", follows: [], games: f.games),
                       "/api/logo/f1cards", "no follow carries one (an older server): the front page's cards")
        XCTAssertNil(SportHomeRules.competitionLogo(league: nil, name: "Max Verstappen", follows: follows, games: f.games))
    }

    // MARK: Apple TV clock (Q5 C)

    func testTheClockSitsTopRightCentredOnTheTabBar() {
        let frame = PigTabClockLayout.frame(bar: CGRect(x: 560, y: 60, width: 800, height: 64), screenWidth: 1920,
                                            size: CGSize(width: 125.4, height: 45.2))
        XCTAssertEqual(frame.maxX, 1920 - 80, accuracy: 1)
        XCTAssertEqual(frame.midY, 92, accuracy: 1)
        let date = Date(timeIntervalSince1970: 1_793_410_062)
        let text = PigTabClockLayout.text(date, locale: Locale(identifier: "en_AU"), timeZone: TimeZone(identifier: "Australia/Sydney")!)
        XCTAssertEqual(text, text.lowercased())
        XCTAssertFalse(text.contains(":62"))
        XCTAssertLessThanOrEqual(PigTabClockLayout.untilNextMinute(date), 60)
    }
}
