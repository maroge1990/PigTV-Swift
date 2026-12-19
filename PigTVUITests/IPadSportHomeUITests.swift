import XCTest

#if os(iOS)
// 1.14.0 (SPEC-sport-home.md, Mock 4, Mock 5 B): the iPad Sport home. In portrait its three sections, Catch up, Live now
// and Coming up, are stacked (each section's cards in a row); in landscape they are three columns side by side. The Live
// now heading opens All live games as a centred card (PadCard) that a tap outside closes. On the sport-pages fixture
// (times moved to the clock) with a sport recording for Catch up (PIGTV_UI_TEST_RECORDINGS_JSON), no server. Run on the
// iPad Pro 13-inch (M5) and the iPad Air 11-inch (M4). Screenshots (sport-home-ipad-*) go to the attachments (T3).
final class IPadSportHomeUITests: XCTestCase {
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

    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }

    private func launch() throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let now = Date().timeIntervalSince1970 * 1000
        let delta = now - (json["now"] as? Double ?? 0)
        // One part-watched recording, so Catch up has a card (its game is not in the answer: the recording's own title).
        let recordings: [[String: Any]] = [
            ["id": 902, "title": "Cricket: Australia v England", "status": "completed", "started_at": now - 26 * 3_600_000,
             "duration_sec": 7200, "position_sec": 1800, "watched": false, "gameId": "gone:1"],
        ]
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try JSONSerialization.data(withJSONObject: recordings)
            .base64EncodedString()
        app.launch()
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The three sections, waited for (a frame read before they settle can be the rotation's).
    private func sections(_ app: XCUIApplication, _ name: String) -> [XCUIElement] {
        let any = app.descendants(matching: .any)
        let found = ["catchUp", "liveNow", "comingUp"].map { any["sport.home.\($0)"] }
        for section in found {
            XCTAssertTrue(section.waitForExistence(timeout: 15), "\(name): the \(section.identifier) section")
        }
        Thread.sleep(forTimeInterval: 1)
        return found
    }

    /// Portrait stacks the sections top to bottom; landscape puts them side by side, tops level.
    @MainActor
    func testPortraitStacksTheSectionsAndLandscapePutsThemSideBySide() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }

        XCUIDevice.shared.orientation = .portrait
        var app = try launch()
        var found = sections(app, "portrait")
        attach(app, "sport-home-ipad-\(device)-portrait")
        for (upper, lower) in zip(found, found.dropFirst()) {
            XCTAssertLessThanOrEqual(upper.frame.maxY, lower.frame.minY + 1,
                                     "portrait: \(upper.identifier) \(upper.frame) above \(lower.identifier) \(lower.frame)")
        }
        let window = app.windows.firstMatch.frame
        for section in found {
            XCTAssertLessThanOrEqual(section.frame.maxY, window.maxY, "portrait: \(section.identifier) on one screen: \(section.frame)")
        }
        app.terminate()

        XCUIDevice.shared.orientation = .landscapeLeft
        app = try launch()
        found = sections(app, "landscape")
        attach(app, "sport-home-ipad-\(device)-landscape")
        for (left, right) in zip(found, found.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX + 1,
                                     "landscape: \(left.identifier) \(left.frame) left of \(right.identifier) \(right.frame)")
            XCTAssertEqual(left.frame.minY, right.frame.minY, accuracy: 2, "landscape: the columns' tops are level")
        }
        let wide = app.windows.firstMatch.frame
        for section in found {
            XCTAssertLessThanOrEqual(section.frame.maxY, wide.maxY, "landscape: \(section.identifier) on one screen: \(section.frame)")
        }
    }

    /// Mock 5 B, #432 B2: a tap on Live now's "All live games" bar opens All live games as a centred card; a tap outside
    /// closes it.
    @MainActor
    func testTheLiveNowHeadingOpensACardThatClosesOnATapOutside() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            XCUIDevice.shared.orientation = orientation
            let app = try launch()
            _ = sections(app, name)
            let any = app.descendants(matching: .any)
            let heading = any["sport.home.heading.liveNow"].firstMatch
            XCTAssertTrue(heading.exists, "\(name): the Live now heading")
            XCTAssertTrue(heading.label.hasPrefix("Live now, "), "\(name): the heading's count: \(heading.label)")
            // #432 (B2): the "All live games" bar under the lane opens the list (the heading is title and count only).
            let button = any["sport.home.button.liveNow"].firstMatch
            XCTAssertTrue(button.exists, "\(name): the All live games button")
            button.tap()
            // PadCard ("pad.card").
            let card = any.matching(NSPredicate(format: "identifier == 'pad.card'")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5), "\(name): All live games opened as a card")
            XCTAssertTrue(any["sport.list.heading"].waitForExistence(timeout: 5), "\(name): the list's heading")
            XCTAssertTrue(any["sport.list.heading"].firstMatch.label.contains("Live now"), "\(name): \(any["sport.list.heading"].firstMatch.label)")
            XCTAssertTrue(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.home.list.game.'")).firstMatch.exists,
                          "\(name): the list's game tiles")
            let window = app.windows.firstMatch.frame
            XCTAssertEqual(card.frame.midX, window.midX, accuracy: 2, "\(name): A2, centred across")
            attach(app, "sport-home-ipad-live-list-\(device)-\(name)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            XCTAssertTrue(card.waitForNonExistence(timeout: 5), "\(name): a tap outside closes the card")
            XCTAssertTrue(any["sport.home.liveNow"].exists, "\(name): back on the Sport home")
            app.terminate()
        }
    }
}
#endif
