import XCTest

#if os(iOS)
// 1.15.0 (SPEC-sport-home.md › Upcoming (Mock 6), Q3 A): on the iPad, Coming up's heading opens Upcoming as a centred
// card (header, filters, rows), a tap outside closes it; Search's game rows have no Watch or Record button. On the
// sport-pages fixture (times moved to the clock), no server. Screenshots (sport-upcoming-ipad-*) go to the attachments
// (T3, landscape and portrait: compare with mock6/M6Upcoming-popup-iPad13.png).
final class IPadSportUpcomingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    /// #452: a followed race a day away with one channel: a single row whose press opens Record.
    private static let nascar = "espn:racing/nascar-premier:202611010020"

    private func launch(probe: Bool = false, switchesAppearance: Bool = false) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if probe { app.launchEnvironment["PIGTV_UI_TEST_POPUP_PROBE"] = "1" }
        if switchesAppearance { app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE_SWITCH"] = "1" }
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let image = app.screenshot()
        let shot = XCTAttachment(screenshot: image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        // With TEST_RUNNER_PIGTV_SCREENSHOT_DIR, also to that folder (mac-gate --shots: the T3 comparison with the mocks).
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor
    func testComingUpOpensUpcomingAndATapOutsideClosesIt() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let app = try launch()
            let any = app.descendants(matching: .any)
            // #432 (B2): the "All coming up" bar under the lane opens Upcoming.
            let button = any["sport.home.button.comingUp"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), "the All coming up button")
            button.tap()
            // In the PadCard the card is found by its header (the pad.card container stands for its contents).
            let card = any["sport.upcoming.range"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5), "Upcoming opened, with its range and zone")
            XCTAssertTrue(any["sport.upcoming.scope.following"].exists && any["sport.upcoming.filter.team"].exists,
                          "the scope and the filters")
            let rows = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.upcoming.row.'"))
            XCTAssertTrue(rows.count > 0 || any["sport.upcoming.empty"].exists, "rows, or the words for none")
            sleep(1)
            attach(app, "sport-upcoming-ipad-\(orientation == .portrait ? "portrait" : "landscape")")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            XCTAssertTrue(card.waitForNonExistence(timeout: 5), "a tap outside closes Upcoming")
            app.terminate()
        }
    }

    /// The pop-up host's probe ("debug.popUp", PIGTV_UI_TEST_POPUP_PROBE=1): "none", or "stage=open ... stack=2".
    private func probe(_ app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["debug.popUp"]
        return element.waitForExistence(timeout: 2) ? element.label : "missing"
    }

    /// #452 (1.20.1): Record from a Coming up row opens over Upcoming, which stays up under it (the host holds both:
    /// `stack=2`); a tap outside closes Record only, and Upcoming is there again unchanged, on the same row. Fails on
    /// 1.20.0: the host's one slot closed Upcoming first, so it was gone once Record had closed.
    @MainActor
    func testRecordFromARowOpensOverUpcomingAndClosingItLeavesUpcomingOpen() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch(probe: true)
        let any = app.descendants(matching: .any)
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "the All coming up button")
        button.tap()
        let row = any["sport.upcoming.row.\(Self.nascar)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the NASCAR race's row in Following")
        sleep(1)
        let frame = row.frame
        row.tap()
        XCTAssertTrue(any["record.page"].waitForExistence(timeout: 5), "the row's press opened Record")
        XCTAssertTrue(waitUntil(5) { self.probe(app).contains("stage=open") && self.probe(app).contains("stack=2") },
                      "Record is up over Upcoming, which stays: \(probe(app))")
        attach(app, "452-record-over-upcoming-ipad")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        XCTAssertTrue(any["record.page"].waitForNonExistence(timeout: 5), "a tap outside closes Record")
        XCTAssertTrue(waitUntil(5) { self.probe(app).contains("stack=1") }, "Upcoming alone again: \(probe(app))")
        // #402 (1.20.1): the real tab bar stays hidden while Upcoming is still up under the pop-up's backdrop.
        XCTAssertTrue(probe(app).contains("tabs=hidden"), "the tab bar stays hidden under Upcoming: \(probe(app))")
        XCTAssertTrue(any["sport.upcoming.range"].waitForExistence(timeout: 3), "Upcoming is still open")
        XCTAssertTrue(row.waitForExistence(timeout: 3), "on the same row")
        XCTAssertEqual(row.frame, frame, "where it was: Upcoming did not open again from its top")
        attach(app, "452-upcoming-after-record-ipad")
    }

    /// #453 (1.20.1): Dark to Light with the Sport home and Upcoming up (switched as the app's Appearance setting does,
    /// `UITestAppearance`): Upcoming is drawn light at once, not when the page next refreshes (the host's probe reports
    /// the card's appearance). Screenshots before and after for the eye check (two-sided team cards stay dark by design,
    /// #421). Fails on 1.20.0 if the stored copy of the site's environment is what kept it dark (the simulator repro is
    /// the lead's).
    @MainActor
    func testUpcomingTurnsLightAtOnceWhenTheAppearanceChanges() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch(probe: true, switchesAppearance: true)
        let any = app.descendants(matching: .any)
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "the All coming up button")
        button.tap()
        XCTAssertTrue(any["sport.upcoming.range"].waitForExistence(timeout: 5), "Upcoming opened")
        XCTAssertTrue(waitUntil(5) { self.probe(app).contains("scheme=dark") }, "drawn dark first: \(probe(app))")
        sleep(1)
        attach(app, "453-upcoming-dark-ipad")
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("au.markrogers.PigTV.uiTest.appearance" as CFString), nil, nil, true)
        XCTAssertTrue(waitUntil(3) { self.probe(app).contains("scheme=light") },
                      "Upcoming drawn light at once, with no refresh: \(probe(app))")
        XCTAssertTrue(any["sport.upcoming.range"].exists, "still up")
        sleep(1)
        attach(app, "453-upcoming-light-ipad")
    }

    @MainActor
    func testSearchGameRowsHaveNoActionButton() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-search"
        app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let field = app.descendants(matching: .any)["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15), "the search field")
        field.tap()
        field.typeText("carlton")
        let games = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search.row.games.'"))
        XCTAssertTrue(waitUntil(10) { games.count > 0 }, "a game row")
        let id = games.firstMatch.identifier.replacingOccurrences(of: "search.row.", with: "")
        XCTAssertFalse(app.buttons["search.action.\(id)"].exists, "no Watch or Record button on a game row")
        attach(app, "search-game-row-ipad")
    }
}
#endif
