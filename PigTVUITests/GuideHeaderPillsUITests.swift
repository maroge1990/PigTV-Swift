import XCTest

#if os(tvOS)
/// #377: the TV Guide's header pills do not fit one row (twenty-odd categories, one name wider than the row), so they
/// wrap onto further rows, nothing clipped or slid, and the focus engine treats them as a grid. The remote reaches every
/// pill (Right and Left along a row, Down and Up between rows), Right at the end of the top row goes to Search and Left
/// from Search comes back, Up from the top row reaches the tab bar, Up from a lower row the row above, Down from the
/// bottom row the day strip, and Up from the day strip the chosen pill on a lower row. The long name is cut short on
/// screen and whole for VoiceOver.
final class GuideHeaderPillsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(filter: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_VERY_LONG_CATEGORY"] = "1"
        if let filter { app.launchArguments += ["-pigtv.guide.filter", filter] }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].waitForExistence(timeout: 15))
        for _ in 0..<3 where !app.tabBars.buttons["TV Guide"].hasFocus {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(2) { app.tabBars.buttons["TV Guide"].hasFocus }
        }
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].hasFocus, "could not reach the TV Guide tab")
        XCTAssertTrue(app.buttons["guide.filter.all"].waitForExistence(timeout: 15), "no header pills")
        XCTAssertTrue(app.buttons["guide.filter.1:review-16"].waitForExistence(timeout: 15), "the categories never came")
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

    /// The fixture's pills in order.
    private static let pills: [String] = (["all", "favourites", "sport", "1:movies", "1:news", "1:kids"]
        + (1...8).map { "1:review-\($0)" } + ["1:review-wide"] + (9...16).map { "1:review-\($0)" }).map { "guide.filter.\($0)" }

    /// Up from the focused pill reaches the tab bar.
    private func assertUpReachesTheTabBar(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let from = focusedID(app)
        XCUIRemote.shared.press(.up)
        let tabBar = app.tabBars.firstMatch.frame
        XCTAssertTrue(waitUntil(3) { self.focused(app).frame.maxY <= tabBar.maxY + 1 },
                      "Up from \(from) did not reach the tab bar: \(focusedID(app))", file: file, line: line)
    }

    /// From the tab bar down through the pill rows to the day strip.
    private func downToTheDayStrip(_ app: XCUIApplication) {
        for _ in 0..<10 where !focusedID(app).hasPrefix("guide.day.") { _ = press(app, .down) }
        XCTAssertTrue(focusedID(app).hasPrefix("guide.day."), "Down never reached the day strip: \(focusedID(app))")
    }

    /// Down to the day strip, then Up to the chosen pill.
    private func upFromTheDayStrip(_ app: XCUIApplication) -> String? {
        downToTheDayStrip(app)
        return press(app, .up)
    }

    /// The focused pill is whole on screen: right of the title, left of Search, above the day strip.
    private func assertFocusedPillShows(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pill = focused(app).frame
        let title = app.staticTexts["page.header.title"].frame, search = app.buttons["page.header.search"].frame
        let slack: CGFloat = 12 // the focus lift
        XCTAssertGreaterThanOrEqual(pill.minX, title.maxX - slack, "\(focusedID(app)) starts under the title", file: file, line: line)
        XCTAssertLessThanOrEqual(pill.maxX, search.minX + slack, "\(focusedID(app)) runs under Search", file: file, line: line)
    }

    /// The pills wrap: the last is on a lower row than the first, and the day strip sits below the lowest row.
    private func assertTheHeaderWraps(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let first = app.buttons[Self.pills.first!].frame, last = app.buttons[Self.pills.last!].frame
        XCTAssertGreaterThan(last.minY, first.maxY, "the pills did not wrap (first \(first), last \(last))", file: file, line: line)
        let lowest = Self.pills.map { app.buttons[$0].frame.maxY }.max() ?? 0
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.day.'")).firstMatch
        XCTAssertTrue(day.exists, "no day strip", file: file, line: line)
        XCTAssertGreaterThanOrEqual(day.frame.minY, lowest, "the day strip sits under the pills (\(day.frame) vs \(lowest))",
                                    file: file, line: line)
    }

    /// The long pill, focused: its whole name for VoiceOver, its width capped at the row's.
    private func assertTheLongPillIsCutShort(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pill = focused(app)
        XCTAssertTrue(pill.label.hasPrefix("A Category Name From The Server So Long")
                      && pill.label.hasSuffix("Nothing Else Beside It In That Row"),
                      "the long pill keeps its whole name for VoiceOver: \(pill.label)", file: file, line: line)
        let row = app.buttons["page.header.search"].frame.minX - app.staticTexts["page.header.title"].frame.maxX
        XCTAssertLessThanOrEqual(pill.frame.width, row, "the long pill is capped at the row's width", file: file, line: line)
    }

    /// The wrapped pills are a grid to the focus engine: each row is walked with Right (and back with Left), the next row
    /// entered with Down from the row's first pill. Every pill is reached; Right at the end of the top row goes to
    /// Search, and Left from Search comes back into the pills.
    @MainActor
    func testTheRemoteReachesEveryPillRowByRow() {
        let app = launch()
        let pills = Self.pills
        XCTAssertEqual(upFromTheDayStrip(app), pills[0], "Up from the day strip lands on the chosen pill (All)")
        assertTheHeaderWraps(app)
        attach(app, "guide-pills-wrap")

        var visited: Set<String> = [], rows: [[String]] = [], searchFromTheTopRow = false, searchFromTheLast = false
        var rowStart = pills[0]
        for _ in 0..<pills.count {
            let rowY = focused(app).frame.midY
            var row = [rowStart]
            if rowStart == "guide.filter.1:review-wide" { assertTheLongPillIsCutShort(app) }
            assertFocusedPillShows(app)
            // Right along the row, until Right leaves it (Search from the end of the top row and from the last pill) or
            // stays
            while let next = press(app, .right), row.count <= pills.count {
                guard next.hasPrefix("guide.filter."), abs(focused(app).frame.midY - rowY) < 20 else {
                    if next == "page.header.search", row.last == pills.last {
                        searchFromTheLast = true // pigRootLastPill
                    } else if next == "page.header.search" {
                        XCTAssertTrue(rows.isEmpty, "Right from the end of a lower row went to Search (row \(row))")
                        searchFromTheTopRow = true
                        let back = press(app, .left)
                        XCTAssertTrue(back?.hasPrefix("guide.filter.") == true, "Left from Search reaches the pills: \(back ?? "stayed")")
                    } else if next.hasPrefix("guide.filter.") {
                        visited.insert(next) // reached too, though off the row
                    }
                    break
                }
                row.append(next)
                assertFocusedPillShows(app)
                if next == "guide.filter.1:review-wide" { assertTheLongPillIsCutShort(app) }
            }
            rows.append(row)
            visited.formUnion(row)
            if searchFromTheLast { break } // the last pill's row: the walk is done
            // Left back to the row's first pill, then Down to the next row
            for _ in 0..<(pills.count + 1) where focusedID(app) != rowStart { _ = press(app, .left) }
            XCTAssertEqual(focusedID(app), rowStart, "Left did not walk back to the row's first pill (rows \(rows))")
            guard let below = press(app, .down), below.hasPrefix("guide.filter.") else { break }
            let belowY = focused(app).frame.midY
            XCTAssertGreaterThan(belowY, rowY + 20, "Down from \(rowStart) did not go to a lower row: \(below)")
            // Down lands on the pill under the one it left (the middle of a row under the long pill): Left to the new
            // row's first pill, where its walk starts.
            rowStart = below
            while let left = press(app, .left), left.hasPrefix("guide.filter."), abs(focused(app).frame.midY - belowY) < 20,
                  !visited.contains(left) {
                rowStart = left
            }
            if focusedID(app) != rowStart {
                for _ in 0..<(pills.count + 1) where focusedID(app) != rowStart { _ = press(app, .right) }
            }
            XCTAssertEqual(focusedID(app), rowStart, "lost the row's first pill (rows \(rows))")
        }
        XCTAssertTrue(searchFromTheTopRow, "Right at the end of the top row never reached Search (rows \(rows))")
        XCTAssertTrue(searchFromTheLast, "Right from the last pill never reached Search (rows \(rows))")
        let missing = Set(pills).subtracting(visited)
        XCTAssertTrue(missing.isEmpty, "pills the remote never reached: \(missing.sorted()) (rows \(rows))")
    }

    @MainActor
    func testUpFromATopRowPillReachesTheTabBar() {
        let app = launch()
        XCTAssertEqual(upFromTheDayStrip(app), Self.pills[0])
        XCTAssertEqual(press(app, .right), Self.pills[1], "Right from All")
        assertUpReachesTheTabBar(app)
    }

    @MainActor
    func testUpAndDownBetweenThePillRowsAndTheDayStrip() {
        let app = launch(filter: "1:review-6")
        let chosen = "guide.filter.1:review-6"
        XCTAssertEqual(upFromTheDayStrip(app), chosen, "Up from the day strip lands on the chosen pill")
        let top = app.buttons[Self.pills.first!].frame
        let lower = app.buttons[chosen].frame
        XCTAssertGreaterThan(lower.minY, top.maxY, "the chosen pill is on a lower row (\(lower) vs \(top))")

        let above = press(app, .up)
        XCTAssertTrue(above?.hasPrefix("guide.filter.") == true, "Up from a lower row stays in the pills: \(above ?? "stayed")")
        XCTAssertLessThan(focused(app).frame.midY, lower.minY, "Up goes to the row above") // midY: the focus lift
    }

    @MainActor
    func testDownFromTheBottomPillRowReachesTheDayStrip() {
        let app = launch(filter: "1:review-16")
        XCTAssertEqual(upFromTheDayStrip(app), Self.pills.last, "Up from the day strip lands on the chosen pill (the last)")
        let strip = press(app, .down)
        XCTAssertTrue(strip?.hasPrefix("guide.day.") == true, "Down from the bottom pill row reaches the day strip: \(strip ?? "stayed")")
    }
}
#endif
