import XCTest

// 1.8.0 (iPad parity, SPEC-1.8.0 E; T3): the iPad Sport home and sport pages are one screen in both orientations (no
// scroll view, nothing past the foot) and the pig on the tab line (1.14.0: the home is the three sections of
// SPEC-sport-home.md; its All live games card is IPadSportHomeUITests'). On the
// sport-pages fixture (times moved to the clock), no server. Screenshots go to the attachments, named by device and orientation. Run on the iPad Pro
// 13-inch (M5) and the iPad Air 11-inch (M4).
final class IPadParityUITests: XCTestCase {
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

    private func launch(_ environment: [String: String] = [:]) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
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

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }
    private let orientations: [(UIDeviceOrientation, String)] = [(.landscapeLeft, "landscape"), (.portrait, "portrait")]
    #endif

    /// B, A1, A3: the Sport home fits the screen in both orientations, with the pig on the tab line.
    @MainActor
    func testSportHomeIsOneScreen() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = try launch()
            let any = app.descendants(matching: .any)
            let page = any["sport.front"]
            XCTAssertTrue(page.waitForExistence(timeout: 15), "\(name): the Sport home")
            // 1.14.0 (SPEC-sport-home.md, Mock 4): the three sections, Catch up, Live now and Coming up, in place of
            // the banners, the game grid, "All N games" and the sport buttons.
            // 1.19.0 (#426, the sparse home): nothing to catch up on in this fixture, so no Catch up section.
            for column in ["liveNow", "comingUp"] {
                XCTAssertTrue(any["sport.home.\(column)"].waitForExistence(timeout: 10), "\(name): the \(column) section")
            }
            XCTAssertFalse(any["sport.home.catchUp"].exists, "\(name): #426, no Catch up section")
            XCTAssertFalse(any["sport.front.banners"].exists, "\(name): no banners")
            XCTAssertFalse(any["sport.front.row"].exists, "\(name): no game grid")
            XCTAssertFalse(any["sport.front.allGames"].exists, "\(name): no All games link")
            XCTAssertFalse(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.chip.'")).firstMatch.exists,
                           "\(name): no sport buttons")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "sport-home-ipad-one-screen-\(device)-\(name)")
            let window = app.windows.firstMatch.frame
            // A1: the page itself does not scroll.
            XCTAssertEqual(page.scrollViews.count, 0, "\(name): A1, nothing on the page scrolls")
            let cards = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.' OR identifier BEGINSWITH 'sport.home.recording.'"))
                .allElementsBoundByIndex
            for card in cards {
                XCTAssertLessThanOrEqual(card.frame.maxY, window.maxY, "\(name): \(card.identifier) on screen")
                XCTAssertLessThanOrEqual(card.frame.maxX, window.maxX, "\(name): \(card.identifier) inside the window")
            }
            let pig = any["sport.pad.pig"]
            XCTAssertTrue(pig.exists, "\(name): A3, the pig on the tab line")
            // The mark's frame is wider than its ink (BrandLayout.markInkFraction): the 44 pt pig centred on the bar (y 31-75), centre 53.
            XCTAssertEqual(pig.frame.midY, 53, accuracy: 2, "\(name): R1, the 44 pt pig centred at y 53 (its centre \(pig.frame.midY))")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// SPEC-1.8.0 addendum: a Plus or Pro Max iPhone is regular width in landscape, and still keeps the phone layout
    /// (the iPad layouts are gated on the idiom, never on the size class). Run on an iPhone Pro Max.
    @MainActor
    func testARegularWidthPhoneKeepsThePhoneLayout() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the Sport home")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "iphone-landscape-sport-home")
        XCTAssertFalse(any["sport.pad.pig"].exists, "no iPad pig on the tab line")
        XCTAssertFalse(any["sport.front.allGames"].exists, "no iPad \"All N games\" link")
        #else
        throw XCTSkip("iPhone only")
        #endif
    }
}
