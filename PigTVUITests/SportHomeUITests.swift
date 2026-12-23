import XCTest

#if os(tvOS)
// 1.14.0 (SPEC-sport-home.md, Mock 4, Mock 5 B): the Apple TV Sport home's behaviour, on the server's own answer
// (PigTVTests/Fixtures/sport-front-0381.json, read from the source tree: simulator runs are on the Mac) and two sport
// recordings (PIGTV_UI_TEST_RECORDINGS_JSON, the `GET /api/recordings` rows) for Catch up, no server. Focus first lands on
// the first live game; Catch up is newest first and says what is left; Live now's "All live games" button (1.19.0, #432
// A2: under the cards, the heading no longer a target) opens All live games, which holds focus until Menu returns it to
// the button; a hold on a card opens its menu where a press acts; the tab bar's
// clock shows on every tab. #412: a Top Shelf game link (PIGTV_UI_TEST_GAME_LINK, sent by a Darwin notification) lands
// on its card, or opens All live games on it, replacing a list already open. Screenshots (sport-home-*) go to the
// attachments (T3).
final class SportHomeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Focus can be between two targets for a moment while it moves: wait for it to land.
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Two completed sport recordings: 901 (the Packers v Bears, unwatched, the newer) and 902 (a cricket match whose
    /// game has left the answer, 30 of its 120 minutes watched).
    private static func recordings() throws -> String {
        let now = Date().timeIntervalSince1970 * 1000
        let rows: [[String: Any]] = [
            ["id": 901, "title": "Packers v Bears", "status": "completed", "started_at": now - 3 * 3_600_000,
             "duration_sec": 10_800, "watched": false, "gameId": "espn:football/nfl:405",
             "teams": [["name": "Packers"], ["name": "Bears"]]],
            ["id": 902, "title": "Cricket: Australia v England", "status": "completed", "started_at": now - 26 * 3_600_000,
             "duration_sec": 7200, "position_sec": 1800, "watched": false, "gameId": "gone:1"],
        ]
        return try JSONSerialization.data(withJSONObject: rows).base64EncodedString()
    }

    /// `link` (#412): the game a Top Shelf link names, delivered each time the test calls `sendGameLink()`.
    private func launch(link: String? = nil, _ change: (inout [String: Any]) -> Void = { _ in }) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        change(&json)
        let app = XCUIApplication()
        if let link { app.launchEnvironment["PIGTV_UI_TEST_GAME_LINK"] = link }
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try Self.recordings()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.liveNow"].waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// Q5 C: the clock is the tab bar's, so it shows on Sport and still on the TV Guide.
    @MainActor
    func testTheClockShowsOnSportAndOnTheGuide() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        let clock = any["page.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the clock on the Sport tab")
        XCTAssertGreaterThan(clock.frame.minX, 1600, "top right: \(clock.frame)")
        XCTAssertFalse(clock.label.isEmpty, "the clock tells the time")
        attach(app, "sport-home-clock-sport")
        // Up into the tab bar, then right to the TV Guide.
        let barFocus = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !barFocus.exists { XCUIRemote.shared.press(.up); usleep(300_000) }
        XCTAssertTrue(barFocus.exists, "focus in the tab bar: \(focused(app).identifier)")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(any["page.top.guide"].waitForExistence(timeout: 10), "the TV Guide")
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the clock on the TV Guide tab")
        XCTAssertTrue(waitUntil(5) { clock.value as? String == "shown" }, "shown with the tab bar: \(String(describing: clock.value))")
        XCTAssertGreaterThan(clock.frame.minX, 1600, "still top right: \(clock.frame)")
        attach(app, "sport-home-clock-guide")
    }
}
#endif
