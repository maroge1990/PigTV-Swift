import XCTest
import SwiftUI
import Combine
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// #334 (D-67): a live play started from Sport lists the other live games in the player (not the channels). The list is
/// built from the Sport front page's answer: under way or on air with a channel, followed first, each group in the
/// answer's order; scores follow D-66 (hidden when the household hides them, when the game is recording, without the
/// scores feed, or when none came: fail closed); a game is chosen on its preferred channel.
@MainActor
final class PlayerGamesTests: XCTestCase {
    private static let now = Date().timeIntervalSince1970 * 1000

    private static func channel(_ id: String, _ name: String) -> [String: Any] {
        ["sourceId": 1, "id": id, "name": name]
    }

    private static func game(_ id: String, league: String = "NFL", status: String = "live", followed: Bool = false,
                             competitors: [[String: Any]]? = nil, scores: [String]? = ["7", "3"],
                             channels: [[String: Any]]? = nil, recording: [String: Any]? = nil,
                             onAir: Bool? = nil, freshness: String = "fresh", start: Double = now - 600_000) -> [String: Any] {
        var game: [String: Any] = [
            "id": id, "league": league, "title": "Game \(id)", "start": start, "status": status,
            "freshness": freshness, "progress": ["clock": "5:00", "period": 2],
            "availability": "matched", "broadcastStatus": "on-tv",
            "channels": channels ?? [channel("ch-\(id)", "Channel \(id)")], "events": [], "canWatch": true,
            "competitors": competitors ?? [["id": "1", "name": "Green Bay Packers", "logo": "/api/logo/gb"],
                                           ["id": "2", "name": "Chicago Bears"]],
            "followed": followed,
        ]
        if let scores { game["scores"] = scores }
        if let recording { game["recording"] = recording }
        if let onAir { game["onAir"] = onAir }
        return game
    }

    private static func front(_ games: [[String: Any]], spoilerFree: Bool = false, scores: String = "fresh") throws -> SportFront {
        let json: [String: Any] = ["now": now, "spoilerFree": spoilerFree, "scores": scores, "sports": [], "follows": [],
                                   "rails": [], "games": games]
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: Which games, in which order

    func testOnlyGamesUnderWayOrOnAirWithAChannelAreListed() throws {
        let front = try Self.front([
            Self.game("live"), Self.game("break", status: "break"), Self.game("suspended", status: "suspended"),
            Self.game("onair", status: "scheduled", onAir: true),
            Self.game("later", status: "scheduled", start: Self.now + 600_000), Self.game("done", status: "finished"),
            Self.game("nochannel", channels: []),
        ])
        XCTAssertEqual(PlayerGames.list(front, hidden: false).map(\.id), ["live", "break", "suspended", "onair"])
        XCTAssertEqual(PlayerGames.list(nil, hidden: false), [], "no answer yet: no games")
    }

    func testFollowedGamesComeFirstThenTheRestEachInTheAnswersOrder() throws {
        let front = try Self.front([
            Self.game("a"), Self.game("b", followed: true), Self.game("c"), Self.game("d", followed: true),
        ])
        XCTAssertEqual(PlayerGames.list(front, hidden: false).map(\.id), ["b", "d", "a", "c"])
    }

    // MARK: Scores (D-66)

    func testScoresShowWhenNothingHidesThem() throws {
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g")]), hidden: false).first)
        XCTAssertEqual(row.sides?.map(\.score), ["7", "3"])
        XCTAssertFalse(row.recording)
    }

    func testTheHouseholdsHideScoresHidesThem() throws {
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g")]), hidden: true).first)
        XCTAssertEqual(row.sides?.map(\.score), [nil, nil])
        let answer = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g")], spoilerFree: true), hidden: false).first)
        XCTAssertEqual(answer.sides?.map(\.score), [nil, nil], "the answer's own switch hides too")
    }

    func testARecordingGameShowsRecordingAndNoScore() throws {
        for recording: [String: Any] in [["scheduleId": 4, "status": "recording"], ["scheduleId": 4, "status": "scheduled"],
                                         ["status": 7]] {
            let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", recording: recording)]), hidden: false).first)
            XCTAssertTrue(row.recording, "\(recording)")
            XCTAssertEqual(row.sides?.map(\.score), [nil, nil], "a game being recorded never shows its score: \(recording)")
        }
    }

    func testScoresFailClosed() throws {
        let noFeed = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g")], scores: "unavailable"), hidden: false).first)
        XCTAssertEqual(noFeed.sides?.map(\.score), [nil, nil], "without the scores feed")
        let none = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", scores: nil)]), hidden: false).first)
        XCTAssertEqual(none.sides?.map(\.score), [nil, nil], "the server sent none")
        let stale = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", freshness: "stale")]), hidden: false).first)
        XCTAssertEqual(stale.sides?.map(\.score), [nil, nil], "a stale game")
        let one = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", scores: ["7"])]), hidden: false).first)
        XCTAssertEqual(one.sides?.map(\.score), [nil, nil], "not one per side")
    }

    /// The account's preference unknown counts as hidden (F1PageModel.hidesSpoilers): the models as they are before the
    /// preferences have been read.
    func testUnknownPreferenceHidesScores() throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let browse = BrowseModel(client: try server.client())
        browse.sportFront.setFixture(try Self.front([Self.game("g")]))
        XCTAssertTrue(browse.f1Page.hidesSpoilers, "control: the preference is not known yet")
        let row = try XCTUnwrap(PlayerGames.current(front: browse.sportFront, preferences: browse.f1Page).first)
        XCTAssertEqual(row.sides?.map(\.score), [nil, nil])
    }

