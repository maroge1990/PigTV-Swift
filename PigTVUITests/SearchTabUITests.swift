import XCTest

#if os(tvOS)
// Build 2 D5/D8: the Apple TV Search tab, on the offline library fixture (PIGTV_UI_TEST_SCREEN=home) with the fixture's
// server search (PIGTV_UI_TEST_LIBRARY_SEARCH=1: "carlton" finds a team, a game, programmes, a channel and a recording).
// Opens the tab from the tab bar, types into the system keyboard, reads the pills with their counts, then chooses Teams:
// only team rows are left.
final class SearchTabUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func identifiers(_ app: XCUIApplication, _ prefix: String) -> [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex.map(\.identifier)
    }

    /// Up to the tab bar, then along it to Search.
    private func openSearchTab(_ app: XCUIApplication) {
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(app.tabBars.buttons["Sport"].waitForExistence(timeout: 15), "no tab bar")
        let search = bar.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no Search tab (D5)")
        for _ in 0..<4 where !(focused(app).exists && focused(app).frame.maxY <= bar.frame.maxY + 1) {
            XCUIRemote.shared.press(.up)
        }
        // A tvOS tab item does not always report isSelected: focus on it counts too.
        for _ in 0..<6 where !(search.isSelected || search.hasFocus) {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(1) { search.isSelected || search.hasFocus }
        }
        XCTAssertTrue(search.isSelected || search.hasFocus, "could not reach the Search tab")
    }

    @MainActor
    func testTypingShowsCountedPillsAndTeamsShowsOnlyTeams() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "1"
        app.launch()
        openSearchTab(app)

        // Down from the bar: the search field and its keyboard (arrival focus), then type.
        XCUIRemote.shared.press(.down)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no system search field (.searchable)")
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("carlton")
        attach(app, "search-tab-typed")

        // The pills, each with its count (a kind with none says "· 0").
        let all = app.buttons["search.pill.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 10), "no filter pills after typing")
        for (id, title) in [("all", "All"), ("teams", "Teams"), ("games", "Games"), ("recordings", "Recordings"),
                            ("channels", "Channels")] {
            let pill = app.buttons["search.pill.\(id)"]
            XCTAssertTrue(pill.exists, "no \(title) pill")
            XCTAssertTrue(pill.label.hasPrefix("\(title) · "), "the \(title) pill has no count: \(pill.label)")
        }
        XCTAssertTrue(all.isSelected, "All is selected on arrival")
        XCTAssertTrue(waitUntil(5) { !self.identifiers(app, "search.row.teams.").isEmpty }, "no team row under All")
        XCTAssertTrue(identifiers(app, "search.row.").contains { !$0.hasPrefix("search.row.teams.") },
                      "All shows other kinds too")

        // Down onto the pills, right to Teams, Select.
        for _ in 0..<6 where !focusedID(app).hasPrefix("search.pill.") { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(focusedID(app).hasPrefix("search.pill."), "could not reach the pills: \(focusedID(app))")
        for _ in 0..<5 where focusedID(app) != "search.pill.teams" {
            XCUIRemote.shared.press(focusedID(app) == "search.pill.all" ? .right : .left)
        }
        XCTAssertEqual(focusedID(app), "search.pill.teams")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { app.buttons["search.pill.teams"].isSelected }, "Teams was not selected")
        attach(app, "search-tab-teams")

        let rows = identifiers(app, "search.row.")
        XCTAssertFalse(rows.isEmpty, "no rows under Teams")
        XCTAssertTrue(rows.allSatisfy { $0.hasPrefix("search.row.teams.") }, "Teams shows other kinds: \(rows)")
    }

    /// #641: a search the server failed says so, with Try again, never "Nothing found".
    @MainActor
    func testAFailedSearchSaysSoAndTryAgainSearchesAgain() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "fails"
        app.launch()
        openSearchTab(app)
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("zzqqzz")
        let again = app.buttons["search.error.retry"]
        XCTAssertTrue(again.waitForExistence(timeout: 10), "no Try again")
        XCTAssertFalse(app.buttons["search.empty.action"].exists)
        attach(app, "search-tab-failed")
        // Try again, or the page's own try 20 s on.
        for _ in 0..<6 where !again.hasFocus { XCUIRemote.shared.press(.down) }
        if again.hasFocus { XCUIRemote.shared.press(.select) }
        XCTAssertTrue(app.buttons["search.empty.action"].waitForExistence(timeout: 30), "the server's answer: nothing found")
        XCTAssertFalse(again.exists)
    }
}
#endif
