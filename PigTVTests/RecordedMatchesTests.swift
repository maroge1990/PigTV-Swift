import SwiftUI
import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigState
@testable import PlayerUI
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// #619: the Recordings page works out each recording's game and teams once, not at every draw (on the Apple TV every move
/// of the remote is one): again only for a recording that changed, or when the Sport data did.
@MainActor
final class RecordedMatchesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private static let teams = ["Collingwood", "Carlton", "Arsenal", "Real Madrid", "Manchester City", "Liverpool", "Jets",
                                "Arizona Cardinals", "Melbourne Storm", "São Paulo", "Celtics", "Lakers", "Brisbane Lions"]

    /// The fixture's front page with `count` games between those teams, one in five followed.
    private func front(games count: Int, title: String = "Packers v Bears") throws -> SportFront {
        var page = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json")) as? [String: Any])
        let base = try XCTUnwrap((page["games"] as? [[String: Any]])?.first)
        let teams = Self.teams
        page["games"] = (0..<count).map { index -> [String: Any] in
            var game = base
            game["id"] = "g\(index)"
            game["title"] = title
            game["league"] = ["NFL", "EPL", "AFL"][index % 3]
            game["followed"] = index % 5 == 0
            let sides = [teams[index % teams.count], teams[(index * 7 + 3) % teams.count]]
            game["competitors"] = sides.enumerated().map { ["id": "\($0.offset)", "name": $0.element, "logo": "/api/logo/\(index)-\($0.offset)"] }
            if index % 11 == 10 { game["competitors"] = [[String: Any]]() } // an event with no two sides
            return game
        }
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: page))
    }

    /// Every kind: a linked game, a title naming two sides, one whose game has gone, the server's teams, a programme.
    private func recordings(_ count: Int) throws -> [Recording] {
        let teams = Self.teams
        let rows = (0..<count).map { index -> [String: Any] in
            let a = teams[index % teams.count], b = teams[(index * 5 + 1) % teams.count]
            var row: [String: Any] = ["id": index, "title": "EPL: \(a) v \(b) · Round 3", "status": "completed",
                                      "started_at": 1_797_076_800_000.0 - Double(index) * 2.1e7, "duration_sec": 7200]
            switch index % 6 {
            case 0: row["title"] = "Programme \(index)"
            case 1: row["gameId"] = "g\(index % 40)"
            case 2: row["gameId"] = "gone\(index)"; row["league"] = "EPL"; row["sport"] = "Football"
            case 3: row["teams"] = ["home": ["name": a, "logo": "/api/logo/x"], "away": ["name": b, "logo": "/api/logo/y"]]
            case 4: row["title"] = "Saturday Footy"; row["gameId"] = "g\(index % 40)"
            default: break
            }
            return row
        }
        return try JSONDecoder().decode([Recording].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    /// What the page worked out at every draw before.
    private func before(_ item: Recording, front: SportFront, labels: [String: String]) -> RecordedRules.Facts {
        let games = front.games, follows = front.follows.map(\.name)
        let game = RecordingsTV.game(for: item, in: games)
        let teams = RecordingTeams.match(item, games: games, known: RecordingTeams.known(games: games, follows: front.follows))?.map(\.name) ?? []
        let own = RecordedRules.ownLeague(item)
        let league = game?.league ?? own.league
        var facts = RecordedRules.Facts()
        facts.isSport = RecordingsTV.isSport(item, games: games) || own.league != nil || own.sport != nil
        facts.league = league.map { SportLabels.label($0, in: labels) }
        facts.sport = RecordedRules.sport(league: league, own: own.sport, front: front)
        facts.teams = teams
        facts.followed = game?.followed == true
            || teams.contains { team in follows.contains { RecordingTeams.same(team, $0) || RecordingTeams.same($0, team) } }
        return facts
    }

    private func draw(_ matches: RecordedMatches<Recording, RecordedMatch>, _ items: [Recording], _ front: SportFront?,
                      labels: [String: String] = [:]) -> [RecordedMatch] {
        matches.use(front: front, labels: labels)
        matches.keep(items)
        let names = matches.names
        return items.map { matches.value($0) { RecordedMatch.make($0, front: front, labels: labels, names: names) } }
    }

    func testTheAnswersAreTheSameAsBefore() throws {
        let front = try front(games: 45), items = try recordings(90), labels = ["EPL": "Premier League"]
        let matches = RecordedMatches<Recording, RecordedMatch>()
        for (item, match) in zip(items, draw(matches, items, front, labels: labels)) {
            XCTAssertEqual(match.facts, before(item, front: front, labels: labels), "\(item.id) \(item.title)")
            XCTAssertEqual(match.game, RecordingsTV.game(for: item, in: front.games), "\(item.id) \(item.title)")
        }
        XCTAssertTrue(matches.names.count == 45 && draw(matches, items, nil).allSatisfy { $0.game == nil }, "no Sport data yet")
    }

    func testOnlyWhatChangedIsWorkedOutAgain() throws {
        let page = try front(games: 20)
        var items = try recordings(30)
        let matches = RecordedMatches<Recording, RecordedMatch>()
        _ = draw(matches, items, page)
        XCTAssertEqual(matches.worked, 30)
        _ = draw(matches, items, page)
        _ = draw(matches, items, try front(games: 20))
        XCTAssertEqual(matches.worked, 30, "the same recordings and the same games, read again: nothing")
        items[4] = RecordingActions.toggled(items[4], to: RecordingWatchedBody(position_sec: 0, watched: true))
        _ = draw(matches, items, page)
        XCTAssertEqual(matches.worked, 31, "the recording that changed")
        _ = draw(matches, items, try front(games: 21))
        XCTAssertEqual(matches.worked, 61, "a new game: all of them")
        _ = draw(matches, items, try front(games: 21), labels: ["EPL": "Premier League"])
        XCTAssertEqual(matches.worked, 91, "the leagues' names")
    }

    /// The budget is wide (a loaded simulator); before, 200 recordings and 150 games took far longer than it at every draw.
    func testADrawOfTwoHundredRecordingsIsWithinItsBudget() throws {
        let front = try front(games: 150), items = try recordings(200)
        let matches = RecordedMatches<Recording, RecordedMatch>()
        let clock = ContinuousClock()
        _ = draw(matches, items, front)
        let again = (0..<5).map { _ in clock.measure { _ = draw(matches, items, front) } }.min() ?? .seconds(1)
        XCTAssertLessThan(again, .milliseconds(8), "half a frame at 60 Hz")
        XCTAssertEqual(matches.worked, 200)
    }

    func testABookingsTeamsAreKeptToo() throws {
        let front = try front(games: 20)
        let item = try JSONDecoder().decode(ScheduledRecording.self, from: Data(
            #"{"id":1,"title":"Collingwood v Real Madrid","channel_name":"7","program_start":1,"program_end":2,"status":"scheduled","gameId":"g0"}"#.utf8))
        let matches = RecordedMatches<ScheduledRecording, BookingLook>()
        for _ in 0..<3 {
            matches.use(front: front, labels: [:])
            let known = matches.known
            let look = matches.value(item) { BookingLook.make($0, front: front, labels: [:], known: known) }
            XCTAssertEqual(look.sides.map(\.name), ["Collingwood", "Real Madrid"])
            XCTAssertTrue(look.gameFollowed)
        }
        XCTAssertEqual(matches.worked, 1)
    }

    /// The page itself: drawn again (something hidden that is not on it, as a move of the remote draws it), it works nothing out.
    func testThePageDrawnAgainWorksNothingOut() async throws {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        browse.recordings += try recordings(40).map { item in
            try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(9000 + item.id),"title":"\#(item.title)","status":"completed","started_at":\#(item.started_at ?? 0)}"#.utf8))
        }
        let screen = try HostedScreen(RecordingsView(model: browse, presenter: app.presenter).buttonStyle(PigSecondaryButtonStyle()))
        self.screen = screen
        try await screen.find("recorded.library", "the library")
        try await Task.sleep(for: .seconds(1)) // the first draws and the page's own loads settle
        let worked = RecordedPageMatches.workedForTesting
        XCTAssertGreaterThan(worked, 0)
        for turn in 0..<3 {
            let draws = RecordedPageMatches.drawsForTesting
            browse.recordingStore.pendingRemovals.insert("rule:\(9000 + turn)")
            try await screen.until("the page is drawn again") { RecordedPageMatches.drawsForTesting > draws }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertEqual(RecordedPageMatches.workedForTesting, worked, "nothing on it changed")
    }
}
