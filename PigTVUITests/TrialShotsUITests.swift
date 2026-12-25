import XCTest

#if os(iOS)
// Trial only, never merged: pictures of the iPhone's Sport home with five games to come, and of its two lists.
final class TrialShotsUITests: XCTestCase {
    private func shoot(_ look: String, live: Bool) throws {
        let now = Date().timeIntervalSince1970 * 1000, hour = 3_600_000.0
        var json = try UpcomingPagesFixture.front(now: now)
        let games = json["games"] as? [[String: Any]] ?? []
        let base = try XCTUnwrap(games.first { $0["id"] as? String == (live ? "espn:football/nfl:401" : UpcomingPagesFixture.chiefs) })
        json["games"] = (0..<6).map { index -> [String: Any] in
            var game = base
            game["id"] = "espn:football/nfl:77\(index)"
            game["followed"] = index == 1 || index == 4
            if !live { game["start"] = now + Double(index + 1) * hour }
            return game
        }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = look
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launch()
        let kind = live ? "liveNow" : "comingUp"
        let button = app.descendants(matching: .any)["sport.home.button.\(kind)"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        sleep(2)
        take(app, "trial-home-\(kind)-\(look)")
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
        sleep(3)
        take(app, "trial-list-\(kind)-\(look)")
    }

    private func take(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testComingUpLight() throws { try shoot("light", live: false) }
    func testComingUpDark() throws { try shoot("dark", live: false) }
    func testLiveLight() throws { try shoot("light", live: true) }
    func testLiveDark() throws { try shoot("dark", live: true) }
}
#endif
