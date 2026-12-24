import XCTest

#if os(tvOS)
/// Runs real remote commands against offline media and existing application screens.
final class BrandDepthUITests: XCTestCase {
    private func launch(_ screen: String, _ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = mode
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = "/private/tmp/pig-deep-media/review.mp4"
        if screen == "settings" { app.launchArguments = ["-pigtv.appearance", mode] }
        app.launch()
        return app
    }
    /// A screenshot to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
    private func shot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let native presentation and focus transitions settle.
        let image = app.screenshot()
        let a = XCTAttachment(screenshot: image); a.name = name; a.lifetime = .keepAlways; add(a)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("player-\(name).png"))
        }
    }
    private func value(_ element: XCUIElement) -> String { element.value as? String ?? "" }
    private func expect(_ element: XCUIElement, _ part: String) {
        XCTAssertTrue(NSPredicate(format: "value CONTAINS %@", part).evaluate(with: element), value(element))
    }
    private func requireMedia() throws {
        guard FileManager.default.fileExists(atPath: "/private/tmp/pig-deep-media/review.mp4") else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh before running player visual checks.")
        }
    }
    @MainActor
    func testLivePlayerOverlaysAndTrackSelectionInBothAppearances() throws {
        try requireMedia()
        for mode in ["light", "dark"] {
            let app = launch("player", mode)
            let surface = app.buttons["review.livePlayer"]
            XCTAssertTrue(surface.waitForExistence(timeout: 15))
            // Pause preserves the chrome while we inspect it.
            XCUIRemote.shared.press(.playPause)
            sleep(1)
            expect(surface, "info")
            shot(app, "live-info-\(mode)")
            // #58: the row is Pause, then Audio & subtitles.
            XCUIRemote.shared.press(.right)
            XCUIRemote.shared.press(.select)
            expect(surface, "tracks")
            shot(app, "live-tracks-\(mode)")
            let before = value(surface).components(separatedBy: "selected=").last
            XCUIRemote.shared.press(.down)
            XCUIRemote.shared.press(.select)
            XCTAssertNotEqual(value(surface).components(separatedBy: "selected=").last, before, "Track selection did not change")
            XCUIRemote.shared.press(.down)
            XCUIRemote.shared.press(.select)
            expect(surface, "subtitles.off")
            shot(app, "live-subtitles-off-\(mode)")
            XCUIRemote.shared.press(.down)
            XCUIRemote.shared.press(.select)
            XCTAssertFalse(value(surface).contains("subtitles.off"))
            shot(app, "live-tracks-selected-\(mode)")
            XCUIRemote.shared.press(.menu)
            expect(surface, "hidden")
            XCUIRemote.shared.press(.up)
            expect(surface, "channels")
            shot(app, "live-channels-\(mode)")
            let channel = value(surface)
            XCUIRemote.shared.press(.down)
            XCTAssertNotEqual(value(surface), channel, "Channel cursor did not move")
            shot(app, "live-channels-focus-\(mode)")
            XCUIRemote.shared.press(.menu)
            expect(surface, "hidden")
            XCUIRemote.shared.press(.right)
            expect(surface, "scrub")
            shot(app, "live-scrub-\(mode)")
            XCUIRemote.shared.press(.menu)
            expect(surface, "hidden")
            XCUIRemote.shared.press(.select)
            expect(surface, "info")
            app.terminate()
        }
    }
    @MainActor
    func testRecordingPlayerRemoteControlsInBothAppearances() throws {
        try requireMedia()
        for mode in ["light", "dark"] {
            let app = launch("recording-player", mode)
            let surface = app.buttons["review.recordingPlayer"]
            XCTAssertTrue(surface.waitForExistence(timeout: 15))
            XCUIRemote.shared.press(.playPause)
            expect(surface, "paused=true")
            shot(app, "recorded-info-\(mode)")
            XCUIRemote.shared.press(.up) // 1.4.1: the card opens on the bar; the buttons are above it
            XCUIRemote.shared.press(.right)
            XCUIRemote.shared.press(.select)
            expect(surface, "autoSkip=true")
            shot(app, "recorded-auto-skip-\(mode)")
            XCUIRemote.shared.press(.select) // auto-skip off, so the break prompt can be inspected
            expect(surface, "autoSkip=false")
            XCUIRemote.shared.press(.menu)
            expect(surface, "hidden")
            XCUIRemote.shared.press(.right)
            expect(surface, "scrub")
            shot(app, "recorded-scrub-\(mode)")
            XCUIRemote.shared.press(.menu)
            expect(surface, "hidden")
            expect(surface, "break=1")
            shot(app, "recorded-skip-break-prompt-\(mode)")
            XCUIRemote.shared.press(.select) // Hidden chrome: Select skips the current break.
            XCTAssertTrue(waitUntil { !value(surface).contains("break=1") }, "Skip break did not leave the break")
            expect(surface, "hidden")
            XCUIRemote.shared.press(.select)
            expect(surface, "info")
            app.terminate()
        }
    }
    private func focus(_ app: XCUIApplication, label: String) {
        focus(app, app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch, label)
    }
    private func focus(_ app: XCUIApplication, id: String) { focus(app, app.buttons[id], id) }
    private func focus(_ app: XCUIApplication, _ target: XCUIElement, _ label: String) {
        XCTAssertTrue(target.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<16 {
            if target.hasFocus { return }
            let current = app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
            let a = current.frame, b = target.frame
            if abs(a.midY - b.midY) > max(25, b.height / 2) {
                XCUIRemote.shared.press(a.midY < b.midY ? .down : .up)
            } else { XCUIRemote.shared.press(a.midX < b.midX ? .right : .left) }
            // A press lands asynchronously (a segmented control reports its new
            // focus late on a slow runner); judging the stale snapshot sent the
            // next press back the way it came.
            for _ in 0..<15 where !target.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(target.hasFocus, "Could not focus \(label): \(app.debugDescription)")
    }
    @MainActor
    func testSubmenuDialogsAndCancellationInBothAppearances() throws {
        for mode in ["light", "dark"] {
            var app = launch("record", mode)
            XCTAssertTrue(app.buttons["record.schedule"].waitForExistence(timeout: 10))
            shot(app, "record-options-\(mode)")
            // N5 (D-85; Codex review of 465, finding 1): the TV draws no Cancel; Menu closes the page, and focus goes
            // back to the programme's Record action that opened it.
            XCTAssertFalse(app.buttons["record.close"].exists, "no Cancel on the TV")
            XCTAssertFalse(app.buttons["Cancel"].exists, "no Cancel on the TV")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(waitUntil(5) { !app.buttons["record.schedule"].exists }, "Menu closes the Record page")
            let record = app.buttons["details.record"]
            XCTAssertTrue(record.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(waitUntil(5) { record.hasFocus }, "focus back on Record: \(app.debugDescription)")
            shot(app, "record-cancel-return-\(mode)")
            app.terminate()
            app = launch("recording", mode)
            focus(app, id: "recording.delete")
            XCUIRemote.shared.press(.select)
            // Apple 122 (D-44 point 9): Delete acts at once, with the 10 s Undo; nothing asks first.
            XCTAssertTrue(app.buttons["undo.toast.undo"].waitForExistence(timeout: 5))
            shot(app, "recording-delete-undo-\(mode)")
            XCUIRemote.shared.press(.select)
            XCTAssertFalse(app.buttons["undo.toast.undo"].waitForExistence(timeout: 2) && app.buttons["undo.toast.undo"].isHittable)
            XCTAssertTrue(app.buttons["recording.delete"].exists)
            app.terminate()
            app = launch("settings", mode)
            // #279 (Apple 201): Account's page opens on a press of its menu row, and focus moves into it.
            focus(app, id: "settings.menu.account")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["settings.account.signOut"].waitForExistence(timeout: 5), "the press did not open Account")
            focus(app, label: "Sign out")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["Stay signed in"].waitForExistence(timeout: 5))
            shot(app, "sign-out-confirmation-\(mode)")
            XCUIRemote.shared.press(.menu)
            // Menu answers Stay signed in: the row comes back (animated), still on Account's page.
            XCTAssertTrue(app.buttons["settings.account.signOut"].waitForExistence(timeout: 5), "Sign out is gone after Menu")
            app.terminate()
            app = launch("search", mode)
            XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
            XCUIRemote.shared.press(.select)
            shot(app, "search-keyboard-\(mode)")
            XCUIRemote.shared.press(.menu)
            shot(app, "search-keyboard-dismissed-\(mode)")
            // 1.12.0 (item 11): the TV's Search page has no Jump to (its Show guide went with it); the page stays.
            XCTAssertTrue(app.textFields.firstMatch.exists, "Menu dismissed the keyboard, not the page")
            XCTAssertFalse(app.buttons["Show guide"].exists, "no Jump to on the TV")
            app.terminate()
        }
    }

    @MainActor
    func testScheduledRecordingCancellationAndSettingsFooter() throws {
        for mode in ["light", "dark"] {
            let app = launch("recordings", mode)
            // 1.17.0 (Recordings › Recorded): Scheduled opens from the header's Scheduled pill (before: Coming up's All ›,
            // the column right of Latest).
            focus(app, id: "recordings.section.scheduled")
            XCUIRemote.shared.press(.select)
            shot(app, "recordings-scheduled-\(mode)")
            // 1.18.0 (Mock 21): a press on the booking opens its pop-up with one action (Skip this episode: 90 is the
            // series rule's), which acts at once with the 10 s Undo; Undo brings it back.
            focus(app, id: "scheduled.row.90")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["scheduled.option.skip"].waitForExistence(timeout: 5))
            shot(app, "booking-options-\(mode)")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["undo.toast.undo"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["scheduled.row.90"].exists)
            // Focus first, then the screenshot: on CI's runner the screenshot can take a large part of the 10 s.
            let undo = app.buttons["undo.toast.undo"]
            for _ in 0..<50 where !undo.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
            XCTAssertTrue(undo.hasFocus, "the toast's Undo has focus")
            shot(app, "schedule-cancel-undo-\(mode)")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["scheduled.row.90"].waitForExistence(timeout: 3))
            app.terminate()
            let settings = launch("settings", mode)
            // D-44 batch 6: Diagnostics is its own page beside the menu; #279 (Apple 201): a press opens it.
            focus(settings, id: "settings.menu.diagnostics")
            XCUIRemote.shared.press(.select)
            // 1.30.0: the page's rows are "Home screen row" and "Apple TV", the same labels as the menu's summary beside it
            // ("Home screen row: When PigTV last updated it"). Only the page's row carries a value of its own (Checking…,
            // Not updated yet, Updated …), so the check waits for that row and the summary's line can never meet it.
            let pageRow = settings.descendants(matching: .any).matching(NSPredicate(
                format: "label BEGINSWITH %@ AND NOT (label CONTAINS %@)", "Home screen row", "When PigTV last updated it")).firstMatch
            XCTAssertTrue(pageRow.waitForExistence(timeout: 5), "Diagnostics did not open: \(settings.debugDescription)")
            shot(settings, "settings-diagnostics-\(mode)")
            settings.terminate()
        }
    }

    @MainActor
    func testGuideCategoryFocusWhileScrollingInBothAppearances() throws {
        for mode in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
            app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = mode
            app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
            app.launch()
            // C-AB (1.2.0): the Category button opens the list card; Down walks its rows, which scroll.
            let button = app.buttons["guide.category"]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "no Category button")
            for _ in 0..<8 where !button.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { button.hasFocus } }
            XCTAssertTrue(button.hasFocus, "could not focus the Category button")
            shot(app, "category-focus-start-\(mode)")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["guide.filter.all"].waitForExistence(timeout: 5), "the list card did not open")
            let focused = app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
            for _ in 0..<12 { XCUIRemote.shared.press(.down); _ = waitUntil(1) { focused.label.hasPrefix("Category ") } }
            XCTAssertTrue(focused.label.hasPrefix("Category "), focused.label)
            shot(app, "category-focus-scrolled-\(mode)")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(waitUntil(3) { button.hasFocus }, "Menu did not close the card onto the Category button")
            shot(app, "category-focus-return-\(mode)")
            app.terminate()
        }
    }

    @MainActor
    func testPlaybackErrorFocusAndPairingCancellation() throws {
        try requireMedia()
        for mode in ["light", "dark"] {
            for screen in ["player-error", "recording-error"] {
                let app = launch(screen, mode)
                focus(app, label: "Try again")
                shot(app, "\(screen)-retry-focus-\(mode)")
                // Look review (N5): Menu closes a player on Apple TV; no page there draws a Close player.
                XCTAssertFalse(app.buttons["Close player"].exists, screen)
                app.terminate()
            }
            let app = launch("pairing", mode)
            focus(app, label: "Cancel pairing")
            shot(app, "pairing-code-\(mode)")
            XCUIRemote.shared.press(.select)
            XCTAssertFalse(app.buttons["Cancel pairing"].exists)
            // D-44 batch 6: cancelled, Sign in is back on its two tiles.
            XCTAssertTrue(app.buttons["signin.password"].waitForExistence(timeout: 5))
            shot(app, "pairing-cancel-return-\(mode)")
            app.terminate()
        }
    }

}
#endif
