import XCTest

// 1.11.0 R8: the iPad Search tab is the Apple TV's design: the field at y 100, the five filter pills with their counts once
// something is typed, one ranked list; no Jump to and no hint sentence. On the offline library fixture opened on the
// Search tab (PIGTV_UI_TEST_SCREEN=tab-search) with the fixture's server search (PIGTV_UI_TEST_LIBRARY_SEARCH=1:
// "carlton" finds a team, a game, programmes, a channel and a recording). Landscape and portrait, on the iPad Pro 13-inch
// and 11-inch; skipped elsewhere.
final class IPadSearchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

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

    private func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    private func identifiers(_ app: XCUIApplication, _ prefix: String) -> [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex.map(\.identifier)
    }

    /// What 1.9.0's Search page drew and R8 takes away: Jump to (G4) and the sentence before typing.
    private func assertNoJumpOrHint(_ app: XCUIApplication, _ name: String) {
        let any = app.descendants(matching: .any)
        for gone in ["Jump to", "Jump to…", "Show guide"] {
            XCTAssertFalse(any[gone].exists, "\(name): no \(gone)")
        }
        let hint = NSPredicate(format: "label BEGINSWITH 'Search programmes' OR label BEGINSWITH 'Type two letters'")
        XCTAssertEqual(app.staticTexts.matching(hint).count, 0, "\(name): no hint sentence")
    }

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }
    #endif

    /// #641: a search the server failed says so, with Try again, never "Nothing found".
    @MainActor
    func testAFailedSearchSaysSoAndTryAgainSearchesAgain() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-search"
        app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "fails"
        app.launch()
        let field = app.descendants(matching: .any)["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("zzqqzz")
        let again = app.buttons["search.error.retry"]
        XCTAssertTrue(again.waitForExistence(timeout: 10), "no Try again")
        XCTAssertFalse(app.buttons["search.empty.action"].exists)
        attach(app, "search-failed-\(device)")
        again.tap()
        XCTAssertTrue(app.buttons["search.empty.action"].waitForExistence(timeout: 30), "the server's answer: nothing found")
        XCTAssertFalse(again.exists)
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    @MainActor
    func testTypingShowsTheFivePillsWithCountsAndNoJumpTo() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            XCUIDevice.shared.orientation = orientation
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-search"
            app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "1"
            app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["search.pad"].waitForExistence(timeout: 15), "\(name): the iPad Search tab")
            let field = any["search.field"]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "\(name): the search field")
            // 1.11.1 (R1): the text sits centred in the field's 44 pt line at y 100.
            XCTAssertEqual(field.frame.midY, 100 + 22, accuracy: 2, "\(name): the field's line at y 100")
            XCTAssertFalse(any["search.pill.all"].exists, "\(name): no pills before typing")
            assertNoJumpOrHint(app, "\(name), before typing")

            field.tap()
            field.typeText("carlton")
            let all = app.buttons["search.pill.all"]
            XCTAssertTrue(all.waitForExistence(timeout: 10), "\(name): no filter pills after typing")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1110-search-\(device)-\(name)")
            var right = -Double.infinity
            for (id, title) in [("all", "All"), ("teams", "Teams"), ("games", "Games"), ("recordings", "Recordings"),
                                ("channels", "Channels")] {
                let pill = app.buttons["search.pill.\(id)"]
                XCTAssertTrue(pill.exists, "\(name): no \(title) pill")
                XCTAssertTrue(pill.label.hasPrefix("\(title) · "), "\(name): the \(title) pill has no count: \(pill.label)")
                XCTAssertGreaterThan(pill.frame.minX, right, "\(name): the pills in order on one line")
                XCTAssertEqual(pill.frame.minY, all.frame.minY, accuracy: 1, "\(name): one line")
                XCTAssertLessThanOrEqual(pill.frame.maxX, app.windows.firstMatch.frame.maxX, "\(name): \(title) on screen")
                right = pill.frame.minX
            }
            XCTAssertTrue(all.isSelected, "\(name): All is chosen on arrival")
            XCTAssertTrue(waitUntil { !self.identifiers(app, "search.row.").isEmpty }, "\(name): no rows")
            assertNoJumpOrHint(app, "\(name), after typing")

            // The list ends above the keyboard (when the simulator shows one).
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.frame.height > 100 {
                XCTAssertLessThanOrEqual(any["search.list"].frame.maxY, keyboard.frame.minY + 1, "\(name): the list ends above the keyboard")
            }

            // Teams: only team rows.
            app.buttons["search.pill.teams"].tap()
            XCTAssertTrue(waitUntil { app.buttons["search.pill.teams"].isSelected }, "\(name): Teams was not chosen")
            let rows = identifiers(app, "search.row.")
            XCTAssertFalse(rows.isEmpty, "\(name): no rows under Teams")
            XCTAssertTrue(rows.allSatisfy { $0.hasPrefix("search.row.teams.") }, "\(name): Teams shows other kinds: \(rows)")
            // R8: one action per row; a team's is Follow / Following (Carlton, not followed, offers Follow).
            let actions = identifiers(app, "search.action.teams.")
            XCTAssertEqual(actions.count, rows.count, "\(name): a team row has no action: rows \(rows), actions \(actions)")
            let follow = app.buttons["Follow Carlton"]
            XCTAssertTrue(follow.waitForExistence(timeout: 5), "\(name): Carlton's row has no Follow")
            XCTAssertTrue(follow.isEnabled, "\(name): Carlton's Follow cannot be pressed")

            // Codex r2: a recording row's one control is its Watch (the title is not a second button).
            app.buttons["search.pill.recordings"].tap()
            XCTAssertTrue(waitUntil { app.buttons["search.pill.recordings"].isSelected }, "\(name): Recordings was not chosen")
            let recordings = identifiers(app, "search.row.recordings.")
            XCTAssertFalse(recordings.isEmpty, "\(name): no rows under Recordings")
            for id in recordings {
                let buttons = any[id].buttons.allElementsBoundByIndex.map(\.label)
                XCTAssertEqual(buttons.count, 1, "\(name): \(id) has \(buttons.count) controls: \(buttons)")
                XCTAssertTrue(buttons.first?.hasPrefix("Watch ") == true, "\(name): \(id)'s control is not Watch: \(buttons)")
            }
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
