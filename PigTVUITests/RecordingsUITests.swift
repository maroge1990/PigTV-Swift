import XCTest

#if os(tvOS)
// The Recordings tab on the offline fixture (PIGTV_UI_TEST_SCREEN=tab-recordings). 1.17.0 (BRIEF-1.17.0, Mocks 12-18):
// the tab is Recordings › Recorded (`RecordedPage`): the header (Recorded / Scheduled N / Recurring N and the filter
// pill), Continue watching and the library grid. A press plays by its context (the play choice for a partly watched
// one, Watch from start / from live while it records, a group's panel), a hold (a long Select) opens the menu, Delete
// and Select several delete at once with one Undo. The fixture's shelf (GuideFixtures.recordings, newest first): 31
// Grand Final Replay (recording, nothing to play yet), 26 Weekend Special (scheduled), 30 The Headlines (10 of 30 min
// watched), 24 AFL: Collingwood v Carlton (not started), 29 Feature Film (partly watched), 28 Documentary (watched), 27
// Classic Replay (not started); 25 Late Movie failed and is not on it. Extra rows come in PIGTV_UI_TEST_RECORDINGS_JSON.
final class RecordingsUITests: XCTestCase {
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Focus can be between two targets for a moment while it moves: wait for it to land.
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: Recorded (1.17.0) helpers

