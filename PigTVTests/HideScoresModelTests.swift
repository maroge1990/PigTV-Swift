import XCTest
@testable import PigBase
@testable import SportCore

/// The account's Hide scores choice and the sport preferences it comes in. #278 (audit D5): the app only reads them; #162: a
/// server that cannot answer them (an older one's 404 too) leaves the scores hidden.
@MainActor
final class HideScoresModelTests: XCTestCase {
    private func server(_ status: Locked<Int>) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            guard (request.method, request.path) == ("GET", "/api/sports/pages/preferences") else { return .notFound }
            guard status.value == 200 else { return .json(#"{"error":"x"}"#, status: status.value) }
            return .json(#"{"spoilerFree":false,"following":{"F1":"Lando Norris"}}"#)
        }
    }

    private func model(_ http: LocalHTTPServer) throws -> HideScoresModel {
        HideScoresModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1))
    }

    func testPreferencesRoundTrip() throws {
        let decoded = try JSONDecoder().decode(SportPagePreferences.self,
                                               from: Data(#"{"spoilerFree":true,"following":{"F1":"Oscar Piastri"}}"#.utf8))
        XCTAssertEqual(decoded, SportPagePreferences(spoilerFree: true, f1Following: "Oscar Piastri"))
        XCTAssertNil(decoded.nflFollowing, "a server before 0379")
        let none = try JSONDecoder().decode(SportPagePreferences.self, from: Data(#"{"spoilerFree":false,"following":{"F1":null}}"#.utf8))
        XCTAssertNil(none.f1Following)
        let both = try JSONDecoder().decode(SportPagePreferences.self,
                                            from: Data(#"{"spoilerFree":true,"following":{"F1":"Lando Norris","NFL":"GB"}}"#.utf8))
        XCTAssertEqual(both.nflFollowing, "GB")
        for prefs in [decoded, both] {
            XCTAssertEqual(try JSONDecoder().decode(SportPagePreferences.self, from: try JSONEncoder().encode(prefs)), prefs)
        }
    }

    func testReadsTheHouseholdsPreferences() async throws {
        let http = try server(Locked(200))
        defer { http.stop() }
        let model = try model(http)
        XCTAssertTrue(model.hidesSpoilers, "not known yet: hidden")
        await model.revalidatePreferences()
        XCTAssertEqual(model.preferences.f1Following, "Lando Norris")
        XCTAssertTrue(model.preferencesKnown)
        XCTAssertFalse(model.hidesSpoilers)
        model.invalidatePreferences()
        XCTAssertTrue(model.hidesSpoilers, "forgotten: hidden until a read answers again")
    }

    func testAPreferencesRouteThatIsNotThereLeavesTheScoresHidden() async throws {
        let http = try server(Locked(404))
        defer { http.stop() }
        let model = try model(http)
        await model.revalidatePreferences()
        XCTAssertFalse(model.preferencesKnown, "no device copy: the choice is unknown")
        XCTAssertTrue(model.hidesSpoilers)
    }

    func testScoresStayHiddenUntilThePreferencesAreKnown() async throws {
        let status = Locked(500)
        let http = try server(status)
        defer { http.stop() }
        let model = try model(http)
        await model.revalidatePreferences()
        XCTAssertTrue(model.hidesSpoilers, "the household's choice is unknown: nothing that could spoil is shown")
        status.value = 200
        await model.revalidatePreferences()
        XCTAssertFalse(model.hidesSpoilers, "known now: spoiler-free is off")
    }
}
