import XCTest

/// #342 (Mark, 19 Nov 2026, TestFlight 324): the splash's pig lands on a page that is already still. The hand-off waits
/// until the opening page (Sport) has its first content, so when the splash goes the page is never its loading
/// placeholder. PIGTV_UI_TEST_LAUNCH=home is the real start-up path with a saved sign-in; PIGTV_UI_TEST_FRONT_DELAY makes the
/// Sport answer come 2 s after start-up, about 2.5 s into the splash (it would otherwise play from 0.6 s and be gone at
/// 3.2 s, on the placeholders: Apple 324). 1.6.2: the launch frame now holds until the page is in and the whole
/// animation (2.6 s) plays after it, so the delay is 2 s, not 3: the splash ends near 5.3 s, the cap (4 s past
/// start-up's end) near 7.1 s, and the 6.5 s bound stays between them.
final class SplashPageReadyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        // Removes the fixture's saved sign-in (LaunchFixture.clear).
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_LAUNCH"] = "clear"
        app.launch()
        app.terminate()
    }

    @MainActor func testTheSplashHandsOverOnlyOnceTheOpeningPageHasItsContent() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_LAUNCH"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_DELAY"] = "2"
        app.launch()
        let splash = app.otherElements["Starting PigTV"]
        XCTAssertTrue(splash.waitForExistence(timeout: 10), "the splash plays")
        let shown = Date()
        // The page under the splash is hidden from accessibility until the splash has gone: then it is checked at once.
        XCTAssertTrue(waitUntil(20) { !splash.exists }, "the splash hands over (it plays at the latest 4 s past start-up's end)")
        // The answer is in at about 2.5 s, so the splash ends near 5.3 s; waiting out the cap would end near 7.1 s.
        XCTAssertLessThan(Date().timeIntervalSince(shown), 6.5, "the splash went when the page was ready, not at the cap")
        let loading = app.descendants(matching: .any)["sport.front.loading"]
        XCTAssertFalse(loading.exists, "the splash handed over to the Sport page's placeholders")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "landed-on-content"; shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(tvOS)
    /// 1.4.1 (Mark, on 551): the splash's pig flew to the very top corner, not to where the corner pig sits. It lands on
    /// the corner pig's own frame, at once and after the tab bar has settled.
    @MainActor func testTheSplashPigLandsOnTheCornerPig() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_LAUNCH"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let splash = app.otherElements["Starting PigTV"]
        XCTAssertTrue(splash.waitForExistence(timeout: 10), "the splash plays")
        let began = Date()
        var shot = 0
        while Date().timeIntervalSince(began) < 5 {
            keep(XCUIScreen.main.screenshot(), String(format: "splash-%02d-%.2fs", shot, Date().timeIntervalSince(began)))
            shot += 1
        }
        let landed = app.descendants(matching: .any)["splash.landedAt"]
        XCTAssertTrue(landed.waitForExistence(timeout: 20), "the splash's pig flew")
        let corner = app.descendants(matching: .any)["page.cornerMark"]
        XCTAssertTrue(waitUntil(10) { corner.value as? String == "shown" }, "the corner pig shows")
        Thread.sleep(forTimeInterval: 1.5) // the tab bar has settled
        keep(XCUIScreen.main.screenshot(), "splash-settled")
        let at = landed.frame, pig = corner.frame
        print("SPLASH landed \(at) corner \(pig) bar \(app.tabBars.firstMatch.frame)")
        XCTAssertEqual(at.minX, pig.minX, accuracy: 1, "x: landed \(at), the corner pig \(pig)")
        XCTAssertEqual(at.midY, pig.midY, accuracy: 1, "y: landed \(at), the corner pig \(pig)")
        XCTAssertEqual(at.height, pig.height, accuracy: 1, "height: landed \(at), the corner pig \(pig)")
    }

    /// To the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
    @MainActor private func keep(_ screenshot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }
    #endif
}
