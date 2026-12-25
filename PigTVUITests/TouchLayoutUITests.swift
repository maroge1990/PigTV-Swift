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
        // Nothing to go back to from the menu: the swipe leaves it working.
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        menu.tap()
        XCTAssertTrue(football.waitForExistence(timeout: 5), "the menu stopped answering")
    }

    @MainActor
    func testDiagTiles() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launch()
        let any = app.descendants(matching: .any)
        let menu = any["settings.menu.sport"].firstMatch
        _ = menu.waitForExistence(timeout: 15); sleep(4)
        var log: [String] = []
        func tiles(_ at: String) {
            let list = any.matching(NSPredicate(format: "identifier BEGINSWITH 'settings.sport.tile.'")).allElementsBoundByIndex
            log.append("\(at): menu \(menu.exists) " + list.prefix(6).compactMap { (try? $0.snapshot()).map { "\($0.identifier.dropFirst(20)) \($0.frame)" } }.joined(separator: " | "))
        }
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let far = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        for drag in [false, true] {
            menu.tap(); sleep(2); tiles("open")
            let football = any["settings.sport.tile.Football"].firstMatch, cricket = any["settings.sport.tile.Cricket"].firstMatch
            if drag {
                football.press(forDuration: 1, thenDragTo: cricket, withVelocity: .slow, thenHoldForDuration: 0.5); sleep(2); tiles("dragged")
            }
            football.swipeUp(); sleep(2); tiles("swipeUp")
            if football.exists {
                let from = football.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -250))); sleep(2); tiles("250 up")
            }
            edge.press(forDuration: 0.05, thenDragTo: far); sleep(2); tiles("edge 1")
            edge.press(forDuration: 0.05, thenDragTo: far); sleep(2); tiles("edge 2")
            if !menu.exists { log.append(String(app.debugDescription.prefix(2500))); break }
        }
        XCTFail(log.joined(separator: "\n"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
#endif
