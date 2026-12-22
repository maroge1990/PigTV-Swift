import XCTest

#if os(tvOS)
/// Settings by the remote (TV16 and TV17 in the map of screen tests).
final class SettingsJourneysUITests: XCTestCase, TVJourney {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        XCTAssertTrue(element(app, "settings.sport.tile.Football").waitForExistence(timeout: 10), "Settings › Sport")
        return app
    }

    private func menu(_ app: XCUIApplication, _ page: String) -> XCUIElement { app.buttons["settings.menu.\(page)"] }

    /// Along the menu's rows to `page`'s, from the page or the tab bar.
    private func toMenu(_ app: XCUIApplication, _ page: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = menu(app, page)
        for _ in 0..<16 where !target.hasFocus {
            let at = focused(app)
            press(!at.exists || !at.identifier.hasPrefix("settings.") ? .down
                  : !at.identifier.hasPrefix("settings.menu.") ? .left : at.frame.midY < target.frame.midY ? .down : .up)
            _ = waitUntil(1) { target.hasFocus }
        }
        XCTAssertTrue(target.hasFocus, "never reached the menu's \(page): \(focusedID(app))", file: file, line: line)
    }

    /// Settings › Sport's controls, from the page, its menu or the tab bar.
    private func go(_ app: XCUIApplication, to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        if !focusedID(app).hasPrefix("settings.sport.") {
            toMenu(app, "sport", file: file, line: line)
            press(.select)
            _ = waitUntil(3) { focusedID(app).hasPrefix("settings.sport.") }
        }
        walk(app, to: target, onPage: { $0.hasPrefix("settings.") }, file: file, line: line)
    }

    /// TV16: focus on the menu shows a summary and opens nothing; a press opens the page and moves into it, except an
    /// information page; Menu goes back to the row; the score delay changes and its summary says so; Sign out asks inside
    /// its row, on Stay signed in, and signs out.
    @MainActor
    func testTheMenuItsPagesAndSignOut() throws {
        let app = launch()
        toMenu(app, "sport")
        for page in ["tvGuide", "account", "appearance"] {
            press(.down)
            XCTAssertTrue(waitUntil(3) { menu(app, page).hasFocus }, "Down did not reach \(page): \(focusedID(app))")
        }
        XCTAssertTrue(element(app, "settings.summary.appearance").waitForExistence(timeout: 3), "no Appearance summary")
        XCTAssertFalse(app.buttons["appearance.dark"].exists, "the focus alone opened Appearance")
        XCTAssertEqual(menu(app, "sport").value as? String, "Selected", "the focus alone changed the page")
        press(.select)
        XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("appearance.") }, "the focus did not move into Appearance: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { menu(app, "appearance").hasFocus }, "Menu did not go back to Appearance: \(focusedID(app))")

        toMenu(app, "about")
        press(.select)
        XCTAssertTrue(waitUntil(5) { menu(app, "about").value as? String == "Selected" }, "About did not open")
        XCTAssertTrue(menu(app, "about").hasFocus, "the focus left the menu: \(focusedID(app))")

        toMenu(app, "sport")
        press(.select)
        XCTAssertTrue(waitUntil(5) { element(app, "settings.sport.tile.Football").hasFocus }, "Sport did not open on its first tile: \(focusedID(app))")
        let delay = app.buttons["settings.sport.delay"]
        go(app, to: delay)
        press(.select)
        let value = app.staticTexts["settings.sport.delay.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 5), "Score delay did not open")
        XCTAssertEqual(value.label, "Score delay 30 seconds")
        walk(app, to: app.buttons["settings.sport.delay.more"], onPage: { $0.hasPrefix("settings.") })
        press(.select)
        XCTAssertTrue(waitUntil(5) { value.label == "Score delay 40 seconds" }, value.label)
        press(.menu)
        XCTAssertTrue(waitUntil(5) { delay.hasFocus }, "Menu did not go back to Score delay: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { menu(app, "sport").hasFocus }, "Menu did not go back to Sport: \(focusedID(app))")
        let line = element(app, "settings.summary.sport").descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Score delay'")).firstMatch
        XCTAssertTrue(waitUntil(5) { line.exists && line.label == "Score delay: 40 s" }, "Sport's summary is out of date")

        toMenu(app, "account")
        press(.select)
        let signOut = app.buttons["settings.account.signOut"], stay = app.buttons["settings.account.stay"]
        let confirm = element(app, "settings.account.confirm")
        XCTAssertTrue(waitUntil(5) { !focusedID(app).hasPrefix("settings.menu.") }, "the focus did not move into Account")
        walk(app, to: signOut, onPage: { $0.hasPrefix("settings.") })
        for (how, button) in [("Stay signed in", XCUIRemote.Button.select), ("Menu", .menu)] {
            press(.select)
            XCTAssertTrue(waitUntil(5) { stay.hasFocus }, "the question is not on Stay signed in: \(focusedID(app))")
            press(button)
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 5), "\(how) left the question open")
            XCTAssertTrue(waitUntil(5) { signOut.hasFocus }, "\(how): the focus is not back on Sign out: \(focusedID(app))")
        }
        press(.select)
        XCTAssertTrue(waitUntil(5) { stay.hasFocus }, "the question is not on Stay signed in: \(focusedID(app))")
        press(.right)
        XCTAssertTrue(waitUntil(5) { app.buttons["settings.account.confirmSignOut"].hasFocus }, "Right did not reach Sign out: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { !app.tabBars.buttons["Sport"].exists }, "still signed in")
    }

    /// TV17: a team's pop-up opens on Favourite and Menu returns to its card; Add favourite opens on its search; every
    /// unfollow is at once, with the focus on Undo; a tile not followed can't be lifted; the last competition stays on.
    @MainActor
    func testTheSportPopUps() throws {
        let app = launch()
        let favourite = element(app, "settings.team.favourite"), following = element(app, "settings.competitions.following")
        let arsenal = element(app, "settings.sport.favourite.Football.Arsenal")
        let liverpool = element(app, "settings.sport.favourite.Football.Liverpool")
        go(app, to: arsenal)
        press(.select)
        XCTAssertTrue(waitUntil(5) { favourite.hasFocus }, "the team's pop-up is not on Favourite: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { arsenal.hasFocus }, "Menu did not go back to the card: \(focusedID(app))")

        let add = app.buttons["settings.sport.favourite.add"]
        go(app, to: liverpool)
        press(.down)
        XCTAssertTrue(waitUntil(3) { add.hasFocus }, "Down from Liverpool: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { element(app, "settings.addFavourite.search").hasFocus }, "Add favourite is not on its search: \(focusedID(app))")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { add.hasFocus }, "Menu did not go back to Add favourite: \(focusedID(app))")

        go(app, to: liverpool)
        press(.select)
        XCTAssertTrue(waitUntil(5) { favourite.hasFocus }, "the team's pop-up is not on Favourite: \(focusedID(app))")
        press(.select)
        _ = undoWithFocus(app)
        XCTAssertFalse(liverpool.exists, "Liverpool is still a favourite")
        press(.select)
        XCTAssertTrue(liverpool.waitForExistence(timeout: 5), "Undo did not bring Liverpool back")

        let rugby = element(app, "settings.sport.tile.Rugby league")
        go(app, to: rugby)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertFalse(element(app, "settings.competitions").waitForExistence(timeout: 1), "a hold on a sport not followed opened its pop-up")
        XCTAssertFalse(rugby.isSelected, "a tile not followed was lifted")
        XCTAssertEqual(rugby.value as? String, "Off", "the hold pressed the tile too")
        press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "On, NRL" }, "a press did not follow: \(rugby.value ?? "")")
        XCTAssertTrue(waitUntil(5) { rugby.hasFocus }, "the focus left the tile: \(focusedID(app))")

        let cricket = element(app, "settings.sport.tile.Cricket")
        let only = element(app, "settings.competitions.Cricket"), bbl = element(app, "settings.competitions.BBL")
        go(app, to: cricket)
        press(.select)
        XCTAssertTrue(waitUntil(5) { following.hasFocus }, "the sport's pop-up is not on Following: \(focusedID(app))")
        XCTAssertFalse(only.isEnabled, "the last competition can be switched off")
        XCTAssertTrue(press(.down, upTo: 3) { bbl.hasFocus }, "Down did not pass over the last competition: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { bbl.value as? String == "On" && only.isEnabled }, "BBL was not added")
        press(.select)
        XCTAssertTrue(waitUntil(5) { bbl.value as? String == "Off" }, "BBL was not removed")
        press(.menu)
        XCTAssertTrue(waitUntil(5) { cricket.hasFocus }, "Menu did not go back to the tile: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { following.hasFocus }, "the pop-up again: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { cricket.value as? String == "Off" }, "Following off did not stop following Cricket")
        _ = undoWithFocus(app)
        press(.select)
        XCTAssertTrue(waitUntil(5) { (cricket.value as? String ?? "").hasPrefix("On") }, "Undo did not bring Cricket back")
    }
}
#endif
