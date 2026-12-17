import XCTest

// 1.8.0 (iPad parity, SPEC-1.8.0 E; T3): the iPad Sport home and sport pages are one screen in both orientations (no
// scroll view, nothing past the foot), "All N games ›" only when games are hidden, and the pig on the tab line. On the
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

    /// `busy`: 1.11.1 (Codex round 2), the fixture with more games than any grid holds and a game on two channels
    /// (`PopUpSportFixture`), so the All games tests never skip.
    private func launch(_ environment: [String: String] = [:], busy: Bool = false) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        let large = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = busy
            ? try PopUpSportFixture.pages(copies: PopUpSportFixture.landscapeCardCopies(large: large))
            : try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta)).base64EncodedString()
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
            XCTAssertTrue(any["sport.front.row"].waitForExistence(timeout: 10), "\(name): the game grid")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "180-sport-home-\(device)-\(name)")
            let window = app.windows.firstMatch.frame
            // A1: the page itself does not scroll; the banner's horizontal pager (item 2) is the only scroll view.
            let pager = any["sport.front.banners"].frame
            let scrolling = page.scrollViews.allElementsBoundByIndex.filter { !pager.contains($0.frame) || pager.isEmpty }
            XCTAssertEqual(scrolling.count, 0, "\(name): A1, nothing on the page scrolls vertically")
            let chips = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.chip.'")).allElementsBoundByIndex
            XCTAssertFalse(chips.isEmpty, "\(name): the sport buttons")
            for chip in chips {
                XCTAssertLessThanOrEqual(chip.frame.maxY, window.maxY - 19, "\(name): B6, \(chip.identifier) at the foot, on screen")
                XCTAssertEqual(chip.frame.height, 48, accuracy: 1, "\(name): B6, 48 pt")
            }
            let tiles = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).allElementsBoundByIndex
            for tile in tiles {
                XCTAssertLessThanOrEqual(tile.frame.maxY, window.maxY, "\(name): \(tile.identifier) on screen")
            }
            let link = any["sport.front.allGames"]
            if link.exists {
                // B4: the link says how many games there are, more than the grid shows.
                let words = link.label.components(separatedBy: " ")
                let total = words.count > 1 ? Int(words[1]) ?? 0 : 0
                XCTAssertGreaterThan(total, tiles.count, "\(name): the link only when some games are hidden")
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

    /// A2, B4: "All N games ›" opens every game as a centred card; a tap outside closes it.
    @MainActor
    func testAllGamesOpensACardThatClosesOnATapOutside() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch(busy: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.row"].waitForExistence(timeout: 15))
        let link = any["sport.front.allGames"]
        XCTAssertTrue(link.exists, "more games than the grid holds: the link")
        link.tap()
        let card = any["sport.front.allGames.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the full list's card")
        attach(app, "180-all-games-\(device)")
        XCTAssertTrue(any["pad.card"].exists, "A2: the list is a card (PadCard)")
        XCTAssertTrue(any["pad.card"].descendants(matching: .any)["sport.front.allGames.card"].exists, "the card holds the list")
        XCTAssertEqual(any["pad.card"].scrollViews.count, 0, "A2: the card splits into columns, never scrolls")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "A2: a tap outside closes the card")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Codex round 1 (high): every tile in the All games card is on screen (24 games clipped on the 11-inch), and a hold
    /// menu's "Watch another channel" closes the list before the channel card opens (cards never stack, A2).
    @MainActor
    func testAllGamesCardShowsEveryTileAndItsMenuReplacesTheCard() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch(busy: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.row"].waitForExistence(timeout: 15))
        let link = any["sport.front.allGames"]
        XCTAssertTrue(link.exists, "more games than the grid holds: the link")
        link.tap()
        let card = any["sport.front.allGames.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the full list's card")
        let window = app.windows.firstMatch.frame
        // PadCard is the container ("pad.card"); the list's own identifier lands on its first child (its title).
        let container = any["pad.card"]
        let tiles = container.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'"))
            .allElementsBoundByIndex
        XCTAssertFalse(tiles.isEmpty)
        for tile in tiles {
            XCTAssertLessThanOrEqual(tile.frame.maxY, window.maxY - 100 + 1, "\(tile.identifier): inside the card, on screen")
            XCTAssertGreaterThanOrEqual(tile.frame.height, 72 - 1, "\(tile.identifier): at least 72 pt")
        }
        // The game on two channels: its hold menu offers Choose quality (1.12.1, item E).
        let tile = container.descendants(matching: .any)["sport.front.game.\(PopUpSportFixture.twoChannelGame)"]
        XCTAssertTrue(tile.exists, "the two-channel game is in the list")
        tile.press(forDuration: 1.0)
        let watch = app.buttons["menu.chooseQuality"]
        XCTAssertTrue(watch.waitForExistence(timeout: 3), "Choose quality")
        watch.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "the list closes first")
        XCTAssertTrue(any["pad.card"].waitForExistence(timeout: 5), "then the quality card opens, alone")
        attach(app, "180-all-games-menu-\(device)")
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
