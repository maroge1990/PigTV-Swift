import XCTest
import SwiftUI
@testable import PigBase
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

// C-P (#21): the Formula 1 page. `f1-page-0346.json` is the server's own answer (server 0346's sportPageF1 over its
// captured ESPN feed of 30 Oct 2026, the first session given one channel with its own airing), so the decoding is
// checked against what the server really sends. The presentation rules are pure (`F1PageText`).
final class F1PageTextTests: XCTestCase {
    static func fixture() throws -> Data { try Fixture.data("f1-page-0346.json") }

    func testDecodesTheServersOwnAnswer() throws {
        let page = try JSONDecoder().decode(F1Page.self, from: Self.fixture())
        XCTAssertTrue(page.available)
        let weekend = try XCTUnwrap(page.weekend)
        XCTAssertEqual(weekend.name, "Mexico City Grand Prix")
        XCTAssertEqual(weekend.round, 21)
        XCTAssertEqual(weekend.rounds, 25)
        XCTAssertEqual(weekend.phase, .before)
        XCTAssertEqual(weekend.sessions.map(\.id), ["practice 1", "practice 2", "practice 3", "qualifying", "race"])
        XCTAssertEqual(weekend.sessions.map(\.status), Array(repeating: .scheduled, count: 5))
        XCTAssertEqual(weekend.info?.length, "4.304 km")
        XCTAssertEqual(weekend.info?.lapRecord, "1:17.774")
        XCTAssertNotNil(weekend.info?.map)
        let p1 = weekend.sessions[0]
        let channel = try XCTUnwrap(p1.channels.first)
        XCTAssertEqual(channel.name, "Fox Sports 506 HD")
        XCTAssertEqual(channel.startTime, p1.startTime - 1_800_000, "the channel's own airing (#20)")
        XCTAssertTrue(weekend.sessions.dropFirst().allSatisfy { $0.channels.isEmpty })
        let results = try XCTUnwrap(page.results)
        XCTAssertEqual(results.kind, "race")
        XCTAssertEqual(results.title, "Last race · United States GP")
        XCTAssertEqual(results.rows.count, 10)
        XCTAssertEqual(results.rows.first?.driver, "Kimi Antonelli")
        XCTAssertEqual(results.rows.first?.teamColor, "00D2BE")
        let standings = try XCTUnwrap(page.standings)
        XCTAssertEqual(standings.afterRound, 20)
        XCTAssertEqual(standings.drivers.count, 10)
        XCTAssertEqual(standings.constructors.count, 10)
        XCTAssertNotNil(standings.drivers.first?.points)
    }