    /// The Recorded page on the fixture, with `rows` (the server's `GET /api/recordings` rows) added.
    private func launchRecorded(rows: [[String: Any]] = [], state: String? = nil) throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if !rows.isEmpty {
            app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try JSONSerialization.data(withJSONObject: rows).base64EncodedString()
        }
        if let state { app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_STATE"] = state }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["recorded"].waitForExistence(timeout: 15), "the Recorded page")
        return app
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

    /// A recording being made that can be played from its start (`watch_live`).
    private static func liveRow() -> [[String: Any]] {
        let now = Date().timeIntervalSince1970 * 1000
        return [["id": 950, "title": "Evening News Live", "channel_name": "ABC TV", "status": "recording",
                 "started_at": now - 0.3 * 3_600_000, "duration_sec": 1080, "watch_live": true]]
    }

    private func card(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.buttons["recorded.card.\(id)"] }

    /// Anything of the Recorded page, its pop-ups and panels, and the Undo toast (not the tab bar).
    private static func onPage(_ id: String) -> Bool {
        id.hasPrefix("recorded") || id.hasPrefix("recordings.section") || id.hasPrefix("undo.toast")
    }

    /// Moves focus onto `target` with the remote, steering by the frames (up or down a column first, then along the row).
    /// From the tab bar it goes down first (left and right there would change the tab).
    private func walk(_ app: XCUIApplication, to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(target.waitForExistence(timeout: 10), "no \(target.identifier)", file: file, line: line)
        for _ in 0..<30 where !target.hasFocus {
            let at = focused(app)
            if !at.exists || !Self.onPage(at.identifier) {
                XCUIRemote.shared.press(.down)
            } else {
                let a = at.frame, b = target.frame
                if abs(a.midY - b.midY) > max(30, b.height / 2) {
                    XCUIRemote.shared.press(a.midY < b.midY ? .down : .up)
                } else {
                    XCUIRemote.shared.press(a.midX < b.midX ? .right : .left)
                }
            }
            for _ in 0..<10 where !target.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(target.hasFocus, "focus on \(target.identifier): \(focused(app).identifier)", file: file, line: line)
    }

    /// Focus onto the button and Select.
    private func pick(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        walk(app, to: app.buttons[id], file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// A hold on the card (a long Select, past the 0.5 s hold) opens its menu.
    @discardableResult
    private func hold(_ app: XCUIApplication, _ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        walk(app, to: target, file: file, line: line)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let menu = app.descendants(matching: .any)["recorded.hold"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "a hold on \(target.identifier) opened no menu", file: file, line: line)
        return menu
    }

    /// The Undo toast's button, once it has focus (the TV gives it focus when it appears).
    private func undoWithFocus(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo toast", file: file, line: line)
        // CI's runner is slow: the focus engine first leaves the removed card, then the toast claims focus.
        for _ in 0..<50 where !undo.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertTrue(undo.hasFocus, "the toast's Undo has focus", file: file, line: line)
        return undo
    }

    // MARK: Recorded (1.17.0)

    /// The cards are reachable with the remote: down from the tab bar into Continue watching and the library.
    /// (Before 1.17.0: the hero banner and Latest's poster rows.)
    @MainActor
    func testPosterGridIsReachableWithTheRemote() throws {
        let app = try launchRecorded()
        XCTAssertTrue(card(app, "l:r:24").waitForExistence(timeout: 10), "no library card")
        attach(app, "recordings-initial")
        var seen = Set<String>()
        for _ in 0..<8 {
            XCUIRemote.shared.press(.down)
            seen.insert(focused(app).identifier)
        }
        attach(app, "recordings-after-down")
        XCTAssertTrue(seen.contains { $0.hasPrefix("recorded.card.") }, "focus never reached a card: \(seen)")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(focused(app).identifier.hasPrefix("recorded.card."), "right from a card: \(focused(app).identifier)")
    }

    /// Mock 12: the header (Recorded / Scheduled N / Recurring N, "All · Filter"), Continue watching (The Headlines
    /// first, partly watched, newest first) above the library and its counts line; the failed recording is not on the
    /// page. The Scheduled pill opens Scheduled. (Before 1.17.0: the featured recording, Latest and Coming up's All ›.)
    @MainActor
    func testRecordedPageHeaderContinueLibraryAndScheduledPill() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        XCTAssertFalse(any["recordings.featured"].exists, "no banner")
        XCTAssertTrue(app.buttons["recordings.section.recorded"].waitForExistence(timeout: 10), "the Recorded pill")
        XCTAssertTrue(app.buttons["recordings.section.scheduled"].label.hasPrefix("Scheduled"), app.buttons["recordings.section.scheduled"].label)
        XCTAssertTrue(app.buttons["recordings.section.recurring"].label.hasPrefix("Recurring"), app.buttons["recordings.section.recurring"].label)
        XCTAssertEqual(app.buttons["recorded.filter"].label, "All · Filter")
        let continueRow = any["recorded.continue"], library = any["recorded.library"]
        XCTAssertTrue(continueRow.exists && library.exists, "Continue watching and the library")
        XCTAssertLessThan(continueRow.frame.minY, library.frame.minY, "Continue watching above the library")
        let first = continueRow.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recorded.card.c:'")).firstMatch
        XCTAssertEqual(first.identifier, "recorded.card.c:r:30", "The Headlines (the newest partly watched) first")
        XCTAssertTrue(card(app, "c:r:29").exists, "the other partly watched recording")
        XCTAssertFalse(card(app, "c:r:24").exists, "a recording not started is not in Continue watching")
        XCTAssertTrue(card(app, "l:r:30").exists, "a Continue watching recording is in the library too")
        let counts = any["recorded.counts"].label
        XCTAssertTrue(counts.hasPrefix("Newest first · ") && counts.contains("titles") && counts.contains("recordings"), counts)
        XCTAssertFalse(card(app, "l:r:25").exists, "a failed recording is not on the tab (Scheduled › Needs attention has it)")
        attach(app, "recorded-page")
        pick(app, "recordings.section.scheduled")
        XCTAssertTrue(app.buttons["Cancel schedule"].waitForExistence(timeout: 5) || any["scheduled.page"].waitForExistence(timeout: 1)
                      || app.buttons["scheduled.cancel.90"].waitForExistence(timeout: 1), "the Scheduled pill did not open Scheduled")
        attach(app, "recordings-scheduled")
    }

    /// 1.17.0 (item 9): with nothing recorded the header stays (the Scheduled pill reaches what is scheduled), the empty
    /// page is under it without its hint line, and there is no filter pill. (Before: #311's Coming up strip under the
    /// empty message; the page has no Coming up any more.)
    @MainActor
    func testNothingRecordedShowsTheEmptyPageUnderTheHeader() throws {
        let app = try launchRecorded(state: "no-recordings")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["recordings.empty"].waitForExistence(timeout: 10), "no empty state")
        XCTAssertTrue(app.buttons["recordings.section.scheduled"].exists, "the section pills stay")
        XCTAssertFalse(app.buttons["recorded.filter"].exists, "no filter with nothing to filter")
        XCTAssertFalse(any["recorded.library"].exists, "no library")
        XCTAssertFalse(any["recordings.comingUp"].exists, "no Coming up strip")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Record a programme from the TV Guide'")).firstMatch.exists,
                       "item 9: no hint line on the TV")
        XCTAssertTrue(any["recordings.empty"].frame.minY > app.buttons["recordings.section.scheduled"].frame.maxY, "under the header")
        attach(app, "recordings-empty")
    }

    /// D-44 (Apple 120, R5-Scheduled): Scheduled lists the rules (on/off and Remove) and what needs attention (each with
    /// Delete) beside Coming up, where a schedule names the rule that made it.
    @MainActor
    func testScheduledListsRulesAndNeedsAttentionBesideComingUp() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_SECTION"] = "scheduled"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let any = app.descendants(matching: .any)
        let cancel = app.buttons["scheduled.cancel.90"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "Coming up has the schedule with its Cancel")
        XCTAssertTrue(any["Series"].exists, "the schedule names the rule that made it")
        XCTAssertTrue(app.buttons["rules.remove.7"].exists, "each rule has Remove")
        XCTAssertTrue(app.buttons["rules.remove.9"].exists)
        XCTAssertTrue(any["rules.toggle.8"].exists, "each rule has its switch")
        let delete = app.buttons["scheduled.delete.schedule-91"]
        XCTAssertTrue(delete.exists, "Needs attention offers Delete on the failed schedule")
        XCTAssertTrue(app.buttons["scheduled.delete.recording-25"].exists, "and on the failed recording")
        var reached = false
        for _ in 0..<12 {
            if focused(app).identifier.hasPrefix("scheduled.delete") { reached = true; break }
            XCUIRemote.shared.press(focused(app).identifier.hasPrefix("scheduled.cancel") ? .right : .down)
        }
        attach(app, "scheduled-page")
        XCTAssertTrue(reached, "focus never reached a Delete in Needs attention: \(focused(app).identifier)")
    }

