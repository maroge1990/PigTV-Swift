import XCTest

// 1.8.0 (SPEC-1.8.0 C9, A2): on the iPad a game's channels and an event's details open as a centred pop-up card (at
// most 640 wide, the page dimmed behind it), not a sheet or a full-screen page, and a tap outside the card closes it.
// On the sport-pages fixture (times moved to the clock; PopUpSportFixture), from the 1.14.0 Sport home's Live now, no server. Run on the iPad Pro 13-inch (M5) and the iPad Air
// 11-inch (M4).
final class IPadSportCardsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testAGameOpensACentredCardThatClosesOnATapOutside() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
            app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
            // 1.14.0: the fixture has no game on two feeds, so this test used to skip; PopUpSportFixture puts the live
            // AFL game (followed, the most recent live start: the first card in Live now) on a second channel.
            app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try PopUpSportFixture.pages(copies: 1)
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["sport.home.liveNow"].waitForExistence(timeout: 15), "\(orientation.rawValue): Live now")
            let tile = app.buttons["sport.front.game.\(PopUpSportFixture.twoChannelGame)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5), "\(orientation.rawValue): the two-channel game in Live now")
            // A tap plays a game with one channel; 1.12.1 (item E): the hold menu's "Choose quality" opens the quality card.
            tile.press(forDuration: 1.0)
            let watch = app.buttons["menu.chooseQuality"]
            XCTAssertTrue(watch.waitForExistence(timeout: 3), "\(orientation.rawValue): the hold menu offers Choose quality")
            watch.tap()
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
