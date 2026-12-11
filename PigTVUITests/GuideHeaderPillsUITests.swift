import XCTest

#if os(tvOS)
/// A17 (Mark, after #377): the TV Guide's categories are one line that scrolls left and right through every category, as
/// the Guide's chips did before round 53: no second row and no More. Build 2 (D2): no header row, so the line is the page's
/// first row at y 140 under the tab bar. The remote walks the whole line with Right (each focused pill scrolled into view,
/// whole on screen) and back with Left; Right from the last category stays or goes up to the tab bar (no Search pill); Up from the day strip
/// lands on the chosen category (scrolled into view, however far along it is), Down from a category reaches the day strip,
/// and Menu from the line goes to the tab bar (Up does not reach it: #377). A name wider than the screen is cut short on screen and whole for VoiceOver.
final class GuideHeaderPillsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// `filter`: the Guide starts on it, stored as a choice. `many`: eighty-odd categories (far past one screen's width).
    private func launch(filter: String = "all", many: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = filter
        app.launchEnvironment["PIGTV_UI_TEST_VERY_LONG_CATEGORY"] = "1"
        if many { app.launchEnvironment["PIGTV_UI_TEST_MANY_CATEGORIES"] = "1" }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].waitForExistence(timeout: 15))
        for _ in 0..<3 where !app.tabBars.buttons["TV Guide"].hasFocus {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(2) { app.tabBars.buttons["TV Guide"].hasFocus }
        }
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].hasFocus, "could not reach the TV Guide tab")
        XCTAssertTrue(app.buttons["guide.filter.all"].waitForExistence(timeout: 15), "no category pills")
        XCTAssertTrue(app.buttons["guide.filter.1:review-wide"].waitForExistence(timeout: 15), "the categories never came")
        return app
    }

    /// A screenshot to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    /// Presses `button` and waits for focus to leave `from` (nil: it stayed).
    private func press(_ app: XCUIApplication, _ button: XCUIRemote.Button) -> String? {
        let from = focusedID(app)
        XCUIRemote.shared.press(button)
        return waitUntil(2) { self.focusedID(app) != from } ? focusedID(app) : nil
    }

    private var pillQuery: NSPredicate { NSPredicate(format: "identifier BEGINSWITH 'guide.filter.'") }

    /// From the tab bar down to the day strip.
    private func downToTheDayStrip(_ app: XCUIApplication) {
        for _ in 0..<6 where !focusedID(app).hasPrefix("guide.day.") { _ = press(app, .down) }
        XCTAssertTrue(focusedID(app).hasPrefix("guide.day."), "Down never reached the day strip: \(focusedID(app))")
    }

    /// Down to the day strip, then Up to the chosen pill.
    private func upFromTheDayStrip(_ app: XCUIApplication) -> String? {
        downToTheDayStrip(app)
        return press(app, .up)
    }

    /// The focused pill is whole on screen, under the tab bar, and (given `row`) on the line's one row.
    private func assertFocusedPillShows(_ app: XCUIApplication, row: CGFloat? = nil,
                                        _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pill = focused(app).frame, screen = app.windows.firstMatch.frame
        let slack: CGFloat = 12 // the focus lift
        XCTAssertGreaterThanOrEqual(pill.minX, screen.minX - slack, "\(focusedID(app)) starts off the screen (\(pill))",
                                    file: file, line: line)
        XCTAssertLessThanOrEqual(pill.maxX, screen.maxX + slack, "\(focusedID(app)) runs off the screen (\(pill))",
                                 file: file, line: line)
        XCTAssertGreaterThan(pill.minY + slack, app.tabBars.firstMatch.frame.maxY,
                             "\(focusedID(app)) is not under the tab bar", file: file, line: line)
        if let row {
            XCTAssertEqual(pill.midY, row, accuracy: 4, "\(focusedID(app)) is not on the one line", file: file, line: line)
        }
    }

    /// One line: every pill the page holds on one row, with no More, and the day strip and grid under it.
    private func assertOneLine(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pills = app.buttons.matching(pillQuery).allElementsBoundByIndex.map { ($0.identifier, $0.frame) }
        XCTAssertFalse(pills.contains { $0.0 == "guide.filter.more" }, "a More pill shows", file: file, line: line)
        let rows = Set(pills.map { Int(($0.1.midY / 20).rounded()) })
        XCTAssertEqual(rows.count, 1, "the pills are in \(rows.count) rows: \(pills.map(\.0))", file: file, line: line)
        // D2: the line is the page's first row, at y 140 (the focused pill lifts above it; the others sit on it).
        // XCUITest's frame takes in the clear focus ring, 4 pt outside the pill: 136 for a pill whose top is at 140.
        XCTAssertEqual(pills.map(\.1.minY).max() ?? 0, 140 - 4, accuracy: 2, "the line does not start at y 140", file: file, line: line)
        XCTAssertFalse(app.buttons["page.header.search"].exists, "a header Search pill", file: file, line: line)
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.day.'")).firstMatch
        XCTAssertTrue(day.exists && day.isHittable, "the day strip is not hittable", file: file, line: line)
        let lowest = pills.map(\.1.maxY).max() ?? 0
        XCTAssertGreaterThanOrEqual(day.frame.minY, lowest, "the day strip sits under the pills", file: file, line: line)
        let grid = app.collectionViews["guide.grid"]
        XCTAssertTrue(grid.exists && grid.isHittable, "the grid is not hittable", file: file, line: line)
    }

    /// Right from All along the whole line to the last category (each whole on screen); Right there stays on it.
    @MainActor
    func testEveryCategoryIsOnOneLineThatScrolls() {
        let app = launch(many: true)
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all", "Up from the day strip lands on the chosen pill (All)")
        assertOneLine(app)
        attach(app, "guide-categories-one-line")
        let row = focused(app).frame.midY
        var walked = ["guide.filter.all"]
        while let next = press(app, .right), next.hasPrefix("guide.filter."), walked.count < 200 {
            walked.append(next)
            assertFocusedPillShows(app, row: row)
        }
        XCTAssertGreaterThan(walked.count, 40, "Right stopped part way along the line: \(walked.suffix(3))")
        XCTAssertTrue(walked.contains("guide.filter.1:review-12"), "Category 12 was never reached")
        // Build 2: Right from the last category stays on it or goes up to the tab bar (nothing lies to its right); never
        // down into the page.
        XCTAssertTrue(focusedID(app).hasPrefix("guide.filter.") || app.tabBars.buttons["TV Guide"].hasFocus,
                      "Right from the last category went to \(focusedID(app))")
        if !focusedID(app).hasPrefix("guide.filter.") { _ = press(app, .down) }
        attach(app, "guide-categories-end")
        assertOneLine(app)
    }

    /// From a chosen category far along the line, Left walks back to All, each pill shown.
    @MainActor
    func testLeftWalksBackAlongTheLine() {
        let app = launch(filter: "1:review-16", many: true)
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-16",
                       "Up from the day strip lands on the chosen pill, scrolled into view")
        assertFocusedPillShows(app)
        let row = focused(app).frame.midY
        for _ in 0..<40 where focusedID(app) != "guide.filter.all" {
            guard press(app, .left) != nil else { break }
            assertFocusedPillShows(app, row: row)
        }
        XCTAssertEqual(focusedID(app), "guide.filter.all", "Left never reached All")
    }

    /// D2: Menu from a category goes to the tab bar.
    @MainActor
    func testMenuFromTheLineGoesToTheTabBar() {
        let app = launch()
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all")
        XCTAssertEqual(press(app, .right), "guide.filter.favourites", "Right from All")
        // Build 2 (D2): the line is the page's first row, in a horizontal ScrollView; Up from its pills does not reach the
        // tab bar (the focus engine finds nothing above them; #377), so Menu is the way back to the tabs, as at any tab root.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { app.tabBars.buttons["TV Guide"].hasFocus },
                      "Menu from a category did not reach the tab bar: \(focusedID(app))")
    }

    @MainActor
    func testDownFromACategoryReachesTheDayStrip() {
        let app = launch(filter: "1:review-16", many: true)
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-16")
        let strip = press(app, .down)
        XCTAssertTrue(strip?.hasPrefix("guide.day.") == true, "Down from a category reaches the day strip: \(strip ?? "stayed")")
    }

    @MainActor
    func testTheLongNameIsCutShortOnScreenAndWholeForVoiceOver() {
        let app = launch(filter: "1:review-wide")
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-wide", "Up from the day strip lands on the long pill")
        let pill = focused(app)
        XCTAssertTrue(pill.label.hasPrefix("A Category Name From The Server So Long")
                      && pill.label.hasSuffix("Nothing Else Beside It In That Row"),
                      "the long pill keeps its whole name: \(pill.label)")
        assertFocusedPillShows(app)
        assertOneLine(app)
    }
}
#endif
