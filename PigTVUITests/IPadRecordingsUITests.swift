import XCTest

// 1.8.0 (#387, SPEC-1.8.0 D): on the 11-inch iPad upright the Recordings hero squeezed its buttons until a label wrapped
// one letter a line. Each button keeps one line: the row falls back to two rows, then a column, before a label wraps.
final class IPadRecordingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }
    #endif

    /// #387: on the 11-inch upright the Recordings hero's buttons keep one line each (Resume broke one letter a line).
    @MainActor
    func testRecordingsHeroButtonsKeepOneLine() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-recordings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let any = app.descendants(matching: .any)
        let featured = any["recordings.featured"]
        XCTAssertTrue(featured.waitForExistence(timeout: 15), "the hero")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "387-recordings-hero-\(device)-portrait")
        for id in ["recordings.featured.play", "recordings.featured.details", "recordings.featured.delete"] {
            let button = any[id]
            guard button.exists else { continue }
            XCTAssertLessThan(button.frame.height, 60, "\(id): one line (it was one letter a line)")
            XCTAssertGreaterThan(button.frame.width, 44, "\(id): A6, a touch target")
            XCTAssertLessThanOrEqual(button.frame.maxX, app.windows.firstMatch.frame.maxX, "\(id): on screen")
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
