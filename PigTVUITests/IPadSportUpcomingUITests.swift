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

    private func launch() throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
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
            // #432 (B2): the "View coming up" bar under the lane opens Upcoming.
            let button = any["sport.home.button.comingUp"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), "the View coming up button")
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
