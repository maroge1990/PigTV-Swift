import XCTest

// 1.9.0 (iPad parity, part 2; SPEC-1.9.0 T1–T3): the iPad TV Guide against the offline guide fixture (`tab-guide`, no
// server). In both orientations: no header row and no Earlier, Later or Jump to; the band at y 100 (the Category button and
// the day chips); the Category list opens under its button and a tap outside closes it; touch and hold on a programme
// opens its card, whose Channel replaces it with the channel card; a tap on a channel cell opens the channel card.
// Screenshots go to the attachments (and PIGTV_SCREENSHOT_DIR when set), named by device and orientation. Run on the iPad
// Pro 13-inch (M5) and the iPad Air 11-inch (M4).
final class IPadGuideUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-guide"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        return app
    }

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

    private func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }
    private let orientations: [(UIDeviceOrientation, String)] = [(.landscapeLeft, "landscape"), (.portrait, "portrait")]

    /// A grid cell: a programme ("<channel>, <title>…") or a channel cell (its name alone).
    private func cell(_ app: XCUIApplication, programme: Bool) -> XCUIElement {
        let grid = app.collectionViews["guide.grid"]
        let format = programme ? "label CONTAINS ', '" : "NOT (label CONTAINS ', ') AND label != ''"
        return grid.cells.matching(NSPredicate(format: format)).firstMatch
    }
    #endif

    /// A3, G4, layout: the band and the grid, no header row, no Earlier, Later or Jump to.
    @MainActor
    func testTheGuidePage() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 15), "\(name): the grid")
            XCTAssertTrue(any["guide.pad"].exists, "\(name): the iPad page")
            sleep(1)
            attach(app, "190-guide-\(device)-\(name)")
            for gone in ["Earlier", "Later", "Jump to…", "Jump to", "Details"] {
                XCTAssertFalse(app.buttons[gone].exists, "\(name): no \(gone) button")
            }
            XCTAssertFalse(any["guide.jump"].exists, "\(name): no Jump to chip")
            XCTAssertFalse(any["guide.strip.details"].exists, "\(name): no details strip")
            let header = app.staticTexts.matching(identifier: "page.header.title").matching(NSPredicate(format: "label == 'TV Guide'"))
            XCTAssertEqual(header.count, 0, "\(name): no header row")
            let category = any["guide.category"]
            XCTAssertTrue(category.exists, "\(name): the Category button")
            XCTAssertEqual(category.frame.minY, 100, accuracy: 1, "\(name): the band at y 100")
            XCTAssertEqual(category.frame.height, 44, accuracy: 1, "\(name): one line, 44 high")
            let chips = ["Now", "Tomorrow"].map { any["guide.day.\($0)"] }
            for chip in chips {
                XCTAssertTrue(chip.exists, "\(name): \(chip.identifier)")
                XCTAssertEqual(chip.frame.minY, category.frame.minY, accuracy: 1, "\(name): the chips on the band's line")
            }
            XCTAssertTrue(any["guide.day.Now"].isSelected, "\(name): G4, Now is lit at the present")
            let grid = app.collectionViews["guide.grid"]
            XCTAssertEqual(grid.frame.minY, 188, accuracy: 1, "\(name): the grid's rows from y 188")
            XCTAssertEqual(grid.frame.maxX, category.frame.minX + (app.windows.firstMatch.frame.width - 2 * category.frame.minX),
                           accuracy: 1, "\(name): band and grid share one right edge")
            // G4: Tomorrow moves the grid and lights its chip; Now returns to the present.
            any["guide.day.Tomorrow"].tap()
            // #444: failed once with nothing to say why. The grid's value is the time it was asked for: still now, the tap
            // never reached the chip; tomorrow 6 pm, the grid did not report the move.
            XCTAssertTrue(waitUntil(15) { any["guide.day.Tomorrow"].isSelected },
                          "\(name): Tomorrow lit (the grid was asked for \(grid.value ?? "nothing"), Now lit: \(any["guide.day.Now"].isSelected), at \(Date()))")
            attach(app, "190-guide-tomorrow-\(device)-\(name)")
            any["guide.day.Now"].tap()
            XCTAssertTrue(waitUntil { any["guide.day.Now"].isSelected }, "\(name): back to Now")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// G3: the Category list opens under its button over the dimmed page; a tap outside closes it.
    @MainActor
    func testTheCategoryList() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 15), "\(name): the grid")
            let button = any["guide.category"]
            // 1.11.1 (item 13): the page is hidden from VoiceOver while a pop-up is up, so the button is measured first.
            let buttonFrame = button.frame
            button.tap()
            let list = any["guide.categories"]
            XCTAssertTrue(list.waitForExistence(timeout: 5), "\(name): the list card")
            XCTAssertGreaterThanOrEqual(list.frame.minY, buttonFrame.maxY, "\(name): under its button")
            XCTAssertEqual(list.frame.minX, buttonFrame.minX, accuracy: 1, "\(name): at its button's left edge")
            XCTAssertTrue(app.buttons["guide.filter.all"].exists, "\(name): All")
            XCTAssertTrue(app.buttons["guide.filter.favourites"].exists, "\(name): Favourites")
            XCTAssertTrue(app.buttons["guide.filter.all"].isSelected, "\(name): the chosen row")
            sleep(1)
            attach(app, "190-categories-\(device)-\(name)")
            // A tap outside, bottom-right, closes it with no change.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
            XCTAssertTrue(waitUntil { !list.exists }, "\(name): a tap outside closes the list")
            XCTAssertEqual(button.label, "All", "\(name): no change")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// G1, G2: touch and hold on a programme opens its card; Channel replaces it with the channel card; a tap outside
    /// closes; a tap on a channel cell opens the channel card.
    @MainActor
    func testTheProgrammeAndChannelCards() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 15), "\(name): the grid")
            sleep(1)
            let programme = cell(app, programme: true)
            XCTAssertTrue(programme.exists, "\(name): a programme cell")
            programme.press(forDuration: 1.2)
            // PadCard names its container "pad.card" (the card's own identifier merges into it); its contents say which.
            let card = any["pad.card"]
            let programmeCard = any["card.programme.status"]
            XCTAssertTrue(programmeCard.waitForExistence(timeout: 5), "\(name): G1, the programme card")
            // 1.11.1: the card grows in from 94 %: read its frame once it is full size.
            _ = waitUntil(2) { abs(card.frame.width - 520) < 1 }
            XCTAssertEqual(card.frame.width, 520, accuracy: 1, "\(name): 520 wide")
            XCTAssertEqual(card.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1, "\(name): centred")
            XCTAssertTrue(app.buttons["card.channel"].exists, "\(name): Channel")
            attach(app, "190-programme-card-\(device)-\(name)")
            app.buttons["card.channel"].tap()
            let channelCard = any["pad.card"]
            XCTAssertTrue(any["card.channel.list"].waitForExistence(timeout: 5), "\(name): G2, the channel card")
            XCTAssertTrue(waitUntil { !programmeCard.exists }, "\(name): cards never stack")
            XCTAssertEqual(any.matching(identifier: "pad.card").count, 1, "\(name): one card")
            _ = waitUntil(2) { abs(channelCard.frame.width - 560) < 1 }
            XCTAssertEqual(channelCard.frame.width, 560, accuracy: 1, "\(name): 560 wide")
            let window = app.windows.firstMatch.frame
            XCTAssertEqual(channelCard.frame.height, (window.height * 0.7).rounded(), accuracy: 2, "\(name): about 70 % high")
            attach(app, "190-channel-card-\(device)-\(name)")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil { !channelCard.exists }, "\(name): a tap outside closes the card")
            let channel = cell(app, programme: false)
            XCTAssertTrue(channel.exists, "\(name): a channel cell")
            channel.tap()
            XCTAssertTrue(any["card.channel.list"].waitForExistence(timeout: 5), "\(name): G2, a channel cell opens its card")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
