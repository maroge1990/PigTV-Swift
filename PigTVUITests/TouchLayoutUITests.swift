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
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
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

    /// #255: in iPhone landscape a programme's or channel's menu ran off the bottom of the screen (its last rows could not
    /// be reached). It is capped at the screen and its rows scroll.
    @MainActor
    func testPhoneLandscapeGuideMenuReachesItsLastRow() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.collectionViews.firstMatch.cells.firstMatch.waitForExistence(timeout: 15), "no guide")
        sleep(1)
        // A programme in the grid (its menu has the Record section, the longest).
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).press(forDuration: 1.2)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'menu.'"))
        XCTAssertTrue(app.buttons["menu.recordThis"].waitForExistence(timeout: 5), "no programme menu")
        let screen = app.windows.firstMatch.frame
        func lastRowIsOnScreen(_ which: String) throws {
            let last = try XCTUnwrap(rows.allElementsBoundByIndex.max { $0.frame.maxY < $1.frame.maxY })
            let scroll = app.scrollViews["menu.scroll"]
            if scroll.exists { scroll.swipeUp(); sleep(1) }
            XCTAssertLessThanOrEqual(last.frame.maxY, screen.maxY, "\(which): \(last.identifier) runs off the screen: \(last.frame)")
        }
        try lastRowIsOnScreen("the programme's menu")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "iphone-landscape-menu"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// #317 (Mark, 14 Nov 2026): Settings › Sport's sports and a sport's leagues always show their reorder handles and are
    /// dragged by them: no Edit order, no Move up / Move down, no words; a tap on a sport still opens its page.
    @MainActor
    func testPhoneSportsAndLeaguesAreReorderedByDraggingWithoutEditOrder() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        sleep(4) // the offline fixture signs in and applies its follows after the page appears
        let menu = app.buttons["settings.menu.sport"]
        if menu.exists { menu.tap() }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'settings.sport.row.'"))
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 15), "two followed sports")
        sleep(2) // the follows can be changed once loaded (dragging is off before)
        XCTAssertFalse(app.buttons["settings.sport.order"].exists, "no Edit order")
        XCTAssertFalse(app.staticTexts["in your order"].exists, "no words about the order (Mark, 14 Nov 2026)")
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertEqual(handles.count, rows.count, "every sport shows its reorder handle: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        let before = rows.allElementsBoundByIndex.map(\.identifier)
        handles.element(boundBy: 1).press(forDuration: 0.8, thenDragTo: handles.element(boundBy: 0), withVelocity: .slow,
                                             thenHoldForDuration: 0.5)
        XCTAssertTrue(waitUntil(5) { rows.allElementsBoundByIndex.map(\.identifier) == [before[1], before[0]] + before.dropFirst(2) },
                      "not reordered: \(rows.allElementsBoundByIndex.map(\.identifier))")
        attach(app, "iphone-sport-drag")

        app.buttons["settings.sport.row.Football"].tap()
        XCTAssertTrue(app.buttons["settings.sport.stop"].waitForExistence(timeout: 5), "a tap opens the sport's page")
        XCTAssertFalse(app.buttons["settings.sport.moveUp"].exists, "no Move up / Move down")
        XCTAssertFalse(app.buttons["settings.sport.league.Champions League.up"].exists, "nor on a league")
        let first = app.staticTexts["Premier League"], second = app.staticTexts["Champions League"]
        XCTAssertTrue(first.waitForExistence(timeout: 5) && second.exists, "Football's two leagues")
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        let leagueHandles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertEqual(leagueHandles.count, 2, "each league shows its reorder handle: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        leagueHandles.element(boundBy: 1).press(forDuration: 0.8, thenDragTo: leagueHandles.element(boundBy: 0), withVelocity: .slow,
                                                   thenHoldForDuration: 0.5)
        XCTAssertTrue(waitUntil(5) { second.frame.minY < first.frame.minY },
                      "league not reordered: \(first.frame) \(second.frame)")
        attach(app, "iphone-sport-league-drag")

        // In edit mode a NavigationLink does not open: every row that pushes a page still does.
        let follow = app.buttons["settings.sport.follow"]
        for _ in 0..<6 where !(follow.exists && follow.isHittable) { app.swipeUp() }
        XCTAssertTrue(follow.isHittable, "Follow a team… not found")
        follow.tap()
        XCTAssertTrue(waitUntil(5) { !follow.exists || !follow.isHittable }, "Follow a team… did not open")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(follow.waitForExistence(timeout: 5), "back on Football")
        app.navigationBars.buttons.firstMatch.tap()
        let add = app.buttons["settings.sport.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "back on Settings › Sport")
        add.tap()
        XCTAssertTrue(app.navigationBars["Add a sport"].waitForExistence(timeout: 5), "Add a sport did not open")
        app.navigationBars.buttons.firstMatch.tap()
        let delay = app.buttons["settings.sport.delay"]
        XCTAssertTrue(delay.waitForExistence(timeout: 5), "back on Settings › Sport")
        // Round 53: Score delay sits with Hide scores at the top.
        for _ in 0..<6 where !delay.isHittable { app.swipeDown() }
        delay.tap()
        XCTAssertTrue(app.navigationBars["Score delay"].waitForExistence(timeout: 5), "Score delay did not open")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// #257 (Mark, 8 Nov): a live event carried by several channels: the long-press menu offers "Watch on… (N channels)",
    /// and the channel is chosen before the player opens.
    @MainActor
    func testPhoneGuideMenuOffersWatchOnForALiveEventOnSeveralChannels() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launchEnvironment["PIGTV_UI_TEST_WATCH_ON"] = "1"
        // 1.4.2: on All, whatever filter an earlier suite left stored (it failed on 1.4.0 and 1.4.1 after a suite chose
        // News: the first row was then BBC News, not one of the event's three channels).
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = "all"
        app.launch()
        let list = app.collectionViews["guide.onNow"]
        XCTAssertTrue(list.waitForExistence(timeout: 15), "On now list not shown")
        sleep(1)
        list.cells.element(boundBy: 0).press(forDuration: 1.2)
        let watchOn = app.buttons["Watch on… (3 channels)"].firstMatch
        XCTAssertTrue(watchOn.waitForExistence(timeout: 5), "no Watch on…: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        watchOn.tap()
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'watchOn.'"))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5), "no channel list")
        XCTAssertEqual(Set(choices.allElementsBoundByIndex.map(\.identifier)).count, 3, "one choice per channel")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "iphone-watch-on"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
#endif
