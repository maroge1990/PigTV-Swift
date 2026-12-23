import XCTest

#if os(tvOS)
/// The Recordings tab by the remote, one launch a journey (TV8 and TV9 in the map of screen tests).
final class RecordingsJourneysUITests: XCTestCase, TVJourney {
    override func setUp() { continueAfterFailure = false }

    private func launch(scheduled: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if scheduled {
            app.launchEnvironment["PIGTV_UI_TEST_SCHEDULES"] = "team"
            app.launchEnvironment["PIGTV_UI_TEST_CLASH"] = "1"
        }
        app.launch()
        XCTAssertTrue(element(app, "recorded").waitForExistence(timeout: 15), "the Recorded page")
        return app
    }

    private func card(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.buttons["recorded.card.\(id)"] }

    private func go(_ app: XCUIApplication, to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        walk(app, to: target, onPage: { id in
            ["recorded", "recordings.section", "scheduled.", "undo.toast"].contains { id.hasPrefix($0) }
        }, file: file, line: line)
    }

    private func pick(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        go(app, to: app.buttons[id], file: file, line: line)
        press(.select)
    }

    private func hold(_ app: XCUIApplication, _ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        go(app, to: target, file: file, line: line)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(element(app, "recorded.hold").waitForExistence(timeout: 5), "a hold on \(target) opened no menu", file: file, line: line)
    }

    /// TV8: down reaches the cards; a hold opens the menu on its first row and Menu closes it; Watched takes the card out
    /// of Continue watching; Select several deletes two with one Undo; a delete left alone moves on to the next card.
    @MainActor
    func testHoldWatchedSelectSeveralAndDelete() throws {
        let app = launch()
        XCTAssertTrue(press(app, .down, upTo: 8) { focusedID(app).hasPrefix("recorded.card.") }, "Down never reached a card: \(focusedID(app))")

        let partly = card(app, "c:r:30")
        hold(app, partly)
        XCTAssertTrue(waitUntil { app.buttons["recorded.hold.startAgain"].hasFocus }, "the menu's first row: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(element(app, "recorded.hold").waitForNonExistence(timeout: 5), "Menu did not close the menu")
        XCTAssertTrue(waitUntil { partly.hasFocus }, "the focus went back to the card: \(focusedID(app))")
        hold(app, partly)
        pick(app, "recorded.hold.watched")
        XCTAssertTrue(partly.waitForNonExistence(timeout: 5), "a watched recording stays in Continue watching")
        XCTAssertTrue(card(app, "l:r:30").exists, "it left the library too")

        let first = card(app, "l:r:24"), second = card(app, "l:r:29")
        hold(app, first)
        pick(app, "recorded.hold.selectSeveral")
        let heading = element(app, "recorded.selected")
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "no select mode")
        Thread.sleep(forTimeInterval: 1.6) // past the hold's release window (RecordedRules.HoldGate)
        go(app, to: second)
        press(.select)
        XCTAssertTrue(waitUntil { heading.label == "2 selected" }, "a press did not choose the second card: \(heading.label)")
        pick(app, "recorded.select.delete")
        XCTAssertTrue(undoWithFocus(app).label.contains("2 recordings deleted"))
        XCTAssertFalse(first.exists || second.exists, "both cards go at once")
        attach(app, "journey-recordings-two-deleted")
        press(.select)
        XCTAssertTrue(first.waitForExistence(timeout: 3) && second.waitForExistence(timeout: 3), "Undo did not bring both back")

        // Last: the toast is left to go by itself, and with no press the focus is on the next card.
        hold(app, first)
        pick(app, "recorded.hold.delete")
        XCTAssertTrue(first.waitForNonExistence(timeout: 3), "the card did not go at once")
        _ = undoWithFocus(app)
        XCTAssertTrue(element(app, "undo.toast").waitForNonExistence(timeout: 15), "the toast stayed")
        XCTAssertTrue(waitUntil(3) { second.hasFocus }, "the focus is not on the next card: \(focusedID(app))")
    }

    /// TV9: Menu goes back to the card from View recording and from the resume question; a cancelled booking moves on to
    /// the next row.
    @MainActor
    func testMenuGoesBackToTheCardAndACancelledBookingMovesOn() throws {
        let app = launch(scheduled: true)
        let recording = card(app, "l:r:31")
        go(app, to: recording)
        press(.select)
        XCTAssertTrue(element(app, "recording.facts").waitForExistence(timeout: 5), "View recording did not open")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { recording.hasFocus }, "Menu did not go back to the card: \(focusedID(app))")

        let partly = card(app, "c:r:30")
        go(app, to: partly)
        press(.select)
        XCTAssertTrue(element(app, "recorded.choice").waitForExistence(timeout: 5), "a partly watched card did not ask")
        XCTAssertTrue(waitUntil { app.buttons["recorded.choice.resume"].hasFocus }, "Resume is not focused: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { partly.hasFocus }, "Menu did not go back to the card: \(focusedID(app))")

        pick(app, "recordings.section.scheduled")
        let row = app.buttons["scheduled.row.92"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Scheduled did not open")
        // The rows as drawn: the focus goes to the one after 92, else the one before.
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'scheduled.row.'")).allElementsBoundByIndex
            .map { ($0.identifier, $0.frame) }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }.map(\.0)
        let index = try XCTUnwrap(rows.firstIndex(of: "scheduled.row.92"))
        let expected = try XCTUnwrap(index + 1 < rows.count ? rows[index + 1] : index > 0 ? rows[index - 1] : nil, "\(rows)")
        pick(app, "scheduled.row.92")
        XCTAssertTrue(waitUntil(5) { app.buttons["scheduled.option.cancel"].hasFocus }, "Cancel recording is not focused: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(row.waitForNonExistence(timeout: 3), "the booking did not go")
        _ = undoWithFocus(app)
        XCTAssertTrue(element(app, "undo.toast").waitForNonExistence(timeout: 15), "the toast stayed")
        XCTAssertTrue(waitUntil(3) { app.buttons[expected].hasFocus }, "the focus is on \(focusedID(app)), not \(expected)")
    }
}
#endif