    /// Codex review of 478 (finding F): the touch panel's header (its section pills and "· N live") and its rows come
    /// from one snapshot of the observed Sport model. A refresh that turns a pre-game fixture live tells the observers
    /// (`objectWillChange`, which `PlayerGamesReader` follows) and the snapshot then has the Live games pill and the new
    /// count.
    func testARefreshThatTurnsAPreGameLiveReachesTheHeader() throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let browse = BrowseModel(client: try server.client())
        var later = Self.game("later", status: "scheduled")
        later["start"] = Self.now + 600_000
        browse.sportFront.setFixture(try Self.front([Self.game("g"), later]))
        func header() -> (sections: [PlayerListSection], live: Int) {
            let games = PlayerGames.current(front: browse.sportFront, preferences: browse.f1Page)
            let playing = PlayerGames.playing(games, eventID: "g", channelID: nil)
            return (PlayerGames.sections(games, playing: playing, gameChannels: []), PlayerGames.liveCount(games))
        }
        XCTAssertEqual(header().sections, [], "control: before the refresh only the game playing is listed")
        XCTAssertEqual(header().live, 1)
        var told = 0
        let watch = browse.sportFront.objectWillChange.sink { _ in told += 1 }
        defer { watch.cancel() }
        browse.sportFront.setFixture(try Self.front([Self.game("g"), Self.game("later")]))
        XCTAssertGreaterThan(told, 0, "the refresh tells the observers, so the reader redraws the header with the rows")
        XCTAssertEqual(header().sections, [.liveGames], "the Live games pill appears")
        XCTAssertEqual(header().live, 2, "the live count follows the refreshed rows")
    }

    // MARK: Team codes, races

    func testTheCodeIsTheAbbreviationElseTheFirstThreeLetters() throws {
        let front = try Self.front([Self.game("g", competitors: [
            ["id": "1", "name": "Green Bay Packers", "abbreviation": "GB"],
            ["id": "2", "name": "St. Kilda", "abbreviation": ""],
        ]), Self.game("h", competitors: [
            ["id": "3", "name": "Bears", "abbreviation": 12],
            ["id": "4", "name": "49ers"],
        ])])
        let rows = PlayerGames.list(front, hidden: false)
        XCTAssertEqual(rows.map(\.id), ["g", "h"], "a malformed abbreviation never drops the game")
        XCTAssertEqual(rows[0].sides?.map(\.code), ["GB", "STK"])
        XCTAssertEqual(rows[1].sides?.map(\.code), ["BEA", "49E"])
        XCTAssertEqual(rows[0].sides?.map(PlayerGames.monogram), ["GB", "STK"], "the badge's disc shows the code, not \"GP\"")
    }

    func testARaceHasItsTitleAndClockButNoScoreBug() throws {
        let front = try Self.front([Self.game("f1", league: "F1", competitors: [], scores: nil),
                                    Self.game("one", league: "AFL", competitors: [["id": "1", "name": "Solo"]])])
        let rows = PlayerGames.list(front, hidden: false)
        XCTAssertEqual(rows.map(\.id), ["f1", "one"])
        XCTAssertNil(rows[0].sides)
        XCTAssertEqual(rows[0].title, "Game f1")
        XCTAssertFalse(rows[0].clock.isEmpty)
        XCTAssertNil(rows[1].sides, "not two competitors")
    }

    func testTheClockIsWhereTheGameIsUpTo() throws {
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g")]), hidden: false).first)
        XCTAssertEqual(row.clock, "Q2 5:00")
    }

    // Q7 C, S1, N7 (D-85): the row's status column is the clock in red with the dot while the game is under way (grey, no
    // dot, for coverage on air before play), then "League · channel", or "League · Watching" for the game playing.
    func testALiveGamesClockIsRedWithADot() throws {
        let games = PlayerGames.list(try Self.front([Self.game("g"), Self.game("pre", status: "scheduled", onAir: true)]),
                                     hidden: false)
        let live = try XCTUnwrap(games.first { $0.id == "g" })
        XCTAssertTrue(live.live)
        XCTAssertEqual(live.status(playing: false), SportSkeletonStatus(text: "Q2 5:00", tone: .live, detail: "NFL · Channel g"))
        XCTAssertEqual(live.status(playing: true).detail, "Watching · NFL", "Codex 465 (6): Watching leads, never truncated away")
        let pre = try XCTUnwrap(games.first { $0.id == "pre" })
        XCTAssertFalse(pre.live, "N7: on air before play is not live")
        XCTAssertEqual(pre.status(playing: false).tone, .upcoming)
    }

    // Codex review of 465 (finding 3): the mark follows the schedule status: a ring when set, the words while waiting,
    // filled only while it captures; scores stay withheld for every status.
    func testTheRecordingMarkFollowsTheScheduleStatus() throws {
        func row(_ status: String) throws -> PlayerGame {
            try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", recording: ["scheduleId": 4, "status": status])]),
                                           hidden: false).first)
        }
        XCTAssertEqual(try row("scheduled").recordingMark, .willRecord)
        XCTAssertEqual(try row("scheduled").recordingWords, "Set to record")
        XCTAssertNil(try row("waiting").recordingMark)
        XCTAssertEqual(try row("waiting").recordingWords, "Waiting to record")
        XCTAssertEqual(try row("waiting").status(playing: false).detail, "NFL · Channel g",
                       "Codex 478 (E): the channel stays in the status column")
        XCTAssertEqual(try row("waiting").waitingLine, "Waiting to record")
        XCTAssertNil(try row("scheduled").waitingLine)
        XCTAssertEqual(try row("recording").recordingMark, .recording)
        XCTAssertEqual(try row("recording").recordingWords, "Recording")
        for status in ["scheduled", "waiting", "recording"] { XCTAssertEqual(try row(status).sides?.map(\.score), [nil, nil]) }
    }

    // Codex review of 465 (finding 5): staggered airings: the status column names the channel airing it now.
    func testTheStatusNamesTheChannelAiringItNow() throws {
        var ended = Self.channel("a", "Early Channel")
        ended["start"] = Self.now - 7_200_000
        ended["end"] = Self.now - 60_000
        var on = Self.channel("b", "Late Channel")
        on["start"] = Self.now - 1_800_000
        on["end"] = Self.now + 3_600_000
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", channels: [ended, on])]), hidden: false).first)
        XCTAssertEqual(row.channel, "Late Channel")
        XCTAssertEqual(row.status(playing: false).detail, "NFL · Late Channel")
        // Codex review of 478 (finding E): a waiting schedule keeps the playable channel in the status column and says
        // it waits on its own line.
        let waiting = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", channels: [ended, on],
                                                                                 recording: ["scheduleId": 4, "status": "waiting"])]),
                                                     hidden: false).first)
        XCTAssertEqual(waiting.status(playing: false).detail, "NFL · Late Channel")
        XCTAssertEqual(waiting.waitingLine, "Waiting to record")
        XCTAssertEqual(waiting.recordingWords, "Waiting to record")
    }

    // Codex review of 465 (finding 6): coverage before play fits the 124 pt touch column.
    func testThePreGameStatusIsShort() {
        XCTAssertEqual(PlayerGame.statusText("On air · starts 3:10 pm", live: false), "Starts 3:10 pm")
        XCTAssertEqual(PlayerGame.statusText("LIVE", live: true), "Live")
        XCTAssertEqual(PlayerGame.statusText("Q4 0:17", live: true), "Q4 0:17")
    }

    // Codex review of 465 (finding 7, rule 48): the server sport order within each group; feed order for ties and
    // without an order. Opposite orders give opposite lists (the player and Top Shelf share PlayerGames.list).
    func testTheServersSportOrderOrdersEachGroup() throws {
        let front = try Self.front([Self.game("nfl1"), Self.game("afl1", league: "AFL"), Self.game("nfl2"),
                                    Self.game("f-afl", league: "AFL", followed: true), Self.game("f-nfl", followed: true)])
        XCTAssertEqual(PlayerGames.list(front, hidden: false).map(\.id), ["f-afl", "f-nfl", "nfl1", "afl1", "nfl2"])
        XCTAssertEqual(PlayerGames.list(front, hidden: false, sportOrder: ["NFL", "AFL"]).map(\.id),
                       ["f-nfl", "f-afl", "nfl1", "nfl2", "afl1"])
        XCTAssertEqual(PlayerGames.list(front, hidden: false, sportOrder: ["AFL", "NFL"]).map(\.id),
                       ["f-afl", "f-nfl", "afl1", "nfl1", "nfl2"])
        XCTAssertEqual(PlayerGames.list(front, hidden: false, sportOrder: []).map(\.id), ["f-afl", "f-nfl", "nfl1", "afl1", "nfl2"])
    }

    // S4 (D-85): a followed side takes the star after its name and the row the follow tint.
    func testAFollowedSideIsMarked() throws {
        var game = Self.game("g", followed: true)
        game["followedSides"] = [1]
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([game]), hidden: false).first)
        XCTAssertEqual(row.followedSides, [1])
        XCTAssertEqual(PlayerGameRow.sides(row).map(\.followed), [false, true])
    }

    // MARK: The playing row, the notice, selection

    func testThePlayingRowAndWhetherThereIsAnotherGame() throws {
        let front = try Self.front([Self.game("a"), Self.game("b", channels: [Self.channel("x", "X"), Self.channel("y", "Y")])])
        let rows = PlayerGames.list(front, hidden: false)
        XCTAssertEqual(PlayerGames.playing(rows, eventID: "b", channelID: nil), 1, "the event the play began with")
        XCTAssertEqual(PlayerGames.playing(rows, eventID: "gone", channelID: "1:y"), 1, "else the game on the channel")
        XCTAssertEqual(PlayerGames.playing(rows, eventID: nil, channelID: "1:ch-a"), 0)
        XCTAssertNil(PlayerGames.playing(rows, eventID: nil, channelID: "1:z"))
        XCTAssertEqual(PlayerGames.sections(rows, playing: 0, gameChannels: []), [.liveGames])
        let alone = PlayerGames.list(try Self.front([Self.game("a")]), hidden: false)
        XCTAssertEqual(PlayerGames.sections(alone, playing: 0, gameChannels: []), [], "only this game live: no list")
        XCTAssertEqual(PlayerGames.sections([], playing: nil, gameChannels: []), [])
        XCTAssertEqual(PlayerGames.sections(alone, playing: nil, gameChannels: []), [.liveGames],
                       "a live game that is not the one playing")
        XCTAssertEqual(PlayerGames.noOthers, "No other games live")
        XCTAssertEqual(PlayerGames.header, "Live games")
    }

    /// Mark, 8 Dec 2026: the live games and the game's other channels are two lists, no longer one list with the channels
    /// on top. Each is a section only when it has somewhere to go; the TV opens on Live games (else Other channels), and
    /// Left/Right goes to the other one only when it has somewhere to go.
    func testTheLiveGamesAndTheGamesOtherChannelsAreSeparateLists() throws {
        let rows = PlayerGames.list(try Self.front([Self.game("a"), Self.game("b")]), hidden: false)
        let alone = Array(rows.prefix(1))
        let two = [Channel(rawID: "x", sourceId: 1, name: "X", logo: nil, category: nil, now: nil, next: nil),
                   Channel(rawID: "y", sourceId: 1, name: "Y", logo: nil, category: nil, now: nil, next: nil)]

        let both = PlayerGames.sections(rows, playing: 0, gameChannels: two)
        XCTAssertEqual(both, [.liveGames, .otherChannels], "two lists, Live games on the left")
        XCTAssertEqual(PlayerGames.openingSection(both), .liveGames, "the TV opens on the live games")
        XCTAssertEqual(PlayerGames.openingSection(both, preferred: .otherChannels), .otherChannels)
        XCTAssertEqual(PlayerGames.neighbour(of: .liveGames, step: 1, in: both), .otherChannels, "Right: Other channels")
        XCTAssertNil(PlayerGames.neighbour(of: .liveGames, step: -1, in: both), "Left from the first tab stays put")
        XCTAssertEqual(PlayerGames.neighbour(of: .otherChannels, step: -1, in: both), .liveGames, "Left: Live games")
        XCTAssertNil(PlayerGames.neighbour(of: .otherChannels, step: 1, in: both))

        let channelsOnly = PlayerGames.sections(alone, playing: 0, gameChannels: two)
        XCTAssertEqual(channelsOnly, [.otherChannels], "no other game live: only the game's channels")
        XCTAssertEqual(PlayerGames.openingSection(channelsOnly), .otherChannels)
        XCTAssertNil(PlayerGames.neighbour(of: .otherChannels, step: -1, in: channelsOnly), "Left/Right stays put")

        let gamesOnly = PlayerGames.sections(rows, playing: 0, gameChannels: [])
        XCTAssertEqual(gamesOnly, [.liveGames], "a game on one channel has no Other channels list")
        XCTAssertNil(PlayerGames.neighbour(of: .liveGames, step: 1, in: gamesOnly))

        XCTAssertNil(PlayerGames.openingSection(PlayerGames.sections(alone, playing: 0, gameChannels: [])),
                     "nowhere to go: the list stays closed (noOthers)")

        // Codex review of #373: the last other game ends while Live games is open: the heading still shows it (it is
        // what is drawn) and Other channels beside it, which Right still reaches.
        XCTAssertEqual(PlayerGames.tabs(open: .liveGames, available: channelsOnly), [.liveGames, .otherChannels])
        XCTAssertEqual(PlayerGames.neighbour(of: .liveGames, step: 1, in: channelsOnly), .otherChannels)
        XCTAssertEqual(PlayerGames.tabs(open: .otherChannels, available: []), [.otherChannels])
    }

    #if os(iOS)
    /// Mark, 8 Dec 2026: the iPad's side panel is progressively transparent, as the TV's list is: full behind the rows'
    /// text, then fading to clear past them; Reduce Transparency keeps the solid panel.
    func testTheIPadPanelFadesIntoThePicture() {
        let stops = PlayerPanelBackdrop.fade(solidTo: PlayerSidePanel.solidTo).stops
        XCTAssertEqual(stops.first?.location, 0)
        XCTAssertEqual(stops.last?.location, 1)
        XCTAssertEqual(stops.last?.color, .clear, "the trailing edge is clear")
        XCTAssertGreaterThan(PlayerSidePanel.backdropWidth, PlayerSidePanel.rowsWidth, "the fade runs on past the rows")
        let solidWidth = PlayerSidePanel.backdropWidth * PlayerSidePanel.solidTo
        let atRowsEnd = 1 - (PlayerSidePanel.rowsWidth - solidWidth) / (PlayerSidePanel.backdropWidth - solidWidth)
        XCTAssertGreaterThanOrEqual(atRowsEnd, 0.82, "the rows' trailing edge sits on at least 82 % of the panel (§7)")
    }
    #endif

    /// Selecting a game plays its preferred channel (the first) with no picker, and the player stays in games mode; a play
    /// from the TV Guide, and the end of the play, list channels again.
    func testSelectingAGamePlaysItsPreferredChannelAndKeepsTheGamesList() async throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        let rows = browse.guide.prefix(4).map { ["sourceId": $0.sourceId, "id": $0.rawID, "name": $0.name] as [String: Any] }
        let front = try Self.front([Self.game("first", channels: [rows[0]]), Self.game("second", channels: [rows[1], rows[2]])])
        let games = PlayerGames.list(front, hidden: false)
        let first = try XCTUnwrap(SportFrontText.event(games[0].game))
        app.playSportEvent(first)
        XCTAssertTrue(app.playerShowsGames, "a play from Sport lists the live games")
        XCTAssertEqual(app.sportPlay?.eventID, first.id)

        app.playSportGame(games[1])
        XCTAssertEqual(app.playback?.channel.id, browse.asChannel(browse.guide[1]).id, "the game's preferred channel")
        XCTAssertTrue(app.playerShowsGames, "still the live games")
        XCTAssertEqual(PlayerGames.playing(games, eventID: app.sportPlay?.eventID, channelID: app.playback?.channel.id), 1)

        app.playSportEvent(first, origin: "TV Guide", fromSport: false)
        XCTAssertFalse(app.playerShowsGames, "the TV Guide's Watch on lists channels")
        app.playSportEvent(first)
        XCTAssertTrue(app.playerShowsGames)
        app.zapList = [browse.asChannel(browse.guide[3])]
        XCTAssertFalse(app.playerShowsGames, "a play that sets its own channel list leaves the games")
        app.playSportEvent(first)
        let playback = try XCTUnwrap(app.playback)
        await app.endPlayback(playback)
        XCTAssertNil(app.sportPlay, "ending the play forgets it")
    }

    /// Codex (medium): a row may come from a cached answer. A game whose preferred channel's airing has ended is not
    /// played when picked: the player says so and the list leaves it out.
    func testAGameWhoseAiringHasEndedIsNotPlayed() async throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        var ended = Self.channel(browse.guide[1].rawID, browse.guide[1].name)
        ended["sourceId"] = browse.guide[1].sourceId
        ended["start"] = Self.now - 7_200_000
        ended["end"] = Self.now - 60_000
        var playing = Self.channel(browse.guide[0].rawID, browse.guide[0].name)
        playing["sourceId"] = browse.guide[0].sourceId
        playing["start"] = Self.now - 7_200_000
        let front = try Self.front([Self.game("on", channels: [playing]), Self.game("over", channels: [ended])])
        let cached = PlayerGames.list(front, hidden: false, now: Date(timeIntervalSince1970: (Self.now - 3_600_000) / 1000))
        XCTAssertEqual(cached.map(\.id), ["on", "over"], "control: an hour ago both were on air")
        XCTAssertEqual(PlayerGames.list(front, hidden: false).map(\.id), ["on"], "now the ended one is left out")

        app.playSportEvent(try XCTUnwrap(SportFrontText.event(cached[0].game)))
        let before = app.playback?.channel.id
        XCTAssertFalse(app.playSportGame(cached[1]))
        XCTAssertEqual(app.playback?.channel.id, before, "not switched")
        XCTAssertEqual(app.playerNotice, "Game over isn’t on air now")
        XCTAssertTrue(app.playSportGame(cached[0]), "control: one on air plays")
        if let playback = app.playback { await app.endPlayback(playback) }
    }

    /// The games list needs the server's Sport front page: without it the player lists the event's channels as before.
    func testWithoutTheSportFrontPageThePlayerListsChannels() async throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.injectHomeFixture(sportFront: false)
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        let two = browse.guide.prefix(2).map { SportEventChannel(sourceId: $0.sourceId, rawID: $0.rawID, name: $0.name) }
        app.playSportEvent(SportEvent(id: "e", title: "Event", league: "AFL", startTime: Self.now - 60_000,
                                      endTime: Self.now + 3_600_000, channels: two))
        XCTAssertNotNil(app.sportPlay)
        XCTAssertFalse(app.playerShowsGames)
        if let playback = app.playback { await app.endPlayback(playback) }
    }

    // MARK: Live switcher B (Mark 13 Dec 2026, LIVE-SWITCHER-SPEC L1-L4)

    /// L4. Before: the Live games rows held the game playing (with the rose ▶) and the pill counted it. Now the game playing
    /// is never a row (its other channels are This game), the count is the other live games, and the stack opens on the
    /// game next to the one playing in list order.
    func testTheGamePlayingIsNotInTheLiveGamesRows() throws {
        let rows = PlayerGames.list(try Self.front([Self.game("a"), Self.game("b"), Self.game("c")]), hidden: false)
        let playing = try XCTUnwrap(PlayerGames.playing(rows, eventID: "b", channelID: nil))
        let shown = PlayerGames.switcherGames(rows, playing: playing)
        XCTAssertFalse(shown.map(\.id).contains("b"), "the game playing is never a row")
        XCTAssertEqual(shown.map(\.id), ["a", "c"])
        XCTAssertEqual(PlayerGames.liveCount(shown), 2, "Live games ● 2 while watching one of three")
        XCTAssertEqual(shown[PlayerGames.switcherOpeningRow(playing: playing, count: shown.count)].id, "c",
                       "it opens on the game after the one playing")
        let last = try XCTUnwrap(PlayerGames.playing(rows, eventID: "c", channelID: nil))
        let beforeLast = PlayerGames.switcherGames(rows, playing: last)
        XCTAssertEqual(beforeLast[PlayerGames.switcherOpeningRow(playing: last, count: beforeLast.count)].id, "b",
                       "the one before when the game playing is last")
        let first = PlayerGames.switcherGames(rows, playing: 0)
        XCTAssertEqual(first[PlayerGames.switcherOpeningRow(playing: 0, count: first.count)].id, "b")
        XCTAssertEqual(PlayerGames.switcherGames(rows, playing: nil).map(\.id), ["a", "b", "c"], "nothing of these playing")
        XCTAssertEqual(PlayerGames.switcherOpeningRow(playing: nil, count: 3), 0)
        // No other live game: no Live games rows; the stack opens on This game or not at all (K20).
        let alone = Array(rows.prefix(1))
        XCTAssertEqual(PlayerGames.switcherGames(alone, playing: 0), [])
        XCTAssertEqual(PlayerGames.liveCount(PlayerGames.switcherGames(alone, playing: 0)), 0)
        XCTAssertNil(PlayerGames.openingSection(PlayerGames.sections(alone, playing: 0, gameChannels: [])))
    }

    /// 1.12.0 (item 5, Q9 C; L4): on the Apple TV, Up opens Live games only: the game watched is never a row, the count is
    /// the other live games, and a game on several channels adds no This game section (its feeds are the card's Quality
    /// list). With only the game watched live, Up opens nothing. Fails before: `PlayerSwitcherSections` did not exist, and
    /// the TV's sections were `PlayerGames.sections` (This game whenever the game had two channels).
    func testUpOnTheTVIsLiveGamesOnlyWithoutTheGameWatched() throws {
        let rows = PlayerGames.list(try Self.front([Self.game("a"), Self.game("b"), Self.game("c")]), hidden: false)
        let playing = try XCTUnwrap(PlayerGames.playing(rows, eventID: "b", channelID: nil))
        let shown = PlayerGames.switcherGames(rows, playing: playing)
        XCTAssertEqual(shown.map(\.id), ["a", "c"], "the game watched is left out")
        XCTAssertEqual(PlayerGames.liveCount(shown), 2, "the count leaves it out too")
        XCTAssertEqual(PlayerSwitcherSections.tv(otherLiveGames: shown.count), [.liveGames], "Live games only, no This game")
        let alone = PlayerGames.switcherGames(Array(rows.prefix(1)), playing: 0)
        XCTAssertEqual(PlayerSwitcherSections.tv(otherLiveGames: alone.count), [], "only the game watched is live: nothing opens")
    }

    /// L1: every row names a team by ESPN's short name (served `shortName`), else its abbreviation, else its name.
    func testTheRowsNameTheTeamsByTheirShortNames() throws {
        let competitors: [[String: Any]] = [["id": "1", "name": "Philadelphia Eagles", "abbreviation": "PHI", "shortName": "Eagles"],
                                            ["id": "2", "name": "Washington Commanders", "abbreviation": "WSH"]]
        let row = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("g", competitors: competitors)]), hidden: false).first)
        XCTAssertEqual(row.sides?.map(\.switcherName), ["Eagles", "WSH"])
        XCTAssertEqual(row.sides?.map(\.name), ["Philadelphia Eagles", "Washington Commanders"], "the full names stay (VoiceOver)")
        let plain = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("p")]), hidden: false).first)
        XCTAssertEqual(plain.sides?.map(\.switcherName), ["Green Bay Packers", "Chicago Bears"], "neither: the name")
        let blank: [[String: Any]] = [["id": "1", "name": "Arsenal", "shortName": "  "], ["id": "2", "name": "Chelsea", "shortName": 7]]
        let odd = try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("o", competitors: blank)]), hidden: false).first)
        XCTAssertEqual(odd.sides?.map(\.switcherName), ["Arsenal", "Chelsea"], "an empty or malformed short name is left out")
    }

    /// L1: the possession dot: NFL, the side the served `situation.possession` names, while play is on.
    func testTheTeamWithTheBallIsMarked() throws {
        var nfl = Self.game("nfl")
        nfl["situation"] = ["possession": "2", "down": 3]
        var halftime = Self.game("half", status: "break")
        halftime["situation"] = ["possession": "2"]
        var nba = Self.game("nba", league: "NBA")
        nba["situation"] = ["possession": "2"]
        let rows = PlayerGames.list(try Self.front([nfl, halftime, nba, Self.game("none")]), hidden: false)
        XCTAssertEqual(rows.first { $0.id == "nfl" }?.sides?.map(\.possession), [false, true])
        for id in ["half", "nba", "none"] {
            XCTAssertEqual(rows.first { $0.id == id }?.sides?.map(\.possession), [false, false], id)
        }
    }

    /// Codex 1.6.2 round 1 (medium): who has the ball is a spoiler: with the scores hidden (Avoid spoilers, a cached
    /// answer that still carries `situation`), no side is marked.
    func testTheBallIsNotMarkedWhenScoresAreHidden() throws {
        var nfl = Self.game("nfl")
        nfl["situation"] = ["possession": "2", "down": 3]
        let rows = PlayerGames.list(try Self.front([nfl]), hidden: true)
        XCTAssertEqual(rows.first { $0.id == "nfl" }?.sides?.map(\.possession), [false, false])
    }

    /// L2. Before: a game at half time read "Q2 0:00" (photo 13 Dec 2026): the clock was built from the period and clock
    /// whatever the status. A break reads as the served words, else "Break".
    func testAGameAtItsBreakReadsAsWords() throws {
        var half = Self.game("half", status: "break")
        half["breakLabel"] = "Half"
        let rows = PlayerGames.list(try Self.front([half, Self.game("bare", status: "break"), Self.game("live")]), hidden: false)
        XCTAssertEqual(rows.first { $0.id == "half" }?.clock, "Half")
        XCTAssertEqual(rows.first { $0.id == "bare" }?.clock, "Break")
        XCTAssertEqual(rows.first { $0.id == "live" }?.clock, "Q2 5:00", "play on: the clock")
    }

    /// L2: every row carries the competition badge the Sport home tiles draw.
    func testEveryRowHasTheCompetitionBadge() throws {
        let rows = PlayerGames.list(try Self.front([Self.game("n"), Self.game("e", league: "EPL")]), hidden: false)
        for row in rows {
            XCTAssertEqual(row.badge, SportRowTile.badge(row.game), row.id)
            XCTAssertNotNil(row.badgeColor, row.id)
        }
        XCTAssertEqual(rows.map(\.badge), ["NFL", "EPL"])
    }

    /// #464 (live-switcher-rows B): the iPad's Live games row is the TV switcher's peek: both sides (each one's badge),
    /// "short name score short name" ("v" with the scores withheld), the league alone under it, never the channel. A race
    /// has its title and no badges. Fail before: `PadPlayerCard.gameListRow` did not exist; the row's detail was
    /// "League · channel" and its lead drew the home side's badge only.
    func testTheIPadLiveGamesRowMatchesTheTVSwitcherRow() throws {
        let competitors: [[String: Any]] = [["id": "1", "name": "Philadelphia Eagles", "abbreviation": "PHI", "shortName": "Eagles"],
                                            ["id": "2", "name": "Washington Commanders", "abbreviation": "WSH"]]
        let game = Self.game("g", competitors: competitors)
        let shown = try XCTUnwrap(PlayerGames.list(try Self.front([game]), hidden: false).first)
        let row = PadPlayerCard.gameListRow(shown)
        XCTAssertEqual(row.title, "Eagles 7 – 3 WSH")
        XCTAssertEqual(row.detail, "NFL", "the league alone")
        XCTAssertFalse(row.detail.contains("Channel g"), "no channel")
        XCTAssertEqual(row.home?.name, "Philadelphia Eagles")
        XCTAssertEqual(row.away?.name, "Washington Commanders", "the away side has its badge too")
        XCTAssertEqual(PlayerGames.switcherScore(try XCTUnwrap(shown.sides)), "7 – 3", "the TV peek's score")

        let hidden = PadPlayerCard.gameListRow(try XCTUnwrap(PlayerGames.list(try Self.front([game]), hidden: true).first))
        XCTAssertEqual(hidden.title, "Eagles v WSH", "spoiler-free: no score")
        XCTAssertNotNil(hidden.home)
        XCTAssertNotNil(hidden.away)
        let recording = PadPlayerCard.gameListRow(try XCTUnwrap(PlayerGames.list(
            try Self.front([Self.game("r", competitors: competitors, recording: ["scheduleId": 4, "status": "recording"])]),
            hidden: false).first))
        XCTAssertEqual(recording.title, "Eagles v WSH", "a recording: no score")

        let race = PadPlayerCard.gameListRow(try XCTUnwrap(PlayerGames.list(try Self.front([Self.game("f1", league: "F1", competitors: [], scores: nil)]),
                                                                            hidden: false).first))
        XCTAssertEqual(race.title, "Game f1", "a race: its title")
        XCTAssertEqual(race.detail, "F1")
        XCTAssertNil(race.home)
        XCTAssertNil(race.away)
    }
}
