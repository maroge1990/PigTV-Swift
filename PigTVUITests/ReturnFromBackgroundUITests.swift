import XCTest

/// A return from the background shows PigTV exactly where it was left (Mark, 19 Nov 2026, reversing Apple 320's reset):
/// the same tab and page, no splash. Only a cold launch plays the splash. PIGTV_UI_TEST_LAUNCH=home: the real start-up
/// path (ContentView) with a saved sign-in that lands on the fixture. On Apple 320-324 the return replayed the splash and
/// went back to Sport, so this fails there.
final class ReturnFromBackgroundUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        // Removes the fixture's saved sign-in (LaunchFixture.clear).
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_LAUNCH"] = "clear"
        app.launch()
        app.terminate()
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        // The Mac gate's --shots: the screens come back with the run (T3 evidence).
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func headerTitle(_ app: XCUIApplication) -> String? {
        #if os(tvOS)
        // Build 2 (D2): no header row on the Apple TV; the corner pig names the shown tab (its DEBUG stand-in).
        let corner = app.descendants(matching: .any)["page.cornerMark"]
        return corner.exists ? corner.label : nil
        #else
        let title = app.descendants(matching: .any).matching(identifier: "page.header.title")
            .allElementsBoundByIndex.first { $0.isHittable }
        // #455: iPad Settings has no header row either (its menu and page are two columns, #227); its menu (About, always
        // shown) stands for it. Asked first: the Sport tab stays in the hierarchy (its pig exists) while Settings is shown.
        if title == nil, UIDevice.current.userInterfaceIdiom == .pad, app.buttons["settings.menu.about"].firstMatch.isHittable {
            return "Settings"
        }
        // 1.8.0 (A3): the iPad Sport home has no header row; its pig on the tab line stands for it.
        if title == nil, UIDevice.current.userInterfaceIdiom == .pad, app.descendants(matching: .any)["sport.pad.pig"].exists {
            return "Sport"
        }
        return title?.label
        #endif
    }

    #if os(tvOS)
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }
    #endif

    /// Leaves the opening tab for Settings.
    private func openSettings(_ app: XCUIApplication) {
        #if os(tvOS)
        let bar = app.tabBars.firstMatch
        for _ in 0..<10 {
            let frame = focused(app).frame
            if focused(app).exists, frame.maxY <= bar.frame.maxY + 1, frame.height > 0 { break }
            XCUIRemote.shared.press(.up)
        }
        // Right until Settings is shown (build 2, D5: Search sits before it on the Apple TV).
        for _ in 0..<6 where headerTitle(app) != "Settings" {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(3) { self.headerTitle(app) != nil }
            Thread.sleep(forTimeInterval: 0.7) // the push (0.5 s)
        }
        #else
        // The iPad draws its tabs at the top, not as a tab bar.
        let tab = app.tabBars.buttons["Settings"].firstMatch
        (tab.exists ? tab : app.buttons["Settings"].firstMatch).tap()
        #endif
    }

    /// The Home button sends PigTV to the background (the TV's or the device's home screen), then PigTV comes back.
    private func goToTheBackgroundAndBack(_ app: XCUIApplication) {
        #if os(tvOS)
        XCUIRemote.shared.press(.home)
        #else
        XCUIDevice.shared.press(.home)
        #endif
        // XCUIApplication.state kept saying runningForeground here although the home screen was up (the run's screen
        // recording shows it), so the test gives the system time instead of asking.
        sleep(3)
        app.activate()
    }

    @MainActor func testAReturnFromTheBackgroundKeepsThePageAndPlaysNoSplash() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_LAUNCH"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let splash = app.otherElements["Starting PigTV"]
        XCTAssertTrue(waitUntil(20) { !splash.exists && self.headerTitle(app) == "Sport" }, "the cold launch lands on Sport")

        openSettings(app)
        let onSettings = waitUntil(10) { self.headerTitle(app) == "Settings" }
        attach(app, "return-1-left-on-settings")
        XCTAssertTrue(onSettings, "on Settings before leaving (\(self.headerTitle(app) ?? "none"))")

        goToTheBackgroundAndBack(app)
        // The splash's hand-off would take 3.2 s: watch past it, polling, so a splash that appears at all is caught.
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            XCTAssertFalse(splash.exists, "no splash on a return from the background")
            Thread.sleep(forTimeInterval: 0.2)
        }
        attach(app, "return-2-back")
        XCTAssertTrue(waitUntil(10) { self.headerTitle(app) == "Settings" },
                      "back in front, still on the page that was left, not the opening tab (\(self.headerTitle(app) ?? "none"))")
    }
}
