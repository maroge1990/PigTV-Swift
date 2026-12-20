import XCTest

// 1.17.0 (BRIEF-1.17.0, Mocks 12-18): the iPad Recordings tab is Recordings › Recorded (`RecordedPage`), as on the Apple
// TV: the header (Recorded / Scheduled N / Recurring N, "All · Filter"), Continue watching above a four-column library.
// A tap plays by its context (the play choice for a partly watched one, a group's panel at the right, the recording card
// for one with nothing to play yet); a hold (0.5 s) opens the menu, with the download row; Delete and Select several
// delete at once with one Undo. Before 1.17.0 (1.11.0 R1-R7): no banner, Continue above Latest, a row opened the
// recording card with four one-width buttons, "All N scheduled ›" the Scheduled card. Run at 13-inch landscape and 11-inch
// portrait (the layout tests turn the device to both). Offline fixture (PIGTV_UI_TEST_SCREEN=tab-recordings), no provider:
// GuideFixtures.recordings' shelf is 31 (recording, nothing to play yet), 26, 30 (partly watched), 24 (not started), 29
// (partly watched), 28 (watched), 27; extra rows come in PIGTV_UI_TEST_RECORDINGS_JSON. T3: each step saves a screenshot
// (attachments, and PIGTV_SCREENSHOT_DIR when set).
final class IPadRecordingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }

    private func launch(_ orientation: UIDeviceOrientation, card: String? = nil, rows: [[String: Any]] = [],
                        schedules: String? = nil) throws -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        if let schedules { app.launchEnvironment["PIGTV_UI_TEST_SCHEDULES"] = schedules }
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if let card { app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_CARD"] = card }
        if !rows.isEmpty {
            app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try JSONSerialization.data(withJSONObject: rows).base64EncodedString()
        }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["recorded"].waitForExistence(timeout: 15), "the Recorded page")
        return app
    }

    private func name(_ orientation: UIDeviceOrientation) -> String { orientation == .portrait ? "portrait" : "landscape" }

    private func padOnly() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
    }

    private func card(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.buttons["recorded.card.\(id)"] }

    /// A tap outside a pop-up or the right panel, at the page's left edge.
    private func tapOutside(_ app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6)).tap()
    }

    /// A hold (past the 0.5 s hold) opens the card's menu.
    @discardableResult
    private func hold(_ app: XCUIApplication, _ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(target.waitForExistence(timeout: 10), "no \(target.identifier)", file: file, line: line)
        target.press(forDuration: 1.0)
        let menu = app.descendants(matching: .any)["recorded.hold"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "a hold on \(target.identifier) opened no menu", file: file, line: line)
        return menu
    }

    /// Two parts of one game (one `gameId`): one library card, an event, whose panel lists Qualifying and Race.
    private static let eventKey = "uitest:f1:1"
    private static func eventRows() -> [[String: Any]] {
        let now = Date().timeIntervalSince1970 * 1000, hour = 3_600_000.0
        return [
            ["id": 960, "title": "F1: Test Grand Prix · Qualifying", "channel_name": "Sky Sports F1", "status": "completed",
             "started_at": now - 50 * hour, "duration_sec": 5400, "gameId": eventKey],
            ["id": 961, "title": "F1: Test Grand Prix · Race", "channel_name": "Sky Sports F1", "status": "completed",
             "started_at": now - 48 * hour, "duration_sec": 7200, "gameId": eventKey],
        ]
    }
    #endif

    /// Mock 12 (replaces 1.11.0's R1, R2 "no banner, Continue above Latest"): the header's pills, Continue watching above
    /// the library, the library three columns (#460, H1: the Sport hub's card), the counts line; no banner, no Latest or
    /// Coming up.
    @MainActor
    func testRecordedPageHasContinueWatchingAboveAThreeColumnLibrary() throws {
        #if os(iOS)
        try padOnly()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation)
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["recorded.continue"].waitForExistence(timeout: 10), "Continue watching")
            XCTAssertFalse(any["recordings.featured"].exists, "no banner")
            XCTAssertFalse(any["recordings.pad"].exists || any["recordings.latest"].exists || any["recordings.comingUp"].exists,
                           "the 1.11.0 page is gone")
            for section in ["recorded", "scheduled", "recurring"] {
                XCTAssertTrue(app.buttons["recordings.section.\(section)"].exists, "the \(section) pill")
            }
            XCTAssertEqual(app.buttons["recorded.filter"].label, "All · Filter")
            XCTAssertLessThan(any["recorded.continue"].frame.maxY, any["recorded.library"].frame.minY + 1, "Continue above the library")
            XCTAssertTrue(card(app, "c:r:30").exists && card(app, "c:r:29").exists, "the partly watched recordings")
            let counts = any["recorded.counts"].label
            XCTAssertTrue(counts.hasPrefix("Newest first · ") && counts.contains("titles"), counts)
            let cards = any["recorded.library"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recorded.card.l:'"))
            XCTAssertGreaterThan(cards.count, 3, "more than one row of cards")
            let top = cards.element(boundBy: 0).frame
            for index in 1..<3 {
                let frame = cards.element(boundBy: index).frame
                XCTAssertEqual(frame.minY, top.minY, accuracy: 1, "card \(index) is on the first row")
                XCTAssertEqual(frame.width, top.width, accuracy: 1, "card \(index): one width")
            }
            XCTAssertGreaterThan(cards.element(boundBy: 3).frame.minY, top.maxY, "three columns: the fourth card starts the next row")
            XCTAssertLessThanOrEqual(cards.element(boundBy: 2).frame.maxX, app.windows.firstMatch.frame.maxX, "on screen")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1170-recorded-\(device)-\(name(orientation))")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// #441 (1.20.0; fails before: the strip at about y 216 in portrait): the section strip starts at y 100 in window
    /// points, where Sport, TV Guide and Settings start, in both orientations and in all three sections. T3: each
    /// section's shot, and Sport's beside it.
    @MainActor
    func testTheStripStartsWhereTheOtherTabsStart() throws {
        #if os(iOS)
        try padOnly()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation)
            for section in ["recorded", "scheduled", "recurring"] {
                let pill = app.buttons["recordings.section.\(section)"]
                XCTAssertTrue(pill.waitForExistence(timeout: 10), "the \(section) pill")
                if section != "recorded" {
                    pill.tap()
                    XCTAssertTrue(waitUntil { pill.isSelected }, "\(section) shown")
                }
                Thread.sleep(forTimeInterval: 1)
                XCTAssertEqual(pill.frame.minY, 100, accuracy: 1, "\(name(orientation)), \(section): the strip at y 100")
                attach(app, "1200-recordings-top-\(section)-\(device)-\(name(orientation))")
            }
            // iPadOS 27's tab bar draws the tab as two nested "Sport" buttons (a tap on the query was ambiguous).
            let sport = app.buttons["Sport"].firstMatch
            if sport.exists {
                sport.tap()
                Thread.sleep(forTimeInterval: 2)
                attach(app, "1200-sport-top-\(device)-\(name(orientation))")
            }
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R6, 1.17.0: the recording card now opens only for a recording with nothing to play yet (31, recording without a
    /// start to play from): no Watch, Delete; a tap outside closes it. (1.11.0's four one-width buttons belonged to a
    /// finished recording's card, which a tap now plays instead.)
    @MainActor
    func testACardWithNothingToPlayOpensTheRecordingCard() throws {
        #if os(iOS)
        try padOnly()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation)
            let any = app.descendants(matching: .any)
            let target = card(app, "l:r:31")
            XCTAssertTrue(target.waitForExistence(timeout: 10), "the recording being made")
            target.tap()
            XCTAssertTrue(any["recording.card"].waitForExistence(timeout: 5), "the recording card")
            XCTAssertTrue(any["recording.card.delete"].exists, "Delete")
            XCTAssertFalse(any["recording.card.watch"].exists, "nothing to watch yet")
            XCTAssertLessThanOrEqual(any["recording.card.delete"].frame.maxX, app.windows.firstMatch.frame.maxX, "on screen")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1170-recording-card-\(device)-\(name(orientation))")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recording.card"].waitForNonExistence(timeout: 5), "a tap outside closes it")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Mark (SPEC Q4, 18 Dec): Stop on a recording in progress asks first; Keep recording changes nothing; Stop
    /// recording stops at once, with no Undo toast.
    @MainActor
    func testStoppingARecordingInProgressAsksFirst() throws {
        #if os(iOS)
        try padOnly()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation, schedules: "recording")
            let any = app.descendants(matching: .any)
            XCTAssertTrue(app.buttons["recordings.section.scheduled"].waitForExistence(timeout: 15))
            app.buttons["recordings.section.scheduled"].tap()
            let row = app.buttons["scheduled.row.95"]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "the recording now")
            row.tap()
            app.buttons["scheduled.option.stop"].tap()
            XCTAssertTrue(any["scheduled.stop.question"].waitForExistence(timeout: 3), "it asks first")
            XCTAssertTrue(any["scheduled.stop.question"].label.contains("Stop recording Evening News?"))
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1180-stop-question-\(device)-\(name(orientation))")
            app.buttons["scheduled.stop.keep"].tap()
            XCTAssertTrue(any["scheduled.options"].waitForNonExistence(timeout: 5), "Keep recording closes it")
            XCTAssertTrue(row.exists)
            XCTAssertFalse(any["undo.toast"].exists, "nothing done")
            XCTAssertEqual(any["fixture.cancels"].label, "none", "asking and Keep recording sent nothing")
            row.tap()
            app.buttons["scheduled.option.stop"].tap()
            app.buttons["scheduled.stop.confirm"].tap()
            XCTAssertTrue(any["scheduled.options"].waitForNonExistence(timeout: 5))
            XCTAssertFalse(any["undo.toast"].waitForExistence(timeout: 2), "stopped at once, no Undo")
            XCTAssertEqual(any["fixture.cancels"].label, "95", "exactly one cancel, of this booking")
            XCTAssertTrue(row.waitForNonExistence(timeout: 3), "and it goes")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// 1.18.0 (Mocks 20-22; was 1.17.0's Scheduled card): the Scheduled pill shows Scheduled in the page's place; a
    /// tap on a booking opens its pop-up with one action, which acts at once with Undo; Recurring likewise.
    @MainActor
    func testScheduledAndRecurringActAtOnceWithUndo() throws {
        #if os(iOS)
        try padOnly()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation)
            let any = app.descendants(matching: .any)
            let pill = app.buttons["recordings.section.scheduled"]
            XCTAssertTrue(pill.waitForExistence(timeout: 15), "the Scheduled pill")
            XCTAssertTrue(pill.label.hasPrefix("Scheduled"), pill.label)
            pill.tap()
            XCTAssertTrue(any["scheduled.section"].waitForExistence(timeout: 5), "Scheduled")
            XCTAssertFalse(any["pad.card"].exists, "no card any more")
            let row = app.buttons["scheduled.row.90"]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "the series booking")
            XCTAssertTrue(row.label.contains("Series · New episodes"), row.label)
            attach(app, "1180-scheduled-\(device)-\(name(orientation))")
            row.tap()
            XCTAssertTrue(any["scheduled.options"].waitForExistence(timeout: 5), "the booking's pop-up")
            let skip = app.buttons["scheduled.option.skip"]
            XCTAssertEqual(skip.label, "Skip this episode")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1180-booking-options-\(device)-\(name(orientation))")
            skip.tap()
            XCTAssertTrue(any["undo.toast"].waitForExistence(timeout: 5), "Undo is on screen")
            XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
            XCTAssertTrue(row.waitForNonExistence(timeout: 3), "the booking goes at once")
            XCTAssertTrue(app.buttons["undo.toast.undo"].waitForExistence(timeout: 3))
            app.buttons["undo.toast.undo"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 3), "Undo brings it back")
            app.buttons["recordings.section.recurring"].tap()
            let rule = app.buttons["recurring.row.7"]
            XCTAssertTrue(rule.waitForExistence(timeout: 5), "the series rule")
            attach(app, "1180-recurring-\(device)-\(name(orientation))")
            rule.tap()
            XCTAssertTrue(any["recurring.options"].waitForExistence(timeout: 5), "the rule's pop-up")
            XCTAssertEqual(app.buttons["recurring.option.stop"].label, "Stop recording this series")
            app.buttons["recurring.option.stop"].tap()
            XCTAssertTrue(any["undo.toast"].waitForExistence(timeout: 5), "Undo is on screen")
            XCTAssertTrue(rule.waitForNonExistence(timeout: 3), "the rule goes at once")
            app.buttons["undo.toast.undo"].tap()
            XCTAssertTrue(rule.waitForExistence(timeout: 3), "Undo brings it back")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Item 3, Mock 14: a tap on a partly watched card opens the play choice: Resume ("Resume from …") first, then Start
    /// again; a tap outside closes it.
    @MainActor
    func testTappingAPartlyWatchedCardAsksResumeOrStartAgain() throws {
        #if os(iOS)
        try padOnly()
        let app = try launch(.landscapeLeft)
        let any = app.descendants(matching: .any)
        let target = card(app, "c:r:30")
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        target.tap()
        XCTAssertTrue(any["recorded.choice"].waitForExistence(timeout: 5), "no play choice")
        let resume = app.buttons["recorded.choice.resume"], again = app.buttons["recorded.choice.startAgain"]
        XCTAssertTrue(resume.exists && again.exists, "Resume and Start again")
        XCTAssertTrue(resume.label.hasPrefix("Resume from "), resume.label)
        XCTAssertLessThan(resume.frame.minY, again.frame.minY, "Resume first")
        XCTAssertFalse(app.buttons["recorded.choice.watchFromLive"].exists)
        attach(app, "1170-recorded-choice-\(device)")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        XCTAssertTrue(any["recorded.choice"].waitForNonExistence(timeout: 5), "a tap outside closes it")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Item 6, Mock 17 (and Mark, 9 Dec 2026: Download on the Recordings screen): a hold opens the menu: Start again,
    /// Watched, Delete, the download row ("Download") and Select several; a tap outside closes it.
    @MainActor
    func testHoldOpensTheMenuWithItsDownloadRow() throws {
        #if os(iOS)
        try padOnly()
        let app = try launch(.landscapeLeft)
        let any = app.descendants(matching: .any)
        hold(app, card(app, "l:r:24"))
        for id in ["startAgain", "watched", "delete", "download", "selectSeveral"] {
            XCTAssertTrue(app.buttons["recorded.hold.\(id)"].exists, "the menu has \(id)")
        }
        XCTAssertFalse(app.buttons["recorded.hold.unwatched"].exists)
        XCTAssertEqual(app.buttons["recorded.hold.download"].label, "Download")
        XCTAssertLessThan(app.buttons["recorded.hold.download"].frame.minY, app.buttons["recorded.hold.selectSeveral"].frame.minY,
                          "the download row is above Select several")
        attach(app, "1170-recorded-hold-\(device)")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        XCTAssertTrue(any["recorded.hold"].waitForNonExistence(timeout: 5), "a tap outside closes it")
        // A watched recording offers Unwatched.
        hold(app, card(app, "l:r:28"))
        XCTAssertTrue(app.buttons["recorded.hold.unwatched"].exists, "Unwatched")
        XCTAssertFalse(app.buttons["recorded.hold.watched"].exists)
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Item 6: Delete deletes at once (no question) with the Undo toast; Undo brings the card back.
    @MainActor
    func testHoldDeleteActsAtOnceAndUndoBringsItBack() throws {
        #if os(iOS)
        try padOnly()
        let app = try launch(.landscapeLeft)
        let any = app.descendants(matching: .any)
        let target = card(app, "l:r:24")
        hold(app, target)
        app.buttons["recorded.hold.delete"].tap()
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo toast")
        XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
        XCTAssertTrue(target.waitForNonExistence(timeout: 3), "the card did not go at once")
        XCTAssertTrue(undo.label.contains("AFL: Collingwood v Carlton"), undo.label)
        attach(app, "1170-recorded-delete-undo-\(device)")
        undo.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 3), "Undo did not bring the card back")
        XCTAssertTrue(any["undo.toast"].waitForNonExistence(timeout: 3), "the toast stays after Undo")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Item 7, Mock 18: Select several chooses the held card ("1 selected"); a tap chooses another ("2 selected",
    /// "Delete 2"); Delete 2 deletes both with one toast ("2 recordings deleted") whose Undo brings both back.
    @MainActor
    func testSelectSeveralDeletesTwoWithOneUndo() throws {
        #if os(iOS)
        try padOnly()
        let app = try launch(.landscapeLeft)
        let any = app.descendants(matching: .any)
        let first = card(app, "l:r:24"), second = card(app, "l:r:29")
        hold(app, first)
        app.buttons["recorded.hold.selectSeveral"].tap()
        let heading = any["recorded.selected"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "no select mode")
        XCTAssertEqual(heading.label, "1 selected")
        XCTAssertTrue(app.buttons["recorded.select.cancel"].exists, "Cancel")
        XCTAssertFalse(app.buttons["recorded.filter"].exists, "no filter pill while selecting")
        Thread.sleep(forTimeInterval: 1.6) // past the hold's release window (RecordedRules.HoldGate)
        second.tap()
        XCTAssertTrue(waitUntil { heading.label == "2 selected" }, "a tap did not choose the second card: \(heading.label)")
        XCTAssertTrue(second.isSelected || second.label.hasSuffix("Selected"), second.label)
        let delete = app.buttons["recorded.select.delete"]
        XCTAssertEqual(delete.label, "Delete 2")
        attach(app, "1170-recorded-select-several-\(device)")
        delete.tap()
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo toast")
        XCTAssertTrue(undo.label.contains("2 recordings deleted"), undo.label)
        XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
        XCTAssertTrue(first.waitForNonExistence(timeout: 3) && second.waitForNonExistence(timeout: 3), "both cards go at once")
        XCTAssertFalse(heading.exists, "select mode ends")
        undo.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3) && second.waitForExistence(timeout: 3), "Undo did not bring both back")
        // Cancel leaves select mode with nothing deleted.
        hold(app, first)
        app.buttons["recorded.hold.selectSeveral"].tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        app.buttons["recorded.select.cancel"].tap()
        XCTAssertTrue(heading.waitForNonExistence(timeout: 3), "Cancel did not leave select mode")
        XCTAssertTrue(first.exists && app.buttons["recorded.filter"].exists)
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Items 4, 5, Mock 13: two parts of one game are one card; a tap opens its panel at the right with a row per part
    /// (Qualifying, Race); a tap outside closes it.
    @MainActor
    func testAGroupCardOpensItsPanelWithItsParts() throws {
        #if os(iOS)
        try padOnly()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = try launch(orientation, rows: Self.eventRows())
            let any = app.descendants(matching: .any)
            let group = card(app, "l:e:g:\(Self.eventKey)")
            XCTAssertTrue(group.waitForExistence(timeout: 10), "the two parts are not one card")
            XCTAssertFalse(card(app, "l:r:960").exists || card(app, "l:r:961").exists, "a part has a card of its own")
            XCTAssertTrue(group.label.contains("2 parts"), group.label)
            group.tap()
            let panel = any["recorded.panel"]
            XCTAssertTrue(panel.waitForExistence(timeout: 5), "no panel")
            let qualifying = app.buttons["recorded.panel.part.0"], race = app.buttons["recorded.panel.part.1"]
            XCTAssertTrue(qualifying.exists && race.exists, "a row per part")
            XCTAssertFalse(app.buttons["recorded.panel.part.2"].exists, "two parts only")
            XCTAssertTrue(qualifying.label.hasPrefix("Qualifying"), qualifying.label)
            XCTAssertTrue(race.label.hasPrefix("Race"), race.label)
            XCTAssertGreaterThan(panel.frame.midX, app.windows.firstMatch.frame.midX, "the panel is at the right")
            XCTAssertLessThanOrEqual(panel.frame.maxX, app.windows.firstMatch.frame.maxX, "on screen")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1170-recorded-group-panel-\(device)-\(name(orientation))")
            tapOutside(app)
            XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "a tap outside closes the panel")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Mock 16: the filter pill opens the filter panel; Watch status › Unwatched applies at once: the library keeps the
    /// unwatched cards, the counts line says "matches" and the pill names the choice. Reset filters puts it back.
    @MainActor
    func testTheFilterAppliesLiveAndResetFiltersClearsIt() throws {
        #if os(iOS)
        try padOnly()
        let app = try launch(.landscapeLeft)
        let any = app.descendants(matching: .any)
        let pill = app.buttons["recorded.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        XCTAssertEqual(pill.label, "All · Filter")
        pill.tap()
        let panel = any["recorded.filter.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "no filter panel")
        XCTAssertTrue(any["recorded.filter.matches"].label.hasPrefix("Library · "), any["recorded.filter.matches"].label)
        for row in ["content", "watch", "sort"] {
            XCTAssertTrue(app.buttons["recorded.filter.row.\(row)"].exists, "the \(row) row")
        }
        XCTAssertFalse(app.buttons["recorded.filter.reset"].isEnabled, "nothing to reset yet")
        app.buttons["recorded.filter.row.watch"].tap()
        let unwatched = app.buttons["recorded.filter.option.Unwatched"]
        XCTAssertTrue(unwatched.waitForExistence(timeout: 5), "Watch status's options")
        XCTAssertTrue(app.buttons["recorded.filter.option.All"].isSelected, "All is chosen")
        attach(app, "1170-recorded-filter-options-\(device)")
        unwatched.tap()
        // The choice applies at once and the panel goes back to its rows.
        let watchRow = app.buttons["recorded.filter.row.watch"]
        XCTAssertTrue(watchRow.waitForExistence(timeout: 5), "back to the rows")
        XCTAssertTrue(watchRow.label.hasSuffix("Unwatched"), watchRow.label)
        XCTAssertFalse(card(app, "l:r:28").exists, "it applies live, under the panel")
        tapOutside(app)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "a tap outside closes the panel")
        XCTAssertEqual(pill.label, "Unwatched · Filter")
        XCTAssertTrue(any["recorded.counts"].label.contains("match"), any["recorded.counts"].label)
        XCTAssertTrue(card(app, "l:r:24").exists, "an unwatched card stays")
        XCTAssertFalse(card(app, "l:r:30").exists, "a partly watched card goes")
        XCTAssertFalse(any["recorded.continue"].exists, "no Continue watching while filtered")
        attach(app, "1170-recorded-filtered-\(device)")
        pill.tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        app.buttons["recorded.filter.reset"].tap()
        XCTAssertTrue(waitUntil { app.buttons["recorded.filter.row.watch"].label.hasSuffix("All") }, "Reset filters left Unwatched")
        tapOutside(app)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(pill.label, "All · Filter")
        XCTAssertTrue(any["recorded.counts"].label.contains("titles"), any["recorded.counts"].label)
        XCTAssertTrue(card(app, "l:r:28").exists, "the watched card is back")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
