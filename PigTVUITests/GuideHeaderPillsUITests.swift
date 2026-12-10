import XCTest

#if os(tvOS)
/// #377: the TV Guide's header pills do not fit one row (twenty-odd categories, one name wider than the row), so they
/// wrap, nothing clipped or slid, and the focus engine treats them as a grid. At most two rows (Codex high on 499): past
/// them a More pill opens a list of every category, and the chosen one always shows. The remote reaches every pill shown
/// (Right and Left along a row, Down and Up between rows), Right at the end of the top row and from the last pill (More)
/// goes to Search and Left from Search comes back, Up from the top row reaches the tab bar, Down from the bottom row the
/// day strip, and Up from the day strip the chosen pill. The long name is cut short on screen and whole for VoiceOver.
final class GuideHeaderPillsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// `filter`: the Guide starts on it, stored as a choice (so a category chosen through More in one test never carries
    /// into the next). `categories`: only the first n "Category" ones and no long name (two rows, no More).
    private func launch(filter: String = "all", many: Bool = false, categories: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = filter
        if let categories {
            app.launchEnvironment["PIGTV_UI_TEST_CATEGORY_COUNT"] = "\(categories)"
        } else {
            app.launchEnvironment["PIGTV_UI_TEST_VERY_LONG_CATEGORY"] = "1"
        }
        if many { app.launchEnvironment["PIGTV_UI_TEST_MANY_CATEGORIES"] = "1" }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].waitForExistence(timeout: 15))
        for _ in 0..<3 where !app.tabBars.buttons["TV Guide"].hasFocus {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(2) { app.tabBars.buttons["TV Guide"].hasFocus }
        }
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].hasFocus, "could not reach the TV Guide tab")
        XCTAssertTrue(app.buttons["guide.filter.all"].waitForExistence(timeout: 15), "no header pills")
        if let categories {
            XCTAssertTrue(app.buttons["guide.filter.1:review-\(categories)"].waitForExistence(timeout: 15), "the categories never came")
        } else {
            XCTAssertTrue(app.buttons[Self.more].waitForExistence(timeout: 15), "the categories never came (no More)")
        }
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

    private static let more = "guide.filter.more"

    /// A pill's row, by its middle (the focused pill's lift moves its top, not its middle; rows are 78 apart).
    private static func row(_ frame: CGRect) -> Int { Int((frame.midY / 39).rounded()) }

    /// The pills shown, top row first, left to right (More last).
    private func shownPills(_ app: XCUIApplication) -> [(id: String, frame: CGRect)] {
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.filter.'"))
        return query.allElementsBoundByIndex.map { ($0.identifier, $0.frame) }
            .sorted { (Self.row($0.frame), $0.frame.minX) < (Self.row($1.frame), $1.frame.minX) }
    }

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
        for _ in 0..<6 where !focusedID(app).hasPrefix("guide.day.") { _ = press(app, .down) }
        XCTAssertTrue(focusedID(app).hasPrefix("guide.day."), "Down never reached the day strip: \(focusedID(app))")
    }

    /// Down to the day strip, then Up to the chosen pill.
    private func upFromTheDayStrip(_ app: XCUIApplication) -> String? {
        downToTheDayStrip(app)
        return press(app, .up)
    }

    /// The focused pill is whole on screen: right of the title, left of Search.
    private func assertFocusedPillShows(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pill = focused(app).frame
        let title = app.staticTexts["page.header.title"].frame, search = app.buttons["page.header.search"].frame
        let slack: CGFloat = 12 // the focus lift
        XCTAssertGreaterThanOrEqual(pill.minX, title.maxX - slack, "\(focusedID(app)) starts under the title", file: file, line: line)
        XCTAssertLessThanOrEqual(pill.maxX, search.minX + slack, "\(focusedID(app)) runs under Search", file: file, line: line)
    }

    /// Two rows of pills, More last, and under them the day strip and the grid, on screen and hittable.
    private func assertTwoRowsAndThePageOnScreen(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pills = shownPills(app)
        let rows = Set(pills.map { Self.row($0.frame) })
        XCTAssertEqual(rows.count, 2, "the pills are in \(rows.count) rows: \(pills.map(\.id))", file: file, line: line)
        XCTAssertEqual(pills.last?.id, Self.more, "More is the last pill: \(pills.map(\.id))", file: file, line: line)
        let lowest = pills.map(\.frame.maxY).max() ?? 0
        let screen = app.windows.firstMatch.frame
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.day.'")).firstMatch
        XCTAssertTrue(day.exists && day.isHittable, "the day strip is not hittable", file: file, line: line)
        XCTAssertGreaterThanOrEqual(day.frame.minY, lowest, "the day strip sits under the pills (\(day.frame) vs \(lowest))",
                                    file: file, line: line)
        let grid = app.collectionViews["guide.grid"]
        XCTAssertTrue(grid.exists && grid.isHittable, "the grid is not hittable", file: file, line: line)
        XCTAssertLessThan(grid.frame.minY + 200, screen.maxY, "the grid is pushed off the screen (\(grid.frame))", file: file, line: line)
    }

    /// The long pill, focused: its whole name for VoiceOver, its width capped inside the row.
    private func assertTheLongPillIsCutShort(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pill = focused(app)
        XCTAssertTrue(pill.label.hasPrefix("A Category Name From The Server So Long")
                      && pill.label.hasSuffix("Nothing Else Beside It In That Row"),
                      "the long pill keeps its whole name for VoiceOver: \(pill.label)", file: file, line: line)
        let row = app.buttons["page.header.search"].frame.minX - app.staticTexts["page.header.title"].frame.maxX
        XCTAssertLessThanOrEqual(pill.frame.width, row, "the long pill is capped inside the row", file: file, line: line)
    }

    /// From All (focused), the shown pills as a grid: each row walked with Right (and back with Left), the next row entered
    /// with Down. Every shown pill is reached; Right at the end of the top row and from the last pill (More) goes to
    /// Search, and Left from Search comes back into the pills.
    private func assertEveryShownPillIsReachable(_ app: XCUIApplication, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let pills = shownPills(app).map(\.id)
        var visited: Set<String> = [], rows: [[String]] = [], searchFromTheTopRow = false, searchFromTheLast = false
        var rowStart = focusedID(app)
        for _ in 0..<pills.count {
            let rowY = focused(app).frame.midY
            var row = [rowStart]
            assertFocusedPillShows(app, file, line)
            while let next = press(app, .right), row.count <= pills.count {
                guard next.hasPrefix("guide.filter."), abs(focused(app).frame.midY - rowY) < 20 else {
                    if next == "page.header.search", row.last == pills.last {
                        searchFromTheLast = true // pigRootLastPill
                    } else if next == "page.header.search" {
                        XCTAssertTrue(rows.isEmpty, "Right from the end of a lower row went to Search (row \(row))", file: file, line: line)
                        searchFromTheTopRow = true
                        let back = press(app, .left)
                        XCTAssertTrue(back?.hasPrefix("guide.filter.") == true, "Left from Search reaches the pills: \(back ?? "stayed")",
                                      file: file, line: line)
                    } else if next.hasPrefix("guide.filter.") {
                        visited.insert(next) // reached too, though off the row
                    }
                    break
                }
                row.append(next)
                assertFocusedPillShows(app, file, line)
            }
            rows.append(row)
            visited.formUnion(row)
            if searchFromTheLast { break } // the last pill's row: the walk is done
            for _ in 0..<(pills.count + 1) where focusedID(app) != rowStart { _ = press(app, .left) }
            XCTAssertEqual(focusedID(app), rowStart, "Left did not walk back to the row's first pill (rows \(rows))", file: file, line: line)
            guard let below = press(app, .down), below.hasPrefix("guide.filter.") else { break }
            let belowY = focused(app).frame.midY
            XCTAssertGreaterThan(belowY, rowY + 20, "Down from \(rowStart) did not go to a lower row: \(below)", file: file, line: line)
            // Down lands on the pill under the one it left: Left to the new row's first pill, where its walk starts.
            rowStart = below
            while let left = press(app, .left), left.hasPrefix("guide.filter."), abs(focused(app).frame.midY - belowY) < 20,
                  !visited.contains(left) {
                rowStart = left
            }
            if focusedID(app) != rowStart {
                for _ in 0..<(pills.count + 1) where focusedID(app) != rowStart { _ = press(app, .right) }
            }
            XCTAssertEqual(focusedID(app), rowStart, "lost the row's first pill (rows \(rows))", file: file, line: line)
        }
        XCTAssertTrue(searchFromTheTopRow, "Right at the end of the top row never reached Search (rows \(rows))", file: file, line: line)
        XCTAssertTrue(searchFromTheLast, "Right from the last pill never reached Search (rows \(rows))", file: file, line: line)
        let missing = Set(pills).subtracting(visited)
        XCTAssertTrue(missing.isEmpty, "pills the remote never reached: \(missing.sorted()) (rows \(rows))", file: file, line: line)
    }

    @MainActor
    func testTheRemoteReachesEveryShownPillInTwoRows() {
        let app = launch()
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all", "Up from the day strip lands on the chosen pill (All)")
        assertTwoRowsAndThePageOnScreen(app)
        attach(app, "guide-pills-wrap")
        assertEveryShownPillIsReachable(app)
    }

    @MainActor
    func testUpFromATopRowPillReachesTheTabBar() {
        let app = launch()
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all")
        XCTAssertEqual(press(app, .right), "guide.filter.favourites", "Right from All")
        assertUpReachesTheTabBar(app)
    }

    @MainActor
    func testUpBetweenThePillRowsFromAChosenPillOnTheLowerRow() {
        let app = launch(filter: "1:review-16") // hidden behind More unless chosen: it takes the last place
        let chosen = "guide.filter.1:review-16"
        XCTAssertEqual(upFromTheDayStrip(app), chosen, "Up from the day strip lands on the chosen pill")
        let top = app.buttons["guide.filter.all"].frame, lower = app.buttons[chosen].frame
        XCTAssertGreaterThan(lower.minY, top.maxY, "the chosen pill is on the lower row (\(lower) vs \(top))")
        assertTwoRowsAndThePageOnScreen(app)

        let above = press(app, .up)
        XCTAssertTrue(above?.hasPrefix("guide.filter.") == true, "Up from the lower row stays in the pills: \(above ?? "stayed")")
        XCTAssertLessThan(focused(app).frame.midY, lower.minY, "Up goes to the row above") // midY: the focus lift
    }

    @MainActor
    func testDownFromTheBottomPillRowReachesTheDayStrip() {
        let app = launch(filter: "1:review-16")
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-16")
        let strip = press(app, .down)
        XCTAssertTrue(strip?.hasPrefix("guide.day.") == true, "Down from the bottom pill row reaches the day strip: \(strip ?? "stayed")")
    }

    @MainActor
    func testTheLongNameIsCutShortAndWholeForVoiceOver() {
        let app = launch(filter: "1:review-wide")
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-wide", "Up from the day strip lands on the long pill")
        assertTheLongPillIsCutShort(app)
        assertTwoRowsAndThePageOnScreen(app)
    }

    /// Eighty-odd categories: two rows and More; More's list chooses a hidden one, which then shows, chosen.
    @MainActor
    func testMoreChoosesAHiddenCategory() {
        let app = launch(many: true)
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all")
        assertTwoRowsAndThePageOnScreen(app)
        attach(app, "guide-pills-more")
        let hidden = "guide.filter.1:review-12"
        XCTAssertFalse(app.buttons[hidden].exists, "Category 12 shows already: the fixture no longer hides it")
        assertEveryShownPillIsReachable(app)
        XCTAssertEqual(focusedID(app), "page.header.search", "the walk ends on Search (Right from More)")

        // Left from Search along the top row to All, Down to the lower row's first pill, Right along it to More (Down
        // from the top row's right end has no pill under it: it goes to the panel)
        for _ in 0..<20 where focusedID(app) != "guide.filter.all" { _ = press(app, .left) }
        XCTAssertEqual(focusedID(app), "guide.filter.all")
        _ = press(app, .down)
        for _ in 0..<20 where focusedID(app) != Self.more { _ = press(app, .right) }
        XCTAssertEqual(focusedID(app), Self.more, "could not reach More")
        XCTAssertEqual(focused(app).label, "More categories")
        XCUIRemote.shared.press(.select)
        let picker = app.buttons["guide.category.1:review-12"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "More did not open the category list")
        attach(app, "guide-pills-more-picker")
        let isTwelve = { self.focusedID(app) == "guide.category.1:review-12" || self.focused(app).label == "Category 12" }
        for _ in 0..<40 where !isTwelve() { XCUIRemote.shared.press(.down); _ = waitUntil(1) { isTwelve() } }
        XCTAssertTrue(isTwelve(), "Down never reached Category 12 in the list: \(focusedID(app)) \(focused(app).label)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { !picker.exists }, "choosing did not close the list")
        XCTAssertTrue(app.buttons[hidden].waitForExistence(timeout: 5), "the chosen category does not show as a pill")
        XCTAssertTrue(app.buttons[hidden].isSelected, "the chosen category's pill is not marked chosen")
        assertTwoRowsAndThePageOnScreen(app)

        // Menu closes the list with no change
        downToTheDayStrip(app)
        XCTAssertEqual(press(app, .up), hidden, "Up from the day strip lands on the newly chosen pill")
        for _ in 0..<20 where focusedID(app) != Self.more { _ = press(app, .right) }
        XCTAssertEqual(focusedID(app), Self.more)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "More did not open the list again")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !picker.exists }, "Menu did not close the list")
        XCTAssertTrue(app.buttons[hidden].isSelected, "Menu changed the chosen category")

        // Up from a top-row pill reaches the tab bar
        downToTheDayStrip(app)
        _ = press(app, .up)
        for _ in 0..<3 where focused(app).frame.midY > app.buttons["guide.filter.all"].frame.maxY { _ = press(app, .up) }
        XCTAssertTrue(focusedID(app).hasPrefix("guide.filter."), "not on a top-row pill: \(focusedID(app))")
        assertUpReachesTheTabBar(app)
    }

    /// Codex round 2 on 494-500: More beside a long chosen name sits over the display-only panel, right of the day strip;
    /// Down from it still lands on a day chip (the band is one focus section).
    @MainActor
    func testDownFromMoreBesideTheLongNameReachesTheDayStrip() {
        let app = launch(filter: "1:review-wide")
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.1:review-wide")
        XCTAssertEqual(press(app, .right), Self.more, "Right from the long pill goes to More")
        let strip = press(app, .down)
        XCTAssertTrue(strip?.hasPrefix("guide.day.") == true, "Down from More reaches the day strip: \(strip ?? "stayed")")
    }

    /// Two rows and no More: Down from the bottom row's rightmost pill lands on a day chip.
    @MainActor
    func testDownFromTheRightmostBottomPillWithoutMoreReachesTheDayStrip() {
        let app = launch(categories: 6)
        XCTAssertEqual(upFromTheDayStrip(app), "guide.filter.all")
        let pills = shownPills(app)
        XCTAssertFalse(pills.contains { $0.id == Self.more }, "More shows: \(pills.map(\.id))")
        XCTAssertEqual(Set(pills.map { Self.row($0.frame) }).count, 2, "not two rows: \(pills.map(\.id))")
        let rightmost = pills.last!.id
        _ = press(app, .down)
        for _ in 0..<12 where focusedID(app) != rightmost { _ = press(app, .right) }
        XCTAssertEqual(focusedID(app), rightmost, "could not reach the bottom row's rightmost pill")
        let strip = press(app, .down)
        XCTAssertTrue(strip?.hasPrefix("guide.day.") == true, "Down from \(rightmost) reaches the day strip: \(strip ?? "stayed")")
    }
}
#endif
