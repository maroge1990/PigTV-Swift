import XCTest

// #298 (batch L, 11 Nov 2026): Sport pages laid out at the Apple TV's fixed widths on screens that have less room. An
// 11-inch iPad in landscape: the Formula 1 page's session tiles needed about 1,330 pt of 1,146, so the page was wider
// than the screen and the banner's back button went off the left. The Apple TV: the tiles ran about 40 pt past the page's
// right edge. An iPad in portrait: the banner's buttons broke inside their words ("Watc/h"). An iPhone at the largest
// text size: the Sport header cut "Sport" to "S…". On PigTVTests/Fixtures/sport-pages-d43.json (times moved to the
// clock), no server. Screenshots go to the attachments (T3).
final class SportFitUITests: XCTestCase {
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

    private func launch(_ environment: [String: String] = [:], arguments: [String] = []) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launchArguments += arguments
        app.launch()
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(iOS)
    private var device: String { min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) > 800 ? "ipad-11" : "ipad-mini" }
    #endif

    /// The Formula 1 page: every session tile and the circuit end inside the page (the standings' right edge) and the
    /// banner's back button starts on screen. Apple TV, and an iPad in both orientations (in portrait the row scrolls
    /// sideways, so only the banner is checked there).
    @MainActor
    func testTheFormula1PageFitsTheScreen() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        let orientations: [(UIDeviceOrientation, String)] = [(.landscapeLeft, "landscape"), (.portrait, "portrait")]
        #else
        let orientations: [(Int, String)] = [(0, "tv")]
        #endif
        #if os(tvOS)
        let isTV = true
        #else
        let isTV = false
        #endif
        for (orientation, name) in orientations {
            #if os(iOS)
            XCUIDevice.shared.orientation = orientation
            #else
            _ = orientation
            #endif
            let app = try launch(["PIGTV_UI_TEST_OPEN_SPORT": "Motorsport", "PIGTV_UI_TEST_FRONT_F1": "1"])
            let any = app.descendants(matching: .any)
            #if os(tvOS)
            // Round 50: the Apple TV's F1 strip (sessions as chips).
            XCTAssertTrue(any["sport.strip.chip.race"].waitForExistence(timeout: 15), "\(name): the session chips")
            #else
            XCTAssertTrue(any["f1.session.race"].waitForExistence(timeout: 15), "\(name): the session tiles")
            #endif
            Thread.sleep(forTimeInterval: 1)
            #if os(iOS)
            attach(app, "298-f1-\(device)-\(name)")
            #else
            attach(app, "298-f1-tv")
            #endif
            let window = app.windows.firstMatch.frame
            // B2: the back control (iPad) and the sport's title in the window (no banner).
            let back = any["sport.page.back"]
            if back.exists {
                XCTAssertGreaterThanOrEqual(back.frame.minX, window.minX - 0.5, "\(name): the back button is off the left: \(back.frame)")
            }
            let title = any["sport.page.title"].frame
            XCTAssertGreaterThanOrEqual(title.minX, window.minX - 0.5, "\(name): the title starts off screen: \(title)")
            XCTAssertLessThanOrEqual(title.maxX, window.maxX + 0.5, "\(name): the title ends off screen: \(title)")
            // In portrait, and on an iPad mini in landscape (1,085 pt: less than five tiles at their narrowest and the
            // circuit), the row keeps its full tiles and scrolls sideways; elsewhere it fits the page.
            #if os(iOS)
            let fits = name != "portrait" && device != "ipad-mini"
            #else
            let fits = true
            #endif
            #if os(tvOS)
            // Round 50: the strip's chips and the side column end inside the safe width.
            for chip in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).allElementsBoundByIndex {
                XCTAssertLessThanOrEqual(chip.frame.maxX, window.maxX + 0.5, "\(chip.identifier) runs off screen")
            }
            XCTAssertLessThanOrEqual(any["f1.standings.constructors"].firstMatch.frame.maxY, window.maxY + 0.5, "the side column fits")
            #endif
            if fits && !isTV {
                let edge = any["f1.standings.constructors"].firstMatch.frame.maxX
                let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'f1.session.'")).allElementsBoundByIndex
                XCTAssertGreaterThanOrEqual(tiles.count, 5)
                for tile in tiles + [any["f1.circuit"].firstMatch] {
                    print(String(format: "WIDTH298 %@ %@ x %.1f…%.1f edge %.1f", name, tile.identifier, tile.frame.minX, tile.frame.maxX, edge))
                    XCTAssertLessThanOrEqual(tile.frame.maxX, edge + 1, "\(name): \(tile.identifier) runs past the page's edge \(edge)")
                }
            }
            app.terminate()
        }
    }

    #if os(iOS)
    /// An iPad's Sport front page in both orientations: the banner's buttons sit on one line (none taller than the others,
    /// as a button whose words wrap is), inside the banner.
    @MainActor
    func testTheBannersButtonsKeepTheirWordsWhole() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for (orientation, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            let app = try launch()
            let any = app.descendants(matching: .any)
            let banner = any["sport.front.banners"]
            XCTAssertTrue(banner.waitForExistence(timeout: 15), "\(name): the banner")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "298-banner-\(device)-\(name)")
            let buttons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.banner.button.'")).allElementsBoundByIndex
            XCTAssertGreaterThanOrEqual(buttons.count, 1, "\(name): the banner's buttons")
            let heights = buttons.map(\.frame.height)
            print("WIDTH298 banner \(name) " + buttons.map { "\($0.identifier) \($0.frame)" }.joined(separator: ", "))
            // A wrapped label adds a line (about 20 pt); a shrunk one is a point or two shorter.
            XCTAssertLessThanOrEqual((heights.max() ?? 0) - (heights.min() ?? 0), 4, "\(name): a button is taller (its words wrapped): \(heights)")
            for button in buttons {
                XCTAssertLessThanOrEqual(button.frame.height, 60, "\(name): \(button.identifier) is two lines tall")
                XCTAssertLessThanOrEqual(button.frame.maxX, banner.frame.maxX, "\(name): \(button.identifier) runs past the banner")
            }
            app.terminate()
        }
    }

    /// An iPhone at the largest text size: the Sport header's title, date and scores chip and the sports' titles stay
    /// whole and on screen (before, "S… We… Sc…").
    @MainActor
    func testTheIPhoneSportHeaderAtTheLargestTextSize() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = try launch(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let any = app.descendants(matching: .any)
        let title = app.staticTexts.matching(identifier: "page.header.title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the header")
        XCTAssertTrue(any["sport.front.carousel"].waitForExistence(timeout: 15), "the page")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "298-iphone-ax5-header")
        let window = app.windows.firstMatch.frame
        let chip = any["sport.front.scores"]
        print("WIDTH298 header title \(title.frame) chip \(chip.frame) window \(window)")
        XCTAssertLessThanOrEqual(chip.frame.maxX, window.maxX + 0.5, "the scores chip ends on screen")
        if chip.frame.minY < title.frame.maxY && chip.frame.maxY > title.frame.minY {
            XCTAssertGreaterThanOrEqual(chip.frame.minX, title.frame.maxX, "the chip overlaps the title")
        }
        // The sports' titles further down.
        let page = app.scrollViews.containing(.any, identifier: "sport.front").firstMatch
        for step in 0..<3 {
            page.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            attach(app, "298-iphone-ax5-sections-\(step)")
        }
        for header in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.rail.header.'")).allElementsBoundByIndex
        where header.isHittable {
            print("WIDTH298 section \(header.identifier) \(header.frame)")
            XCTAssertLessThanOrEqual(header.frame.maxX, window.maxX + 0.5, "\(header.identifier) ends on screen")
        }
    }
    #endif
}
