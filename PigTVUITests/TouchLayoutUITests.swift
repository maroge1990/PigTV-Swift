import XCTest

#if os(iOS)
// 18 Oct (app test team), iPhone and iPad. Run on an iOS simulator (the tvOS tiers skip it): offline fixtures, no server.
final class TouchLayoutUITests: XCTestCase {
    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    /// D-65 (#266): on an iPhone, touch and hold opens a channel row in place (its quality chips and Record…) on the
    /// live picker as on the later one. Bug: on the live picker the hold did nothing (the row stayed closed).
    @MainActor
    func testPhoneTouchAndHoldOpensTheChannelRowLiveAndLater() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        for screen in ["sport-picker-qualities", "sport-picker-qualities-later"] {
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
            app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark" // the bug showed in dark appearance
            app.launch()
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.channel.'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(screen): no channel row")
            sleep(4) // as a person would: the page has settled (the live bug showed only then)
            let id = row.identifier
            row.press(forDuration: 0.8)
            XCTAssertTrue(app.descendants(matching: .any)["\(id).chips"].waitForExistence(timeout: 3), "\(screen): the hold did not open the row")
            XCTAssertTrue(app.buttons["\(id).record"].exists, "\(screen): no Record… in the opened row")
            app.terminate()
        }
    }

    /// Bug: the touch player's TV Guide pill did nothing Close doesn't (it closed the player onto the Guide tab).
    @MainActor
    func testTouchPlayerHasNoTVGuideButton() throws {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "player"
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = Self.media
        app.launch()
        XCTAssertTrue(app.buttons["player.channels"].waitForExistence(timeout: 20), "player controls not shown")
        XCTAssertFalse(app.buttons["player.guide"].exists, "the player still has a TV Guide button")
    }

    /// Apple 118, remade for the iPhone's new design: Record comes up from the bottom, its one action full width under the
    /// rows; set to record, Save comes only once Extra time has changed, and a tap outside leaves the recording as it was.
    @MainActor
    func testPhoneRecordSheetStacksItsActionsAndSaysItsExtraTime() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        for (screen, action, words) in [("record-change", "record.cancelRecording", "2 min early, 15 min late"),
                                        ("record", "record.schedule", "Usual")] {
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
            app.launch()
            let button = app.buttons[action], extra = app.buttons["record.row.extra"], save = app.buttons["record.schedule"]
            XCTAssertTrue(button.waitForExistence(timeout: 15), "\(screen): no record page")
            let width = app.windows.firstMatch.frame.width
            XCTAssertGreaterThan(button.frame.width, width * 0.7, "\(screen): the action is \(button.frame.width) wide of \(width)")
            XCTAssertTrue(extra.exists, "\(screen): no Extra time row")
            XCTAssertLessThanOrEqual(extra.frame.maxX, width + 1, "\(screen): Extra time runs off the sheet: \(extra.frame)")
            XCTAssertGreaterThan(button.frame.minY, extra.frame.maxY - 1, "\(screen): the action is under the rows")
            XCTAssertTrue(extra.label.hasSuffix(words), extra.label)
            XCTAssertFalse(app.buttons["record.close"].exists, "\(screen): a tap outside closes it")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "iphone-\(screen)"
            shot.lifetime = .keepAlways
            add(shot)
            if screen == "record-change" {
                XCTAssertFalse(save.exists, "nothing to save yet")
                for (step, saves) in [("record.after.more", true), ("record.after.less", false), ("record.after.more", true)] {
                    extra.tap()
                    XCTAssertTrue(app.buttons[step].waitForExistence(timeout: 5), "no Extra time page")
                    app.buttons[step].tap()
                    app.buttons["record.back"].tap()
                    XCTAssertTrue(extra.waitForExistence(timeout: 5), "back to the rows")
                    XCTAssertEqual(save.waitForExistence(timeout: 2), saves, "Save after \(step)")
                }
                // The page above the sheet, clear of the status bar: iOS keeps a tap there for itself.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
                XCTAssertTrue(button.waitForNonExistence(timeout: 5), "a tap outside closes it")
                XCTAssertFalse(app.descendants(matching: .any)["undo.toast"].exists, "and changes nothing")
            }
            app.terminate()
        }
    }

    /// Audit B2 (Mark, 21 Dec): Stop on a recording in progress asks first, on the iPhone and iPad: Keep recording leaves
    /// it as it was (before, one press stopped it and closed the page).
    @MainActor
    func testStoppingARecordingInProgressAsksFirst() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "record-change"
        app.launchEnvironment["PIGTV_UI_TEST_RECORD_FLIP"] = "recording"
        app.launch()
        let stop = app.buttons["record.cancelRecording"]
        XCTAssertTrue(stop.waitForExistence(timeout: 15), "no record page")
        let recording = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'Stop recording'"), object: stop)
        XCTAssertEqual(XCTWaiter.wait(for: [recording], timeout: 15), .completed, stop.label)
        stop.tap()
        XCTAssertTrue(app.staticTexts["What it has recorded so far is kept."].waitForExistence(timeout: 5), "Stop did not ask first")
        XCTAssertFalse(app.descendants(matching: .any)["undo.toast"].exists, "nothing has stopped yet")
        let keep = app.buttons["Keep recording"]
        // A dialog drawn as a popover (iPad) has no cancel button: a tap outside it is Keep recording.
        if keep.exists { keep.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap() }
        XCTAssertTrue(app.staticTexts["What it has recorded so far is kept."].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["undo.toast"].exists, "it was kept")
    }

    /// #255: sideways on an iPhone a programme's sheet stays on the screen, down to its last action. A hold on the grid opens it.
    @MainActor
    func testPhoneLandscapeGuideSheetReachesItsLastAction() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.collectionViews["guide.grid"].cells.firstMatch.waitForExistence(timeout: 15), "no guide")
        sleep(1)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).press(forDuration: 1.2)
        let sheet = app.descendants(matching: .any)["guide.card.programme"].firstMatch, record = app.buttons["card.record"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5) && record.exists, "no programme sheet")
        let screen = app.windows.firstMatch.frame
        for _ in 0..<3 where !(record.isHittable && record.frame.maxY <= screen.maxY) { sheet.swipeUp(); sleep(1) }
        XCTAssertTrue(record.isHittable, "Record can't be reached: \(record.frame)")
        XCTAssertLessThanOrEqual(record.frame.maxY, screen.maxY, "Record runs off the screen: \(record.frame)")
        attach(app, "iphone-landscape-sheet")
    }

    /// The iPhone's Settings › Sport (iPhone design spec, section 8): a followed tile held and dragged changes places with
    /// its neighbour, a swipe that starts on a tile scrolls, and a swipe from the left edge goes back to the menu.
    @MainActor
    func testPhoneSportTilesMoveByHoldingAndTheEdgeSwipeGoesBack() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_SPORT_STATE"] = "many" // the usual four sports fit the screen: nothing to scroll
        app.launch()
        let menu = app.descendants(matching: .any)["settings.menu.sport"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "the menu")
        sleep(4) // the offline fixture signs in and applies its follows after the page appears
        menu.tap()
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"].firstMatch
        let cricket = app.descendants(matching: .any)["settings.sport.tile.Cricket"].firstMatch
        XCTAssertTrue(football.waitForExistence(timeout: 10) && cricket.exists, "two followed sports")
        XCTAssertLessThan(football.frame.midX, cricket.frame.midX, "Football first")
        football.press(forDuration: 1, thenDragTo: cricket, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(waitUntil(5) { cricket.frame.midX < football.frame.midX }, "not moved: \(football.frame) \(cricket.frame)")
        attach(app, "iphone-sport-drag")

        let top = football.frame.minY
        football.swipeUp()
        XCTAssertTrue(waitUntil(5) { !football.exists || football.frame.minY < top - 40 }, "a swipe from a tile did not scroll")

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(waitUntil(5) { menu.exists && menu.isHittable && !football.exists }, "the edge swipe did not go back")
        // #678: nothing to go back to from the menu. A swipe across its rows, from the edge or from a row, presses none.
        let across = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 0, dy: menu.frame.midY))
        for (from, to) in [(0.0, 0.9), (0.3, 0.8), (0.8, 0.3)] {
            across.withOffset(CGVector(dx: app.frame.width * from, dy: 0))
                .press(forDuration: 0.05, thenDragTo: across.withOffset(CGVector(dx: app.frame.width * to, dy: 0)))
            let title = app.descendants(matching: .any)["settings.page.title"].firstMatch
            XCTAssertFalse(title.waitForExistence(timeout: 1.5), "a swipe from \(from) to \(to) opened \(title.exists ? title.label : "-")")
        }
        menu.tap()
        XCTAssertTrue(football.waitForExistence(timeout: 5), "the menu stopped answering")
    }

    /// #402 (Mark, 25 Dec 2026), iPhone and iPad: behind a pop-up the page is blurred up under the status bar too. Before, the
    /// strip there was one flat colour, with a hard edge where the page began.
    @MainActor
    func testThePageRunsUpUnderTheStatusBarBehindAPopUp() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark" // the page's glow is strongest beside the canvas
        app.launch()
        let card = app.buttons["recorded.card.l:r:24"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "a library card")
        for _ in 0..<5 where !card.isHittable { app.swipeUp(velocity: .slow) }
        card.press(forDuration: 1)
        XCTAssertTrue(app.descendants(matching: .any)["recorded.hold"].waitForExistence(timeout: 5), "the hold menu")
        sleep(1) // the blur has come
        attach(app, "402-strip")
        let picture = XCUIScreen.main.screenshot().image
        // The page's left edge, where no card or word reaches: in the status bar's strip, and below it.
        let strip = try colour(picture, CGPoint(x: 4, y: 28)), page = try colour(picture, CGPoint(x: 4, y: 66))
        for part in 0..<3 { XCTAssertEqual(strip[part], page[part], accuracy: 8, "the strip \(strip), the page \(page)") }
    }

    /// The colour drawn at a point: red, green, blue, 0 to 255.
    private func colour(_ picture: UIImage, _ point: CGPoint) throws -> [Double] {
        let whole = try XCTUnwrap(picture.cgImage)
        let dot = try XCTUnwrap(whole.cropping(to: CGRect(x: point.x * picture.scale, y: point.y * picture.scale, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { place in
            let context = CGContext(data: place.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            try XCTUnwrap(context).draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes.prefix(3).map(Double.init)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
#endif
