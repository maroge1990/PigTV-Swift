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

}

