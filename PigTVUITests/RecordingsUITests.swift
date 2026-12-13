import XCTest

#if os(tvOS)
// The Recordings tab on the offline fixture (PIGTV_UI_TEST_SCREEN=tab-recordings): D-44 (Apple 119) the featured
// recording, the cards and the Coming up strip are reachable with the remote, and "All ›" opens Scheduled.
final class RecordingsUITests: XCTestCase {
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testPosterGridIsReachableWithTheRemote() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        // Apple 119: The Headlines (partly watched) is the featured recording; the rest are cards.
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Grand Final'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "no recording tile")
        attach(app, "recordings-initial")
        var seen = Set<String>()
        for _ in 0..<8 {
            XCUIRemote.shared.press(.down)
            seen.insert(focused(app).label)
        }
        attach(app, "recordings-after-down")
        XCTAssertTrue(seen.contains { $0.hasPrefix("Grand Final") || $0.hasPrefix("Feature Film") || $0.hasPrefix("AFL: Collingwood") },
                      "focus never reached a recording tile: \(seen)")
        XCUIRemote.shared.press(.right)
        XCTAssertFalse(focused(app).label.isEmpty)
    }

    /// D-44 (Apple 119): no library. The featured recording (Continue: The Headlines), the cards, and Coming up, whose
    /// "All ›" opens Scheduled.
    @MainActor
    func testFeaturedRecordingCardsAndComingUpOpenScheduled() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let any = app.descendants(matching: .any)
        let featured = any["recordings.featured"]
        XCTAssertTrue(featured.waitForExistence(timeout: 10), "no featured recording")
        XCTAssertTrue(featured.label.hasPrefix("The Headlines"), featured.label)
        XCTAssertTrue(app.buttons["recordings.featured.play"].exists, "the featured recording offers Watch")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Late Movie'")).firstMatch.exists,
                       "a failed recording is not on the tab (Scheduled › Needs attention has it)")
        let all = app.buttons["recordings.comingUp.all"]
        XCTAssertTrue(all.exists, "Coming up has All ›")
        // Round 53, F4 B: Coming up is the column right of Latest; its "All N scheduled ›" ends it.
        XCTAssertTrue(app.buttons["recordings.all"].exists, "Latest ends on All N recordings ›")
        // 1.4.2 (TestFlight 1.4.1 item 12): the hero is a shortcut; its recording is a Latest row too.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'recordings.row' AND label BEGINSWITH 'The Headlines'"))
            .firstMatch.exists, "the hero's recording is not in Latest")
        for _ in 0..<3 where !focused(app).identifier.hasPrefix("recordings.row") { XCUIRemote.shared.press(.down) }
        for _ in 0..<4 where !focused(app).identifier.hasPrefix("recordings.comingUp") { XCUIRemote.shared.press(.right) }
        for _ in 0..<8 where focused(app).identifier != "recordings.comingUp.all" { XCUIRemote.shared.press(.down) }
        attach(app, "recordings-tab")
        XCTAssertEqual(focused(app).identifier, "recordings.comingUp.all", "focus never reached All ›")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Cancel schedule"].waitForExistence(timeout: 5) || any["scheduled.page"].waitForExistence(timeout: 1),
                      "All › did not open Scheduled")
        attach(app, "recordings-scheduled")
    }

    /// maroge1990/PigTV#311: with nothing recorded, the empty message takes only the room left, so Coming up shows at the
    /// bottom of the first screen (as it does on the iPad) instead of starting below it.
    @MainActor
    func testComingUpShowsOnTheFirstScreenWhenNothingIsRecorded() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_STATE"] = "no-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["recordings.empty"].waitForExistence(timeout: 10), "no empty state")
        let strip = any["recordings.comingUp"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "no Coming up strip")
        attach(app, "recordings-empty-coming-up")
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(screen.contains(strip.frame), "Coming up \(strip.frame) is not fully on the first screen \(screen)")
        XCTAssertTrue(app.buttons["recordings.comingUp.all"].isHittable, "All is below the screen")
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

    /// D-44 (Apple 121, R5-View): a card opens View recording on the tab's own stack: the art, its state, the facts and
    /// its actions; Menu goes back to the tab.
    /// 1.5.0: one width: the buttons not focused match exactly; the focused one is the same width lifted (`PigFocus`, at
    /// most 10%), as the gate measured (171.2 focused against 161.5).
    private func oneWidth(_ buttons: [XCUIElement], file: StaticString = #filePath, line: UInt = #line) {
        let rest = buttons.filter { !$0.hasFocus }
        guard let width = rest.first?.frame.width else { return XCTFail("no button without focus", file: file, line: line) }
        for button in buttons {
            let ratio = button.frame.width / width
            if button.hasFocus {
                XCTAssertTrue(ratio >= 0.995 && ratio <= 1.1, "\(button.identifier) focused \(button.frame) vs \(width)",
                              file: file, line: line)
            } else {
                XCTAssertEqual(button.frame.width, width, accuracy: 1, "\(button.identifier) \(button.frame) vs \(width)",
                               file: file, line: line)
            }
        }
    }

    @MainActor
    func testACardOpensViewRecordingAndMenuGoesBack() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'AFL: Collingwood'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no game card")
        for _ in 0..<12 where !card.hasFocus {
            let at = focused(app).frame, to = card.frame
            XCUIRemote.shared.press(abs(at.midY - to.midY) > 40 ? .down : (at.midX < to.midX ? .right : .left))
            for _ in 0..<10 where !card.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(card.hasFocus, "focus never reached the game card")
        XCUIRemote.shared.press(.select)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["recording.facts"].waitForExistence(timeout: 5), "View recording did not open")
        XCTAssertEqual(any["recording.state"].label, "Recorded")
        // 1.5.0 (R2): Watch · Watched · Delete, one width; no Find breaks.
        let watch = app.buttons["recording.play"], watched = app.buttons["recording.watched"], delete = app.buttons["recording.delete"]
        XCTAssertTrue(watch.exists && watched.exists && delete.exists, "Watch, Watched and Delete")
        XCTAssertFalse(app.buttons["recording.findBreaks"].exists, "Find breaks is gone")
        oneWidth([watch, watched, delete])
        attach(app, "recording-view")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["recordings.featured"].waitForExistence(timeout: 5), "Menu did not go back to the tab")
    }

    /// 1.5.0 (R1, R4): the banner is Watch · Watched · Details · Delete, one width, words only. Watch on the Continue
    /// recording (partly watched) opens the centred card with Resume focused; Back closes it and focus is on Watch again.
    /// Watched marks it watched (the label reads Unwatched, and it leaves Continue). Before: Resume · Start again ·
    /// Details · Delete with icons, and the player asked.
    @MainActor
    func testTheBannerWatchesAsksAndMarksWatched() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launch()
        let watch = app.buttons["recordings.featured.play"]
        XCTAssertTrue(watch.waitForExistence(timeout: 10), "no Watch on the banner")
        let watched = app.buttons["recordings.featured.watched"]
        let details = app.buttons["recordings.featured.details"]
        let delete = app.buttons["recordings.featured.delete"]
        XCTAssertEqual(watch.label, "Watch The Headlines")
        XCTAssertEqual(watched.label, "Mark as watched")
        oneWidth([watch, watched, details, delete])
        XCTAssertFalse(app.buttons["recordings.featured.startAgain"].exists, "Start again moved into the card")
        // The tab opens on its filters (as before 1.5.0): moved to Watch the way the card test moves to its card.
        for _ in 0..<12 where !watch.hasFocus {
            let at = focused(app).frame, to = watch.frame
            XCUIRemote.shared.press(abs(at.midY - to.midY) > 40 ? (at.midY < to.midY ? .down : .up)
                                    : (at.midX < to.midX ? .right : .left))
            for _ in 0..<10 where !watch.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(watch.hasFocus, "focus never reached Watch: \(focused(app).identifier)")

        XCUIRemote.shared.press(.select)
        let resume = app.buttons["watch.ask.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5), "Watch on a partly watched recording did not ask")
        XCTAssertTrue(app.buttons["watch.ask.startAgain"].exists)
        XCTAssertTrue(resume.label.hasPrefix("Resume from "), resume.label)
        XCTAssertTrue(waitUntil { resume.hasFocus }, "Resume is not focused")
        attach(app, "watch-ask-card")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !resume.exists }, "Back did not close the card")
        XCTAssertTrue(waitUntil { watch.hasFocus }, "focus did not go back to Watch")

        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil { watched.hasFocus }, "Right from Watch did not reach Watched")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil { !app.descendants(matching: .any)["recordings.featured"].label.hasPrefix("The Headlines") },
                      "a recording marked watched stays in Continue")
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
