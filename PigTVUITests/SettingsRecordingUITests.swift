import XCTest

#if os(tvOS)
/// 1.13.0 (team-recording/SPEC.md, B): Settings › Recording on the offline Sport fixture (PIGTV_UI_TEST_SCREEN=
/// settings-sport, opened as a press would with PIGTV_UI_TEST_SETTINGS_PAGE=recording): second in the menu, one "Record
/// every game" section, the followed teams under their sports, the 1.12.0 switch on each row, no person sports.
final class SettingsRecordingUITests: XCTestCase {
    private func launch(state: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "recording"
        if let state { app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_SPORT_STATE"] = state }
        app.launch()
        return app
    }

    @MainActor
    func testTheTeamsAreGroupedBySportWithTheSwitch() throws {
        continueAfterFailure = false
        let app = launch()
        let arsenal = app.descendants(matching: .any)["settings.recording.Football.Arsenal"]
        XCTAssertTrue(arsenal.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["settings.recording.heading"].exists, "Record every game")
        XCTAssertTrue(app.staticTexts["settings.recording.sport.Football"].exists)
        XCTAssertTrue(app.staticTexts["settings.recording.sport.Cricket"].exists)
        XCTAssertEqual(arsenal.value as? String, "On", "the fixture's rule records every Arsenal game")
        XCTAssertEqual(app.descendants(matching: .any)["settings.recording.Football.Liverpool"].value as? String, "Off")
        XCTAssertEqual(app.descendants(matching: .any)["settings.recording.Cricket.Australia"].value as? String, "Off")
        XCTAssertLessThan(app.staticTexts["settings.recording.sport.Football"].frame.minY,
                          app.staticTexts["settings.recording.sport.Cricket"].frame.minY, "the account's sport order")
        let menu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'settings.menu.'")).allElementsBoundByIndex
            .map(\.identifier)
        XCTAssertEqual(Array(menu.prefix(3)), ["settings.menu.sport", "settings.menu.recording", "settings.menu.tvGuide"],
                       "Recording second, after Sport")
    }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    /// Codex R1: Select on the menu's Recording row moves focus to the first team; Menu returns it to the row.
    @MainActor
    func testAPressOnRecordingFocusesTheFirstTeamAndMenuReturns() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        let recording = app.buttons["settings.menu.recording"]
        XCTAssertTrue(recording.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<12 where !recording.hasFocus {
            let id = focused(app).identifier
            XCUIRemote.shared.press(id.hasPrefix("settings.menu.") ? (id == "settings.menu.sport" ? .down : .up)
                                    : id.hasPrefix("settings.") ? .left : .down)
            _ = waitUntil(1) { recording.hasFocus }
        }
        XCTAssertTrue(recording.hasFocus, "focus never reached Recording: \(focused(app).identifier)")
        XCTAssertTrue(app.descendants(matching: .any)["settings.summary.recording"].waitForExistence(timeout: 3),
                      "focus shows the summary")
        XCUIRemote.shared.press(.select)
        let arsenal = app.descendants(matching: .any)["settings.recording.Football.Arsenal"]
        XCTAssertTrue(waitUntil(5) { arsenal.hasFocus }, "focus did not move to the first team: \(focused(app).identifier)")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { recording.hasFocus }, "Menu did not return to Recording: \(focused(app).identifier)")
    }

    @MainActor
    func testPersonSportsAreLeftOut() throws {
        continueAfterFailure = false
        let app = launch(state: "many")
        XCTAssertTrue(app.descendants(matching: .any)["settings.recording.Football.Arsenal"].waitForExistence(timeout: 10), app.debugDescription)
        for sport in ["Tennis", "Motorsport", "Golf"] {
            XCTAssertFalse(app.staticTexts["settings.recording.sport.\(sport)"].exists, "\(sport) follows people: no heading")
        }
        XCTAssertTrue(app.staticTexts["settings.recording.sport.Rugby league"].exists)
    }

    @MainActor
    func testNoTeamsIsOneStatusLine() throws {
        continueAfterFailure = false
        let app = launch(state: "empty")
        let none = app.staticTexts["settings.recording.none"]
        XCTAssertTrue(none.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(none.label, "Follow a team in Settings › Sport to record all its games.")
        XCTAssertFalse(app.staticTexts["settings.recording.heading"].exists)
    }
}
#endif
