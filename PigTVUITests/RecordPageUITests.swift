import XCTest

#if os(tvOS)
// D-44 batch 5 (Apple 114, R5-Record-TV), remade to Mark's final design (#358): the one record page on the offline
// fixtures (DesignTestScreen, no server). PIGTV_UI_TEST_SCREEN=record (a guide programme), record-sport (a game on three
// channels, with its game id) and record-change (a scheduled programme: Set to record, Done, Cancel recording with Undo);
// PIGTV_UI_TEST_RECORD_PAGE=extra opens it on the Extra time page (quality: the Quality list, 1.12.0). Screenshots are attached (T3).
final class RecordPageUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ screen: String, flip: String? = nil, page: String? = nil, longPills: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        if let flip { app.launchEnvironment["PIGTV_UI_TEST_RECORD_FLIP"] = flip }
        if let page { app.launchEnvironment["PIGTV_UI_TEST_RECORD_PAGE"] = page }
        if longPills { app.launchEnvironment["PIGTV_UI_TEST_RECORD_LONG_PILLS"] = "1" }
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["record.page"].waitForExistence(timeout: 15), "no record page")
        return app
    }

    /// Moves focus up (then down) until `id` has it.
    private func focus(_ app: XCUIApplication, _ id: String) {
        for direction in [XCUIRemote.Button.up, .down] {
            for _ in 0..<6 where focused(app).identifier != id {
                XCUIRemote.shared.press(direction)
                _ = waitUntil(1) { self.focused(app).identifier == id }
            }
        }
        XCTAssertEqual(focused(app).identifier, id)
    }

    /// A guide programme: What (this programme, every new episode, every episode) as a switch, the date once, the Quality
    /// row with nothing to choose (one feed: no focus, 1.12.0 item 12), Extra time "Usual", no "When it stops"; focus on
    /// Record programme.
    @MainActor
    func testAProgrammeOffersWhatAndTwoRows() throws {
        let app = launch("record")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(app.buttons["record.what.this"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["record.what.this"].isSelected)
        XCTAssertTrue(app.buttons["record.what.newEpisodes"].exists && app.buttons["record.what.episodes"].exists)
        // Codex R1 #14 (spec item 2): the three are one row of one width, never 2 + 1.
        let pills = ["this", "newEpisodes", "episodes"].map { app.buttons["record.what.\($0)"].frame }
        XCTAssertLessThanOrEqual((pills.map(\.midY).max() ?? 0) - (pills.map(\.midY).min() ?? 0), 2, "one row: \(pills)")
        XCTAssertLessThanOrEqual((pills.map(\.width).max() ?? 0) - (pills.map(\.width).min() ?? 0), 2, "one width: \(pills)")
        XCTAssertTrue(any["record.when"].exists, "the date and time, in the header")
        XCTAssertFalse(any["record.stop"].exists, "no When it stops")
        XCTAssertTrue(any["record.row.quality"].exists)
        XCTAssertTrue(any["record.row.quality"].label.hasPrefix("Quality, "), any["record.row.quality"].label)
        XCTAssertFalse(app.buttons["record.row.quality"].exists, "one feed: the row opens nothing")
        XCTAssertTrue(app.buttons["record.row.extra"].label.hasSuffix("Usual"), app.buttons["record.row.extra"].label)
        XCTAssertTrue(waitUntil { self.focused(app).identifier == "record.schedule" }, "focus: \(focused(app).identifier)")
        XCTAssertEqual(app.buttons["record.schedule"].label, "Record programme")
        attach(app, "record-programme")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !any["record.page"].exists }, "Back did not close the page")
    }

    /// A game on three channels: no plan pills (1.12.0 item 12), the Quality list (quality first, the channel under it,
    /// the best ticked; choosing returns to the main page) and the Extra time page (left and right step Finish late, its
    /// usual 0 for a game ESPN follows).
    @MainActor
    func testAGameOpensItsQualityAndExtraTimePages() throws {
        let app = launch("record-sport")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(app.buttons["record.row.quality"].waitForExistence(timeout: 5), "three feeds: Quality opens its list")
        XCTAssertFalse(any["record.row.channel"].exists, "S17: Quality, not Channel")
        // 1.12.0 (item 12, Mark 06:04Z): no plan pills on a game (every game of a team is in Settings › Sport); focus
        // opens on the one Record button.
        XCTAssertFalse(app.buttons["record.what.this"].exists, "a game has no plan pills")
        XCTAssertEqual(app.buttons.matching(identifier: "record.what.team").count, 0, "no Every <team> game")
        XCTAssertFalse(app.buttons["record.what.league"].exists, "no Every <league> game")
        XCTAssertTrue(waitUntil { self.focused(app).identifier == "record.schedule" }, "focus: \(focused(app).identifier)")
        XCTAssertEqual(app.buttons["record.schedule"].label, "Record game")
        XCTAssertTrue(app.buttons["record.row.extra"].label.hasSuffix("Usual"))
        attach(app, "record-game")

        focus(app, "record.row.quality")
        XCUIRemote.shared.press(.select)
        let best = app.buttons["record.feed.0"], other = app.buttons["record.feed.1"]
        XCTAssertTrue(best.waitForExistence(timeout: 5), "the Quality list")
        XCTAssertTrue(app.buttons["record.feed.2"].exists, "three feeds")
        XCTAssertTrue(best.isSelected, "the best feed is chosen to start with")
        XCTAssertFalse(best.label.contains("best"), "no BEST word: \(best.label)")
        XCTAssertFalse(any["record.schedule"].exists, "the list replaces the main page")
        XCTAssertTrue(waitUntil { best.hasFocus }, "focus on the chosen feed: \(focused(app).identifier)")
        attach(app, "record-game-quality")
        // A row's label: the quality, then the channel's name (then its start, when it differs).
        let parts = other.label.components(separatedBy: ", ")
        let otherQuality = parts.first ?? "", otherName = parts.count > 1 ? parts[1] : ""
        XCTAssertFalse(otherName.isEmpty, other.label)
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil { other.hasFocus }, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let qualityRow = app.buttons["record.row.quality"]
        XCTAssertTrue(qualityRow.waitForExistence(timeout: 5), "choosing returns to the main page")
        XCTAssertEqual(qualityRow.label, "Quality, \(otherQuality), \(otherName)", "the quality over the channel")
        XCTAssertTrue(waitUntil { qualityRow.hasFocus }, "focus back on Quality: \(focused(app).identifier)")

        focus(app, "record.row.extra")
        XCUIRemote.shared.press(.select)
        let finish = app.buttons["record.after"], start = app.buttons["record.before"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "the Extra time page")
        XCTAssertTrue(start.exists)
        XCTAssertTrue(waitUntil { start.hasFocus }, "focus: \(focused(app).identifier)")
        XCTAssertTrue(finish.label.hasSuffix("0 min"), "Finish late's usual for a game ESPN follows: \(finish.label)")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil { finish.hasFocus }, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil { finish.label.hasSuffix("1 min") }, finish.label)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(finish.label.hasSuffix("1 min"), "select changes nothing: \(finish.label)")
        XCTAssertTrue(finish.hasFocus, "select leaves the page as it is")
        attach(app, "record-game-extra")
        XCUIRemote.shared.press(.menu)
        let extraRow = app.buttons["record.row.extra"]
        XCTAssertTrue(extraRow.waitForExistence(timeout: 5), "Back returns to the main page, the sheet stays")
        XCTAssertTrue(extraRow.label.hasSuffix("1 min early, 1 min late"), extraRow.label)
        attach(app, "record-game-extra-chosen")
    }

    /// Audit B2 (Mark, 21 Dec): Stop on a recording in progress asks first; Menu keeps it recording and the page stays.
    @MainActor
    func testStoppingARecordingInProgressAsksFirst() throws {
        let app = launch("record-change", flip: "recording")
        let stop = app.buttons["record.cancelRecording"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(10) { stop.label.hasPrefix("Stop recording") }, stop.label)
        focus(app, "record.cancelRecording")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["What it has recorded so far is kept."].waitForExistence(timeout: 5), "Stop did not ask first")
        attach(app, "record-change-stop-question")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { stop.isHittable }, "the page closed")
        XCTAssertFalse(app.descendants(matching: .any)["undo.toast"].exists, "nothing was stopped")
    }
}
#endif
