import XCTest

#if os(tvOS)
/// D-44 batch 6 (R5-Settings-TV): Settings is a menu beside its page. Signed in on the offline fixture
/// (PIGTV_UI_TEST_SCREEN=settings-sport), the menu lists Sport, Account, Appearance, Labs, Diagnostics and About; on the
/// Apple TV a summary follows the focused item and a press opens its page (#279).
final class SettingsUITests: XCTestCase {
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    /// A screenshot to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func launch(page: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if let page { app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = page }
        app.launch()
        return app
    }

    /// Presses Down (then Right, into the page) until `target` has the focus.
    private func reach(_ target: XCUIElement, in app: XCUIApplication, from direction: XCUIRemote.Button = .down) -> Bool {
        for _ in 0..<14 {
            if target.hasFocus { return true }
            XCUIRemote.shared.press(direction)
            _ = waitUntil(1) { target.hasFocus }
        }
        return target.hasFocus
    }

    /// Into the menu: Down from the tab bar, Left from the page.
    private func intoTheMenu(_ app: XCUIApplication) {
        for _ in 0..<8 where !focused(app).identifier.hasPrefix("settings.menu.") {
            XCUIRemote.shared.press(focused(app).identifier.hasPrefix("settings.") ? .left : .down)
            _ = waitUntil(1) { focused(app).identifier.hasPrefix("settings.menu.") }
        }
    }

    /// #279 (owner, 11 Nov 2026; Apple 201): a short read-only summary of the section follows focus, the real page opens on a
    /// press and focus moves into it, and Menu returns to the row it came from. Before 201 the page followed the focus.
    @MainActor
    func testTheSummaryFollowsTheFocusAndAPressOpensThePage() throws {
        continueAfterFailure = false
        let app = launch(page: "sport")
        // 1.2.0: TV Guide (C-AB guideCategories, which the fixture's server has) sits between Sport and Account. 1.16.0:
        // no Recording item (Record all games is in Settings › Sport's team pop-up).
        XCTAssertFalse(app.buttons["settings.menu.recording"].exists, "no Recording item")
        let ids = ["sport", "tvGuide", "account", "appearance", "labs", "diagnostics", "about"].map { "settings.menu.\($0)" }
        let items = ids.map { app.buttons[$0] }
        XCTAssertTrue(items[0].waitForExistence(timeout: 10), app.debugDescription)
        for item in items { XCTAssertTrue(item.exists, "missing \(item)") }
        let tops = items.map(\.frame.minY)
        XCTAssertEqual(tops, tops.sorted(), "the menu reads Sport, TV Guide, Account, Appearance, Labs, Diagnostics, About")
        // The fixture opened Sport: its page is beside the menu.
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(football.frame.minX, items[0].frame.maxX, "the page is beside the menu, not below it")
        intoTheMenu(app)
        XCTAssertTrue(reach(items[0], in: app, from: .up), "focus never reached Sport: \(focused(app).identifier)")
        // Down three rows: the summary follows, no page opens and Sport stays the selected row.
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { items[1].hasFocus })
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { items[2].hasFocus })
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { items[3].hasFocus }, "focus: \(focused(app).identifier)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons["appearance.dark"].exists, "focus opened Appearance's page")
        XCTAssertFalse(app.buttons["settings.account.signOut"].exists, "focus opened Account's page on the way")
        XCTAssertEqual(items[0].value as? String, "Selected", "moving focus never selects")
        XCTAssertEqual(items[3].value as? String, "")
        let summary = app.descendants(matching: .any)["settings.summary.appearance"]
        XCTAssertTrue(summary.waitForExistence(timeout: 3), "no Appearance summary: \(app.debugDescription)")
        // A press opens the page and focus lands inside it.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["appearance.dark"].waitForExistence(timeout: 5), "the press did not open Appearance")
        XCTAssertTrue(waitUntil(5) { focused(app).identifier.hasPrefix("appearance.") },
                      "focus did not move into the page: \(focused(app).identifier)")
        XCTAssertGreaterThan(focused(app).frame.minX, items[3].frame.maxX)
        XCTAssertEqual(items[3].value as? String, "Selected")
        // Menu: back to the same row, and its summary again.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { items[3].hasFocus }, "Menu did not return to Appearance: \(focused(app).identifier)")
        XCTAssertTrue(summary.waitForExistence(timeout: 3), "no summary after Menu")
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists, "Menu left Settings")
    }

    /// #279: an information page (About in the tab) opens on a press and focus stays on its row.
    @MainActor
    func testAnInformationPageOpensAndFocusStaysOnTheMenu() throws {
        continueAfterFailure = false
        let app = launch()
        let about = app.buttons["settings.menu.about"]
        XCTAssertTrue(about.waitForExistence(timeout: 10), app.debugDescription)
        intoTheMenu(app)
        XCTAssertTrue(reach(about, in: app), "focus never reached About: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["settings.page"].waitForExistence(timeout: 5), "About did not open")
        XCTAssertTrue(about.hasFocus, "focus left the menu: \(focused(app).identifier)")
        XCTAssertEqual(about.value as? String, "Selected")
    }

    /// D-44: Sign out is the one action that confirms, and it confirms inside its own row, never in a dialog.
    @MainActor
    func testSignOutConfirmsInsideItsRow() throws {
        continueAfterFailure = false
        let app = launch(page: "account")
        let signOut = app.buttons["settings.account.signOut"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<10 where !signOut.hasFocus {
            let at = focused(app).frame
            XCUIRemote.shared.press(at.midY < signOut.frame.minY ? .down : at.midX < signOut.frame.minX ? .right : .up)
            _ = waitUntil(1) { signOut.hasFocus }
        }
        XCTAssertTrue(signOut.hasFocus, "Sign out never took the focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let confirm = app.descendants(matching: .any)["settings.account.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "no confirmation in the row: \(app.debugDescription)")
        XCTAssertEqual(app.alerts.count, 0, "a dialog asked instead")
        XCTAssertEqual(app.sheets.count, 0, "a dialog asked instead")
        let stay = app.buttons["settings.account.stay"]
        XCTAssertTrue(waitUntil(5) { stay.hasFocus }, "Stay signed in should take the focus: \(focused(app).identifier)")
        XCTAssertTrue(app.buttons["settings.account.confirmSignOut"].exists)
        // Stay signed in puts the row back.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { !confirm.exists }, "Stay signed in left the confirmation open")
        XCTAssertTrue(waitUntil(5) { signOut.hasFocus }, "focus should return to Sign out: \(focused(app).identifier)")
        // Menu answers Stay signed in too.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !confirm.exists }, "Menu left the confirmation open")
        XCTAssertTrue(app.tabBars.buttons["Sport"].exists, "still signed in")
        // Sign out, confirmed in the row, signs out.
        XCTAssertTrue(waitUntil(5) { signOut.hasFocus } || { XCUIRemote.shared.press(.down); return waitUntil(2) { signOut.hasFocus } }())
        XCUIRemote.shared.press(.select)
        let yes = app.buttons["settings.account.confirmSignOut"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil(5) { yes.hasFocus }, "Sign out sits beside Stay signed in: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { !app.tabBars.buttons["Sport"].exists }, "signing out left the session's tabs")
    }

    /// Round 53 (R53TvSettingsSport): "Scores" (Hide scores, then Score delay: a row with its value that opens its page)
    /// and "My sports" with its followed names (S4; no ★ on the Apple TV since 1.12.0, Codex R2 #12). #447 (1.20.1, Mark):
    /// My sports first (the focus arrives on its first tile), then My favourites, then Scores at the bottom.
    @MainActor
    func testTheSportPageHasMySportsFirstAndTheScoresLast() throws {
        continueAfterFailure = false
        let app = launch(page: "sport")
        let hide = app.descendants(matching: .any)["settings.sport.spoilerFree"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 10), app.debugDescription)
        let scores = app.staticTexts["settings.sport.heading.scores"]
        let yourSport = app.staticTexts["settings.sport.heading.competitions"]
        XCTAssertTrue(scores.exists && yourSport.exists, app.debugDescription)
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"]
        // 1.16.0 (Mock 8), 1.19.0 (#436): a followed sport's tile reads its competitions; the followed names are My favourites.
        XCTAssertEqual(football.value as? String, "On, Premier League, Champions League", "the competitions")
        XCTAssertEqual(football.label, "Football")
        XCTAssertEqual(yourSport.label, "My sports", "#435")
        XCTAssertFalse(app.staticTexts["settings.sport.delay.value"].exists, "Score delay's stepper is one level down")
        let delayRow = app.buttons["settings.sport.delay"]
        XCTAssertTrue(delayRow.waitForExistence(timeout: 5))
        // #447 (1.20.1): My sports, its tiles, My favourites, then Scores (Hide scores, Score delay) at the bottom.
        let favourites = app.staticTexts["settings.sport.heading.favourites"]
        XCTAssertTrue(favourites.exists, app.debugDescription)
        XCTAssertGreaterThan(football.frame.minY, yourSport.frame.maxY, "My sports comes first, its tiles under it")
        XCTAssertGreaterThan(favourites.frame.minY, football.frame.maxY, "then My favourites")
        XCTAssertGreaterThan(scores.frame.minY, favourites.frame.maxY, "Scores comes last")
        XCTAssertLessThan(scores.frame.maxY, hide.frame.minY, "Hide scores under Scores")
        XCTAssertGreaterThan(delayRow.frame.minY, hide.frame.maxY, "Score delay follows Hide scores")
        // #447 (1.20.1): Select on the menu's Sport puts the focus on the first tile (the launch opens the page with the
        // focus on the tab bar): Down into the page, Left to the menu, Up to its Sport row.
        for _ in 0..<12 where focused(app).identifier != "settings.menu.sport" {
            let id = focused(app).identifier
            XCUIRemote.shared.press(id.hasPrefix("settings.menu.") ? .up : id.hasPrefix("settings.sport.") ? .left : .down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(focused(app).identifier, "settings.menu.sport", "the menu's Sport row")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { football.hasFocus }, "the focus arrives on the first tile: \(focused(app).identifier)")
        // README departure 3: no "Sport" page title beside the menu (the selected menu row says it).
        let pageTitles = app.staticTexts.matching(NSPredicate(format: "label == 'Sport'")).allElementsBoundByIndex
            .filter { $0.frame.minX >= hide.frame.minX - 1 && $0.frame.minY > app.tabBars.firstMatch.frame.maxY }
        XCTAssertTrue(pageTitles.isEmpty, "a page title: \(pageTitles.map(\.frame))")
        attach(app, "settings-sport-r53")
        for _ in 0..<14 where !delayRow.hasFocus {
            XCUIRemote.shared.press(.down)
            _ = waitUntil(1) { delayRow.hasFocus }
        }
        XCTAssertTrue(waitUntil(5) { delayRow.hasFocus }, "the Score delay row never took the focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let value = app.staticTexts["settings.sport.delay.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 5), "its page opens")
        XCTAssertEqual(value.label, "Score delay 30 seconds")
        let more = app.buttons["settings.sport.delay.more"]
        for _ in 0..<6 where !more.hasFocus {
            let at = focused(app).frame
            XCUIRemote.shared.press(at.maxY < more.frame.minY ? .down : at.minY > more.frame.maxY ? .up : at.midX < more.frame.midX ? .right : .left)
            _ = waitUntil(1) { more.hasFocus }
        }
        XCTAssertTrue(waitUntil(5) { more.hasFocus }, "+10 never took the focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { value.label == "Score delay 40 seconds" }, value.label)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { delayRow.hasFocus }, "Menu returns to the Score delay row: \(focused(app).identifier)")
        // Codex review of 478 (finding B): Back to the menu, and the Sport summary shows the delay just set.
        let sport = app.buttons["settings.menu.sport"]
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { sport.hasFocus }, "Menu did not return to Sport: \(focused(app).identifier)")
        let summary = app.descendants(matching: .any)["settings.summary.sport"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "no Sport summary after Back")
        let line = summary.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Score delay")).firstMatch
        XCTAssertTrue(waitUntil(5) { line.exists && line.label == "Score delay: 40 s" },
                      "the summary's Score delay: \(line.exists ? line.label : "<none>")")
    }

    /// #362: About's "Guide speed readout" switch shows the readout line (and Reset) while on, and hides it when off.
    @MainActor
    func testTheGuideSpeedReadoutShowsItsLineWhileOn() throws {
        continueAfterFailure = false
        let app = launch(page: "about")
        let toggle = app.buttons["settings.guideReadout"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        let summary = app.descendants(matching: .any)["settings.guideReadout.summary"]
        if toggle.value as? String == "On" { // left on by an earlier run: start from off
            XCTAssertTrue(reach(toggle, in: app, from: .right) || reach(toggle, in: app), "focus never reached the switch")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(waitUntil(5) { !summary.exists })
        }
        XCTAssertFalse(summary.exists, "no readout while the switch is off")
        XCTAssertTrue(reach(toggle, in: app, from: .right) || reach(toggle, in: app), "focus never reached the switch: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "switching on showed no readout")
        XCTAssertTrue(summary.label.contains("Apple "), summary.label)
        XCTAssertTrue(app.buttons["settings.guideReadout.reset"].exists)
        XCTAssertEqual(toggle.value as? String, "On")
        XCUIRemote.shared.press(.select) // off again, as the next run expects
        XCTAssertTrue(waitUntil(5) { !summary.exists }, "switching off left the readout")
    }

    @MainActor
    func testAFixtureCanOpenAPage() throws {
        let app = launch(page: "appearance")
        XCTAssertTrue(app.buttons["appearance.dark"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(app.buttons["settings.menu.appearance"].value as? String, "Selected")
    }
}
#endif
