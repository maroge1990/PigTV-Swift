import XCTest

#if os(tvOS)
// A2.1: remote navigation across the UIKit guide grid (the only tvOS grid since build 27),
// on the offline guide fixture (PIGTV_UI_TEST_SCREEN=guide; no server).
// Covers Left/Right through the day and the Up/Down time-column check.
final class GuideGridNavigationUITests: XCTestCase {
    private let tile = "Sky Sports Main Event"
    /// The channel tile's own label: its number, then its name (`GuideGridCells`), as a current server's guide reads; the
    /// fixture numbers it 501. Programme cells read "<channel>, <title>".
    private let tileLabel = "501 Sky Sports Main Event"

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func focusedLabel(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.label : "<none>"
    }

    /// The grid's committed viewport (ISO time), published as its
    /// accessibility value.
    private func viewport(_ app: XCUIApplication) -> String {
        (app.collectionViews["guide.grid"].value as? String) ?? "<none>"
    }

    /// Waits out the next half hour when it is nearer than `margin` (the longest this suite's sweep takes, with room).
    private func startClearOfTheHalfHour(margin: TimeInterval = 120) {
        let now = Date().timeIntervalSince1970
        let next = (floor(now / 1800) + 1) * 1800
        if next - now < margin { Thread.sleep(forTimeInterval: next - now + 3) }
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 10), "new guide grid not shown")
        return app
    }

    /// Down from the tab bar into the grid, then Right onto a programme in
    /// the first row.
    private func enterFirstRow(_ app: XCUIApplication) {
        for _ in 0..<8 where focusedLabel(app) != tileLabel && !focusedLabel(app).contains(", ") {
            XCUIRemote.shared.press(.down)
        }
        if focusedLabel(app) == tileLabel { XCUIRemote.shared.press(.right) }
    }

    private func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENapp.screenshot()_DIR"], !dir.isEmpty {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    @MainActor
    func testRightThroughTheDayAndLeftBackToTheTile() throws {
        // 1.6.1 (B1): the live baseline moves on at each :00 and :30, so a run that crossed one expected 02:00 and found
        // 02:30 (tf/509, the full gate on 533). The run starts clear of the next one.
        startClearOfTheHalfHour()
        let app = launch()
        enterFirstRow(app)
        let start = focusedLabel(app)
        XCTAssertTrue(start.hasPrefix("\(tile), "), "no first-row programme focused: \(start)")
        let startViewport = viewport(app)
        var labels = [start]
        for _ in 0..<12 {
            XCUIRemote.shared.press(.right)
            labels.append(focusedLabel(app))
        }
        print("New guide Right sequence: \(labels) viewport \(startViewport) → \(viewport(app))")
        attach(app, "New guide after 12 × Right")
        XCTAssertGreaterThanOrEqual(Set(labels).count, 8, "focus stalled: \(labels)")
        XCTAssertTrue(labels.allSatisfy { $0.hasPrefix("\(tile), ") }, "Right left the row: \(labels)")
        XCTAssertNotEqual(viewport(app), startViewport, "the grid did not scroll")
        var back: [String] = []
        for _ in 0..<20 {
            XCUIRemote.shared.press(.left)
            back.append(focusedLabel(app))
            if !back.last!.contains(", ") { break }
        }
        print("New guide Left sequence: \(back) viewport \(viewport(app))")
        XCTAssertEqual(back.last, tileLabel, "Left did not reach the channel tile: \(back)")
        XCTAssertEqual(viewport(app), startViewport, "Left did not return to the live baseline")
    }

    @MainActor
    func testUpAndDownKeepTheTimeColumn() throws {
        let app = launch()
        enterFirstRow(app)
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        let startLabel = focusedLabel(app)
        let startFrame = focused(app).frame
        let startViewport = viewport(app)
        XCTAssertTrue(startLabel.contains(", "), "no programme focused: \(startLabel)")
        var labels = [startLabel]
        for direction in [XCUIRemote.Button.down, .down, .down, .up, .up, .up] {
            XCUIRemote.shared.press(direction)
            let label = focusedLabel(app)
            let frame = focused(app).frame
            labels.append(label)
            XCTAssertTrue(label.contains(", "), "Up/Down left the programmes: \(labels)")
            // The new cell lies under the same time: the frames overlap
            // horizontally, and the grid did not move sideways.
            XCTAssertTrue(frame.maxX > startFrame.minX && frame.minX < startFrame.maxX,
                          "\(label) \(frame) is not in the column of \(startLabel) \(startFrame)")
            XCTAssertEqual(viewport(app), startViewport, "Up/Down moved the grid sideways")
        }
        print("New guide Up/Down sequence: \(labels)")
        attach(app, "New guide after Down/Up")
        XCTAssertEqual(labels.last, startLabel, "Up did not return to the starting programme: \(labels)")
        XCTAssertNotEqual(labels[1], startLabel, "Down did not move: \(labels)")
        // Further down the grid scrolls vertically only, and the focused row
        // stays wholly inside the grid (below the time header).
        let grid = app.collectionViews["guide.grid"].frame
        for _ in 0..<10 {
            XCUIRemote.shared.press(.down)
            let frame = focused(app).frame
            XCTAssertGreaterThanOrEqual(frame.minY, grid.minY - 1, "\(focusedLabel(app)) is under the time header")
            XCTAssertLessThanOrEqual(frame.maxY, grid.maxY + 1, "\(focusedLabel(app)) is below the grid")
            XCTAssertEqual(viewport(app), startViewport, "Down moved the grid sideways")
        }
        attach(app, "New guide after 10 more × Down")
        for _ in 0..<10 { XCUIRemote.shared.press(.up) }
        let top = focused(app).frame
        XCTAssertEqual(focusedLabel(app), startLabel, "Up did not return to the first row")
        XCTAssertGreaterThanOrEqual(top.minY, grid.minY - 1, "\(focusedLabel(app)) is under the time header")
    }

    /// A2.1 follow-up: Now after moving right returns the grid to the live
    /// baseline and focus to what is on now in the same row.
    @MainActor
    func testNowAfterMovingRight() throws {
        let app = launch()
        enterFirstRow(app)
        XCTAssertTrue(focusedLabel(app).hasPrefix("\(tile), "), "no first-row programme focused: \(focusedLabel(app))")
        let baseline = viewport(app)
        for _ in 0..<6 { XCUIRemote.shared.press(.right) }
        let later = focusedLabel(app)
        XCTAssertNotEqual(viewport(app), baseline, "the grid did not scroll")
        // Build 22: Now sits in the header next to Earlier/Later, and Up
        // from the grid's top row lands on it.
        XCUIRemote.shared.press(.up)
        let deadlineUp = Date().addingTimeInterval(2)
        while focusedLabel(app) != "Now" && Date() < deadlineUp { usleep(100_000) }
        attach(app, "New guide after Up from the top row")
        XCTAssertEqual(focusedLabel(app), "Now", "Up from the top row did not reach Now")
        XCUIRemote.shared.press(.select)
        let deadline = Date().addingTimeInterval(3)
        while !focusedLabel(app).hasPrefix("\(tile), ") && Date() < deadline { usleep(200_000) }
        attach(app, "New guide after Now")
        // The live baseline (the current half hour; it may have moved on
        // during the test).
        XCTAssertTrue([baseline, currentHalfHour()].contains(viewport(app)), "Now did not return to the live baseline: \(viewport(app))")
        let now = focusedLabel(app)
        XCTAssertTrue(now.hasPrefix("\(tile), ") && now != later, "focus did not follow the grid to the first row: \(now)")
        // It is the programme on now: everything left of it has finished,
        // so Left goes straight to the tile without moving the grid.
        let atNow = viewport(app)
        XCUIRemote.shared.press(.left)
        XCTAssertEqual(focusedLabel(app), tileLabel, "focus after Now was not on the live programme (\(now))")
        XCTAssertEqual(viewport(app), atNow)
    }

    /// The half hour on now, as `viewport` gives the grid's start.
    private func currentHalfHour() -> String {
        let half = (Date().timeIntervalSince1970 / 1800).rounded(.down) * 1800
        return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: half))
    }

    /// Round 53, F3 B (was build 22's Earlier/Later): Up from the grid's first row lands on the day strip's Now chip; a
    /// day chip moves the grid to that day and keeps focus, so the next chip can be chosen; Play/Pause returns to Now.
    @MainActor
    func testTheDayStripMovesTheGridAndPlayPauseReturnsToNow() throws {
        let app = launch()
        enterFirstRow(app)
        let baseline = viewport(app)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(2) { self.focusedID(app) == "guide.day.Now" }, "Up did not reach Now: \(focusedID(app))")
        XCTAssertFalse(app.buttons["Earlier"].exists || app.buttons["Later"].exists || app.buttons["Jump to…"].exists,
                       "F3 B: the tools are gone")
        var seen: [String] = [baseline]
        for _ in 0..<2 {
            XCUIRemote.shared.press(.right)
            let chip = focusedID(app)
            XCTAssertTrue(chip.hasPrefix("guide.day."), "Right left the strip: \(chip)")
            let before = viewport(app)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(waitUntil(5) { self.viewport(app) != before }, "\(chip) did not move the grid")
            XCTAssertEqual(focusedID(app), chip, "a chip took focus away")
            seen.append(viewport(app))
        }
        attach(app, "Guide after two day chips")
        XCTAssertEqual(Set(seen).count, 3, "each chip moved the grid: \(seen)")
        XCUIRemote.shared.press(.playPause)
        // Now is the half hour at the press: Xcode Cloud run 413 crossed 19:00 in this test (baseline 18:30, back at 19:00).
        XCTAssertTrue(waitUntil(5) { [baseline, self.currentHalfHour()].contains(self.viewport(app)) }, "Play/Pause did not return to now: \(viewport(app))")
        // Down returns to the grid.
        XCUIRemote.shared.press(.down)
        for _ in 0..<4 where !focusedLabel(app).contains(", ") && focusedLabel(app) != tileLabel { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(focusedLabel(app).contains(", ") || focusedLabel(app) == tileLabel, "Down did not reach the grid")
    }

    /// Build 33 ("the guide hits a wall moving forward in time"): the fixture's
    /// synthetic programmes reach `GuideFixtures.forwardHorizon` (26 h) past
    /// now, well past the old hard-coded 24 h grid width. Moving right must
    /// reach past the 24 h mark and land on real next-day programmes, not
    /// stall at the old boundary.
    @MainActor
    func testMovingRightPast24HoursReachesTheNextDaysProgrammes() throws {
        let app = launch()
        enterFirstRow(app)
        XCTAssertTrue(focusedLabel(app).hasPrefix("\(tile), "), "no first-row programme focused: \(focusedLabel(app))")
        let startViewport = viewport(app)
        guard let start = ISO8601DateFormatter().date(from: startViewport) else {
            return XCTFail("could not parse the starting viewport: \(startViewport)")
        }
        let past24Hours = start.addingTimeInterval(24 * 3600)
        var labels: [String] = []
        var reachedNextDay = false
        for _ in 0..<60 {
            XCUIRemote.shared.press(.right)
            let label = focusedLabel(app)
            labels.append(label)
            XCTAssertTrue(label.hasPrefix("\(tile), "), "focus left the row or stalled: \(labels.suffix(5))")
            if let now = ISO8601DateFormatter().date(from: viewport(app)), now >= past24Hours {
                reachedNextDay = true
                break
            }
        }
        attach(app, "New guide after moving right past 24 h")
        XCTAssertTrue(reachedNextDay, "the grid never reached 24 h ahead of the start — still hits the old wall: \(labels.suffix(10))")
        XCTAssertTrue(focusedLabel(app).hasPrefix("\(tile), "), "no programme focused once past 24 h: \(focusedLabel(app))")
        XCTAssertGreaterThanOrEqual(Set(labels.suffix(20)).count, 4,
                                    "focus stalled repeating the same cells near the boundary: \(labels.suffix(20))")
    }

    /// A long press on a programme offers the old grid's menu; after the
    /// programme card (1.12.0: was the details cover) closes, focus is back on that programme.
    @MainActor
    func testLongPressMenuAndFocusAfterDetails() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // D-44 (Apple 107): PigTV's menu card; Programme details is after the RECORD section.
        let details = app.buttons["menu.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 3), "no menu card")
        XCTAssertFalse(app.otherElements["Channel and favourites"].exists, "the old system menu is back")
        attach(app, "New guide long-press menu")
        for _ in 0..<6 where !details.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(details.hasFocus, "could not reach Programme details: \(focusedLabel(app))")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil { !details.exists }, "the menu did not close")
        // 1.12.0 (item 8, Q1 B): Programme details opens the programme card, a pop-up over the grid (no longer a page),
        // with focus on its first button. The menu closes a moment before the card takes focus, and the card takes
        // focus while it is still appearing (a Menu press then is ignored): wait until it has settled.
        let card = app.descendants(matching: .any)["guide.card.programme"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no programme card opened")
        XCTAssertTrue(waitUntil { self.focusedID(app).hasPrefix("card.") }, "focus is not on the card's first button: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5) // the end of the appearance, which focus does not report
        attach(app, "Programme card")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !card.exists }, "Menu did not close the card")
        let deadline = Date().addingTimeInterval(4)
        while focusedLabel(app) != programme && Date() < deadline { usleep(200_000) }
        XCTAssertEqual(focusedLabel(app), programme, "focus did not return to the programme after its card")
    }

    /// R6.14, round 53: Jump to… has left the TV Guide (F3 B: the day strip moves through the week). Tomorrow's chip
    /// moves the grid a day on and Down gives the grid focus back.
    @MainActor
    func testTomorrowsChipMovesTheGridAndDownReturnsToIt() throws {
        let app = launch()
        enterFirstRow(app)
        let before = viewport(app)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(2) { self.focusedID(app) == "guide.day.Now" })
        for _ in 0..<3 where focusedID(app) != "guide.day.Tomorrow" { XCUIRemote.shared.press(.right) }
        XCTAssertEqual(focusedID(app), "guide.day.Tomorrow")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { self.viewport(app) != before }, "Tomorrow did not move the grid")
        let iso = ISO8601DateFormatter()
        if let a = iso.date(from: before), let b = iso.date(from: viewport(app)) {
            XCTAssertGreaterThan(b.timeIntervalSince(a), 6 * 3600, "the grid is not on tomorrow")
        }
        attach(app, "Guide on tomorrow")
        let deadline = Date().addingTimeInterval(5)
        while !(focusedLabel(app).contains(", ") || focusedLabel(app) == tileLabel) && Date() < deadline {
            XCUIRemote.shared.press(.down); usleep(400_000)
        }
        XCTAssertTrue(focusedLabel(app).contains(", ") || focusedLabel(app) == tileLabel,
                      "focus did not return to the grid: \(focusedLabel(app))")
    }
}
#endif
