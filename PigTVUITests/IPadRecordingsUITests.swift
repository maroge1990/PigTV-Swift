import XCTest

// 1.11.0 (iPad parity, SPEC-1.11.0 R1-R7, T2): the iPad Recordings page has no banner; a row opens the recording card
// with its four one-width buttons; "All N scheduled ›" opens the Scheduled card. Run at 13-inch landscape and 11-inch
// portrait (each test turns the device to both). Offline fixture (PIGTV_UI_TEST_SCREEN=tab-recordings), no provider.
// T3: each step saves a screenshot (attachments, and PIGTV_SCREENSHOT_DIR when set).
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

    private func launch(_ orientation: UIDeviceOrientation, card: String? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if let card { app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_CARD"] = card }
        app.launch()
        return app
    }

    private func name(_ orientation: UIDeviceOrientation) -> String { orientation == .portrait ? "portrait" : "landscape" }
    #endif

    /// R1, R2: no banner; Continue holds the part-watched recordings above Latest; Coming up is on the same screen.
    @MainActor
    func testNoBannerAndContinueAboveLatest() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = launch(orientation)
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["recordings.pad"].waitForExistence(timeout: 15), "the iPad page")
            XCTAssertTrue(any["recordings.continue"].waitForExistence(timeout: 10), "Continue")
            XCTAssertFalse(any["recordings.featured"].exists, "R1: no banner")
            let rows = app.buttons.matching(identifier: "recordings.row")
            XCTAssertGreaterThan(rows.count, 2, "Continue and Latest rows")
            XCTAssertLessThan(any["recordings.continue"].frame.maxY, any["recordings.latest"].frame.minY + 1, "Continue above Latest")
            XCTAssertEqual(rows.element(boundBy: 0).frame.height, 116, accuracy: 1, "R2: the TV's 116 pt row")
            XCTAssertTrue(any["recordings.comingUp"].exists, "Coming up")
            XCTAssertLessThanOrEqual(any["recordings.comingUp"].frame.maxY, app.windows.firstMatch.frame.maxY, "one screen")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1110-recordings-\(device)-\(name(orientation))")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R6 (and #387 at the 11-inch upright): tapping a row opens the recording card with four one-width buttons, each one
    /// line.
    @MainActor
    func testRowOpensRecordingCardWithFourOneWidthButtons() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = launch(orientation)
            let any = app.descendants(matching: .any)
            let continueRow = any["recordings.continue"].buttons["recordings.row"].firstMatch
            XCTAssertTrue(continueRow.waitForExistence(timeout: 15), "a Continue row")
            continueRow.tap()
            XCTAssertTrue(any["recording.card"].waitForExistence(timeout: 5), "the recording card")
            let ids = ["recording.card.watch", "recording.card.watched", "recording.card.download", "recording.card.delete"]
            let buttons = ids.map { any[$0] }
            for (id, button) in zip(ids, buttons) { XCTAssertTrue(button.exists, "\(id)") }
            let width = buttons[0].frame.width
            for (id, button) in zip(ids, buttons) {
                XCTAssertEqual(button.frame.width, width, accuracy: 1, "\(id): one width")
                XCTAssertLessThan(button.frame.height, 60, "\(id): one line")
                XCTAssertLessThanOrEqual(button.frame.maxX, app.windows.firstMatch.frame.maxX, "\(id): on screen")
            }
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1110-recording-card-\(device)-\(name(orientation))")
            any["pad.card.outside"].coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recording.card"].waitForNonExistence(timeout: 5), "a tap outside closes it")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R4, R7: "All N scheduled ›" is a link, and opens the Scheduled card (Coming up, Rules, Needs attention).
    @MainActor
    func testAllScheduledOpensTheScheduledCard() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = launch(orientation)
            let any = app.descendants(matching: .any)
            let link = any["recordings.comingUp.all"]
            XCTAssertTrue(link.waitForExistence(timeout: 15), "All N scheduled ›")
            XCTAssertLessThan(link.frame.height, 50, "a link, not a tile")
            link.tap()
            XCTAssertTrue(any["scheduled.card"].waitForExistence(timeout: 5), "the Scheduled card")
            let begins = { (text: String) in app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", text)).count > 0 }
            XCTAssertTrue(begins("Coming up"), "Coming up")
            XCTAssertTrue(begins("Recording rules"), "Rules")
            XCTAssertTrue(begins("Needs attention"), "Needs attention")
            XCTAssertLessThanOrEqual(any["pad.card"].frame.maxY, app.windows.firstMatch.frame.maxY, "inside the screen")
            Thread.sleep(forTimeInterval: 1)
            attach(app, "1110-scheduled-card-\(device)-\(name(orientation))")
            // Codex r1 (high): a removal closes the card so its Undo is on screen before it commits.
            let remove = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'rules.remove.'")).firstMatch
            XCTAssertTrue(remove.exists, "a rule's Remove")
            remove.tap()
            XCTAssertTrue(any["scheduled.card"].waitForNonExistence(timeout: 5), "the card closes")
            XCTAssertTrue(any["undo.toast"].waitForExistence(timeout: 5), "Undo is on screen")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
