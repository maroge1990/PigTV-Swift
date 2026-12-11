import XCTest

#if os(tvOS)
/// Build 2, D11 (M1 option C): a tab switch pushes whole pages; fast hops are retargeted, never stacked. Two tab changes
/// within 0.2 s end with exactly one page on screen, never more than two show on the way, and the corner pig and the tab
/// bar never move. The app's DEBUG probe (PIGTV_UI_TEST_TABPUSH=1, `TabPushProbe`) counts the tab pages in the window plus
/// a push's snapshot.
final class TabPushUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The probe's page count ("pages N pushes M").
    private func pages(_ probe: XCUIElement) -> Int? {
        guard probe.exists else { return nil }
        let parts = probe.label.split(separator: " ")
        return parts.count > 1 && parts[0] == "pages" ? Int(parts[1]) : nil
    }

    private func pushes(_ probe: XCUIElement) -> Int? {
        let parts = probe.label.split(separator: " ")
        return parts.count > 3 ? Int(parts[3]) : nil
    }

    @MainActor
    func testTwoTabChangesWithinAFifthOfASecondEndWithOnePageOnScreen() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_TABPUSH"] = "1"
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Sport"].waitForExistence(timeout: 15))
        let corner = app.descendants(matching: .any)["page.cornerMark"]
        XCTAssertTrue(corner.waitForExistence(timeout: 15), "no corner pig")
        XCTAssertTrue(waitUntil(5) { corner.label == "Sport" }, "the fixture opens on Sport")
        let probe = app.staticTexts["debug.tabPush"]
        XCTAssertTrue(probe.waitForExistence(timeout: 5), "no push probe")
        Thread.sleep(forTimeInterval: 1.5) // the first page settles
        let pig = corner.frame
        let bar = app.tabBars.firstMatch.frame
        let start = Date()
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        let gap = Date().timeIntervalSince(start)
        print(String(format: "TABPUSH two presses %.0f ms apart", gap * 1000))
        var most = 0
        let watch = Date().addingTimeInterval(0.6)
        while Date() < watch {
            if let count = pages(probe) { most = max(most, count) }
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertLessThanOrEqual(most, 2, "more than the outgoing and incoming page showed: \(most)")
        XCTAssertTrue(waitUntil(5) { corner.label == "Recordings" && self.pages(probe) == 1 },
                      "two switches did not end with one page on Recordings: \(corner.label), \(probe.label)")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(pages(probe), 1, "a page was left on screen: \(probe.label)")
        XCTAssertGreaterThanOrEqual(pushes(probe) ?? 0, 1, "no push ran (the system's switch?): \(probe.label)")
        XCTAssertEqual(corner.frame, pig, "the corner pig moved")
        XCTAssertEqual(app.tabBars.firstMatch.frame.midY, bar.midY, accuracy: 1, "the tab bar moved")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tab-push-two-hops"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
#endif
