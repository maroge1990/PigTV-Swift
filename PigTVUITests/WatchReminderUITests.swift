import XCTest

/// maroge1990/PigTV#626: a "Remind me" asks at the game's start over whatever is on screen (PIGTV_UI_TEST_REMIND: a game
/// starting that many seconds after launch), on every device. Before, it switched to the game by itself.
final class WatchReminderUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ screen: String, remind seconds: Int, _ more: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_REMIND"] = String(seconds)
        app.launchEnvironment.merge(more) { _, new in new }
        app.launch()
        return app
    }

    @MainActor private func question(_ app: XCUIApplication) -> XCUIElement {
        let alert = app.alerts["Packers v Bears"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "the question")
        XCTAssertTrue(alert.staticTexts["Starting now on \(Self.channel)"].exists)
        XCTAssertTrue(alert.buttons["Watch"].exists && alert.buttons["Not now"].exists)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "watch-reminder"
        shot.lifetime = .keepAlways
        add(shot)
        return alert
    }

    /// The Apple TV's remote moves to the button; a finger taps it.
    @MainActor private func choose(_ name: String, in alert: XCUIElement) {
        let button = alert.buttons.matching(identifier: name).firstMatch
        #if os(tvOS)
        // The Apple TV's alert lists a button more than once (its label within it): the focus may be on either.
        let focused = { alert.buttons.matching(identifier: name).allElementsBoundByIndex.contains { $0.hasFocus } }
        XCTAssertTrue(waitUntil(5) { alert.buttons.allElementsBoundByIndex.contains { $0.hasFocus } }, "the question has the focus")
        for way in [XCUIRemote.Button.down, .down, .up, .up, .right, .left] where !focused() { XCUIRemote.shared.press(way) }
        XCTAssertTrue(focused(), name)
        XCUIRemote.shared.press(.select)
        #else
        button.tap()
        #endif
        XCTAssertTrue(waitUntil(5) { !alert.exists }, "\(name) closes the question")
    }

    private static let channel = "ESPN"

    /// Over the player, itself a cover over the tabs: Not now leaves it as it was, with the remote's focus back on it.
    @MainActor func testItAsksOverThePlayerAndNotNowLeavesItPlaying() throws {
        // The link opens the player as the app does, in its full-screen cover.
        let app = launch("tab-guide", remind: 14, ["PIGTV_UI_TEST_DASHBOARD_PLAY": "1",
                                                   "PIGTV_UI_TEST_OPEN_URL": "3|pigtv://play?sourceId=1&id=ch4&name=Sky%20Sports%20F1"])
        let tuning = app.staticTexts["Tuning…"]
        XCTAssertTrue(tuning.waitForExistence(timeout: 15))
        choose("Not now", in: question(app))
        XCTAssertTrue(tuning.exists, "the player is still up")
        #if os(tvOS)
        let card = app.descendants(matching: .any)["tuning.card"].firstMatch
        XCTAssertTrue(waitUntil(5) { card.hasFocus }, "the focus is back in the player")
        #endif
    }

    /// Over a recording's player: Not now leaves the recording open.
    @MainActor func testItAsksOverARecordingAndNotNowLeavesItOpen() throws {
        let app = launch("tab-guide", remind: 10, ["PIGTV_UI_TEST_REMIND_OVER": "recording"])
        let grid = app.collectionViews["guide.grid"]
        XCTAssertTrue(waitUntil(8) { !grid.isHittable }, "the recording's player covers the guide")
        choose("Not now", in: question(app))
        XCTAssertFalse(waitUntil(2) { grid.exists && grid.isHittable }, "the recording is still open")
    }

    /// Over the tabs, with nothing playing: nothing plays until Watch, which opens the player on the game's channel.
    @MainActor func testWatchOpensThePlayerOnlyWhenPressed() throws {
        let app = launch("tab-guide", remind: 10, ["PIGTV_UI_TEST_DASHBOARD_PLAY": "1"])
        let alert = question(app)
        let tuning = app.staticTexts["Tuning…"]
        XCTAssertFalse(tuning.waitForExistence(timeout: 3), "nothing plays by itself")
        choose("Watch", in: alert)
        XCTAssertTrue(tuning.waitForExistence(timeout: 15), "the player opens")
    }
}
