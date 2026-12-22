import XCTest
import SwiftUI
@testable import GuideCore
@testable import PigBase
@testable import PlayerCore
@testable import PlayerUI
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

// sport-followed-redesign (8 Dec 2026): the Apple TV Sport front page's banners (C-Z) and the rows under them.
// `sport-front-banners.json` is shaped as the server's `GET /api/sports/front/banners` (C-Z): Oscar Piastri (a driver,
// the Bahrain race recorded and not watched with its sessions, a ladder whose positions come as numbers and strings, a
// race to come set to record, one event of an unknown status and one with no name), Arsenal (a kind the client does not
// know, a featured index out of range, a result watched, one partly watched, one live with a watch state it does not
// know) and a follow with no name. Before this there was no C-Z: none of these types exist.
@MainActor
final class SportFrontBannersTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_793_410_062.253)

    private func banners() throws -> SportBanners {
        try JSONDecoder().decode(SportBanners.self, from: Fixture.data("sport-front-banners.json"))
    }

    private func front(_ name: String = "sport-front-0381.json") throws -> SportFront {
        try JSONDecoder().decode(SportFront.self, from: Fixture.data(name))
    }

    // MARK: Decoding

    func testTheAnswerDecodesTolerantly() throws {
        let answer = try banners()
        XCTAssertFalse(answer.spoilerFree)
        XCTAssertEqual(answer.scores, "fresh")
        XCTAssertFalse(answer.fallback)
        XCTAssertEqual(answer.banners.map(\.follow.name), ["Oscar Piastri", "Arsenal"], "a follow with no name is dropped")

        let piastri = answer.banners[0]
        XCTAssertEqual(piastri.follow.kind, .driver)
        XCTAssertNil(piastri.follow.logo)
        XCTAssertEqual(piastri.featuredIndex, 1)
        XCTAssertEqual(piastri.ladder?.rows.map(\.pos), ["6", "7", "8"], "positions as numbers or strings")
        XCTAssertEqual(piastri.ladder?.rows.map(\.value), ["214", "200", nil])
        XCTAssertEqual(piastri.ladder?.rows.map(\.followed), [false, true, false])
        XCTAssertEqual(piastri.events.map(\.id), ["espn:racing/f1:0", "espn:racing/f1:1", "espn:racing/f1:2", "espn:racing/f1:3"],
                       "an event with no name is dropped")
        let race = piastri.events[1]
        XCTAssertEqual(race.status, .finished)
        XCTAssertEqual(race.watch, SportBanners.Watch(state: .unwatched, recordingId: 41, positionSec: nil, durationSec: 5880))
        XCTAssertNil(race.cachedLogo, "only a logo-cache path is drawn")
        XCTAssertNil(race.competition, "a missing optional key is nil")
        XCTAssertEqual(race.sessions.map(\.name), ["FP3", "Race"], "a session with no id is dropped")
        XCTAssertEqual(race.sessions[0].watch.state, .partial)
        XCTAssertEqual(piastri.events[0].cachedLogo, "/api/logo/circuit-abu")
        XCTAssertEqual(piastri.events[0].result, "DNF")
        XCTAssertEqual(piastri.events[2].recording?.scheduleId, 7)
        XCTAssertEqual(piastri.events[3].status, .unknown, "an unknown status decodes to its fallback")
        XCTAssertEqual(piastri.events[3].sessions, [], "absent sessions are none")

        let arsenal = answer.banners[1]
        XCTAssertEqual(arsenal.follow.kind, .team, "an unknown kind reads as a team")
        XCTAssertNil(arsenal.featuredIndex, "a featured index out of range points at nothing")
        XCTAssertNil(arsenal.ladder)
        XCTAssertEqual(arsenal.events[2].watch.state, .none, "an unknown watch state is none")
        XCTAssertEqual(arsenal.events[2].status, .live)
    }

    func testAnEmptyOrBrokenAnswerIsNoBanners() throws {
        let empty = try JSONDecoder().decode(SportBanners.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.banners, [])
        XCTAssertTrue(empty.scoresUnavailable, "no scores word reads as unavailable")
        let broken = try JSONDecoder().decode(SportBanners.self, from: Data(#"{"banners": 3, "spoilerFree": "yes"}"#.utf8))
        XCTAssertEqual(broken.banners, [])
        XCTAssertFalse(broken.spoilerFree)
    }

    /// Codex round 1 (high): a finite number outside Int's range (1e20) or a time no clock reaches must not trap. Before
    /// the fix `Int(number)` in the decoder trapped on the ladder's `pos` and an event's numeric `id`, and the progress and
    /// length words trapped on a huge `positionSec` or `durationSec`: this test crashed the test host.
    func testNumbersOutsideIntsRangeDecodeAndShowWithoutTrapping() throws {
        let json = """
        {"now": 1e300, "spoilerFree": false, "scores": "fresh", "banners": [{
          "follow": {"name": "Arsenal", "league": "EPL"},
          "featured": 1e20,
          "ladder": {"rows": [{"pos": 1e20, "name": "Arsenal", "value": -1e20}, {"pos": 2, "name": "City", "value": 200.5}]},
          "events": [
            {"id": 1e20, "name": "Dropped: an id outside Int", "start": 1793410062253},
            {"id": 7, "name": "Arsenal v Fulham", "start": 1793410062253, "end": 1e300, "status": "finished",
             "watch": {"state": "partial", "recordingId": 1e20, "positionSec": 1e20, "durationSec": 1e21}},
            {"id": "x", "name": "Dropped: a start no clock reaches", "start": 1e300},
            {"id": "y", "name": "Dropped: a negative start", "start": -1e20},
            {"id": "z", "name": "Fulham v Arsenal", "start": 1793410062253,
             "sessions": [{"id": "s1", "name": "Day 1", "start": 1e300}, {"id": "s2", "name": "Day 2", "start": 1793410062253}]}
          ]}]}
        """
        let answer = try JSONDecoder().decode(SportBanners.self, from: Data(json.utf8))
        XCTAssertLessThan(answer.now, 1e300, "a time no clock reaches is replaced by the device's")
        let banner = try XCTUnwrap(answer.banners.first)
        XCTAssertNil(banner.featuredIndex)
        XCTAssertEqual(banner.ladder?.rows.map(\.pos), ["", "2"], "a position outside Int is left out")
        XCTAssertEqual(banner.ladder?.rows.map(\.value), [nil, "200.5"])
        XCTAssertEqual(banner.events.map(\.id), ["7", "z"], "an id outside Int, and starts no clock reaches, are dropped")
        let played = banner.events[0]
        XCTAssertNil(played.end)
        XCTAssertEqual(played.watch, SportBanners.Watch(state: .partial), "the out-of-range id, position and length are left out")
        XCTAssertEqual(banner.events[1].sessions.map(\.id), ["s2"])

        // The words, given such values directly (an answer decoded before the fix, or built on the device).
        typealias R = SportFrontBannerRules
        XCTAssertNil(R.progressWords(SportBanners.Watch(state: .partial, positionSec: 1e20, durationSec: 1e21)))
        XCTAssertNil(R.progressWords(SportBanners.Watch(state: .partial, positionSec: 60, durationSec: 1e300)))
        XCTAssertNil(R.duration(1e20))
        XCTAssertNil(R.duration(.infinity))
        XCTAssertEqual(R.progressWords(SportBanners.Watch(state: .partial, positionSec: 34 * 60, durationSec: 112 * 60)), "34 of 112 min")
        XCTAssertFalse(R.metaLine(venue: "Emirates", score: nil, start: 1e300, channel: nil, duration: 1e20, now: Self.now)
                        .contains("·"), "no date and no length from values out of range")
        let top = R.top(event: SportBanners.Event(id: "e", name: "Arsenal v Fulham", start: 1e300, status: .finished,
                                                  watch: SportBanners.Watch(state: .partial, positionSec: 1e20, durationSec: 1e21)),
                        kind: .team, hidden: false, now: Self.now, progress: true)
        XCTAssertEqual(top.kicker, "Partly watched")
        XCTAssertEqual(top.meta, "")
    }

    // MARK: Dots and buttons

    func testTheCornerDotFollowsTheWatchState() {
        typealias R = SportFrontBannerRules
        let set = SportsGame.RecordingMark(scheduleId: 1, status: "scheduled")
        XCTAssertEqual(R.dot(watch: .init(state: .unwatched), status: .finished, recording: nil), .unwatched)
        XCTAssertEqual(R.dot(watch: .init(state: .partial), status: .finished, recording: nil), .partial)
        XCTAssertEqual(R.dot(watch: .init(state: .watched), status: .finished, recording: nil), .none)
        XCTAssertEqual(R.dot(watch: .none, status: .finished, recording: nil), .none)
        XCTAssertEqual(R.dot(watch: .none, status: .scheduled, recording: set), .scheduled, "a recording set for a game to come")
        XCTAssertEqual(R.dot(watch: .none, status: .scheduled, recording: SportsGame.RecordingMark()), .none, "an unusable mark")
        XCTAssertEqual(R.dot(watch: .none, status: .finished, recording: set), .none)
    }

    // 1.11.1 (item 5): a game to come whose provider is not known (no channel, so no `recording` on its card) with a
    // `game` rule waiting for the guide to list it still shows the scheduled mark. Before, `dot` read only `recording`,
    // so that tile drew nothing (the call is new: `waitingRule`).
    func testAWaitingGameRuleShowsTheScheduledDotWithNoChannel() throws {
        typealias R = SportFrontBannerRules
        XCTAssertEqual(R.dot(watch: .none, status: .scheduled, recording: nil, waitingRule: true), .scheduled)
        XCTAssertEqual(R.dot(watch: .none, status: .scheduled, recording: nil), .none, "no rule, no recording: no mark")
        XCTAssertEqual(R.dot(watch: .none, status: .finished, recording: nil, waitingRule: true), .none, "a game over has none")
        XCTAssertEqual(R.dot(watch: .none, status: .live, recording: nil, waitingRule: true), .none, "nor one under way")
        XCTAssertEqual(R.dot(watch: .init(state: .unwatched), status: .scheduled, recording: nil, waitingRule: true), .unwatched,
                       "a recording's own state still leads")
        let event = try JSONDecoder().decode(SportBanners.Event.self, from: Data(
            #"{"id":"espn:soccer/eng.1:9","name":"Arsenal v Fulham","start":4102444800000,"status":"scheduled","channel":null,"gameRule":{"id":4,"waiting":true}}"#.utf8))
        XCTAssertNil(event.channel)
        XCTAssertNil(event.recording)
        XCTAssertEqual(R.dot(watch: event.watch, status: event.status, recording: event.recording,
                             waitingRule: event.gameRule?.waiting == true), .scheduled)
        XCTAssertTrue(SportBannerCarousel.showsWaitingRule == !isTV, "iPad draws it; the Apple TV's tiles are unchanged")
    }
    // 1.11.1 (item 5): a card (the iPad tile) draws the waiting mark from this device's own answer too: Record on a game with
    // no channel, before the card's `recordWhenListed` has refreshed. Before, the tile read the card alone (no `answered:`).
    func testACardHonoursThisDevicesWaitingRule() throws {
        let json = #"{"id":"g1","league":"EPL","title":"Arsenal v Fulham","start":4102444800000,"end":4102452000000,"session":null,"circuit":null,"format":null,"competitors":[{"id":"a","name":"Arsenal","logo":null},{"id":"b","name":"Fulham","logo":null}],"status":"scheduled","freshness":"fresh","progress":{},"scores":null,"situation":null,"breakLabel":null,"availability":"unmatched","broadcastStatus":"not-on-tv","channels":[],"events":[],"canWatch":false,"dataSource":null}"#
        let game = try JSONDecoder().decode(SportsGame.self, from: Data(json.utf8))
        XCTAssertNil(SportCardMark(game, answered: nil), "no rule, no recording: no mark")
        let mark = try XCTUnwrap(SportCardMark(game, answered: .init(basis: nil, rule: 7)))
        XCTAssertEqual(mark.shape, .waiting)
        XCTAssertNil(SportCardMark(game, answered: .init(basis: nil, rule: nil)), "removed on this device: no mark")
    }

    // Codex round 1: the banner tile honours this device's own answer (same basis as Record: the card's rule, else the event's).
    func testABannerTileHonoursThisDevicesAnswer() throws {
        typealias R = SportFrontBannerRules
        func event(_ rule: String) throws -> SportBanners.Event {
            try JSONDecoder().decode(SportBanners.Event.self, from: Data(
                #"{"id":"espn:soccer/eng.1:9","name":"Arsenal v Fulham","start":4102444800000,"status":"scheduled"\#(rule)}"#.utf8))
        }
        let none = try event(""), waiting = try event(#","gameRule":{"id":4,"waiting":true}"#)
        XCTAssertFalse(R.waiting(none, cardRule: nil, answered: nil))
        XCTAssertTrue(R.waiting(none, cardRule: nil, answered: .init(basis: nil, rule: 7)), "Record just answered")
        XCTAssertTrue(R.waiting(waiting, cardRule: nil, answered: nil))
        XCTAssertFalse(R.waiting(waiting, cardRule: nil, answered: .init(basis: 4, rule: nil)), "removed on this device")
        XCTAssertTrue(R.waiting(waiting, cardRule: nil, answered: .init(basis: nil, rule: nil)), "a stale answer is ignored")
        XCTAssertTrue(R.waiting(none, cardRule: 5, answered: nil), "the card's rule")
    }

    private var isTV: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }

    func testWhichButtonsAnEventOffers() {
        typealias R = SportFrontBannerRules
        func labels(_ status: SportBanners.Status, _ state: SportBanners.WatchState, recording: Bool = false,
                    noun: String? = nil) -> [String] {
            R.buttons(status: status, watch: .init(state: state),
                      recording: recording ? SportsGame.RecordingMark(scheduleId: 1, status: "scheduled") : nil, noun: noun,
                      actions: true).map(\.label)
        }
        XCTAssertEqual(labels(.live, .none), ["Watch live"])
        // 1.5.0 (R3): a recorded game: Watch (keeping the noun) · Watched · Delete, whatever how far it was watched;
        // Watched reads Unwatched once watched.
        XCTAssertEqual(labels(.finished, .unwatched), ["Watch", "Watched", "Delete"])
        XCTAssertEqual(labels(.finished, .unwatched, noun: "race"), ["Watch race", "Watched", "Delete"])
        XCTAssertEqual(labels(.finished, .partial), ["Watch", "Watched", "Delete"])
        XCTAssertEqual(labels(.finished, .partial, noun: "day 3"), ["Watch day 3", "Watched", "Delete"])
        XCTAssertEqual(labels(.finished, .watched), ["Watch", "Unwatched", "Delete"])
        XCTAssertEqual(labels(.finished, .none), [], "not recorded: nothing to play, mark or delete")
        XCTAssertEqual(labels(.scheduled, .none), ["Record"])
        XCTAssertEqual(labels(.scheduled, .none, recording: true), ["Record options"])
        XCTAssertEqual(labels(.unknown, .none), [])
        XCTAssertEqual(R.buttons(status: .finished, watch: .init(state: .partial), recording: nil, noun: nil, actions: true).map(\.action),
                       [.watch, .toggleWatched, .delete])
        // The touch apps keep Resume / From start until their design follows (PARITY).
        func touch(_ state: SportBanners.WatchState) -> [String] {
            R.buttons(status: .finished, watch: .init(state: state), recording: nil, noun: nil, actions: false).map(\.label)
        }
        XCTAssertEqual(touch(.partial), ["Resume", "Start again"])
        XCTAssertEqual(touch(.unwatched), ["Watch"])
        XCTAssertEqual(touch(.watched), ["Watch again"])
        #if os(tvOS)
        XCTAssertTrue(R.recordingActions, "the Apple TV has 1.5.0's set")
        #else
        XCTAssertFalse(R.recordingActions, "the touch apps keep theirs")
        #endif
        XCTAssertEqual(R.spoken(R.Button(label: "Watched", action: .toggleWatched)), "Mark as watched")
        XCTAssertEqual(R.watchedTarget(R.Button(label: "Watched", action: .toggleWatched)), true)
        XCTAssertEqual(R.watchedTarget(R.Button(label: "Unwatched", action: .toggleWatched)), false)
        XCTAssertNil(R.watchedTarget(R.Button(label: "Watch", action: .watch)))
        XCTAssertEqual(R.spoken(R.Button(label: "Unwatched", action: .toggleWatched)), "Mark as not watched")
        XCTAssertEqual(R.spoken(R.Button(label: "Watch race", action: .watch)), "Watch race")
        XCTAssertEqual(R.noun("Race"), "race")
        XCTAssertEqual(R.noun("Day 3"), "day 3")
        XCTAssertEqual(R.noun("FP3"), "FP3")
        // Watch live and Record need C-R's card; a recording plays by the event's id.
        let all = [R.Button(label: "Watch live", action: .watchLive), R.Button(label: "Record", action: .record),
                   R.Button(label: "Watch", action: .watch), R.Button(label: "Watched", action: .toggleWatched),
                   R.Button(label: "Delete", action: .delete)]
        XCTAssertEqual(R.usable(all, hasCard: false).map(\.action), [.watch, .toggleWatched, .delete])
        XCTAssertEqual(R.usable(all, hasCard: true).count, 5)
    }

    func testThePanelTopForTheFeaturedRaceAndASession() throws {
        let piastri = try banners().banners[0]
        let race = piastri.events[1]
        let top = SportFrontBannerRules.top(event: race, kind: .driver, hidden: false, now: Self.now, actions: true)
        XCTAssertEqual(top.kicker, "Last race · recorded, not watched", "TestFlight 504 (A2): a race already run reads as past")
        XCTAssertEqual(top.tone, .accent)
        XCTAssertEqual(top.title, "Bahrain Grand Prix")
        XCTAssertTrue(top.meta.hasPrefix("Sakhir · "), top.meta)
        XCTAssertTrue(top.meta.hasSuffix(" · Kayo · 1 h 38 m"), top.meta)
        XCTAssertEqual(top.buttons.map(\.label), ["Watch race", "Watched", "Delete"])

        let fp3 = SportFrontBannerRules.top(event: race, session: race.sessions[0], kind: .driver, hidden: false, now: Self.now,
                                            actions: true)
        XCTAssertEqual(fp3.kicker, "FP3 · partly watched")
        XCTAssertEqual(fp3.buttons.map(\.label), ["Watch FP3", "Watched", "Delete"])

        let next = SportFrontBannerRules.top(event: piastri.events[2], kind: .driver, hidden: false, now: Self.now)
        XCTAssertEqual(next.kicker, "Race · will record")
        XCTAssertEqual(next.buttons.map(\.label), ["Record options"])
    }

    func testAScoreIsShownOnlyAsSentAndNeverWhileHidden() throws {
        let arsenal = try banners().banners[1]
        let won = arsenal.events[0]
        XCTAssertTrue(SportFrontBannerRules.top(event: won, kind: .team, hidden: false, now: Self.now).meta.contains("2–0"))
        XCTAssertFalse(SportFrontBannerRules.top(event: won, kind: .team, hidden: true, now: Self.now).meta.contains("2–0"))
        XCTAssertEqual(SportFrontBannerRules.chip(won, hidden: false, scoresUnavailable: false), "W")
        XCTAssertNil(SportFrontBannerRules.chip(won, hidden: true, scoresUnavailable: false))
        XCTAssertNil(SportFrontBannerRules.chip(won, hidden: false, scoresUnavailable: true))
        // The server nulled the partly watched game's result: nothing is drawn, whatever the page decides.
        XCTAssertNil(SportFrontBannerRules.chip(arsenal.events[1], hidden: false, scoresUnavailable: false))
        XCTAssertEqual(SportFrontBannerRules.chip(arsenal.events[2], hidden: true, scoresUnavailable: false), "Live")
        XCTAssertEqual(SportFrontBannerRules.chipTone("L"), .loss)
        XCTAssertEqual(SportFrontBannerRules.chipTone("3"), .plain)
        let piastri = try banners().banners[0]
        XCTAssertNotNil(SportFrontBannerRules.showsLadder(piastri, hidden: false, scoresUnavailable: false))
        XCTAssertNil(SportFrontBannerRules.showsLadder(piastri, hidden: true, scoresUnavailable: false))
        XCTAssertNil(SportFrontBannerRules.showsLadder(piastri, hidden: false, scoresUnavailable: true))
    }

    func testTheKickerForEachState() {
        typealias R = SportFrontBannerRules
        XCTAssertEqual(R.kicker(prefix: "Premier League", words: R.stateWords(status: .live, watch: .none, recording: nil).words),
                       "Premier League · live now")
        XCTAssertEqual(R.kicker(prefix: nil, words: "will record"), "Will record")
        XCTAssertEqual(R.kicker(prefix: nil, words: nil), "")
        XCTAssertEqual(R.stateWords(status: .live, watch: .none, recording: nil).tone, .live)
        XCTAssertEqual(R.stateWords(status: .finished, watch: .init(state: .watched), recording: nil).words, "watched")
        XCTAssertEqual(R.duration(5880), "1 h 38 m")
        XCTAssertEqual(R.duration(52 * 60), "52 m")
        XCTAssertNil(R.duration(20))
    }

    // MARK: Tiles

    /// 1.4.0 (D2, T2 option C): an event tile reads "v Opponent" at home, "at Opponent" away, "v" on a neutral or
    /// unknown ground, never the followed team's own name; line 2 is "when · where", the venue dropped first; the
    /// follow's usual league is never named; a cup names itself and its stage. Before 1.4.0 the tile showed "Arsenal v
    /// Fulham" over "Premier League" (`tileLines`).
    func testAnEventTileNamesTheOpponentOverWhenAndWhere() throws {
        typealias R = SportFrontBannerRules
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let pies = SportBanners.Follow(name: "Collingwood", league: "AFL", sport: "Australian football", kind: .team)
        let start = (Self.now.timeIntervalSince1970 + 2 * 86_400) * 1000
        let when = R.dateLine(SportFrontText.date(start), now: Self.now, calendar: calendar)
        let away = SportBanners.Event(id: "a", name: "North Melbourne v Collingwood", start: start, venue: "Marvel Stadium",
                                      opponent: "North Melbourne", homeAway: .away, stage: "Round 20")
        let words = R.tileWords(away, follow: pies, now: Self.now, calendar: calendar)
        XCTAssertEqual(words.title, "at North Melbourne")
        XCTAssertEqual(words.details, ["\(when) · Marvel Stadium", when], "the venue goes first; a league round stays off")
        XCTAssertFalse(words.live)
        var home = away; home.homeAway = .home
        XCTAssertEqual(R.tileWords(home, follow: pies, now: Self.now, calendar: calendar).title, "v North Melbourne")
        var neutral = away; neutral.homeAway = nil
        XCTAssertEqual(R.tileWords(neutral, follow: pies, now: Self.now, calendar: calendar).title, "v North Melbourne")

        // An older server (no opponent): the side of "Home v Away" that is not the follow; never the follow itself.
        let old = SportBanners.Event(id: "o", name: "Collingwood v Carlton", short: "CARL", start: start)
        XCTAssertEqual(R.tileWords(old, follow: pies, now: Self.now, calendar: calendar).title, "v Carlton")
        let mine = SportBanners.Event(id: "m", name: "Collingwood v Collingwood", start: start, opponent: "Collingwood")
        XCTAssertFalse(R.tileWords(mine, follow: pies, now: Self.now, calendar: calendar).title.contains("Collingwood"))

        // Codex 1.4.0 round 2: D3's stage rule. An ordinary Test, a league round: no stage; a cup round or a final: shown.
        XCTAssertFalse(R.stageShown("3rd Test", competition: "International (men)"))
        XCTAssertFalse(R.stageShown("Round 20", competition: "AFL"))
        XCTAssertTrue(R.stageShown("Fourth Round", competition: "FA Cup"))
        XCTAssertTrue(R.stageShown("Grand Final", competition: "AFL"))
        XCTAssertTrue(R.stageShown("Wild Card", competition: "NFL"))
        // Codex 1.4.0 fix check: leagues called a shield or a cup series are not cups
        XCTAssertFalse(R.stageShown("7th Match", competition: "Sheffield Shield"))
        XCTAssertFalse(R.isCup("NASCAR Cup Series"))
        XCTAssertTrue(R.isCup("League Cup"))
        let nascar = SportBanners.Follow(name: "Kyle Larson", league: "NASCAR", sport: "Racing", kind: .team)
        let race = SportBanners.Event(id: "n", name: "Daytona 500", start: start, competition: "NASCAR Cup")
        XCTAssertNil(R.cupWords(race, follow: nascar), "the follow's own league before the labels load")
        XCTAssertNil(R.cupWords(race, follow: nascar, labels: ["NASCAR": "NASCAR Cup"]), "and after")
        let aleague = SportBanners.Follow(name: "Sydney FC", league: "A-League", sport: "Football", kind: .team)
        let women = SportBanners.Event(id: "aw", name: "Sydney FC v Melbourne City", start: start,
                                       competition: "A-League Women", stage: "Grand Final")
        XCTAssertEqual(R.cupWords(women, follow: aleague), "A-League Women Grand Final", "another league keeps its name")
        // The labels not loaded yet: a Cricket follow's own Test is neither a cup nor given a stage.
        let cricket = SportBanners.Follow(name: "Australia", league: "Cricket", sport: "Cricket", kind: .national)
        let test = SportBanners.Event(id: "t", name: "Australia v England", start: start, competition: "International (men)",
                                      opponent: "England", homeAway: .home, stage: "3rd Test")
        XCTAssertNil(R.cupWords(test, follow: cricket), "an ordinary Test is not a cup")
        let worldCup = SportBanners.Event(id: "w", name: "Australia v India", start: start, competition: "ICC World Cup",
                                          opponent: "India", stage: "Final")
        XCTAssertEqual(R.cupWords(worldCup, follow: cricket), "ICC World Cup Final")

        // Codex 1.4.0 round 1 (medium): a follow named otherwise than in the event ("Spurs", "Tottenham Hotspur v
        // Arsenal") shows the opponent's code, and with no code a plain title; never the event name holding the follow.
        let spurs = SportBanners.Follow(name: "Spurs", league: "EPL", sport: "Football", kind: .team)
        let named = SportBanners.Event(id: "s", name: "Tottenham Hotspur v Arsenal", short: "ARS", start: start)
        XCTAssertEqual(R.tileWords(named, follow: spurs, now: Self.now, calendar: calendar).title, "v ARS")
        var bare = named; bare.short = nil
        XCTAssertEqual(R.tileWords(bare, follow: spurs, now: Self.now, calendar: calendar).title, "Next game")
        bare.status = .finished
        XCTAssertEqual(R.tileWords(bare, follow: spurs, now: Self.now, calendar: calendar).title, "Last game")
        var spursCode = named; spursCode.short = "Spurs"
        XCTAssertEqual(R.tileWords(spursCode, follow: spurs, now: Self.now, calendar: calendar).title, "Next game",
                       "a code that is the follow's own name is never shown")

        // Live: the clock (the dot drawn before it); finished: the date; never "AFL" on a Collingwood banner.
        var live = away; live.status = .live; live.competition = "AFL"
        let liveWords = R.tileWords(live, follow: pies, clock: "Q3 12:04", now: Self.now, calendar: calendar)
        XCTAssertEqual(liveWords.details.first, "Q3 12:04 · Marvel Stadium")
        XCTAssertTrue(liveWords.live)
        var done = away; done.status = .finished
        XCTAssertEqual(R.tileWords(done, follow: pies, now: Self.now, calendar: calendar).details.first,
                       "\(R.dayDate(SportFrontText.date(start), calendar: calendar)) · Marvel Stadium")

        // Arsenal: the Premier League (its usual league, by code or label) is not named; a cup is, with its stage.
        let arsenal = SportBanners.Follow(name: "Arsenal", league: "EPL", sport: "Football", kind: .team)
        let league = SportBanners.Event(id: "l", name: "Arsenal v Fulham", start: start, competition: "Premier League",
                                        opponent: "Fulham", homeAway: .home)
        XCTAssertEqual(R.tileWords(league, follow: arsenal, labels: ["EPL": "Premier League"], now: Self.now,
                                   calendar: calendar).details.first, when)
        let cup = SportBanners.Event(id: "c", name: "Real Madrid v Arsenal", start: start, competition: "Champions League",
                                     opponent: "Real Madrid", homeAway: .away, stage: "Semifinals - 1st Leg")
        XCTAssertEqual(R.tileWords(cup, follow: arsenal, labels: ["EPL": "Premier League"], now: Self.now, calendar: calendar).details,
                       ["Champions League Semifinals - 1st Leg · \(when)", "UCL semi-final · \(when)", when],
                       "the cup stage in short before only the time is left (T3, 13 Dec: the tile had no room for the long one)")
        XCTAssertEqual(R.tileWords(cup, follow: arsenal, labels: ["EPL": "Premier League"], now: Self.now, calendar: calendar).stacked,
                       ["UCL semi-final", when], "a narrow phone box puts the stage over the time")
        XCTAssertEqual(words.stacked, [when], "a league round stays off")
        XCTAssertEqual(words.oneLine, ["\(when) · Marvel Stadium"], "the time alone is what the box falls back to")
        // T3, 13 Dec: five boxes on an iPhone split words ("FA / C / up"); a line breaks at spaces and hyphens only
        XCTAssertEqual(R.narrowLines("FA Cup quarter-final"), ["FA Cup", "quarter-", "final"])
        XCTAssertEqual(R.narrowLines("Preliminary Final"), ["Preliminary", "Final"])
        XCTAssertEqual(R.narrowLines("Wed 7:41 am"), ["Wed 7:41", "am"])
        XCTAssertEqual(R.narrowLines(""), [])
        XCTAssertEqual(R.shortStage("Semifinals", named: false), "Semi-final")
        XCTAssertEqual(R.shortStage("Quarterfinals - 2nd Leg", named: true), "quarter-final")
        XCTAssertEqual(R.shortStage("Final", named: true), "final")
        for kept in ["Grand Final", "Preliminary Final", "Conference Semifinals", "Round of 16", "Fourth Round"] {
            XCTAssertEqual(R.shortStage(kept, named: true), kept)
        }
        XCTAssertEqual(R.shortCup("UEFA Champions League"), "UCL")
        XCTAssertEqual(R.shortCup("FA Cup"), "FA Cup")

        // A driver's event keeps its name.
        let piastri = try banners().banners[0]
        XCTAssertEqual(R.tileWords(piastri.events[1], follow: piastri.follow, now: Self.now, calendar: calendar).title,
                       "Bahrain Grand Prix")
    }

    /// 1.4.0 (D3): the banner hero's line names the stage first when known ("Round 20 · Marvel Stadium · …").
    func testTheHeroLineNamesTheStage() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = (Self.now.timeIntervalSince1970 + 2 * 86_400) * 1000
        let game = SportBanners.Event(id: "g", name: "North Melbourne v Collingwood", start: start, venue: "Marvel Stadium",
                                      stage: "Round 20")
        let top = SportFrontBannerRules.top(event: game, kind: .team, hidden: false, now: Self.now, calendar: calendar)
        XCTAssertTrue(top.meta.hasPrefix("Round 20 · Marvel Stadium · "), top.meta)
    }

    /// 1.4.0: C-Z's `opponent`, `homeAway` and `stage` decode; absent (an older server) or of another type they are nil.
    func testTheNewEventFieldsDecodeTolerantly() throws {
        let decode = { (json: String) in try JSONDecoder().decode(SportBanners.Event.self, from: Data(json.utf8)) }
        let full = try decode(#"{"id":"e","name":"A v B","start":1793410062253,"opponent":"B","homeAway":"away","stage":"Round 20"}"#)
        XCTAssertEqual([full.opponent, full.homeAway?.rawValue, full.stage], ["B", "away", "Round 20"])
        let old = try decode(#"{"id":"e","name":"A v B","start":1793410062253}"#)
        XCTAssertNil(old.opponent); XCTAssertNil(old.homeAway); XCTAssertNil(old.stage)
        let odd = try decode(#"{"id":"e","name":"A v B","start":1793410062253,"opponent":7,"homeAway":"neutral","stage":null}"#)
        XCTAssertNil(odd.opponent); XCTAssertNil(odd.homeAway); XCTAssertNil(odd.stage)
    }

    func testTheTodayLineAndTheDefaults() throws {
        let answer = try banners()
        XCTAssertEqual(SportFrontBannerRules.todayLineAfter(answer.banners[0].events), 1, "after the last finished race")
        XCTAssertNil(SportFrontBannerRules.todayLineAfter(answer.banners[1].events), "the live game is last: no line")
        XCTAssertEqual(SportFrontBannerRules.defaultEvent(answer.banners[0]), 1, "the featured race")
        XCTAssertEqual(SportFrontBannerRules.defaultEvent(answer.banners[1]), 2, "no featured: the live game")
        XCTAssertEqual(SportFrontBannerRules.defaultSession(answer.banners[0].events[1].sessions), 1, "the last finished: the race")
        XCTAssertNil(SportFrontBannerRules.defaultSession([]))
        XCTAssertEqual(SportFrontBannerRules.step(from: 0, by: -1, count: 2), nil)
        XCTAssertEqual(SportFrontBannerRules.step(from: 0, by: 1, count: 2), 1)
        XCTAssertEqual(SportFrontBannerRules.step(from: 1, by: 1, count: 2), nil)
    }

    /// Codex round 1 (high): on Apple TV, Left and Right live on a panel's buttons, sessions and tiles; a panel with none
    /// of them (a follow with nothing to act on, or one built from C-R with no game) could not be left. Its title area
    /// takes focus then, when there is a panel to move to. Before the fix the rule did not exist.
    func testAPanelWithNothingToFocusLetsItsTitleTakeFocus() throws {
        typealias R = SportFrontBannerRules
        let front = try self.front()
        let follow = SportBanners.Follow(name: "Arsenal", league: "EPL")
        func takes(_ banner: SportBanners.Banner, fallback: Bool = false, count: Int = 2) -> Bool {
            let shown = R.shown(banner, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now)
            return R.titleTakesFocus(banner, shown, fallback: fallback, count: count)
        }
        let nothing = SportBanners.Banner(follow: follow)
        XCTAssertTrue(takes(nothing), "C-Z: a follow with no events")
        XCTAssertFalse(takes(nothing, count: 1), "no neighbour to move to")
        // Built from C-R: no tiles are drawn, and an event of unknown status offers no button.
        let unknown = SportBanners.Banner(follow: follow, featured: 0,
                                          events: [SportBanners.Event(id: "u", name: "Arsenal v Fulham", start: 1, status: .unknown)])
        XCTAssertTrue(takes(unknown, fallback: true))
        XCTAssertFalse(takes(unknown), "with C-Z its tile is focusable")
        // A button, or a session, is something to focus.
        let answer = try banners()
        XCTAssertFalse(takes(answer.banners[0]))
        let recorded = SportBanners.Banner(follow: follow, featured: 0, events: [
            SportBanners.Event(id: "r", name: "Arsenal v Fulham", start: 1, status: .finished, watch: .init(state: .watched, recordingId: 3))])
        XCTAssertFalse(takes(recorded, fallback: true), "Watch, Unwatched, Delete")
        let days = SportBanners.Banner(follow: follow, featured: 0, events: [
            SportBanners.Event(id: "t", name: "1st Test", start: 1, status: .unknown,
                               sessions: [SportBanners.Session(id: "d1", name: "Day 1", start: 1, status: .unknown)])])
        XCTAssertFalse(takes(days, fallback: true), "its days")
        // The fixture's own C-R fallback: Piastri's next race is to come and Record needs a card the answer has.
        let built = R.fallback(front)
        XCTAssertFalse(takes(built.banners[0], fallback: true), "Record")
    }

    /// Codex round 1 (medium): qualifying live on Saturday with the race on Sunday. The panel shows and acts on the live
    /// session (its C-R card) until another is chosen. Before the fix the event's own words were shown: Record (or, with
    /// the event marked live, Watch live) on the race's card, a game still to come.
    func testALiveSessionIsWhatThePanelShowsAndActsOn() throws {
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            var qualifying = games.first { $0["id"] as? String == "espn:racing/f1:1" } ?? [:]
            qualifying["id"] = "espn:racing/f1:q"
            qualifying["status"] = "live"
            games.append(qualifying)
            json["games"] = games
        }
        XCTAssertNotNil(front.game("espn:racing/f1:q"), "the qualifying card")
        let start = Self.now.timeIntervalSince1970 * 1000
        for status in [SportBanners.Status.scheduled, .live] {
            let weekend = SportBanners.Event(id: "espn:racing/f1:1", name: "Mexico City Grand Prix", start: start + 86_400_000,
                                             status: status, sessions: [
                SportBanners.Session(id: "espn:racing/f1:fp3", name: "FP3", start: start - 7_200_000, status: .finished),
                SportBanners.Session(id: "espn:racing/f1:q", name: "Qualifying", start: start - 600_000, status: .live),
                SportBanners.Session(id: "espn:racing/f1:1", name: "Race", start: start + 86_400_000, status: .scheduled)])
            let banner = SportBanners.Banner(follow: SportBanners.Follow(name: "Oscar Piastri", league: "F1", kind: .driver),
                                             featured: 0, events: [weekend])
            let shown = SportFrontBannerRules.shown(banner, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false,
                                                    now: Self.now)
            XCTAssertEqual(shown.session?.id, "espn:racing/f1:q", "event \(status): the live session")
            XCTAssertEqual(shown.markedSession, 1)
            XCTAssertEqual(shown.actsOn, "espn:racing/f1:q", "Watch live tunes qualifying's card, not the race's")
            XCTAssertEqual(shown.buttons.map(\.action), [.watchLive])
            XCTAssertEqual(shown.top?.kicker, "Qualifying · live now")
            // A session the viewer chose still wins.
            let race = SportFrontBannerRules.shown(banner, chosenEvent: nil,
                                                   chosenSessions: [SportFrontBannerRules.sessionKey(banner, weekend): 2],
                                                   front: front, hidden: false, now: Self.now)
            XCTAssertEqual(race.actsOn, "espn:racing/f1:1")
            XCTAssertEqual(race.buttons.map(\.action), [.record])
        }
        // No session live: the event's own words, as before.
        let quiet = SportBanners.Event(id: "espn:racing/f1:1", name: "Mexico City Grand Prix", start: start + 86_400_000,
                                       sessions: [SportBanners.Session(id: "espn:racing/f1:1", name: "Race", start: start + 86_400_000)])
        let shown = SportFrontBannerRules.shown(SportBanners.Banner(follow: SportBanners.Follow(name: "Oscar Piastri", league: "F1"),
                                                                    featured: 0, events: [quiet]),
                                                chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now)
        XCTAssertNil(shown.session)
        XCTAssertEqual(shown.markedSession, 0)
    }

    /// Codex sign-off (medium): the F1 weekend's tile acts as the panel's primary does: during live qualifying, Watch live
    /// on qualifying's card with its recording. Before the fix the tile went by the event's own state: Record (Watch live
    /// with the event marked live) on the race's card, with the race's recording.
    func testTheWeekendTileActsOnTheLiveSessionAsThePanelDoes() throws {
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            var qualifying = games.first { $0["id"] as? String == "espn:racing/f1:1" } ?? [:]
            qualifying["id"] = "espn:racing/f1:q"
            qualifying["status"] = "live"
            games.append(qualifying)
            json["games"] = games
        }
        let start = Self.now.timeIntervalSince1970 * 1000
        for status in [SportBanners.Status.scheduled, .live] {
            let weekend = SportBanners.Event(id: "espn:racing/f1:1", name: "Mexico City Grand Prix", start: start + 86_400_000,
                                             status: status, watch: SportBanners.Watch(recordingId: 41), sessions: [
                SportBanners.Session(id: "espn:racing/f1:fp3", name: "FP3", start: start - 7_200_000, status: .finished),
                SportBanners.Session(id: "espn:racing/f1:q", name: "Qualifying", start: start - 600_000, status: .live,
                                     watch: SportBanners.Watch(recordingId: 77)),
                SportBanners.Session(id: "espn:racing/f1:1", name: "Race", start: start + 86_400_000, status: .scheduled)])
            let banner = SportBanners.Banner(follow: SportBanners.Follow(name: "Oscar Piastri", league: "F1", kind: .driver),
                                             featured: 0, events: [weekend])
            let tile = SportFrontBannerRules.tileAction(banner, event: 0, chosenSessions: [:], front: front, hidden: false,
                                                        now: Self.now)
            XCTAssertEqual(tile, SportFrontBannerRules.TileAction(action: .watchLive, id: "espn:racing/f1:q", recordingId: 77),
                           "event \(status): qualifying, as the panel's primary")
            let panel = SportFrontBannerRules.shown(banner, chosenEvent: 0, chosenSessions: [:], front: front, hidden: false,
                                                    now: Self.now)
            XCTAssertEqual(tile?.action, panel.buttons.first?.action)
            XCTAssertEqual(tile?.id, panel.actsOn)
            // The race chosen on the panel: the tile records the race, as the panel's primary does.
            let race = SportFrontBannerRules.tileAction(banner, event: 0,
                                                        chosenSessions: [SportFrontBannerRules.sessionKey(banner, weekend): 2],
                                                        front: front, hidden: false, now: Self.now)
            XCTAssertEqual(race?.action, .record)
            XCTAssertEqual(race?.id, "espn:racing/f1:1")
            XCTAssertNil(SportFrontBannerRules.tileAction(banner, event: 1, chosenSessions: [:], front: front, hidden: false,
                                                          now: Self.now), "no such tile")
        }
    }

    /// 1.4.2 (TestFlight 1.4.1 item 13, Chicago v Utah Jazz): a banner's game to come that C-R's answer has no card for
    /// still has Record, and its tile acts (record when it's listed, from the event alone). Before: `usable` dropped
    /// Record without the card, so the panel had no primary, `tileAction` was nil and Select on the tile did nothing.
    /// Codex round 1 (high): a banner game the server cannot make a rule for (not `recordable`: not in its sports
    /// catalogue yet) never opens a Record that fails to save: its Record says when it can (never a tile with no action).
    /// A rule already made says so once the page reloads: "waiting for a channel", Record options.
    func testABannerGameTheServerCannotRecordYetSaysWhen() throws {
        let front = try self.front()
        let start = Self.now.timeIntervalSince1970 * 1000 + 20 * 86_400_000
        let id = "espn:basketball/nba:401999124"
        let event = SportBanners.Event(id: id, name: "Chicago Bulls v Boston Celtics", start: start, status: .scheduled)
        let banner = SportBanners.Banner(follow: SportBanners.Follow(name: "Chicago Bulls", league: "NBA"), featured: 0,
                                         events: [event])
        XCTAssertNil(SportFrontBannerRules.listingGame(event, league: "NBA", now: Self.now), "no Record that cannot save")
        let panel = SportFrontBannerRules.shown(banner, chosenEvent: 0, chosenSessions: [:], front: front, hidden: false,
                                                now: Self.now)
        XCTAssertEqual(panel.buttons, [.init(label: "Record", action: .notYet)])
        XCTAssertEqual(SportFrontBannerRules.tileAction(banner, event: 0, chosenSessions: [:], front: front, hidden: false, now: Self.now),
                       SportFrontBannerRules.TileAction(action: .notYet, id: id, recordingId: nil))
        XCTAssertTrue(SportFrontBannerRules.notYetWords.contains("closer to the day"))
        // The server's answer decodes (server 1043's fields)
        let json = #"{"id":"\#(id)","name":"Chicago Bulls v Boston Celtics","start":\#(start),"status":"scheduled","recordable":true,"gameRule":{"id":12,"waiting":true}}"#
        let decoded = try JSONDecoder().decode(SportBanners.Event.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.recordable, true)
        XCTAssertEqual(decoded.gameRule, SportBanners.Event.GameRule(id: 12, waiting: true))
        // its rule made: the kicker says it waits for a channel (never "will record": nothing is scheduled), Record options
        let made = SportBanners.Banner(follow: SportBanners.Follow(name: "Chicago Bulls", league: "NBA"), featured: 0, events: [decoded])
        let shown = SportFrontBannerRules.shown(made, chosenEvent: 0, chosenSessions: [:], front: front, hidden: false, now: Self.now)
        XCTAssertTrue((shown.top?.kicker ?? "").lowercased().contains("waiting for a channel"), (shown.top?.kicker ?? ""))
        XCTAssertFalse((shown.top?.kicker ?? "").lowercased().contains("will record"))
        XCTAssertEqual(shown.buttons, [.init(label: "Record options", action: .record)])
        // Codex round 2 (high): Record options acts on that rule (cancel it), as on a card, never a second Record
        let game = try XCTUnwrap(SportFrontBannerRules.listingGame(decoded, league: "NBA", now: Self.now))
        XCTAssertEqual(game.recordWhenListed?.ruleId, 12)
        // a rule no longer waiting (it acted, or is off) is not shown as one: plain Record
        var acted = decoded; acted.gameRule = .init(id: 12, waiting: false)
        let plain = SportBanners.Banner(follow: SportBanners.Follow(name: "Chicago Bulls", league: "NBA"), featured: 0, events: [acted])
        XCTAssertEqual(SportFrontBannerRules.shown(plain, chosenEvent: 0, chosenSessions: [:], front: front, hidden: false, now: Self.now).buttons,
                       [.init(label: "Record", action: .record)])
        XCTAssertNil(SportFrontBannerRules.listingGame(acted, league: "NBA", now: Self.now)?.recordWhenListed)
        // Codex fix check (medium): an older card without the rule the banner shows: Record acts on the banner's rule
        let card = try XCTUnwrap(front.games.first(where: { $0.recording == nil && $0.recordWhenListed == nil }))
        let onCard = SportBanners.Event(id: card.id, name: card.title, start: Self.now.timeIntervalSince1970 * 1000 + 86_400_000,
                                        status: .scheduled)
        var ruled = onCard; ruled.gameRule = .init(id: 31, waiting: true)
        let answer = SportBanners(now: front.now, spoilerFree: false, scores: front.scores,
                                  banners: [SportBanners.Banner(follow: SportBanners.Follow(name: "x", league: card.league), featured: 0, events: [ruled])])
        XCTAssertEqual(SportFrontBannerRules.recordGame(card.id, front: front, banners: answer, now: Self.now)?.recordWhenListed?.ruleId, 31)
        // Codex round 2 (high): the words are shown where the viewer is (the Sport pages' notice), not a message nobody shows
        let press = try SourceFiles.text("SportFrontBanners.swift")
        XCTAssertTrue(press.contains("presenter.notice = SportFrontBannerRules.notYetWords"))
        let pages = try SourceFiles.text("SportPages.swift")
        XCTAssertTrue(pages.contains(".alert(\"Not yet\", isPresented: Binding(get: { presenter.notice != nil }"))
    }

    func testABannerGameToComeWithNoCardStillRecords() throws {
        let front = try self.front()
        let start = Self.now.timeIntervalSince1970 * 1000 + 3 * 86_400_000
        let id = "espn:basketball/nba:401999123"
        XCTAssertNil(front.game(id), "the front page has no card for it")
        var event = SportBanners.Event(id: id, name: "Chicago Bulls v Utah Jazz", start: start, end: start + 9_000_000,
                                       status: .scheduled)
        event.recordable = true // server 1043: its rule can be made
        let banner = SportBanners.Banner(follow: SportBanners.Follow(name: "Chicago Bulls", league: "NBA"), featured: 0,
                                         events: [event])
        let panel = SportFrontBannerRules.shown(banner, chosenEvent: 0, chosenSessions: [:], front: front, hidden: false,
                                                now: Self.now)
        XCTAssertEqual(panel.buttons.first?.action, .record, "the panel's primary is Record")
        let tile = SportFrontBannerRules.tileAction(banner, event: 0, chosenSessions: [:], front: front, hidden: false, now: Self.now)
        XCTAssertEqual(tile, SportFrontBannerRules.TileAction(action: .record, id: id, recordingId: nil), "the tile has an action")

        // What Record opens: the event's own game, with no channel, so the record page offers "Record when it's listed".
        let answer = SportBanners(now: front.now, spoilerFree: false, scores: front.scores, banners: [banner])
        let game = try XCTUnwrap(SportFrontBannerRules.recordGame(id, front: front, banners: answer, now: Self.now))
        XCTAssertEqual(game.id, id)
        XCTAssertEqual(game.league, "NBA")
        XCTAssertEqual(game.title, "Chicago Bulls v Utah Jazz")
        XCTAssertEqual(game.competitors.map(\.name), ["Chicago Bulls", "Utah Jazz"])
        XCTAssertTrue(game.channels.isEmpty)
        XCTAssertEqual(SportFutureRecord.offer(game, now: Self.now), .record)
        XCTAssertTrue(SportFrontBannerRules.recordsWhenListed(game, now: Self.now))

        // Never for a game begun, one already set to record, an F1 weekend with no card id, or a card the front has.
        var begun = event; begun.status = .live
        XCTAssertNil(SportFrontBannerRules.listingGame(begun, league: "NBA", now: Self.now))
        var set = event; set.recording = SportsGame.RecordingMark(scheduleId: 9, status: "scheduled")
        XCTAssertNil(SportFrontBannerRules.listingGame(set, league: "NBA", now: Self.now))
        let weekend = SportBanners.Event(id: "f1:weekend:600041", name: "Las Vegas Grand Prix", start: start, status: .scheduled)
        XCTAssertNil(SportFrontBannerRules.listingGame(weekend, league: "F1", now: Self.now))
        let past = SportBanners.Event(id: id, name: "Chicago Bulls v Utah Jazz", start: Self.now.timeIntervalSince1970 * 1000 - 60_000,
                                      status: .scheduled)
        XCTAssertNil(SportFrontBannerRules.listingGame(past, league: "NBA", now: Self.now))
        let card = try XCTUnwrap(front.games.first)
        XCTAssertEqual(SportFrontBannerRules.recordGame(card.id, front: front, banners: answer, now: Self.now)?.id, card.id)
        // Watch live still needs the card.
        XCTAssertEqual(SportFrontBannerRules.usable([.init(label: "Watch live", action: .watchLive)], hasCard: false,
                                                    recordsWhenListed: true), [])
    }

    /// Codex round 1 (medium): Watch resolves to one recording (the event's `watch.recordingId` when the list has it,
    /// else the game's), and its status picks the player. 1.5.0 (R3, R4): a finished one not started or watched plays
    /// from its start, never asked; one partly watched asks first (the card, at its position).
    func testWatchPlaysTheEventsRecordingInThePlayerItsStatusCallsFor() throws {
        func recording(_ id: Int, game: String?, status: String = "completed", duration: Double = 3600,
                       watchLive: Bool? = nil, position: Double? = nil, watched: Bool? = nil) throws -> Recording {
            var json: [String: Any] = ["id": id, "title": "Game", "status": status, "duration_sec": duration, "is_partial": 0]
            if let game { json["gameId"] = game }
            if let watchLive { json["watch_live"] = watchLive }
            if let position { json["position_sec"] = position }
            if let watched { json["watched"] = watched }
            return try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: json))
        }
        typealias R = SportFrontBannerRules
        let mine = try recording(31, game: "g")
        let longer = try recording(33, game: "g", duration: 7200)
        let other = try recording(32, game: "h")
        let list = [other, longer, mine]
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: 31, in: list), .finished(mine, fromBeginning: true))
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: nil, in: list), .finished(longer, fromBeginning: true),
                       "no id: the game's")
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: 32, in: list), .finished(longer, fromBeginning: true),
                       "another game's id: the game's own")
        XCTAssertNil(R.play(.watch, gameId: "g", recordingId: nil, in: []))
        XCTAssertNil(R.play(.watchLive, gameId: "g", recordingId: 31, in: list))
        XCTAssertNil(R.play(.toggleWatched, gameId: "g", recordingId: 31, in: list), "Watched plays nothing")
        XCTAssertNil(R.play(.delete, gameId: "g", recordingId: 31, in: list), "Delete plays nothing")

        // R4: partly watched asks (Resume at 41:20 or Start again); watched plays from its start.
        let partly = try recording(36, game: "p", position: 2480)
        XCTAssertEqual(R.play(.watch, gameId: "p", recordingId: 36, in: [partly]), .ask(partly, position: 2480))
        let seen = try recording(37, game: "s", position: 3590, watched: true)
        XCTAssertEqual(R.play(.watch, gameId: "s", recordingId: 37, in: [seen]), .finished(seen, fromBeginning: true))

        // Still recording (finishing late): the recording player from its start.
        let going = try recording(34, game: "k", status: "recording", watchLive: true)
        XCTAssertEqual(R.play(.watch, gameId: "k", recordingId: 34, in: [going]), .recording(going))
        XCTAssertEqual(R.play(.watch, gameId: "k", recordingId: nil, in: [going]), .recording(going))
        // One that cannot play yet: nothing.
        let failed = try recording(35, game: "m", status: "failed")
        XCTAssertNil(R.play(.watch, gameId: "m", recordingId: 35, in: [failed]))
        // The touch apps' Resume / From start, as before 1.5.0.
        XCTAssertEqual(R.play(.resume, gameId: "p", recordingId: 36, in: [partly]), .finished(partly, fromBeginning: false))
        XCTAssertEqual(R.play(.fromStart, gameId: "p", recordingId: 36, in: [partly]), .finished(partly, fromBeginning: true))
    }

    /// 1.5.0 (R3): a recording being deleted (its Undo open) offers none of its actions on the banner, as Recordings
    /// hides it at once; Undo brings them back.
    func testADeletedRecordingsActionsLeaveTheBannerWhileItsUndoIsOpen() throws {
        typealias R = SportFrontBannerRules
        let follow = try banners().banners[0].follow
        let banner = SportBanners.Banner(follow: follow, featured: 0, events: [
            SportBanners.Event(id: "r", name: "Arsenal v Fulham", start: 1, status: .finished,
                               watch: .init(state: .partial, recordingId: 3))])
        let front = try self.front()
        let shown = R.shown(banner, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now,
                            actions: true)
        XCTAssertEqual(shown.buttons.map(\.action), [.watch, .toggleWatched, .delete])
        let deleting = R.shown(banner, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now,
                               removing: [PendingRemoval.key(.recording, 3)], actions: true)
        XCTAssertEqual(deleting.buttons, [])
        XCTAssertNil(R.tileAction(banner, event: 0, chosenSessions: [:], front: front, hidden: false, now: Self.now,
                                  removing: [PendingRemoval.key(.recording, 3)], actions: true),
                     "the event's tile plays nothing while it is being deleted (Codex round 1, medium)")
        let another = R.shown(banner, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now,
                              removing: [PendingRemoval.key(.recording, 4)], actions: true)
        XCTAssertEqual(another.buttons.count, 3, "another recording's delete changes nothing here")
        // Codex round 1 (high): without the recording's own id there is nothing to mark or delete (never another copy).
        let noId = SportBanners.Banner(follow: follow, featured: 0, events: [
            SportBanners.Event(id: "r", name: "Arsenal v Fulham", start: 1, status: .finished, watch: .init(state: .partial))])
        XCTAssertEqual(R.shown(noId, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false, now: Self.now,
                               actions: true).buttons.map(\.action), [.watch])
    }

    // MARK: Without C-Z

    func testWithoutTheFlagTheBannersComeFromTheFollows() throws {
        let front = try self.front()
        let built = SportFrontBannerRules.fallback(front)
        XCTAssertTrue(built.fallback)
        XCTAssertEqual(built.banners.map(\.follow.name), ["Oscar Piastri", "Green Bay Packers"])
        XCTAssertEqual(built.banners[0].follow.kind, .team, "0381 sends no sport: a team")
        XCTAssertEqual(built.banners[1].events.map(\.id), ["espn:football/nfl:401"], "the follow's game only")
        XCTAssertEqual(built.banners[1].events[0].status, .live)
        XCTAssertEqual(built.banners[1].featuredIndex, 0)
        XCTAssertNil(built.banners[1].ladder)
        XCTAssertNil(built.banners[1].events[0].result)
        XCTAssertNil(built.banners[1].events[0].score, "C-R's score never reaches the banner")
        XCTAssertEqual(SportFrontBannerRules.top(event: built.banners[1].events[0], kind: .team, hidden: false, now: Self.now)
                        .buttons.map(\.label), ["Watch live"])
        // With the server's banners, those are used.
        let answer = try banners()
        XCTAssertEqual(SportFrontBannerRules.banners(answer: answer, front: front), answer)
        XCTAssertEqual(SportFrontBannerRules.banners(answer: nil, front: front), built)
        XCTAssertNil(SportFrontBannerRules.banners(answer: nil, front: nil))
        XCTAssertEqual(SportFrontBannerRules.kind(sport: "Motorsport"), .driver)
        XCTAssertEqual(SportFrontBannerRules.kind(sport: "Tennis"), .player)
    }

    // MARK: Live and starting soon

    func testTheRowPutsLiveFirstGroupedBySportThenWhatStartsSoon() throws {
        let front = try self.front()
        let groups = SportFrontBannerRules.liveRow(front)
        XCTAssertEqual(groups.map(\.id), ["live.NFL", "live.NBA", "soon.Cricket", "soon.NFL", "soon.F1"])
        XCTAssertEqual(groups[0].games.map(\.id), ["espn:football/nfl:401"])
        XCTAssertFalse(groups.flatMap(\.games).contains { $0.id == "espn:football/nfl:405" }, "a result is not in the row")
    }

    /// D1 (build 2, the server's Codex review): with `sections: []` from a 1017+ server, an elapsed NBA card the
    /// server calls "unknown" makes no Basketball section; Basketball stays in More sports (the server's `more`).
    func testAnEmptySectionsListIsNotRebuiltFromTheCards() throws {
        let base = try front()
        let sport = SportFrontLayout.sport(of: "NBA", in: base)
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == "espn:basketball/nba:1" {
                games[index]["status"] = "unknown"
                games[index]["start"] = now - 2 * 3_600_000
            }
            json["games"] = games
            json["sections"] = [[String: Any]]()
            json["more"] = [["sport": sport, "live": 0, "leagues": ["NBA"]]]
        }
        XCTAssertTrue(SportFrontLayout.serverDecides(front))
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertFalse(parts.contains { $0.sport == sport }, "no section the server left out")
        XCTAssertEqual(parts, [])
        XCTAssertEqual(SportFrontBannerRules.moreSports(front, sections: parts), [sport])
        XCTAssertEqual(SportFrontBannerRules.moreTiles(front, sections: parts).map(\.sport), [sport])
        // An older server's filled list keeps the old behaviour (its sections drawn, "fill" included).
        let filled = try self.front { json in
            json["sections"] = [["sport": sport, "reason": "fill", "leagues": ["NBA"]]]
            json["more"] = [[String: Any]]()
        }
        XCTAssertFalse(SportFrontLayout.serverDecides(filled))
        XCTAssertEqual(SportFrontBannerRules.sections(filled).map(\.sport), [sport])
        XCTAssertFalse(SportFrontLayout.serverDecides(try self.front()), "no sections: an older server")
    }

    /// Build 2 (D6): the Apple TV's one row: every live game of any sport, the most recent start first, then the games
    /// starting soon by start; the same games as before, no longer grouped by sport.
    func testTheTVRowPutsEveryLiveGameFirstMostRecentStartFirst() throws {
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            // the NBA game started a minute ago, the NFL game an hour ago: the NBA game first, whatever its sport
            for index in games.indices {
                if games[index]["id"] as? String == "espn:basketball/nba:1" { games[index]["start"] = now - 60_000 }
                if games[index]["id"] as? String == "espn:football/nfl:401" { games[index]["start"] = now - 3_600_000 }
            }
            json["games"] = games
        }
        let row = SportFrontBannerRules.tvRow(front)
        XCTAssertEqual(Array(row.live.map(\.id).prefix(2)), ["espn:basketball/nba:1", "espn:football/nfl:401"])
        XCTAssertEqual(row.live.map(\.start), row.live.map(\.start).sorted(by: >), "most recent start first")
        XCTAssertEqual(row.soon.map(\.start), row.soon.map(\.start).sorted(), "starting soon by start")
        XCTAssertTrue(row.live.allSatisfy(SportFrontText.showsLive))
        XCTAssertFalse(row.soon.contains(where: SportFrontText.showsLive))
        let grouped = SportFrontBannerRules.liveRow(front)
        XCTAssertEqual(Set(row.live.map(\.id)), Set(grouped.filter(\.live).flatMap(\.games).map(\.id)), "the same live games")
        XCTAssertEqual(Set(row.soon.map(\.id)), Set(grouped.filter { !$0.live }.flatMap(\.games).map(\.id)), "the same to come")
        XCTAssertFalse(row.isEmpty)
    }

    /// Build 2 (D9, D12; M2 option A): the banners are one strip moved by one offset. At every moment of a move each
    /// card keeps its pitch to the next, and every part of a card keeps the same offset from its card: nothing inside a
    /// card moves at a different speed. The television's cards are 1712 wide at a 1740 pitch.
    func testMidTransitionEveryPartKeepsItsCardsOffset() {
        let container: CGFloat = 1760
        #if os(tvOS)
        XCTAssertEqual(SportBannerStrip.cardWidth(container: container), 1712)
        XCTAssertEqual(SportBannerStrip.pitch(container: container), 1740)
        #endif
        let pitch = SportBannerStrip.pitch(container: container)
        let insets: [CGFloat] = [0, 56, 300, SportBannerStrip.cardWidth(container: container) - 44] // words, buttons, tiles, logo
        for (from, to) in [(0, 1), (1, 0), (2, 3), (3, 1)] {
            for progress in stride(from: 0.0, through: 1.0, by: 0.1) {
                let offset = SportBannerStrip.stripOffset(from: from, to: to, progress: progress, container: container)
                for index in 0..<5 {
                    let x = SportBannerStrip.cardX(index: index, stripOffset: offset, container: container)
                    XCTAssertEqual(SportBannerStrip.cardX(index: index + 1, stripOffset: offset, container: container) - x, pitch,
                                   accuracy: 0.001, "the strip is rigid (\(from)→\(to) at \(progress))")
                    for inset in insets {
                        XCTAssertEqual(SportBannerStrip.partX(index: index, inset: inset, stripOffset: offset, container: container) - x,
                                       inset, accuracy: 0.001, "a part moves with its card")
                    }
                }
            }
            // at rest, the current card is in place
            XCTAssertEqual(SportBannerStrip.cardX(index: to, stripOffset: SportBannerStrip.stripOffset(from: from, to: to, progress: 1,
                                                                                                    container: container),
                                                  container: container), 0, accuracy: 0.001)
        }
        XCTAssertTrue(SportBannerStrip.dimmed(index: 1, current: 0))
        XCTAssertFalse(SportBannerStrip.dimmed(index: 2, current: 2))
        XCTAssertTrue(SportBannerStrip.drawn(index: 2, current: 0), "the one coming in is drawn before it shows")
        XCTAssertFalse(SportBannerStrip.drawn(index: 3, current: 0))
        XCTAssertLessThan(SportBannerStrip.neighbourBrightness, 0, "neighbours dimmed by brightness, not opacity")
        if let source = SourceFiles.textIfAvailable("SportFrontBanners.swift") {
            XCTAssertFalse(source.contains("matchedGeometryEffect"), "no per-part matched geometry")
        }
    }

    /// Build 2 (D6): "● 9 live"; "Starting soon" with nothing live. 1.4.2 (item 10): never "· then starting soon".
    func testTheTVRowLabel() {
        XCTAssertEqual(SportFrontBannerRules.rowLabel(live: 9, soon: true),
                       SportFrontBannerRules.RowLabel(live: "9 live", rest: nil))
        XCTAssertEqual(SportFrontBannerRules.rowLabel(live: 9, soon: true, day: "Sun"),
                       SportFrontBannerRules.RowLabel(live: "9 live", rest: nil))
        XCTAssertEqual(SportFrontBannerRules.rowLabel(live: 2, soon: false), SportFrontBannerRules.RowLabel(live: "2 live", rest: nil))
        XCTAssertEqual(SportFrontBannerRules.rowLabel(live: 0, soon: true), SportFrontBannerRules.RowLabel(live: nil, rest: "Starting soon"))
    }

    /// 1.4.0 (D1, T1 option A; fixes 504 item 36 as 510 had it): focus opens the tile in place to 580 (Apple TV), the
    /// same height. Spec O1 (13 Dec 2026): one content column, the tile's inside at every frame of the opening (no side
    /// column); row 3 fits between the sides and the bottom line and fades in with the width; the open tile's lift never
    /// reaches the row label above, and the rest content fits the padding.
    func testTheOpenTileIsOneColumnAtItsWidth() {
        typealias T = SportRowTile
        #if os(tvOS)
        XCTAssertEqual(T.width(progress: 0), 236)
        XCTAssertEqual(T.width(progress: 1), 580, "the 504/510 open width")
        XCTAssertEqual(T.height, 170)
        XCTAssertEqual([T.badgeHeight, T.badgeText], [34, 19], "T3 option A")
        #endif
        var previous: CGFloat = 0
        for step in 0...40 {
            let p = CGFloat(step) / 40
            XCTAssertEqual(T.contentWidth(progress: p) + 2 * T.padding, T.width(progress: p), accuracy: 0.001,
                           "the content column is the tile's inside at \(p)")
            XCTAssertGreaterThanOrEqual(T.contentWidth(progress: p), previous - 0.001, "it only grows as the tile opens")
            previous = T.contentWidth(progress: p)
        }
        XCTAssertEqual(SportLiveTileLayout.contentHeight + T.placeHeight, T.inner, accuracy: 0.001, "row 3 takes what is left")
        XCTAssertGreaterThanOrEqual(T.placeHeight, PigType.caption * 1.2, "row 3 has a caption line's room")
        XCTAssertEqual(T.fade(0), 0, "row 3 clear at rest")
        XCTAssertEqual(T.fade(1), 1)
        XCTAssertLessThan(T.openLiftAbove, SportFrontMetrics.rowLabelGap, "the open tile never touches the row label")
        XCTAssertLessThanOrEqual(SportLiveTileLayout.contentHeight, T.inner, "the rest content fits the padding")
        XCTAssertLessThan(SportLiveTileLayout.liftReach, SportLiveTileLayout.spacing, "a lifted tile never reaches its neighbour")
        XCTAssertGreaterThanOrEqual(SportLiveTileLayout.liftRoom, SportLiveTileLayout.liftReach)
    }

    /// 1.4.0 (D1): drawn at frames of the opening (and with a live and a game to come in it), nothing of the tile draws
    /// outside its own width: a render of the face, every pixel past the tile transparent.
    func testNothingInTheOpeningTileDrawsOutsideIt() throws {
        let front = try self.front()
        let game = try XCTUnwrap(front.games.first { $0.competitors.count == 2 })
        let inset: CGFloat = 40
        for progress in [0, 0.1, 0.25, 0.4, 0.6, 0.8, 1] as [CGFloat] {
            for live in [true, false] {
                let words = SportRowTile.Words(rest: live ? "Q3 12:04" : "11:30 pm", open: live ? "Q3 12:04" : "Sun 11:30 pm",
                                               live: live, competition: "Premier League · Semifinals - 1st Leg",
                                               channel: "Fox Sports 503 HD, a long channel name that runs on and on",
                                               badge: "EPL", badgeColor: "LeagueEPL",
                                               place: "Bank of America Stadium, a long ground name · Fox Sports 503 HD")
                let face = SportRowTileFace(game: game, words: words, scores: ["128", "7"], stars: [0], followed: true,
                                            light: false, focused: true, mark: nil, client: nil, progress: progress)
                let canvas = face.padding(inset)
                    .frame(width: SportRowTile.openWidth + 2 * inset + 200, height: SportRowTile.height + 2 * inset,
                           alignment: .topLeading)
                let renderer = ImageRenderer(content: canvas)
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.cgImage)
                let tile = CGRect(x: inset, y: inset, width: SportRowTile.width(progress: progress),
                                  height: SportRowTile.height).insetBy(dx: -2, dy: -2)
                XCTAssertEqual(Self.drawn(image, outside: tile), 0, "progress \(progress), live \(live): drawn outside the tile")
            }
        }
    }

    /// Spec O2 (Mark: the badge appears and disappears while flicking along the row). The cause, in 1.4.0's face: the
    /// bottom line (time and badge) was drawn only `if progress < 1`, and the open tile's side column had the time (with
    /// its day) and no badge, so each focus move took one tile's badge away and brought another's back. Now the bottom
    /// line is one view in both states: rendered at rest and open, the time sits at the same offset from the bottom-left
    /// corner and is the same text ("5 am", never "Sun 5 am"), and the badge at the same offset from the bottom-right.
    func testTheBadgeAndTheTimeKeepTheirCornersWhenTheTileOpens() throws {
        let front = try self.front()
        let game = try XCTUnwrap(front.games.first { $0.competitors.count == 2 })
        let words = SportRowTile.Words(rest: "5 am", open: "Sun 5 am", live: false, competition: "NFL",
                                       channel: "CBS (Charlotte)", badge: "NFL",
                                       badgeColor: SportRowTile.badgeColorName(game, in: front),
                                       place: "Bank of America Stadium · CBS (Charlotte)")
        typealias Box = (minX: Int, maxX: Int, maxY: Int)
        /// The bounding boxes of what is drawn in the bottom line's band, left half (the time) and right half (the badge).
        func corners(_ progress: CGFloat) throws -> (time: Box?, badge: Box?, width: Int) {
            let face = SportRowTileFace(game: game, words: words, scores: nil, stars: [], followed: false, light: false,
                                        focused: false, mark: nil, client: nil, progress: progress)
            let renderer = ImageRenderer(content: face.environment(\.colorScheme, .dark))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            let bytes = Self.rgba(image)
            let width = image.width
            func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 4]) }
            let ground = pixel(Int(SportRowTile.padding / 2), image.height / 2) // inside the tile, in its padding
            let band = SportRowTile.bottomLine(progress: progress)
            var time: Box?, badge: Box?
            for y in Int(band.minY.rounded(.up))..<min(image.height, Int(band.maxY.rounded(.down))) {
                for x in 0..<width {
                    let here = pixel(x, y)
                    guard (0..<4).contains(where: { abs(Int(here[$0]) - Int(ground[$0])) > 24 }) else { continue }
                    func grow(_ box: Box?) -> Box { box.map { (min($0.minX, x), max($0.maxX, x), max($0.maxY, y)) } ?? (x, x, y) }
                    if x < width / 2 { time = grow(time) } else { badge = grow(badge) }
                }
            }
            return (time, badge, width)
        }
        let rest = try corners(0), open = try corners(1)
        let restTime = try XCTUnwrap(rest.time, "the time at rest"), restBadge = try XCTUnwrap(rest.badge, "the badge at rest")
        let openTime = try XCTUnwrap(open.time, "the time open: the same view, bottom-left")
        let openBadge = try XCTUnwrap(open.badge, "the badge open: the same view, bottom-right")
        XCTAssertGreaterThan(open.width, rest.width, "the tile opened")
        XCTAssertEqual(openTime.minX, restTime.minX, accuracy: 1, "the time's offset from the bottom-left corner")
        XCTAssertEqual(openTime.maxX - openTime.minX, restTime.maxX - restTime.minX, accuracy: 1, "the same time, no day added")
        XCTAssertEqual(open.width - openBadge.maxX, rest.width - restBadge.maxX, accuracy: 1,
                       "the badge's offset from the bottom-right corner")
        XCTAssertEqual(openBadge.maxX - openBadge.minX, restBadge.maxX - restBadge.minX, accuracy: 1, "the same badge")
        XCTAssertEqual(openBadge.maxY, restBadge.maxY, accuracy: 1)
        XCTAssertEqual(openTime.maxY, restTime.maxY, accuracy: 1)
        for p in [0, 0.3, 0.7, 1] as [CGFloat] {
            let line = SportRowTile.bottomLine(progress: p)
            XCTAssertEqual(line.minX, SportRowTile.padding, "bottom-left offset at \(p)")
            XCTAssertEqual(SportRowTile.width(progress: p) - line.maxX, SportRowTile.padding, accuracy: 0.001,
                           "bottom-right offset at \(p)")
            XCTAssertEqual(SportRowTile.height - line.maxY, SportRowTile.padding, accuracy: 0.001, "bottom offset at \(p)")
        }
        if let source = SourceFiles.textIfAvailable("SportFrontLiveRow.swift") {
            XCTAssertFalse(source.contains("if progress < 1"), "the bottom line is never inside a state branch")
            XCTAssertFalse(source.contains("sideColumn"), "no side column (O1)")
        }
    }

    /// Spec O1 row 3: "stadium · channel"; the channel alone with no stadium; nothing with neither.
    func testRowThreeIsTheStadiumAndTheChannel() throws {
        XCTAssertEqual(SportRowTile.place(venue: "Bank of America Stadium", channel: "CBS (Charlotte)"),
                       "Bank of America Stadium · CBS (Charlotte)")
        XCTAssertEqual(SportRowTile.place(venue: nil, channel: "CBS"), "CBS")
        XCTAssertEqual(SportRowTile.place(venue: "  ", channel: "CBS"), "CBS")
        XCTAssertEqual(SportRowTile.place(venue: "Lambeau Field", channel: nil), "Lambeau Field")
        XCTAssertNil(SportRowTile.place(venue: nil, channel: nil))
        let front = try self.front()
        let chiefs = try XCTUnwrap(front.games.first { $0.id == "espn:football/nfl:406" })
        let words = SportRowTile.words(chiefs, in: front, hidden: false, labels: [:], now: Self.now)
        XCTAssertEqual(words.place, "GEHA Field at Arrowhead Stadium · ESPN HD")
        XCTAssertTrue(SportRowTile.accessibilityLabel(chiefs, words: words, scores: nil, followed: false)
            .contains("GEHA Field at Arrowhead Stadium · ESPN HD"))
    }

    /// Spec O3: the open tile shows each side's record where a score would be, only for a game to come with Avoid
    /// spoilers off; live, at a break or finished the score takes its place; Avoid spoilers (the page's switch or the
    /// answer's) hides them even when a server sent them; a side without one stays empty; never "0-0".
    func testRecordsShowOnlyForAGameToComeWithoutSpoilers() throws {
        let front = try self.front()
        let chiefs = try XCTUnwrap(front.games.first { $0.id == "espn:football/nfl:406" })
        XCTAssertEqual(SportRowTile.records(chiefs, in: front, hidden: false), ["7-6", "3-10"])
        XCTAssertNil(SportRowTile.records(chiefs, in: front, hidden: true), "Avoid spoilers: no records")
        for status in ["live", "break", "suspended", "finished", "final"] {
            let other = try self.front { json in
                var games = json["games"] as? [[String: Any]] ?? []
                for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:406" {
                    games[index]["status"] = status
                }
                json["games"] = games
            }
            let game = try XCTUnwrap(other.games.first { $0.id == "espn:football/nfl:406" })
            XCTAssertNil(SportRowTile.records(game, in: other, hidden: false), "\(status): the score takes their place")
        }
        let spoilerFree = try self.front { json in json["spoilerFree"] = true }
        let quiet = try XCTUnwrap(spoilerFree.games.first { $0.id == "espn:football/nfl:406" })
        XCTAssertNil(SportRowTile.records(quiet, in: spoilerFree, hidden: false), "the answer's spoiler switch hides them too")

        func chiefsWith(records: [String?]) throws -> SportsGame {
            let changed = try self.front { json in
                var games = json["games"] as? [[String: Any]] ?? []
                for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:406" {
                    var sides = games[index]["competitors"] as? [[String: Any]] ?? []
                    for side in sides.indices { sides[side]["record"] = records[side].map { $0 as Any } ?? NSNull() }
                    games[index]["competitors"] = sides
                }
                json["games"] = games
            }
            return try XCTUnwrap(changed.games.first { $0.id == "espn:football/nfl:406" })
        }
        XCTAssertEqual(SportRowTile.records(try chiefsWith(records: ["0-0", "3-10"]), in: front, hidden: false), ["", "3-10"],
                       "never 0-0: the space stays empty")
        XCTAssertNil(SportRowTile.records(try chiefsWith(records: [nil, "0-0-0"]), in: front, hidden: false),
                     "no record from ESPN (cricket, AFL, F1): nothing")
        XCTAssertEqual(SportRowTile.shownRecord("10-0"), "10-0")
        XCTAssertEqual(SportRowTile.shownRecord(" 3-2-1 "), "3-2-1")
        XCTAssertEqual(SportRowTile.shownRecord(nil), "")
        let packers = try XCTUnwrap(front.games.first { $0.id == "espn:football/nfl:401" })
        XCTAssertNil(SportRowTile.records(packers, in: front, hidden: false), "live, and no records from an older server")
    }

    /// FIXES 1.4.2 item 20 (Mark 06:58Z): the "will record" mark on a followed (rose-tinted) tile is its own dark disc
    /// alone, at rest and open. Before, a `pigSurface` circle the size of the 30 pt frame sat behind the 22 pt disc and
    /// showed as a white ring on the tint: drawing the mark then added a few hundred surface-coloured pixels to the tile.
    func testTheRecordingMarkHasNoSurfaceRingOnAFollowedTile() throws {
        let front = try self.front()
        let game = try XCTUnwrap(front.games.first { $0.competitors.count == 2 })
        let mark = try XCTUnwrap(SportCardMark(game, waiting: true))
        let words = SportRowTile.words(game, in: front, hidden: false, labels: [:], now: Self.now)
        let surface = try Self.colour(of: Color.pigSurface)
        for progress in [0, 1] as [CGFloat] {
            func surfacePixels(_ mark: SportCardMark?) throws -> Int {
                let face = SportRowTileFace(game: game, words: words, scores: nil, stars: [], followed: true, light: true,
                                            focused: false, mark: mark, client: nil, progress: progress)
                let renderer = ImageRenderer(content: face.environment(\.colorScheme, .light))
                renderer.scale = 1
                return Self.pixels(try XCTUnwrap(renderer.cgImage), matching: surface)
            }
            let with = try surfacePixels(mark), without = try surfacePixels(nil)
            XCTAssertLessThan(abs(with - without), 40, "progress \(progress): the mark adds a surface ring (\(with) vs \(without))")
        }
    }

    /// Spec O4 (13 Dec 2026, additive): a card's `venue` and each competitor's `record` decode; an older server's card
    /// (neither) decodes as before, and a malformed one drops the field, never the card or the competitor.
    func testACardDecodesItsVenueAndRecordsTolerantly() throws {
        let chiefs = try XCTUnwrap(try front().games.first { $0.id == "espn:football/nfl:406" })
        XCTAssertEqual(chiefs.venue?.value, SportsGame.Venue(name: "GEHA Field at Arrowhead Stadium", city: "Kansas City"))
        XCTAssertEqual(chiefs.venueName, "GEHA Field at Arrowhead Stadium")
        XCTAssertEqual(chiefs.competitors.map(\.record), ["7-6", "3-10"])
        let packers = try XCTUnwrap(try front().games.first { $0.id == "espn:football/nfl:401" })
        XCTAssertNil(packers.venue, "an older server: no venue")
        XCTAssertEqual(packers.competitors.map(\.record), [nil, nil], "an older server (or Avoid spoilers): no records")

        let odd = try front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:406" {
                games[index]["venue"] = ["city": "Kansas City"] // no name
                var sides = games[index]["competitors"] as? [[String: Any]] ?? []
                sides[0]["record"] = 7
                sides[1]["record"] = "  "
                games[index]["competitors"] = sides
            }
            for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:401" {
                games[index]["venue"] = NSNull()
                var sides = games[index]["competitors"] as? [[String: Any]] ?? []
                sides[0]["record"] = " 10-2-1 "
                games[index]["competitors"] = sides
            }
            json["games"] = games
        }
        let malformed = try XCTUnwrap(odd.games.first { $0.id == "espn:football/nfl:406" }, "the card stays")
        XCTAssertNil(malformed.venueName, "a venue without its name is absent")
        XCTAssertEqual(malformed.competitors.map(\.name), ["Chiefs", "Bills"], "the competitors stay")
        XCTAssertEqual(malformed.competitors.map(\.record), [nil, nil], "a record of another type or empty is absent")
        let nulled = try XCTUnwrap(odd.games.first { $0.id == "espn:football/nfl:401" })
        XCTAssertNil(nulled.venueName, "venue null")
        XCTAssertEqual(nulled.competitors.first?.record, "10-2-1", "trimmed")
    }

    /// The colour `color` renders as (light appearance), RGBA.
    private static func colour(of color: Color) throws -> [UInt8] {
        let renderer = ImageRenderer(content: color.frame(width: 4, height: 4).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        return Array(rgba(image)[0..<4])
    }

    /// How many pixels of `image` are `colour` (within 3 a channel, opaque).
    private static func pixels(_ image: CGImage, matching colour: [UInt8]) -> Int {
        let bytes = rgba(image)
        var count = 0
        for start in stride(from: 0, to: bytes.count, by: 4) where bytes[start + 3] > 250 {
            if (0..<3).allSatisfy({ abs(Int(bytes[start + $0]) - Int(colour[$0])) <= 3 }) { count += 1 }
        }
        return count
    }

    /// The image's pixels, RGBA (premultiplied), row by row from the top.
    private static func rgba(_ image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    /// T3, 13 Dec: the divider's day is above the line, never over it (an ignored alignment guide put it there); the day
    /// of a first game to come is in the row's label, as the divider before it stands under that label.
    func testTheDividersDayIsAboveItsLine() throws {
        let top: CGFloat = 80
        func image(_ day: String?) throws -> CGImage {
            let renderer = ImageRenderer(content: SportRowDivider(day: day).padding(top))
            renderer.scale = 1
            return try XCTUnwrap(renderer.cgImage)
        }
        let plain = try image(nil), dated = try image("Sun")
        let above = CGRect(x: 0, y: 0, width: CGFloat(dated.width), height: top - 1)
        XCTAssertEqual(Self.drawn(dated, outside: above), Self.drawn(plain, outside: above), "nothing of the day beside the line")
        XCTAssertGreaterThan(Self.drawn(dated, outside: .zero), Self.drawn(plain, outside: .zero), "control: the day is drawn")
        XCTAssertEqual(SportFrontBannerRules.rowLabel(live: 0, soon: true, day: "Sun").rest, "Starting soon · Sun")
        XCTAssertNil(SportFrontBannerRules.rowLabel(live: 1, soon: true, day: "Sun").rest, "1.4.2 (item 10): the live count alone")
        XCTAssertNil(SportFrontBannerRules.rowLabel(live: 1, soon: false, day: nil).rest)
    }

    /// How many pixels of `image` outside `rect` are not transparent.
    private static func drawn(_ image: CGImage, outside rect: CGRect) -> Int {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawnCount: Int = pixels.withUnsafeMutableBytes { buffer -> Int in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var count = 0
            for y in 0..<height {
                for x in 0..<width where !rect.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) {
                    if buffer[(y * width + x) * 4 + 3] > 8 { count += 1 }
                }
            }
            return count
        }
        return drawnCount
    }

    /// 1.4.0 (D1): the tile at rest says the clock or the start time alone (never the day, never the league's words);
    /// the open tile adds the day; a divider carries the day once where the row crosses midnight; the competition
    /// badge has short words and its sport button's colour; a league round stays off the open tile.
    /// Codex 1.4.0 round 2: an open row tile names a stage only for a cup or a final (never "3rd Test").
    func testARowTileNamesAStageOnlyForACupOrAFinal() throws {
        let cases: [(league: String, stage: String, shown: Bool)] = [
            ("Cricket", "3rd Test", false), ("AFL", "Round 20", false), ("AFL", "Grand Final", true),
            ("FA Cup", "Fourth Round", true)]
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for (index, item) in cases.enumerated() where index < games.count {
                games[index]["league"] = item.league
                games[index]["stage"] = item.stage
            }
            json["games"] = games
        }
        XCTAssertGreaterThanOrEqual(front.games.count, cases.count)
        for item in cases {
            let game = try XCTUnwrap(front.games.first { $0.stage?.value == item.stage })
            let words = SportRowTile.words(game, in: front, hidden: false, labels: [:], now: Self.now).competition
            XCTAssertEqual(words.hasSuffix(" · \(item.stage)"), item.shown, "\(item.league) \(item.stage): \(words)")
        }
    }

    func testARowTileSaysTheTimeAloneAndTheDayOnceOnADivider() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 20))!
        let front = try self.front { json in
            let ms = now.timeIntervalSince1970 * 1000
            json["now"] = ms
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices {
                games[index]["status"] = "scheduled"
                games[index]["start"] = ms + Double(index + 1) * 2.5 * 3_600_000 // 22:30, then past midnight
                games[index]["stage"] = index == 0 ? "Round 20" : "Semifinals - 1st Leg"
            }
            json["games"] = games
        }
        let soon = front.games.sorted { $0.start < $1.start }
        XCTAssertGreaterThanOrEqual(soon.count, 3)
        let first = soon[0], later = soon[1]
        let rest = SportRowTile.words(first, in: front, hidden: false, labels: [:], now: now, calendar: calendar)
        XCTAssertEqual(rest.rest, SportRowTile.time(SportFrontText.date(first.start), calendar: calendar))
        XCTAssertFalse(rest.competition.contains("Round 20"), "a league round stays off the tile")
        let next = SportRowTile.words(later, in: front, hidden: false, labels: [:], now: now, calendar: calendar)
        XCTAssertFalse(next.rest.contains("Sun"), "no day on the tile at rest: \(next.rest)")
        XCTAssertTrue(next.open.hasPrefix("Sun"), "the open tile says the day: \(next.open)")
        XCTAssertTrue(next.competition.hasSuffix(" · Semifinals - 1st Leg"), next.competition)
        let days = SportRowTile.dayBreaks(soon, now: now, calendar: calendar)
        XCTAssertNil(days[first.id], "today: no divider")
        XCTAssertEqual(days[later.id], "Sun", "the first game after midnight carries the day")
        XCTAssertEqual(days.count, 1, "the day once")
        for game in soon {
            let words = SportRowTile.words(game, in: front, hidden: false, labels: [:], now: now, calendar: calendar)
            XCTAssertLessThanOrEqual(words.badge.count, 5, words.badge)
            let sport = front.sports.first { $0.league == game.league }?.sportName ?? game.league
            XCTAssertEqual(words.badgeColor,
                           SportFrontText.leagueColorName(SportFrontBannerRules.chip(sport, in: front).league ?? game.league),
                           "the badge has its sport button's colour")
        }
    }

    /// Mark, 9 Dec 2026 (on 423): three days listed too many games; the row lists the next 12 hours.
    func testTheRowListsOnlyTheNextTwelveHours() throws {
        func moved(_ hours: Double) throws -> [String] {
            let front = try self.front { json in
                let now = json["now"] as? Double ?? 0
                var games = json["games"] as? [[String: Any]] ?? []
                for index in games.indices where games[index]["id"] as? String == "espn:racing/f1:1" {
                    games[index]["start"] = now + hours * 3_600_000
                }
                json["games"] = games
            }
            return SportFrontBannerRules.liveRow(front).flatMap(\.games).map(\.id)
        }
        XCTAssertTrue(try moved(11.5).contains("espn:racing/f1:1"), "11.5 hours ahead is listed")
        XCTAssertFalse(try moved(13).contains("espn:racing/f1:1"), "13 hours ahead is not")
        XCTAssertEqual(SportFrontBannerRules.quietTitle, "No games live or starting in the next 12 hours")
    }

    /// Round 47: the banner's colour: the team's own, darkened until white text reads on it; none for a grey kit.
    func testTheBannerTintReadsUnderWhiteText() throws {
        XCTAssertEqual(SportFrontBannerRules.tintHex("203731"), "203731", "dark already: kept")
        let arsenal = try XCTUnwrap(SportFrontBannerRules.tintHex("#EF0107"))
        XCTAssertNotEqual(arsenal, "EF0107", "a bright red is darkened")
        let value = try XCTUnwrap(UInt32(arsenal, radix: 16))
        let rgb = [Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255]
        XCTAssertLessThanOrEqual(SportFrontBannerRules.luminance(rgb), SportFrontBannerRules.tintLuminance + 0.005)
        XCTAssertGreaterThan(rgb[0], rgb[1] * 3, "still red")
        XCTAssertNil(SportFrontBannerRules.tintHex("FFFFFF"), "white: the league colour instead")
        XCTAssertNil(SportFrontBannerRules.tintHex("808080"), "grey")
        XCTAssertNil(SportFrontBannerRules.tintHex("000000"), "black")
        XCTAssertNil(SportFrontBannerRules.tintHex(nil))
        XCTAssertNil(SportFrontBannerRules.tintHex("abc"))
    }

    func testAFollowDecodesItsColour() throws {
        let decode = { (json: String) in try JSONDecoder().decode(SportBanners.Follow.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"name":"Arsenal","league":"EPL","color":"EF0107"}"#).color, "EF0107")
        XCTAssertNil(try decode(#"{"name":"Arsenal","league":"EPL"}"#).color, "before server 0928")
        XCTAssertNil(try decode(#"{"name":"Arsenal","league":"EPL","color":7}"#).color, "tolerant of a wrong type")
    }

    /// 1.3.1: a sport in `sections` (Football starting soon) has no `more` entry: its chip's next date is its leagues'
    /// earliest `sports[].next` still to come; `more[].next` wins when sent.
    func testASectionSportsChipHasItsNextDate() throws {
        let now = 1_793_410_062_253.0
        let front = try self.front { json in
            var sports = json["sports"] as? [[String: Any]] ?? []
            sports += [["league": "EPL", "sport": "Football", "live": 0, "line": "next",
                        "next": ["gameId": "e1", "start": now + 7_200_000]],
                       ["league": "FA Cup", "sport": "Football", "live": 0, "line": "next",
                        "next": ["gameId": "f1", "start": now + 3_600_000]],
                       ["league": "UEFA", "sport": "Football", "live": 0, "line": "next",
                        "next": ["gameId": "u1", "start": now - 60_000]]]
            json["sports"] = sports
            json["sections"] = [["sport": "Football", "reason": "soon", "leagues": ["EPL", "FA Cup", "UEFA"]]]
            json["more"] = [["sport": "F1", "live": 0, "leagues": ["F1"], "next": now + 86_400_000]]
        }
        XCTAssertEqual(front.now, now, "control: the fixture's now")
        XCTAssertEqual(SportFrontBannerRules.chip("Football", in: front).next, now + 3_600_000,
                       "the earliest league start to come (a past one is skipped)")
        XCTAssertEqual(SportFrontBannerRules.chip("F1", in: front).next, now + 86_400_000,
                       "more[].next wins over the league's own (sports[] has F1 two hours ahead)")
        XCTAssertNil(SportFrontBannerRules.chip("Cricket", in: front).next, "no next anywhere")
        let chip = SportFrontBannerRules.chip("Football", in: front)
        XCTAssertEqual(SportFrontBannerRules.chipLine(chip, now: SportFrontText.date(now)),
                       SportFrontBannerRules.nextWords(now + 3_600_000, now: SportFrontText.date(now)))
        XCTAssertNotNil(SportFrontBannerRules.chipLine(chip, now: SportFrontText.date(now)), "the chip says Next …")
    }

    func testAChipCarriesItsLeagueForItsColour() throws {
        let chips = SportFrontBannerRules.chips(try front())
        XCTAssertFalse(chips.isEmpty)
        XCTAssertTrue(chips.allSatisfy { $0.league != nil }, "\(chips)")
    }

    /// Mark, 9 Dec 2026 (on 426): the row's cricket internationals are the full members' and the followed ones.
    func testTheRowLeavesOutAssociateInternationals() throws {
        func game(_ base: [String: Any], _ id: String, _ a: String, _ b: String, followed: Bool = false,
                  league: String = "Cricket") -> [String: Any] {
            var g = base
            g["id"] = id; g["league"] = league; g["title"] = "\(a) v \(b)"; g["followed"] = followed
            g.removeValue(forKey: "scores"); g.removeValue(forKey: "situation")
            g["competitors"] = [["id": "1", "name": a, "logo": NSNull()], ["id": "2", "name": b, "logo": NSNull()]]
            return g
        }
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            let base = games[0]
            for var g in [game(base, "c1", "Canada", "Italy"), game(base, "c2", "India", "England"),
                          game(base, "c3", "Ireland", "Scotland"), game(base, "c4", "Nepal", "Australia", followed: true),
                          game(base, "c5", "India Women", "Sri Lanka Women", league: "Women's Cricket"),
                          game(base, "c6", "Jersey", "Uganda", league: "Women's Cricket")] {
                g["start"] = now - 60_000
                games.append(g)
            }
            json["games"] = games
        }
        let ids = Set(SportFrontBannerRules.liveRow(front).flatMap(\.games).map(\.id))
        XCTAssertFalse(ids.contains("c1"), "associates")
        XCTAssertTrue(ids.contains("c2"), "two full members")
        XCTAssertFalse(ids.contains("c3"), "one full member is not enough")
        XCTAssertTrue(ids.contains("c4"), "followed, whoever the opponent")
        XCTAssertTrue(ids.contains("c5"), "women's full members")
        XCTAssertFalse(ids.contains("c6"))
        XCTAssertTrue(ids.contains("guide:ev-cricket"), "a guide listing without sides stays")
        XCTAssertTrue(SportFrontBannerRules.fullMember("West Indies Men"))
        XCTAssertFalse(SportFrontBannerRules.fullMember("India A"))
    }

    /// 1.3.1: the server's `inRow` (C-R, on every card) decides; without it (an older server) the local rule above.
    func testTheServersInRowDecides() throws {
        func game(_ base: [String: Any], _ id: String, _ a: String, _ b: String, inRow: Any?) -> [String: Any] {
            var g = base
            g["id"] = id; g["league"] = "Cricket"; g["title"] = "\(a) v \(b)"; g["followed"] = false
            g.removeValue(forKey: "scores"); g.removeValue(forKey: "situation")
            g["competitors"] = [["id": "1", "name": a, "logo": NSNull()], ["id": "2", "name": b, "logo": NSNull()]]
            if let inRow { g["inRow"] = inRow } else { g.removeValue(forKey: "inRow") }
            return g
        }
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            let base = games[0]
            for var g in [game(base, "s1", "Canada", "Italy", inRow: true), game(base, "s2", "India", "England", inRow: false),
                          game(base, "s3", "Nepal", "Oman", inRow: "yes"), game(base, "s4", "Nepal", "Oman", inRow: nil),
                          game(base, "s5", "India", "England", inRow: NSNull())] {
                g["start"] = now - 60_000
                games.append(g)
            }
            json["games"] = games
        }
        XCTAssertEqual(front.game("s1")?.inRow?.value, true)
        XCTAssertNil(try XCTUnwrap(front.game("s3"), "a wrong type keeps the card").inRow?.value)
        XCTAssertNil(front.game("s4")?.inRow, "an older server")
        let ids = Set(SportFrontBannerRules.tvRow(front).live.map(\.id))
        XCTAssertTrue(ids.contains("s1"), "the server says in: associates or not")
        XCTAssertFalse(ids.contains("s2"), "the server says out: full members or not")
        XCTAssertFalse(ids.contains("s3"), "a wrong type: the local rule (associates)")
        XCTAssertFalse(ids.contains("s4"), "absent: the local rule (associates)")
        XCTAssertTrue(ids.contains("s5"), "null: the local rule (full members)")
    }

    func testTheSportWithMostLiveComesFirst() throws {
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:406" { games[index]["status"] = "live" }
            json["games"] = games
        }
        XCTAssertEqual(SportFrontBannerRules.liveRow(front).filter(\.live).map(\.sport), ["NFL", "NBA"])
        let nbaFirst = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            var extra = games.first { $0["id"] as? String == "espn:basketball/nba:1" } ?? [:]
            extra["id"] = "espn:basketball/nba:2"
            games.append(extra)
            json["games"] = games
        }
        XCTAssertEqual(SportFrontBannerRules.liveRow(nbaFirst).filter(\.live).map(\.sport), ["NBA", "NFL"], "two live beat one")
    }

    /// Mark, 12 Dec 2026 (1.3.1): a followed game shows its score too (before, status only); hidden scores and no scores
    /// feed still show none.
    func testAFollowedGameShowsItsScoreAndHiddenScoresShowNone() throws {
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String != nil {
                games[index]["scores"] = ["21", "17"]
                games[index]["freshness"] = "fresh"
            }
            json["games"] = games
            json["scores"] = "fresh"
        }
        let packers = try XCTUnwrap(front.game("espn:football/nfl:401"))
        let nba = try XCTUnwrap(front.game("espn:basketball/nba:1"))
        XCTAssertEqual(packers.followed, true)
        XCTAssertEqual(SportFrontBannerRules.miniScores(packers, in: front, hidden: false), ["21", "17"], "followed: the score too")
        XCTAssertNil(SportFrontBannerRules.miniScores(packers, in: front, hidden: true), "followed, scores hidden")
        XCTAssertEqual(SportFrontBannerRules.miniScores(nba, in: front, hidden: false), ["21", "17"])
        XCTAssertNil(SportFrontBannerRules.miniScores(nba, in: front, hidden: true), "scores hidden")
        let off = try self.front { json in json["scores"] = "unavailable" }
        XCTAssertNil(SportFrontBannerRules.miniScores(try XCTUnwrap(off.game("espn:basketball/nba:1")), in: off, hidden: false))
        XCTAssertNil(SportFrontBannerRules.miniScores(try XCTUnwrap(off.game("espn:football/nfl:401")), in: off, hidden: false),
                     "followed, no scores feed")
        XCTAssertEqual(SportFrontBannerRules.miniStatus(try XCTUnwrap(off.game("espn:basketball/nba:1")), in: off, hidden: false,
                                                        now: Self.now), "", "without the scores feed only the LIVE badge")
    }

    /// Mark, 12 Dec 2026 (1.3.1): a resting row tile shows a cricket side's current innings, never cut short; opened, the
    /// whole score.
    func testARestingTileShowsTheCurrentInnings() {
        XCTAssertEqual(SportFrontBannerRules.restScore("326/4"), "326/4")
        XCTAssertEqual(SportFrontBannerRules.restScore("326/4 & 120/2 (35.2 ov)"), "120/2", "the last innings, no overs")
        XCTAssertEqual(SportFrontBannerRules.restScore("406/5d & 169"), "169")
        XCTAssertEqual(SportFrontBannerRules.restScore("406/5d"), "406/5d")
        XCTAssertEqual(SportFrontBannerRules.restScore("245/6 (48.2)"), "245/6")
        XCTAssertEqual(SportFrontBannerRules.restScore("283 (45.5/50 ov)"), "283")
        XCTAssertEqual(SportFrontBannerRules.restScore(""), "", "a side yet to bat")
        XCTAssertEqual(SportFrontBannerRules.restScore("21"), "21", "other sports as they are")
        let scores = ["326/4 & 120/2 (35.2 ov)", "250"]
        XCTAssertEqual(SportFrontBannerRules.tileScores(scores, open: false), ["120/2", "250"])
        XCTAssertEqual(SportFrontBannerRules.tileScores(scores, open: true), ["326/4 & 120/2", "250"],
                       "opened: every innings, no overs (Mark, 12 Dec)")
        XCTAssertEqual(SportFrontBannerRules.openScore("406/5d & 169 (40 ov)"), "406/5d & 169")
        XCTAssertEqual(SportFrontBannerRules.openScore("21"), "21", "other sports as they are")
        XCTAssertEqual(SportFrontBannerRules.openScore(""), "")
        XCTAssertNil(SportFrontBannerRules.tileScores(nil, open: false))
    }

    func testTheChipsCountWhatIsLive() throws {
        let chips = SportFrontBannerRules.chips(try front())
        XCTAssertEqual(chips.map(\.sport), ["F1", "NFL", "NBA", "Cricket"])
        XCTAssertEqual(chips.map(\.live), [0, 1, 1, 0])
    }

    func testTheModelAsksForTheBannersOnlyWithTheFlagAndThePage() throws {
        let model = SportFrontModel(client: APIClient(address: try ServerAddress("http://192.0.2.1:3000"), token: "t", info: nil))
        XCTAssertFalse(model.bannersWanted, "the iPhone's page does not ask")
        XCTAssertFalse(model.bannersEnabled, "an older server: no flag")
        model.setFixtureBanners(try banners())
        XCTAssertEqual(model.banners?.banners.count, 2)
    }

    /// Codex round 1 (medium): a Top Shelf game link (`AppModel` → `SportFrontModel.requestHero`) shows that game on the
    /// redesigned page: the banner with that event (or session) and its index, else the row's tile. Before the fix the
    /// page ignored the request (only the old hero read it) and none of this existed.
    func testATopShelfGameLinkRevealsItsBannerEventOrRowTile() throws {
        typealias R = SportFrontBannerRules
        let front = try self.front()
        let answer = try banners()
        let piastri = answer.banners[0].id
        XCTAssertEqual(R.reveal("espn:racing/f1:1", banners: answer, front: front), .banner(piastri, event: 1, session: nil))
        XCTAssertEqual(R.reveal("espn:racing/f1:1:fp3", banners: answer, front: front), .banner(piastri, event: 1, session: 0),
                       "a session's card")
        XCTAssertEqual(R.reveal("espn:soccer/uefa.champions:12", banners: answer, front: front),
                       .banner(answer.banners[1].id, event: 2, session: nil))
        XCTAssertEqual(R.reveal("espn:basketball/nba:1", banners: answer, front: front), .row("espn:basketball/nba:1"),
                       "no banner has it: the row's tile")
        XCTAssertNil(R.reveal("espn:football/nfl:405", banners: answer, front: front), "a result in neither")
        let built = R.fallback(front)
        XCTAssertEqual(R.reveal("espn:football/nfl:401", banners: built, front: front), .banner(built.banners[1].id, event: 0, session: nil),
                       "without C-Z: the follow's game")

        // The model: a request before the answer is resolved when it comes; the page clears it once shown.
        let model = SportFrontModel(client: APIClient(address: try ServerAddress("http://192.0.2.1:3000"), token: "t", info: nil))
        model.requestHero("espn:football/nfl:401")
        XCTAssertNil(model.reveal, "no answer yet")
        model.setFixture(front)
        XCTAssertEqual(model.reveal, .banner(built.banners[1].id, event: 0, session: nil))
        model.revealed()
        XCTAssertNil(model.reveal)
        model.requestHero("espn:basketball/nba:1")
        XCTAssertEqual(model.reveal, .row("espn:basketball/nba:1"), "with the answer on screen: at once")
        model.revealed()
        model.requestHero("espn:football/nfl:405")
        XCTAssertNil(model.reveal, "not on the page")
        model.setFixture(front)
        XCTAssertNil(model.reveal, "the next answer has it nowhere either: dropped")
    }

    /// Codex sign-off (medium): a Top Shelf race link with qualifying already chosen shows the race. C-Z gives the weekend
    /// and its race session the same card id; the session wins, and replaces the earlier choice. Before the fix the link
    /// matched the weekend (no session) and the chosen qualifying stayed selected and acted on.
    func testARaceLinkSelectsTheRaceOverAnEarlierSessionChoice() throws {
        typealias R = SportFrontBannerRules
        let front = try self.front()
        let start = Self.now.timeIntervalSince1970 * 1000
        let weekend = SportBanners.Event(id: "espn:racing/f1:1", name: "Mexico City Grand Prix", start: start + 86_400_000,
                                         status: .scheduled, sessions: [
            SportBanners.Session(id: "espn:racing/f1:fp3", name: "FP3", start: start - 7_200_000, status: .finished),
            SportBanners.Session(id: "espn:racing/f1:q", name: "Qualifying", start: start - 600_000, status: .finished),
            SportBanners.Session(id: "espn:racing/f1:1", name: "Race", start: start + 86_400_000, status: .scheduled)])
        let banner = SportBanners.Banner(follow: SportBanners.Follow(name: "Oscar Piastri", league: "F1", kind: .driver),
                                         featured: 0, events: [weekend])
        let answer = SportBanners(now: start, spoilerFree: false, scores: "fresh", banners: [banner])
        let reveal = R.reveal("espn:racing/f1:1", banners: answer, front: front)
        XCTAssertEqual(reveal, .banner(banner.id, event: 0, session: 2), "the race session, not the weekend")

        let key = R.sessionKey(banner, weekend)
        let qualifying = [key: 1, "other|event": 0]
        let chosen = R.revealedSessions(qualifying, banner: banner, event: weekend, session: 2)
        XCTAssertEqual(chosen, [key: 2, "other|event": 0], "the race replaces qualifying; other choices stay")
        let shown = R.shown(banner, chosenEvent: 0, chosenSessions: chosen, front: front, hidden: false, now: Self.now)
        XCTAssertEqual(shown.session?.name, "Race")
        XCTAssertEqual(shown.actsOn, "espn:racing/f1:1")

        // A link to an event with no session of that id clears the earlier choice: the event's own state shows.
        let cleared = R.revealedSessions(qualifying, banner: banner, event: weekend, session: nil)
        XCTAssertEqual(cleared, ["other|event": 0])
        XCTAssertNil(R.shown(banner, chosenEvent: 0, chosenSessions: cleared, front: front, hidden: false, now: Self.now).session)
    }

    /// Codex round 1 (high): a refresh whose C-R read succeeds and whose C-Z read fails keeps the banners, but without a
    /// result, a score or a ladder (since they came, a game may have become one not yet watched, which the server would
    /// now hide). Before the fix the previous banners stayed as they were: the Arsenal win's "W" and "2–0" and Piastri's
    /// ladder were still there after the failed read.
    func testAFailedBannersRefreshKeepsTheBannersWithoutResults() async throws {
        BannerRoutes.reset()
        defer { BannerRoutes.reset() }
        BannerRoutes.routes["/api/sports/front"] = (200, try Fixture.data("sport-front-0381.json"))
        BannerRoutes.routes["/api/sports/front/banners"] = (200, try Fixture.data("sport-front-banners.json"))
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFrontBanners":true}}"#.utf8))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BannerRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info)
        let model = SportFrontModel(client: client)
        model.bannersWanted = true
        await model.load()
        XCTAssertEqual(model.banners?.banners[1].events[0].result, "W", "the first answer, as sent")
        XCTAssertEqual(model.banners?.banners[1].events[0].score, "2–0")
        XCTAssertNotNil(model.banners?.banners[0].ladder)

        BannerRoutes.routes["/api/sports/front/banners"] = (500, Data(#"{"error":"down"}"#.utf8))
        await model.load()
        XCTAssertNotNil(model.front)
        XCTAssertFalse(model.stale, "C-R's refresh succeeded")
        let kept = try XCTUnwrap(model.banners, "the banners stay")
        XCTAssertEqual(kept.banners.map(\.follow.name), ["Oscar Piastri", "Arsenal"])
        XCTAssertEqual(kept.banners[1].events.map(\.id), try banners().banners[1].events.map(\.id), "the events stay")
        XCTAssertTrue(kept.banners.allSatisfy { $0.ladder == nil }, "no ladder")
        XCTAssertTrue(kept.banners.flatMap(\.events).allSatisfy { $0.result == nil && $0.score == nil }, "no result or score")

        // The rule, pure: a new answer is taken as sent; none before a first answer.
        let fresh = try banners()
        XCTAssertEqual(SportFrontModel.banners(previous: kept, refreshed: fresh), fresh)
        XCTAssertNil(SportFrontModel.banners(previous: nil, refreshed: nil))
        XCTAssertEqual(SportFrontModel.banners(previous: fresh, refreshed: nil), fresh.withoutResults)
    }

    /// 1.15.0 (Codex fix check, medium): the front answer's arrival (`receivedAt`) is when C-R answered, not when it was
    /// published after the banners: a scheduled list asked for between the two is newer than its recording marks.
    func testTheFrontAnswerKeepsWhenItArrivedBeforeTheBanners() async throws {
        BannerRoutes.reset()
        defer { BannerRoutes.reset() }
        BannerRoutes.routes["/api/sports/front"] = (200, try Fixture.data("sport-front-0381.json"))
        BannerRoutes.routes["/api/sports/front/banners"] = (200, try Fixture.data("sport-front-banners.json"))
        BannerRoutes.delays["/api/sports/front/banners"] = 0.6
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFrontBanners":true}}"#.utf8))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BannerRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info)
        let model = SportFrontModel(client: client)
        model.bannersWanted = true
        await model.load()
        let arrived = try XCTUnwrap(model.receivedAt), published = try XCTUnwrap(model.updatedAt)
        XCTAssertGreaterThan(published.timeIntervalSince(arrived), 0.3, "arrival is before the banners came")
    }

    /// Codex sign-off (high): C-Z's outcome is handled when C-R's read fails too. Both failing leaves the banners without
    /// results, scores or ladders; C-Z answering (here withholding the Arsenal win's result and score) is taken. Before
    /// the fix a failed C-R read skipped C-Z altogether: the "W", the "2–0" and the ladder stayed in both cases.
    func testAFailedFrontRefreshStillHandlesTheBannersOutcome() async throws {
        BannerRoutes.reset()
        defer { BannerRoutes.reset() }
        BannerRoutes.routes["/api/sports/front"] = (200, try Fixture.data("sport-front-0381.json"))
        BannerRoutes.routes["/api/sports/front/banners"] = (200, try Fixture.data("sport-front-banners.json"))
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFrontBanners":true}}"#.utf8))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BannerRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info)
        let model = SportFrontModel(client: client)
        model.bannersWanted = true
        await model.load()
        XCTAssertEqual(model.banners?.banners[1].events[0].result, "W", "the first answer, as sent")
        XCTAssertNotNil(model.banners?.banners[0].ladder)

        // Both fail: the previous C-R answer stays (stale), the banners lose their results.
        BannerRoutes.routes["/api/sports/front"] = (500, Data(#"{"error":"down"}"#.utf8))
        BannerRoutes.routes["/api/sports/front/banners"] = (500, Data(#"{"error":"down"}"#.utf8))
        await model.load()
        XCTAssertNotNil(model.front)
        XCTAssertTrue(model.stale, "C-R's refresh failed")
        let stripped = try XCTUnwrap(model.banners, "the banners stay")
        XCTAssertEqual(stripped.banners.map(\.follow.name), ["Oscar Piastri", "Arsenal"])
        XCTAssertTrue(stripped.banners.allSatisfy { $0.ladder == nil }, "no ladder")
        XCTAssertTrue(stripped.banners.flatMap(\.events).allSatisfy { $0.result == nil && $0.score == nil },
                      "no result or score")

        // C-R fails, C-Z answers without the win's result: the new answer is taken.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-banners.json")) as? [String: Any])
        var list = try XCTUnwrap(json["banners"] as? [[String: Any]])
        var events = try XCTUnwrap(list[1]["events"] as? [[String: Any]])
        events[0]["result"] = NSNull()
        events[0]["score"] = NSNull()
        list[1]["events"] = events
        json["banners"] = list
        let withheld = try JSONSerialization.data(withJSONObject: json)
        BannerRoutes.routes["/api/sports/front/banners"] = (200, withheld)
        await model.load()
        XCTAssertTrue(model.stale, "C-R's refresh failed again")
        let taken = try XCTUnwrap(model.banners)
        XCTAssertEqual(taken, try JSONDecoder().decode(SportBanners.self, from: withheld), "C-Z's answer, as sent")
        XCTAssertNil(taken.banners[1].events[0].result)
        XCTAssertNotNil(taken.banners[0].ladder, "the new answer's ladder")
    }

    /// Codex sign-off round 3 (medium): a Top Shelf game asked for before the banners that hold it is shown when a refresh
    /// brings them, even though C-R's read failed (its previous answer stays). Before the fix only a C-R answer resolved
    /// the request: the game was never shown, until C-R answered again.
    func testAPendingRevealIsFoundInFreshBannersWhenTheFrontRefreshFails() async throws {
        BannerRoutes.reset()
        defer { BannerRoutes.reset() }
        BannerRoutes.routes["/api/sports/front"] = (200, try Fixture.data("sport-front-0381.json"))
        BannerRoutes.routes["/api/sports/front/banners"] = (500, Data(#"{"error":"down"}"#.utf8))
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFrontBanners":true}}"#.utf8))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BannerRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info)
        let model = SportFrontModel(client: client)
        model.bannersWanted = true
        await model.load()
        XCTAssertNotNil(model.front)
        XCTAssertNil(model.banners, "C-Z failed: no banners yet")

        model.requestHero("espn:soccer/uefa.champions:12")
        XCTAssertNil(model.reveal, "neither the answer nor its built banners have it")

        // C-R fails, and C-Z answers with nothing holding it: the request is kept
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-banners.json")) as? [String: Any])
        var list = try XCTUnwrap(json["banners"] as? [[String: Any]])
        var events = try XCTUnwrap(list[1]["events"] as? [[String: Any]])
        events.remove(at: 2)
        list[1]["events"] = events
        json["banners"] = list
        BannerRoutes.routes["/api/sports/front"] = (500, Data(#"{"error":"down"}"#.utf8))
        BannerRoutes.routes["/api/sports/front/banners"] = (200, try JSONSerialization.data(withJSONObject: json))
        await model.load()
        XCTAssertTrue(model.stale)
        XCTAssertNil(model.reveal, "not in these banners")

        // C-R fails again, C-Z answers with it: shown
        BannerRoutes.routes["/api/sports/front/banners"] = (200, try Fixture.data("sport-front-banners.json"))
        await model.load()
        XCTAssertTrue(model.stale)
        let answer = try banners()
        XCTAssertEqual(model.reveal, .banner(answer.banners[1].id, event: 2, session: nil))
    }

    // MARK: TestFlight 504

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func dayDate(_ date: Date, _ calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
            .replacingOccurrences(of: ",", with: "")
    }

    /// 1.4.1: a date reads "Thu 25 Mar", never "Thu, 25 Mar" (an Apple TV in Australia showed "Next Thu, 25 Mar").
    func testADayAndDateHasNoComma() {
        let calendar = Self.utc
        for days in 0..<14 {
            let date = Self.now.addingTimeInterval(Double(days) * 86_400)
            XCTAssertFalse(SportFrontBannerRules.dayDate(date, calendar: calendar).contains(","))
        }
        let later = Self.now.addingTimeInterval(20 * 86_400)
        XCTAssertEqual(SportFrontBannerRules.nextWords(later.timeIntervalSince1970 * 1000, now: Self.now, calendar: calendar),
                       "Next \(Self.dayDate(later, calendar))")
    }

    #if os(tvOS)
    /// 1.4.1: the longest next date fits a sport button at full size; "Next Sun 1:20 pm" was cut to "Next Sun 1:20 p…".
    func testASportButtonHoldsTheLongestNextDate() {
        let base = UIFont.monospacedDigitSystemFont(ofSize: PigType.caption, weight: .heavy)
        let font = UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: PigType.caption)
        let room = SportFrontMetrics.chip.width - 2 * PigSpacing.m
        let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        for words in days.flatMap({ ["Next \($0) 12:45 pm", "Next \($0) 25 Sept"] }) {
            let width = (words as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(width.rounded(.up), room, "\(words) is \(width) wide")
        }
    }
    #endif

    /// A2: a date within the last six days read as the weekday to come ("Mon 12:00 am" for last Monday). Before the fix
    /// `dateLine` and `shortDate` gave the weekday and time for any date within six days either side.
    func testAPastDateReadsAsPast() {
        typealias R = SportFrontBannerRules
        let calendar = Self.utc
        let past = Self.now.addingTimeInterval(-2 * 86_400)
        XCTAssertEqual(R.dateLine(past, now: Self.now, calendar: calendar), Self.dayDate(past, calendar))
        XCTAssertEqual(R.shortDate(past, now: Self.now, calendar: calendar), Self.dayDate(past, calendar))
        let longAgo = Self.now.addingTimeInterval(-20 * 86_400)
        XCTAssertEqual(R.dateLine(longAgo, now: Self.now, calendar: calendar), Self.dayDate(longAgo, calendar), "no time on a past day")
        // Today and the days to come are as before.
        let soon = Self.now.addingTimeInterval(2 * 86_400)
        XCTAssertEqual(R.dateLine(soon, now: Self.now, calendar: calendar), SportFrontText.when(soon, now: Self.now, calendar: calendar))
        XCTAssertEqual(R.shortDate(soon, now: Self.now, calendar: calendar), SportFrontText.when(soon, now: Self.now, calendar: calendar))
        let earlierToday = calendar.startOfDay(for: Self.now)
        XCTAssertEqual(R.dateLine(earlierToday, now: Self.now, calendar: calendar),
                       SportFrontText.when(earlierToday, now: Self.now, calendar: calendar), "today: its time")

        // A finished game's meta line and a driver's race already run.
        let start = past.timeIntervalSince1970 * 1000
        let game = SportBanners.Event(id: "g", name: "Arsenal v Fulham", start: start, status: .finished, venue: "Emirates")
        XCTAssertEqual(R.top(event: game, kind: .team, hidden: false, now: Self.now, calendar: calendar).meta,
                       "Emirates · \(Self.dayDate(past, calendar))")
        let race = SportBanners.Event(id: "r", name: "Abu Dhabi Grand Prix", start: start, status: .finished)
        let top = R.top(event: race, kind: .driver, hidden: false, now: Self.now, calendar: calendar)
        XCTAssertEqual(top.kicker, "Last race · not recorded")
        XCTAssertEqual(top.meta, Self.dayDate(past, calendar))
        let next = SportBanners.Event(id: "n", name: "Bahrain Grand Prix", start: soon.timeIntervalSince1970 * 1000)
        XCTAssertEqual(R.top(event: next, kind: .driver, hidden: false, now: Self.now, calendar: calendar).kicker, "Race · next")
    }

    /// A2: C-Z's `offSeason` and `nextSeasonStart` decode (optional: an older server sends neither) and the kicker says
    /// "Off season", with the next season's start when known. Before, neither key was read.
    func testAFollowOutOfSeasonSaysSo() throws {
        let json = """
        {"now": 1793410062253, "spoilerFree": false, "scores": "fresh", "banners": [
          {"follow": {"name": "Arsenal", "league": "EPL"}, "featured": 0, "offSeason": true, "nextSeasonStart": 1796000000000,
           "events": [{"id": "espn:soccer/eng.1:1", "name": "Arsenal v Fulham", "start": 1793000000000, "status": "finished",
                       "watch": {"state": "watched"}}]},
          {"follow": {"name": "Leeds", "league": "EPL"}, "offSeason": true, "nextSeasonStart": "soon", "events": []},
          {"follow": {"name": "Spurs", "league": "EPL"}, "nextSeasonStart": 1796000000000, "events": []}
        ]}
        """
        let answer = try JSONDecoder().decode(SportBanners.self, from: Data(json.utf8))
        XCTAssertEqual(answer.banners.map(\.offSeason), [true, true, false])
        XCTAssertEqual(answer.banners.map(\.nextSeasonStart), [1_796_000_000_000, nil, nil],
                       "a start that is not a time, or one without offSeason, is left out")
        let calendar = Self.utc
        let day = Date(timeIntervalSince1970: 1_796_000_000)
            .formatted(Date.FormatStyle(timeZone: calendar.timeZone).day().month(.abbreviated))
        let arsenal = answer.banners[0]
        XCTAssertEqual(SportFrontBannerRules.offSeasonKicker(arsenal, calendar: calendar), "Off season · next season \(day)")
        let page = try front()
        let shown = SportFrontBannerRules.shown(arsenal, chosenEvent: nil, chosenSessions: [:], front: page, hidden: false,
                                                now: Self.now, calendar: calendar)
        XCTAssertEqual(shown.top?.kicker, "Off season · next season \(day)")
        XCTAssertEqual(shown.top?.tone, .plain)
        XCTAssertEqual(shown.top?.title, "Arsenal v Fulham", "the last game stays on the banner")
        XCTAssertEqual(SportFrontBannerRules.offSeasonKicker(answer.banners[1]), "Off season")
        XCTAssertNil(SportFrontBannerRules.offSeasonKicker(answer.banners[2]))
        // The fixture (no offSeason key): in season.
        XCTAssertEqual(try banners().banners.map(\.offSeason), [false, false])
    }

    /// A20: Arsenal's ladder held back by the spoiler guard (`ladder: null`) drew nothing, a hole in the bar. A team's
    /// missing ladder is now a blank placeholder of the same rows; a driver's is still nothing.
    func testATeamsHeldBackLadderLeavesNoHole() throws {
        typealias R = SportFrontBannerRules
        let answer = try banners()
        let piastri = answer.banners[0], arsenal = answer.banners[1]
        XCTAssertNil(arsenal.ladder)
        XCTAssertEqual(R.ladderShown(arsenal, hidden: false, scoresUnavailable: false), .placeholder)
        XCTAssertEqual(R.ladderShown(piastri, hidden: false, scoresUnavailable: false),
                       .rows(Array(piastri.ladder?.rows.prefix(3) ?? [])))
        XCTAssertEqual(R.ladderShown(piastri, hidden: true, scoresUnavailable: false), .nothing, "a driver's: nothing, as before")
        var shown = arsenal
        shown.ladder = SportBanners.Ladder(rows: [.init(pos: "1", name: "Arsenal", value: "30", followed: true)])
        XCTAssertEqual(R.ladderShown(shown, hidden: false, scoresUnavailable: false),
                       .rows([.init(pos: "1", name: "Arsenal", value: "30", followed: true)]))
        XCTAssertEqual(R.ladderShown(shown, hidden: true, scoresUnavailable: false), .placeholder, "scores hidden: blank")
    }

    /// 1.4.3 (item 24, Mark 07:31Z): a banner with no ladder (tennis, cricket) still drew the divider and its two gaps,
    /// so its tiles started in from the bar's edge. No ladder column: no divider, the first tile at the bar's inset. An
    /// international cricket side never has a ladder, so it is never a blank placeholder.
    func testABannerWithNoLadderHasNoDividerAndItsTilesStartAtTheInset() throws {
        typealias R = SportFrontBannerRules
        let json = """
        {"now": 1793410062253, "spoilerFree": false, "scores": "fresh", "banners": [
          {"follow": {"name": "Australia", "league": "Cricket", "sport": "Cricket"}, "events": []},
          {"follow": {"name": "Alex de Minaur", "league": "ATP", "kind": "player"}, "events": []}
        ]}
        """
        let answer = try JSONDecoder().decode(SportBanners.self, from: Data(json.utf8))
        XCTAssertEqual(answer.banners.count, 2)
        let cricket = answer.banners[0], tennis = answer.banners[1]
        XCTAssertEqual(cricket.follow.kind, .team, "an older answer's national side reads as a team")
        for banner in [cricket, tennis] {
            let shown = R.ladderShown(banner, hidden: false, scoresUnavailable: false)
            XCTAssertEqual(shown, .nothing, banner.follow.name)
            XCTAssertFalse(R.barShowsLadder(shown, scoresUnavailable: false), "no ladder column, no divider")
            XCTAssertEqual(R.barFirstTileX(showsLadder: R.barShowsLadder(shown, scoresUnavailable: false),
                                           inset: SportFrontMetrics.barInset, ladderWidth: SportFrontMetrics.ladderWidth,
                                           gap: PigSpacing.l),
                           SportFrontMetrics.barInset, "the first tile at the bar's inset")
            XCTAssertTrue(R.barShowsLadder(R.ladderShown(banner, hidden: false, scoresUnavailable: true), scoresUnavailable: true),
                          "the scores-unavailable note keeps its column")
        }
        // A club's held-back ladder keeps its blank rows, and so its column and divider.
        let arsenal = try banners().banners[1]
        XCTAssertTrue(R.barShowsLadder(R.ladderShown(arsenal, hidden: false, scoresUnavailable: false), scoresUnavailable: false))
        XCTAssertEqual(R.barFirstTileX(showsLadder: true, inset: SportFrontMetrics.barInset,
                                       ladderWidth: SportFrontMetrics.ladderWidth, gap: PigSpacing.l),
                       SportFrontMetrics.barInset + SportFrontMetrics.ladderWidth + 2 * PigSpacing.l + 1)
    }

    /// A21: an F1 tile or backdrop with no art showed nothing; it now shows the series logo (C-Z `follow.seriesLogo`).
    func testAnF1TileWithNoArtShowsTheSeriesLogo() throws {
        typealias R = SportFrontBannerRules
        let driver = try JSONDecoder().decode(SportBanners.Follow.self, from: Data(
            #"{"name": "Oscar Piastri", "league": "F1", "kind": "driver", "seriesLogo": "/api/logo/f1"}"#.utf8))
        XCTAssertEqual(driver.cachedSeriesLogo, "/api/logo/f1")
        let piastri = try banners().banners[0]
        XCTAssertNil(piastri.follow.seriesLogo, "absent from an older server")
        XCTAssertNil(R.tileArt(piastri.events[1], follow: piastri.follow), "no art and no series logo: nothing")
        XCTAssertEqual(R.tileArt(piastri.events[1], follow: driver), "/api/logo/f1", "no circuit map: the series logo")
        XCTAssertEqual(R.tileArt(piastri.events[0], follow: driver), "/api/logo/circuit-abu", "the circuit map first")
        XCTAssertEqual(R.tileArt(nil, follow: driver), "/api/logo/f1")
        XCTAssertEqual(R.backdropArt(driver), "/api/logo/f1", "a driver has no logo of his own")
        XCTAssertNil(R.backdropArt(piastri.follow))
        let team = SportBanners.Follow(name: "Arsenal", league: "EPL", logo: "/api/logo/ars", seriesLogo: "/api/logo/epl")
        XCTAssertEqual(R.backdropArt(team), "/api/logo/ars", "the follow's own logo first")
        let elsewhere = SportBanners.Follow(name: "Oscar Piastri", league: "F1", kind: .driver, seriesLogo: "https://elsewhere/f1.png")
        XCTAssertNil(R.tileArt(piastri.events[1], follow: elsewhere), "only a logo-cache path is drawn")
    }

    /// The fixture, changed as JSON first.
    private func front(_ change: (inout [String: Any]) -> Void) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json")) as? [String: Any])
        change(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }
}

/// C-R and C-Z for the model test: each path's status and body, set by the test.
private final class BannerRoutes: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: (status: Int, body: Data)] = [:]
    /// How late a path answers (seconds), else at once.
    nonisolated(unsafe) static var delays: [String: TimeInterval] = [:]

    static func reset() { routes = [:]; delays = [:] }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if let delay = Self.delays[request.url?.path ?? ""] {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { self.answer() }
        } else {
            answer()
        }
    }
    private func answer() {
        let route = Self.routes[request.url?.path ?? ""] ?? (404, Data(#"{"error":"not found"}"#.utf8))
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: route.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: route.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
