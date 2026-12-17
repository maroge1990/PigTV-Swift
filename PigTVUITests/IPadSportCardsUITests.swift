import XCTest

// 1.8.0 (SPEC-1.8.0 C9, A2): on the iPad a game's channels and an event's details open as a centred pop-up card (at
// most 640 wide, the page dimmed behind it), not a sheet or a full-screen page, and a tap outside the card closes it.
// On the sport-pages fixture (times moved to the clock), no server. Run on the iPad Pro 13-inch (M5) and the iPad Air
// 11-inch (M4).
final class IPadSportCardsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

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

    @MainActor
    func testAGameOpensACentredCardThatClosesOnATapOutside() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let fixture = try UIFixture.url("sport-pages-d43.json")
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
            app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
            app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
                .base64EncodedString()
            app.launch()
            let any = app.descendants(matching: .any)
            let tiles = any.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sport.front.game."))
            XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 15), "\(orientation.rawValue): a game")
            // A tap plays a game with one channel; 1.12.1 (item E): the hold menu's "Choose quality" opens the quality card.
            var opened = false
            for tile in tiles.allElementsBoundByIndex.prefix(8) {
                tile.press(forDuration: 1.0)
                let watch = app.buttons["menu.chooseQuality"]
                if watch.waitForExistence(timeout: 2) { watch.tap(); opened = true; break }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.6)).tap()
            }
            guard opened else { throw XCTSkip("no game in the fixture is on two feeds now") }
            let card = any["pad.card"]
            XCTAssertTrue(card.waitForExistence(timeout: 8), "\(orientation.rawValue): A2, the channels open in a centred card")
            let window = app.windows.firstMatch.frame
            XCTAssertLessThanOrEqual(card.frame.width, 641, "C9: at most 640 wide (\(card.frame.width))")
            XCTAssertEqual(card.frame.midX, window.midX, accuracy: 2, "A2: centred across")
            // Codex round 2: each channel button is an A6 touch target.
            let channels = any.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sport.quality.")).allElementsBoundByIndex
                .filter { $0.elementType == .button }
            XCTAssertFalse(channels.isEmpty, "the quality rows")
            for button in channels {
                XCTAssertGreaterThanOrEqual(button.frame.height, 44 - 0.5, "\(button.identifier): A6, 44 pt high")
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "c9-card-\(orientation == .portrait ? "portrait" : "landscape")"
            shot.lifetime = .keepAlways
            add(shot)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil(5) { !card.exists }, "A2: a tap outside closes the card")
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