    /// D-44 (Apple 121, R5-View), 1.17.0: a card with nothing to play yet (31, recording without a start to play from)
    /// opens View recording on the tab's own stack; Menu goes back to the page, focus on the card. (Before 1.17.0 any
    /// card opened it, with Watch · Watched · Delete one width; a finished card now plays, so that check went with it.)
    @MainActor
    func testACardOpensViewRecordingAndMenuGoesBack() throws {
        let app = try launchRecorded()
        let target = card(app, "l:r:31")
        walk(app, to: target)
        XCUIRemote.shared.press(.select)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["recording.facts"].waitForExistence(timeout: 5), "View recording did not open")
        attach(app, "recording-view")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["recorded"].waitForExistence(timeout: 5), "Menu did not go back to the tab")
        XCTAssertTrue(waitUntil(5) { target.hasFocus }, "focus is not back on the card: \(focused(app).identifier)")
    }

    /// Item 3, Mock 14: a press on a partly watched card opens the play choice with Resume focused ("Resume from …") and
    /// Start again; Back closes it and focus is on the card again. (Replaces 1.5.0's banner Watch test.)
    @MainActor
    func testPressingAPartlyWatchedCardAsksWithResumeFocused() throws {
        let app = try launchRecorded()
        let target = card(app, "c:r:30")
        walk(app, to: target)
        XCUIRemote.shared.press(.select)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["recorded.choice"].waitForExistence(timeout: 5), "a press on a partly watched card did not ask")
        let resume = app.buttons["recorded.choice.resume"]
        XCTAssertTrue(resume.exists && app.buttons["recorded.choice.startAgain"].exists, "Resume and Start again")
        XCTAssertFalse(app.buttons["recorded.choice.watchFromLive"].exists, "no live row on a finished recording")
        XCTAssertTrue(resume.label.hasPrefix("Resume from "), resume.label)
        XCTAssertTrue(waitUntil { resume.hasFocus }, "Resume is not focused: \(focused(app).identifier)")
        attach(app, "recorded-choice")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["recorded.choice"].waitForNonExistence(timeout: 5), "Back did not close the choice")
        XCTAssertTrue(waitUntil(5) { target.hasFocus }, "focus did not go back to the card: \(focused(app).identifier)")
    }

    /// Item 3, Mock 14: a recording still being made that plays from its start asks Watch from start (focused) or Watch
    /// from live.
    @MainActor
    func testPressingARecordingBeingMadeOffersWatchFromStartOrLive() throws {
        let app = try launchRecorded(rows: Self.liveRow())
        walk(app, to: card(app, "l:r:950"))
        XCUIRemote.shared.press(.select)
        let start = app.buttons["recorded.choice.watchFromStart"]
        XCTAssertTrue(start.waitForExistence(timeout: 5), "no Watch from start")
        XCTAssertTrue(app.buttons["recorded.choice.watchFromLive"].exists, "Watch from live")
        XCTAssertFalse(app.buttons["recorded.choice.resume"].exists, "no Resume while it records")
        XCTAssertTrue(waitUntil { start.hasFocus }, "Watch from start is not focused: \(focused(app).identifier)")
        attach(app, "recorded-choice-live")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.descendants(matching: .any)["recorded.choice"].waitForNonExistence(timeout: 5), "Back closes it")
    }

    /// Item 6, Mock 17: a hold opens the menu: Start again, Watched (Unwatched once watched), Delete, Select several (no
    /// download row on the TV). Watched marks it watched, so it leaves Continue watching.
    @MainActor
    func testHoldOpensTheMenuAndWatchedLeavesContinueWatching() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        // A watched one offers Unwatched.
        hold(app, card(app, "l:r:28"))
        XCTAssertTrue(app.buttons["recorded.hold.unwatched"].exists, "a watched recording offers Unwatched")
        XCTAssertFalse(app.buttons["recorded.hold.watched"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["recorded.hold"].waitForNonExistence(timeout: 5), "Back closes the menu")
        // A partly watched one.
        let target = card(app, "c:r:30")
        hold(app, target)
        for id in ["startAgain", "watched", "delete", "selectSeveral"] {
            XCTAssertTrue(app.buttons["recorded.hold.\(id)"].exists, "the menu has \(id)")
        }
        XCTAssertFalse(app.buttons["recorded.hold.unwatched"].exists)
        XCTAssertFalse(app.buttons["recorded.hold.download"].exists, "no download on the TV")
        XCTAssertTrue(waitUntil { app.buttons["recorded.hold.startAgain"].hasFocus }, "the first row is focused")
        attach(app, "recorded-hold")
        pick(app, "recorded.hold.watched")
        XCTAssertTrue(any["recorded.hold"].waitForNonExistence(timeout: 5), "the menu closes")
        XCTAssertTrue(target.waitForNonExistence(timeout: 5), "a recording marked watched stays in Continue watching")
        XCTAssertTrue(card(app, "l:r:30").exists, "it stays in the library")
    }

    /// Item 6: Delete deletes at once (no question), the Undo toast takes focus, and Undo brings the card back.
    @MainActor
    func testHoldDeleteActsAtOnceAndUndoBringsItBack() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        let target = card(app, "l:r:24")
        hold(app, target)
        pick(app, "recorded.hold.delete")
        XCTAssertTrue(any["undo.toast"].waitForExistence(timeout: 5), "no Undo toast")
        XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
        XCTAssertTrue(target.waitForNonExistence(timeout: 3), "the card did not go at once")
        let undo = undoWithFocus(app)
        XCTAssertTrue(undo.label.contains("AFL: Collingwood v Carlton"), undo.label)
        attach(app, "recorded-delete-undo")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(target.waitForExistence(timeout: 3), "Undo did not bring the card back")
        XCTAssertTrue(any["undo.toast"].waitForNonExistence(timeout: 3), "the toast stays after Undo")
    }

    /// Item 8 (default in the brief): after a delete focus goes to the next card (24 → 29, the next in the library's
    /// order), else the previous one. The Undo toast also takes focus when it appears, so the next card is either focused
    /// at once or once the toast has gone (10 s).
    @MainActor
    func testFocusGoesToTheNextCardAfterADelete() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        let target = card(app, "l:r:24"), next = card(app, "l:r:29")
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no next card")
        hold(app, target)
        pick(app, "recorded.hold.delete")
        XCTAssertTrue(target.waitForNonExistence(timeout: 3), "the card did not go")
        var reached = waitUntil(3) { next.hasFocus }
        if !reached {
            // The toast took focus: when it goes, focus is back on the page, on the next card.
            XCTAssertTrue(any["undo.toast"].waitForNonExistence(timeout: 14), "the toast never went")
            reached = waitUntil(3) { next.hasFocus }
        }
        attach(app, "recorded-focus-after-delete")
        XCTAssertTrue(reached, "focus is not on the next card: \(focused(app).identifier)")
    }

    /// Item 7, Mock 18: Select several from the hold menu chooses that card ("1 selected"); a press chooses another
    /// ("2 selected", "Delete 2"); Delete 2 deletes both at once with one toast ("2 recordings deleted") whose Undo brings
    /// both back.
    @MainActor
    func testSelectSeveralDeletesTwoWithOneUndo() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        let first = card(app, "l:r:24"), second = card(app, "l:r:29")
        hold(app, first)
        pick(app, "recorded.hold.selectSeveral")
        let heading = any["recorded.selected"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "no select mode")
        XCTAssertEqual(heading.label, "1 selected")
        XCTAssertTrue(first.isSelected || first.label.hasSuffix("Selected"), "the held card is chosen: \(first.label)")
        XCTAssertTrue(app.buttons["recorded.select.cancel"].exists, "Cancel")
        XCTAssertFalse(app.buttons["recorded.filter"].exists, "no filter pill while selecting")
        Thread.sleep(forTimeInterval: 1.6) // past the hold's release window (RecordedRules.HoldGate)
        walk(app, to: second)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil { heading.label == "2 selected" }, "a press did not choose the second card: \(heading.label)")
        let delete = app.buttons["recorded.select.delete"]
        XCTAssertEqual(delete.label, "Delete 2")
        attach(app, "recorded-select-several")
        pick(app, "recorded.select.delete")
        let undo = undoWithFocus(app)
        XCTAssertTrue(undo.label.contains("2 recordings deleted"), undo.label)
        XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
        XCTAssertFalse(first.exists || second.exists, "both cards go at once")
        XCTAssertFalse(heading.exists, "select mode ends")
        attach(app, "recorded-select-several-undo")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(first.waitForExistence(timeout: 3) && second.waitForExistence(timeout: 3), "Undo did not bring both back")
    }

    /// Items 4, 5, Mock 13: two parts of one game are one library card; a press opens its panel at the right with one row
    /// per part (Qualifying, Race, oldest first); Back closes it.
    @MainActor
    func testAGroupCardOpensItsPanelWithItsParts() throws {
        let app = try launchRecorded(rows: Self.eventRows())
        let any = app.descendants(matching: .any)
        let group = card(app, "l:e:g:\(Self.eventKey)")
        XCTAssertTrue(group.waitForExistence(timeout: 10), "the two parts are not one card")
        XCTAssertFalse(card(app, "l:r:960").exists || card(app, "l:r:961").exists, "a part has a card of its own")
        XCTAssertTrue(group.label.contains("2 parts"), group.label)
        walk(app, to: group)
        XCUIRemote.shared.press(.select)
        let panel = any["recorded.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "no panel")
        let qualifying = app.buttons["recorded.panel.part.0"], race = app.buttons["recorded.panel.part.1"]
        XCTAssertTrue(qualifying.exists && race.exists, "a row per part")
        XCTAssertFalse(app.buttons["recorded.panel.part.2"].exists, "two parts only")
        XCTAssertTrue(qualifying.label.hasPrefix("Qualifying"), qualifying.label)
        XCTAssertTrue(race.label.hasPrefix("Race"), race.label)
        XCTAssertGreaterThan(panel.frame.midX, app.windows.firstMatch.frame.midX, "the panel is at the right")
        XCTAssertTrue(waitUntil { qualifying.hasFocus }, "focus is not in the panel: \(focused(app).identifier)")
        attach(app, "recorded-group-panel")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "Back did not close the panel")
    }

    /// Mock 16: the filter pill opens the filter panel; Watch status › Unwatched applies at once (no Show button): the
    /// library keeps the unwatched cards, the counts line says "matches" and the pill names the choice. Reset filters
    /// puts it back to All.
    @MainActor
    func testTheFilterAppliesLiveAndResetFiltersClearsIt() throws {
        let app = try launchRecorded()
        let any = app.descendants(matching: .any)
        let pill = app.buttons["recorded.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        XCTAssertEqual(pill.label, "All · Filter")
        pick(app, "recorded.filter")
        let panel = any["recorded.filter.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "no filter panel")
        XCTAssertTrue(any["recorded.filter.matches"].label.hasPrefix("Library · "), any["recorded.filter.matches"].label)
        for row in ["content", "watch", "sort"] {
            XCTAssertTrue(app.buttons["recorded.filter.row.\(row)"].exists, "the \(row) row")
        }
        XCTAssertFalse(app.buttons["recorded.filter.reset"].isEnabled, "nothing to reset yet")
        pick(app, "recorded.filter.row.watch")
        let unwatched = app.buttons["recorded.filter.option.Unwatched"]
        XCTAssertTrue(unwatched.waitForExistence(timeout: 5), "Watch status's options")
        XCTAssertTrue(app.buttons["recorded.filter.option.All"].isSelected, "All is chosen")
        attach(app, "recorded-filter-options")
        pick(app, "recorded.filter.option.Unwatched")
        // The choice applies and the panel goes back to its rows.
        XCTAssertTrue(app.buttons["recorded.filter.row.watch"].waitForExistence(timeout: 5), "back to the rows")
        XCTAssertTrue(app.buttons["recorded.filter.row.watch"].label.hasSuffix("Unwatched"), app.buttons["recorded.filter.row.watch"].label)
        XCTAssertTrue(any["recorded.filter.matches"].label.hasSuffix("matches") || any["recorded.filter.matches"].label.hasSuffix("match"),
                      any["recorded.filter.matches"].label)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "Back did not close the panel")
        XCTAssertNotEqual(pill.label, "All · Filter", "the pill still says All")
        XCTAssertEqual(pill.label, "Unwatched · Filter")
        let counts = any["recorded.counts"].label
        XCTAssertTrue(counts.contains("match"), counts)
        XCTAssertTrue(card(app, "l:r:24").exists, "an unwatched card stays")
        XCTAssertFalse(card(app, "l:r:28").exists, "a watched card goes")
        XCTAssertFalse(card(app, "l:r:30").exists, "a partly watched card goes")
        XCTAssertFalse(any["recorded.continue"].exists, "no Continue watching while filtered")
        attach(app, "recorded-filtered")
        // Reset filters.
        pick(app, "recorded.filter")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        pick(app, "recorded.filter.reset")
        XCTAssertTrue(waitUntil { app.buttons["recorded.filter.row.watch"].label.hasSuffix("All") }, "Reset filters left Unwatched")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(pill.label, "All · Filter")
        XCTAssertTrue(any["recorded.counts"].label.contains("titles"), any["recorded.counts"].label)
        XCTAssertTrue(card(app, "l:r:28").exists, "the watched card is back")
    }

    /// D-44 point 9 (Apple 122): Remove acts at once: the rule goes, the Undo toast takes focus on the TV, and Select
    /// (Undo) brings the rule back. Nothing asks first.
    @MainActor
    func testRemovingARuleActsAtOnceAndUndoBringsItBack() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_SECTION"] = "scheduled"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let remove = app.buttons["rules.remove.9"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10), "no Remove on the rule")
        // Focus starts in the tab bar: down into Coming up, then right into the rules column.
        for _ in 0..<3 where !focused(app).identifier.hasPrefix("scheduled.") { XCUIRemote.shared.press(.down) }
        XCUIRemote.shared.press(.right)
        for _ in 0..<14 where !remove.hasFocus {
            let at = focused(app).frame, to = remove.frame
            XCUIRemote.shared.press(abs(at.midY - to.midY) > 30 ? (at.midY < to.midY ? .down : .up) : (at.midX < to.midX ? .right : .left))
            for _ in 0..<10 where !remove.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(remove.hasFocus, "focus never reached Remove: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["undo.toast"].waitForExistence(timeout: 3), "no Undo toast")
        XCTAssertFalse(app.alerts.firstMatch.exists, "it asked first")
        XCTAssertFalse(app.buttons["rules.remove.9"].exists, "the rule did not go at once")
        attach(app, "scheduled-undo")
        // CI's runner is slow: the focus engine first leaves the removed button, then the toast claims focus.
        for _ in 0..<50 where !app.buttons["undo.toast.undo"].hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertTrue(app.buttons["undo.toast.undo"].hasFocus, "the toast's Undo has focus")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["rules.remove.9"].waitForExistence(timeout: 3), "Undo did not bring the rule back")
        XCTAssertFalse(any["undo.toast"].exists)
    }

    /// #12 (D-42, server 0410; maroge1990/PigTV#200): a schedule that loses its clash says why it waits and offers
    /// "Record this one instead", which asks first (PIGTV_UI_TEST_CLASH=1: 92 wins, 93 loses).
    @MainActor
    func testALosingScheduleOffersRecordThisOneInstead() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_SECTION"] = "scheduled"
        app.launchEnvironment["PIGTV_UI_TEST_CLASH"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let any = app.descendants(matching: .any)
        let beaten = any["recordings.beaten.93"]
        XCTAssertTrue(beaten.waitForExistence(timeout: 10), "the losing schedule says why it waits")
        XCTAssertEqual(beaten.label, "Clashes with \u{201C}Evening Match\u{201D}, which was scheduled first.")
        XCTAssertFalse(any["recordings.beaten.92"].exists, "the winner is not beaten")
        XCTAssertTrue(any["recordings.clash.92"].label.contains("this one records; Late Movie waits"), any["recordings.clash.92"].label)
        let choose = app.buttons["recordings.choose.93"]
        XCTAssertTrue(choose.exists, "Record this one instead")
        XCTAssertFalse(app.buttons["recordings.choose.92"].exists)
        var reached = false
        for _ in 0..<12 {
            if focused(app).identifier == "recordings.choose.93" { reached = true; break }
            XCUIRemote.shared.press(.down)
        }
        attach(app, "recordings-clash")
        XCTAssertTrue(reached, "focus never reached Record this one instead: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Record this one"].waitForExistence(timeout: 5), "the choice is confirmed first")
        // tvOS: the dialog's title is the alert's own label, not a static text.
        XCTAssertTrue(app.alerts["Record Late Movie instead?"].exists || any["Record Late Movie instead?"].exists)
        attach(app, "recordings-clash-confirm")
    }
}
#endif