    func testDecodesTolerantly() throws {
        let notYet = try JSONDecoder().decode(F1Page.self, from: Data(#"{"available":false}"#.utf8))
        XCTAssertFalse(notYet.available)
        XCTAssertNil(notYet.weekend)
        let odd = #"""
        {"available":true,"weekend":{"round":null,"name":"Las Vegas Grand Prix","phase":"warp","info":null,
          "sessions":[{"id":"race","name":"Race","start":2000,"end":1000,"status":"done","top":{"kind":"winner","driver":"Lando Norris"}},
                      {"id":"practice 1","start":"soon"},{"id":"practice 2","name":"Practice 2","start":1000,"status":"later",
                       "channels":[{"sourceId":1,"id":7,"name":"Seven"},{"name":"broken"}]}]},
         "results":{"kind":"race","title":"Last race","rows":[{"pos":1,"driver":"A"},{"pos":"x"}]},"standings":null}
        """#
        let page = try JSONDecoder().decode(F1Page.self, from: Data(odd.utf8))
        let weekend = try XCTUnwrap(page.weekend)
        XCTAssertEqual(weekend.phase, .before, "an unknown phase reads as before")
        XCTAssertNil(weekend.round)
        XCTAssertEqual(weekend.sessions.map(\.id), ["practice 2", "race"], "the broken session is dropped; in time order")
        XCTAssertEqual(weekend.sessions[0].status, .scheduled)
        XCTAssertEqual(weekend.sessions[0].channels.map(\.name), ["Seven"])
        XCTAssertEqual(weekend.sessions[1].endTime, 2000 + 3_600_000, "an end before the start is replaced")
        XCTAssertEqual(page.results?.rows.map(\.driver), ["A"])
        XCTAssertNil(page.standings)
        XCTAssertEqual(F1PageText.stats(nil).map(\.value), ["—", "—", "—", "—"])
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func weekend(_ statuses: [(F1Session.Status, Double)], top: F1Session.Top? = nil) -> F1Weekend {
        let names = ["Practice 1", "Practice 2", "Qualifying", "Race"]
        let sessions = statuses.enumerated().map { index, item in
            let start = (now.timeIntervalSince1970 + item.1) * 1000
            return F1Session(id: names[index].lowercased(), name: names[index], startTime: start, endTime: start + 3_600_000,
                             status: item.0, top: item.0 == .done ? top : nil)
        }
        return F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: "Autódromo Hermanos Rodríguez",
                         city: "Mexico City", country: "Mexico", phase: .before, info: nil, sessions: sessions)
    }

    func testBeforeTheWeekendTheFirstSessionIsNext() {
        let w = weekend([(.scheduled, 14 * 3600), (.scheduled, 18 * 3600), (.scheduled, 40 * 3600), (.scheduled, 60 * 3600)])
        XCTAssertEqual(F1PageText.focusSession(w, now: now)?.id, "practice 1")
        XCTAssertEqual(w.sessions.map { F1PageText.pill($0, in: w, now: now, spoilerFree: false) }, [.next, .none, .none, .none])
        XCTAssertTrue(F1PageText.headline(w, now: now).hasPrefix("Practice 1 in 14 h · "))
    }

    func testDuringTheWeekendDoneSessionsNameTheirDriverUnlessSpoilerFree() {
        let w = weekend([(.done, -48 * 3600), (.done, -24 * 3600), (.done, -3 * 3600), (.live, -600)],
                        top: .init(kind: "pole", driver: "Kimi Antonelli"))
        XCTAssertEqual(F1PageText.focusSession(w, now: now)?.id, "race")
        XCTAssertEqual(F1PageText.pill(w.sessions[2], in: w, now: now, spoilerFree: false), .done("Pole · Antonelli"))
        XCTAssertEqual(F1PageText.pill(w.sessions[2], in: w, now: now, spoilerFree: true), .done("Finished"),
                       "spoiler-free hides who took pole")
        XCTAssertEqual(F1PageText.pill(w.sessions[3], in: w, now: now, spoilerFree: true), .live)
        XCTAssertEqual(F1PageText.headline(w, now: now), "Race is live")
    }

    func testTheClockMakesASessionLiveBeforeTheFeedDoes() {
        // ESPN lags a few minutes: inside its time a "scheduled" session is live; past its end it is finished.
        let w = weekend([(.scheduled, -300), (.scheduled, -5 * 3600)])
        XCTAssertEqual(F1PageText.pill(w.sessions[0], in: w, now: now, spoilerFree: false), .live)
        XCTAssertEqual(F1PageText.pill(w.sessions[1], in: w, now: now, spoilerFree: false), .done("Finished"))
        let over = weekend([(.done, -48 * 3600), (.done, -3 * 3600)])
        XCTAssertNil(F1PageText.focusSession(over, now: now))
        XCTAssertEqual(F1PageText.headline(over, now: now), "Weekend finished")
    }

    func testASessionIsASportEventOnItsChannelsOwnTimes() throws {
        let start = now.timeIntervalSince1970 * 1000 + 3_600_000
        let channel = SportEventChannel(sourceId: 1, rawID: "506", name: "Fox Sports 506", startTime: start - 1_800_000, endTime: start + 3_600_000)
        let session = F1Session(id: "practice 1", name: "Practice 1", startTime: start, endTime: start + 3_600_000, status: .scheduled,
                                channels: [channel])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .before, info: nil, sessions: [session])
        let event = F1PageText.event(session, in: w)
        XCTAssertEqual(event.title, "Mexico City GP · Practice 1")
        XCTAssertEqual(event.league, "F1")
        XCTAssertEqual(event.id, "f1:21:practice 1")
        XCTAssertEqual(event.programme(on: channel).startTime, start - 1_800_000, "Record takes the channel's pre-show too")
    }

    func testFollowableDriversAndPoints() {
        let page = F1Page(available: true, results: F1Results(kind: "race", title: "Last race", rows: [
            F1ResultRow(pos: 1, driver: "Kimi Antonelli"), F1ResultRow(pos: 2, driver: "Arvid Lindblad")]),
            standings: F1Standings(afterRound: 20, drivers: [F1StandingRow(pos: 1, name: "Kimi Antonelli", points: 365)], constructors: []))
        XCTAssertEqual(F1PageText.drivers(page), ["Kimi Antonelli", "Arvid Lindblad"])
        XCTAssertEqual(F1PageText.points(365), "365")
        XCTAssertEqual(F1PageText.points(12.5), "12.5")
        XCTAssertEqual(F1PageText.points(nil), "")
        XCTAssertNil(Color(teamHex: "nope"))
        XCTAssertNotNil(Color(teamHex: "00D2BE"))
    }

    func testPreferencesRoundTrip() throws {
        let decoded = try JSONDecoder().decode(SportPagePreferences.self,
                                               from: Data(#"{"spoilerFree":true,"following":{"F1":"Oscar Piastri"}}"#.utf8))
        XCTAssertEqual(decoded, SportPagePreferences(spoilerFree: true, f1Following: "Oscar Piastri"))
        let none = try JSONDecoder().decode(SportPagePreferences.self, from: Data(#"{"spoilerFree":false,"following":{"F1":null}}"#.utf8))
        XCTAssertNil(none.f1Following)
        let again = try JSONDecoder().decode(SportPagePreferences.self, from: try JSONEncoder().encode(decoded))
        XCTAssertEqual(again, decoded)
    }
}

extension F1PageTextTests {
    /// #164: the Follow a driver list never gives the standings away: alphabetical by surname.
    func testTheDriverListIsAlphabeticalNotTheStandings() {
        let page = F1Page(available: true, results: F1Results(kind: "race", title: "Last race", rows: [
            F1ResultRow(pos: 1, driver: "Kimi Antonelli"), F1ResultRow(pos: 2, driver: "Arvid Lindblad")]),
            standings: F1Standings(afterRound: 20, drivers: [F1StandingRow(pos: 1, name: "Max Verstappen", points: 365),
                                                             F1StandingRow(pos: 2, name: "Kimi Antonelli", points: 300),
                                                             F1StandingRow(pos: 3, name: "Lando Norris", points: 250)], constructors: []))
        XCTAssertEqual(F1PageText.drivers(page), ["Kimi Antonelli", "Arvid Lindblad", "Lando Norris", "Max Verstappen"])
    }

    /// #165: a live session on a channel that shows it later is not "Watch live": playing now is the channel's own
    /// airing (build 74), whatever the session's status.
    func testALiveSessionOnADelayedChannelWaitsForThatChannel() {
        let start = now.timeIntervalSince1970 * 1000 - 600_000
        let delayed = SportEventChannel(sourceId: 1, rawID: "d", name: "Delayed", startTime: start + 3 * 3_600_000, endTime: start + 5 * 3_600_000)
        let session = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 7_200_000, status: .live, channels: [delayed])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .during, info: nil, sessions: [session])
        XCTAssertTrue(F1PageText.live(session, now: now), "the race itself is on")
        XCTAssertFalse(F1PageText.watchesNow(F1PageText.event(session, in: w), now: now), "its channel shows it in three hours")
        let onTime = SportEventChannel(sourceId: 1, rawID: "o", name: "On time", startTime: start, endTime: start + 7_200_000)
        var both = session
        both.channels = [onTime]
        XCTAssertTrue(F1PageText.watchesNow(F1PageText.event(both, in: w), now: now))
    }
}

/// The model against a local server: the page and the account's preferences load; #278 (audit D5): it only reads them,
/// and a server that cannot answer them (an older one's 404 too) leaves the scores hidden.
@MainActor
final class F1PageModelTests: XCTestCase {
    private func server(preferences: Int = 200) throws -> LocalHTTPServer {
        let page = try F1PageTextTests.fixture()
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/sports/pages/f1"):
                return .init(status: 200, contentType: "application/json", body: page)
            case ("GET", "/api/sports/pages/preferences"):
                return preferences == 200 ? .json(#"{"spoilerFree":false,"following":{"F1":"Lando Norris"}}"#) : .json(#"{"error":"x"}"#, status: preferences)
            default:
                return .notFound
            }
        }
    }

    func testLoadsThePageAndTheHouseholdsPreferences() async throws {
        let http = try server()
        defer { http.stop() }
        let model = F1PageModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1))
        await model.load()
        XCTAssertTrue(model.loaded)
        XCTAssertEqual(model.page?.weekend?.name, "Mexico City Grand Prix")
        XCTAssertEqual(model.preferences.f1Following, "Lando Norris")
        XCTAssertTrue(model.preferencesKnown)
        XCTAssertFalse(model.hidesSpoilers)
    }

    func testAPreferencesRouteThatIsNotThereLeavesTheScoresHidden() async throws {
        let http = try server(preferences: 404)
        defer { http.stop() }
        let model = F1PageModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1))
        await model.load()
        XCTAssertNotNil(model.page, "the page itself loaded")
        XCTAssertFalse(model.preferencesKnown, "no device copy any more: the choice is unknown")
        XCTAssertTrue(model.hidesSpoilers)
    }
}

/// #162: spoiler protection holds when the preferences fail to load.
@MainActor
final class F1PreferenceOrderTests: XCTestCase {
    /// An account's preferences store; GET can fail.
    private final class Household: @unchecked Sendable {
        let state = Locked<(spoilerFree: Bool, following: String?)>((false, "Lando Norris"))
        let getStatus = Locked(200)
        func json() -> String {
            let s = state.value
            return #"{"spoilerFree":\#(s.spoilerFree),"following":{"F1":\#(s.following.map { "\"\($0)\"" } ?? "null")}}"#
        }
    }

    private func server(_ house: Household) throws -> LocalHTTPServer {
        let page = try F1PageTextTests.fixture()
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/sports/pages/f1"):
                return .init(status: 200, contentType: "application/json", body: page)
            case ("GET", "/api/sports/pages/preferences"):
                guard house.getStatus.value == 200 else { return .json(#"{"error":"x"}"#, status: house.getStatus.value) }
                return .json(house.json())
            default:
                return .notFound
            }
        }
    }

    private func model(_ http: LocalHTTPServer) throws -> F1PageModel {
        F1PageModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1))
    }

    func testResultsStayHiddenUntilThePreferencesAreKnown() async throws {
        let house = Household()
        house.getStatus.value = 500
        let http = try server(house)
        defer { http.stop() }
        let model = try model(http)
        await model.load()
        XCTAssertNotNil(model.page, "the page itself loaded")
        XCTAssertTrue(model.hidesSpoilers, "the household's choice is unknown: nothing that could spoil is shown")
        house.getStatus.value = 200
        await model.load()
        XCTAssertFalse(model.hidesSpoilers, "known now: spoiler-free is off")
    }
}

extension F1PageTextTests {
    /// #202: Follow a driver lists the whole grid (C-P `drivers`, server 0422), not only the top ten of the standings
    /// and results; an older server without it keeps the standings and results.
    func testFollowADriverListsTheWholeGrid() throws {
        let grid = (1...22).map { #"{"name":"Driver \#($0) Grid\#(String(format: "%02d", $0))","team":"Team \#($0 % 11)","teamColor":null}"# }
        let standings = (1...10).map { #"{"pos":\#($0),"name":"Driver \#($0) Grid\#(String(format: "%02d", $0))","team":null,"teamColor":null,"points":\#(100 - $0)}"# }
        let json = #"{"available":true,"weekend":null,"results":null,"standings":{"afterRound":20,"drivers":[\#(standings.joined(separator: ","))],"constructors":[]},"drivers":[\#(grid.joined(separator: ",")),{"team":"no name"}]}"#
        let page = try JSONDecoder().decode(F1Page.self, from: Data(json.utf8))
        let names = F1PageText.drivers(page)
        XCTAssertEqual(names.count, 22, "every car on the grid, a broken entry dropped")
        XCTAssertTrue(names.contains("Driver 22 Grid22"))
        XCTAssertEqual(names.first, "Driver 1 Grid01", "still alphabetical by surname, not the standings")
        var older = page
        older.drivers = nil
        XCTAssertEqual(F1PageText.drivers(older).count, 10, "an older server: the standings stand in")
    }

    /// #345 review: a finished race whose channel still airs (the coverage after it) never plays that channel or offers a
    /// hold menu: its recording (by the race's C-R card id) or nothing.
    func testAFinishedRaceWhoseChannelStillAirsPlaysOnlyItsRecording() throws {
        let start = now.timeIntervalSince1970 * 1000 - 3 * 3_600_000
        let stillOn = SportEventChannel(sourceId: 1, rawID: "c", name: "Channel", startTime: start, endTime: start + 5 * 3_600_000)
        let race = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 2 * 3_600_000, status: .done,
                             channels: [stillOn])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .after, info: nil, sessions: [race])
        let event = F1PageText.event(race, in: w)
        XCTAssertNotNil(SportCardRules.playable(event, now: now), "its channel still airs")
        XCTAssertTrue(SportMotorText.finished(race, now: now))
        XCTAssertEqual(SportCardRules.select(event, finished: true, gameId: "espn:racing/f1:1", now: now, recordings: []), .none,
                       "never the channel")
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":7,"title":"Mexico City Grand Prix","status":"completed","gameId":"espn:racing/f1:1"}"#.utf8))
        XCTAssertEqual(SportCardRules.select(event, finished: true, gameId: "espn:racing/f1:1", now: now, recordings: [recording]),
                       .playRecording(7))
        XCTAssertFalse(SportCardRules.hold(event, finished: true, now: now).offersAnything, "no hold menu")
        var running = race
        running.status = .live
        running.endTime = now.timeIntervalSince1970 * 1000 + 3_600_000
        XCTAssertFalse(SportMotorText.finished(running, now: now))

        // Codex sign-off: the server's live wins over the clock: an overrun past its estimated end keeps Watch, its
        // label and its hold menu.
        var overrun = race
        overrun.status = .live // its end (2 h after the start) is an hour ago
        XCTAssertFalse(SportMotorText.finished(overrun, now: now), "live past its estimated end is not finished")
        XCTAssertEqual(SportMotorText.tiles(F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil,
                                                      country: nil, phase: .during, info: nil, sessions: [overrun]),
                                            now: now, spoilerFree: true).first?.state, .live, "the tile says so")
        let overrunEvent = F1PageText.event(overrun, in: w)
        XCTAssertEqual(SportCardRules.select(overrunEvent, finished: SportMotorText.finished(overrun, now: now), gameId: nil,
                                             now: now, recordings: []), .watch, "its channel still airs it")
        XCTAssertTrue(SportCardRules.hold(overrunEvent, finished: false, now: now).offersAnything)
        // A scheduled session past its end is over by the clock; a done one is over whatever its channel shows.
        var late = race
        late.status = .scheduled
        XCTAssertTrue(SportMotorText.finished(late, now: now))
    }

    /// #345 review: a session's C-R card (whose id its recording carries) is the front's F1 card for the same session.
    func testASessionFindsItsCardsGameId() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-pages-d43.json")) as? [String: Any])
        let front = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: try XCTUnwrap(json["front"])))
        let card = try XCTUnwrap(front.game("espn:racing/f1:1"))
        let race = F1Session(id: "race", name: "Race", startTime: card.start, endTime: card.start + 7_200_000, status: .done)
        XCTAssertEqual(SportMotorText.gameId(race, in: front), "espn:racing/f1:1")
        let practice = F1Session(id: "practice 1", name: "Practice 1", startTime: card.start - 86_400_000,
                                 endTime: card.start - 82_800_000, status: .done)
        XCTAssertNil(SportMotorText.gameId(practice, in: front), "a practice has no card")
        XCTAssertNil(SportMotorText.gameId(race, in: nil))
    }

    /// #345 (Codex sign-off): a live overrun whose channel has no airing times of its own: pressing the tile watches it
    /// (it fell back to the session's estimated window, which has ended); a channel's own ended window is kept.
    func testALiveOverrunOnAChannelWithoutTimesStillPlays() throws {
        let start = now.timeIntervalSince1970 * 1000 - 3 * 3_600_000
        let untimed = SportEventChannel(sourceId: 1, rawID: "u", name: "Untimed")
        let race = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 2 * 3_600_000, status: .live,
                             channels: [untimed])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .during, info: nil, sessions: [race])
        XCTAssertNil(SportCardRules.playable(F1PageText.event(race, in: w), now: now), "the estimated window alone has ended")
        let event = F1PageText.event(race, in: w, now: now)
        XCTAssertEqual(SportCardRules.select(event, finished: SportMotorText.finished(race, now: now), gameId: nil, now: now,
                                             recordings: []), .watch, "the press watches")
        XCTAssertEqual(SportCardRules.playable(event, now: now)?.channels.map(\.name), ["Untimed"])

        let ended = SportEventChannel(sourceId: 1, rawID: "e", name: "Ended", startTime: start, endTime: start + 2 * 3_600_000)
        var explicit = race
        explicit.channels = [ended]
        XCTAssertNil(SportCardRules.playable(F1PageText.event(explicit, in: w, now: now), now: now), "its own ended window is kept")
        var done = race
        done.status = .done
        XCTAssertEqual(F1PageText.event(done, in: w, now: now).endTime, race.endTime, "only while the server says live")
    }

    /// maroge1990/PigTV#384 (Codex sign-off of Apple 319, medium): a live overrun past the estimated end on two channels
    /// with no airing times of their own. The tile's hold menu was judged on the session's own airing (kept for
    /// recording), whose window had ended, so the tile had none (no Watch another channel) while Select still played.
    /// Now it is watched on the stretched event and recorded on the airing.
    func testALiveOverrunOnTwoUntimedChannelsKeepsItsHoldMenu() throws {
        let start = now.timeIntervalSince1970 * 1000 - 3 * 3_600_000
        let sky = SportEventChannel(sourceId: 1, rawID: "s", name: "Sky Sports F1")
        let kayo = SportEventChannel(sourceId: 1, rawID: "k", name: "Kayo")
        let race = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 2 * 3_600_000, status: .live,
                             channels: [sky, kayo])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .during, info: nil, sessions: [race])
        let airing = F1PageText.event(race, in: w)
        let watching = F1PageText.event(race, in: w, now: now)
        let finished = SportMotorText.finished(race, now: now)
        XCTAssertFalse(finished, "the server says live")
        XCTAssertFalse(SportCardRules.hold(airing, finished: finished, now: now).offersAnything,
                       "the airing alone: no menu (the tile's rule before #384)")

        let hold = SportCardRules.hold(watching: watching, recording: airing, finished: finished, now: now)
        XCTAssertTrue(hold.offersAnything, "the tile has its hold menu")
        XCTAssertTrue(hold.watchAnother, "Watch another channel: live on two channel names")
        XCTAssertEqual(hold.record, SportCardRules.hold(airing, now: now).record, "the RECORD section is the airing's")
        XCTAssertFalse(hold.remind, "live: no Remind me")
        XCTAssertEqual(SportCardRules.menuHold(game: nil, event: airing, watchEvent: watching, now: now), hold,
                       "the menu shows what the tile's gate decided")
        XCTAssertEqual(SportCardRules.menuHold(game: nil, event: airing, watchEvent: nil, now: now),
                       SportCardRules.hold(game: nil, event: airing, now: now), "without a watch event, as before")
        XCTAssertFalse(SportCardRules.hold(watching: watching, recording: airing, finished: true, now: now).offersAnything,
                       "a finished session still has none")
    }

    /// 1.20.0 (Codex R1 of #384, medium): the same overrun on two untimed feeds of one channel name (Sky Sports F1 HD and
    /// UHD). They are one channel (no Watch another channel) and the airing has ended (no RECORD), so the tile had no hold
    /// menu, though on the Apple TV and iPad the menu's Choose quality would offer both. The tile now offers its menu
    /// wherever Choose quality is drawn, on the menu's own quality rows.
    func testALiveOverrunOnSameNameHDAndUHDFeedsOffersChooseQuality() throws {
        let start = now.timeIntervalSince1970 * 1000 - 3 * 3_600_000
        let uhd = SportEventChannel(sourceId: 1, rawID: "u", name: "Sky Sports F1 UHD", quality: .uhd)
        let hd = SportEventChannel(sourceId: 1, rawID: "h", name: "Sky Sports F1 HD", quality: .hd)
        let race = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 2 * 3_600_000, status: .live,
                             channels: [uhd, hd])
        let w = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                          phase: .during, info: nil, sessions: [race])
        let airing = F1PageText.event(race, in: w)
        let watching = F1PageText.event(race, in: w, now: now)
        let finished = SportMotorText.finished(race, now: now)
        XCTAssertFalse(SportCardRules.hold(watching: watching, recording: airing, finished: finished, now: now).offersAnything,
                       "one channel name, the airing over: no section of its own (the tile's rule before)")

        let feeds = SportHoldMenu.feedsOnAir(watching, now: now)
        XCTAssertEqual(feeds.map(\.rawID), ["u", "h"], "both feeds air the overrun")
        XCTAssertEqual(SportHoldMenu.rows(recordItems: [], qualityRows: SportHoldMenu.qualityRows(feeds, event: watching)),
                       [.chooseQuality], "the TV and iPad menu: Choose quality, nothing to record")
        XCTAssertTrue(SportCardRules.tileOffersMenu(watching: watching, recording: airing, finished: finished,
                                                    choosesQuality: true, now: now), "the tile offers its menu")
        XCTAssertFalse(SportCardRules.tileOffersMenu(watching: watching, recording: airing, finished: finished,
                                                     choosesQuality: false, now: now),
                       "the iPhone (no Choose quality): still nothing to offer")
        XCTAssertFalse(SportCardRules.tileOffersMenu(watching: watching, recording: airing, finished: true,
                                                     choosesQuality: true, now: now), "a finished session still has none")
        let one = F1Session(id: "race", name: "Race", startTime: start, endTime: start + 2 * 3_600_000, status: .live,
                            channels: [uhd])
        let single = F1Weekend(round: 21, rounds: 25, name: "Mexico City Grand Prix", circuit: nil, city: nil, country: nil,
                               phase: .during, info: nil, sessions: [one])
        XCTAssertFalse(SportCardRules.tileOffersMenu(watching: F1PageText.event(one, in: single, now: now),
                                                     recording: F1PageText.event(one, in: single), finished: false,
                                                     choosesQuality: true, now: now), "one feed: no choice, no menu")
    }
}

