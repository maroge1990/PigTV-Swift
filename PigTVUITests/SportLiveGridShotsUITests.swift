import XCTest

// 1.20.0 (L2b, Mark's frozen spec): T3 shots of the Sport home's All live games pop-up on the Apple TV, the 13-inch iPad
// and the 11-inch iPad (the iPad simulator the run is on decides which). Each game is the home's Live now card at fixed
// sizes, badge / team name / score: Apple TV 52 / 29 / 40, 13-inch 46 / 25 / 36, 11-inch 40 / 22 / 32, in an even
// 3-column grid whose visible area ends partway through the next row's badges. On the server's own answer
// (sport-front-0381.json) with its live game repeated, so the list scrolls; no server. The app's frame probes
// (PIGTV_UI_TEST_FRAME_PROBE=1, `SportLiveGridProbe`) expose each tile's card, badges, names and scores as elements, so
// the frames are read in points: the shot (live-grid-<device>) and its frames (live-grid-<device>-frames, JSON) go to
// the attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder, for the build's measuring check (more
// than 1 pt off is a miss). Visual tier.
// #454 (1.20.1, Board F, F1): the iPad's sizes are 50 / 26 / 40 (13-inch) and 42 / 23 / 33 (11-inch), and its grid runs
// under the pop-up's bottom edge (a row is cut there, not necessarily through its badges); the Apple TV's unchanged.
final class SportLiveGridShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    #if os(iOS)
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }
    #endif

    private static let packers = "espn:football/nfl:401"
    /// The live games in the list: the answer's two and this many repeats of the Packers game.
    private static let repeats = 16

    /// The spec's sizes (L2b): badge, team name, score.
    private static let sizes: [String: (badge: Double, name: Double, score: Double)] = [
        "tv": (52, 29, 40), "ipad-13": (50, 26, 40), "ipad-11": (42, 23, 33),
    ]

    private var device: String {
        #if os(tvOS)
        "tv"
        #else
        max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11"
        #endif
    }

    private func launch() throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        var games = json["games"] as? [[String: Any]] ?? []
        let packers = try XCTUnwrap(games.first { $0["id"] as? String == Self.packers }, "the live Packers game")
        for index in 1...Self.repeats {
            var copy = packers
            copy["id"] = "espn:football/nfl:9\(String(format: "%02d", index))"
            copy["followed"] = false
            games.append(copy)
        }
        json["games"] = games
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_REDUCE_MOTION"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_FRAME_PROBE"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.liveNow"].waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// Opens All live games from Live now's button.
    private func openList(_ app: XCUIApplication) {
        let any = app.descendants(matching: .any)
        let button = any["sport.home.button.liveNow"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the All live games button")
        #if os(tvOS)
        let focused = { app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch }
        let onButton = { focused().identifier == "sport.home.button.liveNow" || button.hasFocus }
        for _ in 0..<8 where !onButton() { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(waitUntil(3, onButton), "focus on the All live games button: \(focused().identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.list.card"].waitForExistence(timeout: 5), "All live games opened")
        #else
        button.tap()
        XCTAssertTrue(any["pad.card"].waitForExistence(timeout: 5), "All live games opened as a card")
        #endif
        XCTAssertTrue(any["sport.list.scroll"].waitForExistence(timeout: 5), "the grid")
        sleep(2)
    }

    private func save(_ app: XCUIApplication, _ name: String, frames: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let text = XCTAttachment(string: frames)
        text.name = "\(name)-frames"
        text.lifetime = .keepAlways
        add(text)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let folder = URL(fileURLWithPath: dir)
            try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
            try? Data(frames.utf8).write(to: folder.appendingPathComponent("\(name)-frames.json"))
        }
    }

    /// Top to bottom (rows within 1 pt are one row), then left to right.
    private static func readingOrder(_ a: (prefix: String, frame: CGRect), _ b: (prefix: String, frame: CGRect)) -> Bool {
        let dy: CGFloat = a.frame.minY - b.frame.minY
        if abs(dy) > 1 { return a.frame.minY < b.frame.minY }
        return a.frame.minX < b.frame.minX
    }

    private static func rect(_ frame: CGRect) -> [String: Double] {
        ["x": Double(frame.minX), "y": Double(frame.minY), "width": Double(frame.width), "height": Double(frame.height)]
    }

    @MainActor
    func testAllLiveGamesDrawsTheLiveNowCardAtFixedSizes() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Apple TV and iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        #endif
        let app = try launch()
        openList(app)
        let any = app.descendants(matching: .any)
        let expected = try XCTUnwrap(Self.sizes[device])
        let scroll = any["sport.list.scroll"].firstMatch.frame

        // The tiles (their probes' cards), top to bottom, left to right.
        // Mac gate: split into typed steps (one chained expression was too slow for the type checker).
        let probes: [XCUIElement] = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.live.grid.' AND identifier ENDSWITH '.card'"))
            .allElementsBoundByIndex
        let found: [(prefix: String, frame: CGRect)] = probes.map { element in
            let prefix: String = String(element.identifier.dropLast(5)) // ".card"
            return (prefix: prefix, frame: element.frame)
        }
        let cards = found.sorted(by: Self.readingOrder)
        XCTAssertGreaterThanOrEqual(cards.count, 6, "\(device): the probes are up (PIGTV_UI_TEST_FRAME_PROBE)")
        guard cards.count >= 4 else { return }

        // The even 3-column grid: one size for every tile, three across, the same gap between columns.
        let first = cards[0].frame
        let row = cards.filter { abs($0.frame.minY - first.minY) <= 1 }
        XCTAssertEqual(row.count, 3, "\(device): three columns")
        for card in cards {
            XCTAssertEqual(card.frame.width, first.width, accuracy: 1, "\(device): \(card.prefix) as wide as the first")
            XCTAssertEqual(card.frame.height, first.height, accuracy: 1, "\(device): \(card.prefix) as tall as the first")
        }
        if row.count == 3 {
            let gaps = zip(row, row.dropFirst()).map { $1.frame.minX - $0.frame.maxX }
            XCTAssertEqual(gaps[0], gaps[1], accuracy: 1, "\(device): even columns")
        }

        // The fixed sizes, on a tile focus is not on (the second: arrival is on the first).
        var record: [String: Any] = ["device": device, "scroll": Self.rect(scroll)]
        var tiles: [[String: Any]] = []
        for (index, card) in cards.enumerated() {
            var parts: [String: Any] = ["id": card.prefix, "card": Self.rect(card.frame)]
            for side in 0..<2 {
                for part in ["badge", "name", "score"] {
                    let element = any["\(card.prefix).\(side).\(part)"].firstMatch
                    if element.exists { parts["\(side).\(part)"] = Self.rect(element.frame) }
                }
            }
            tiles.append(parts)
            guard index == 1 else { continue }
            for side in 0..<2 {
                let badge = any["\(card.prefix).\(side).badge"].firstMatch
                XCTAssertTrue(badge.exists, "\(device): side \(side)'s badge probe")
                XCTAssertEqual(badge.frame.width, expected.badge, accuracy: 1, "\(device): side \(side)'s badge \(badge.frame)")
                XCTAssertEqual(badge.frame.height, expected.badge, accuracy: 1, "\(device): side \(side)'s badge \(badge.frame)")
                // A line of text is taller than its point size (the font's ascent and descent), never by half.
                let name = any["\(card.prefix).\(side).name"].firstMatch
                XCTAssertTrue(name.exists, "\(device): side \(side)'s name probe")
                XCTAssertGreaterThanOrEqual(name.frame.height, expected.name - 1, "\(device): the \(expected.name) pt name \(name.frame)")
                XCTAssertLessThanOrEqual(name.frame.height, expected.name * 1.4, "\(device): the \(expected.name) pt name \(name.frame)")
                let score = any["\(card.prefix).\(side).score"].firstMatch
                XCTAssertTrue(score.exists, "\(device): side \(side)'s score probe (the Packers game has scores)")
                XCTAssertGreaterThanOrEqual(score.frame.height, expected.score - 1, "\(device): the \(expected.score) pt score \(score.frame)")
                XCTAssertLessThanOrEqual(score.frame.height, expected.score * 1.4, "\(device): the \(expected.score) pt score \(score.frame)")
                XCTAssertTrue(card.frame.contains(badge.frame.insetBy(dx: 1, dy: 1)), "\(device): the badge inside its card")
            }
        }
        record["tiles"] = tiles
        record["sizes"] = ["badge": expected.badge, "name": expected.name, "score": expected.score]

        // The next row is cut through its badges: the grid's foot falls inside the first badge of the row it cuts.
        let cut = cards.first { $0.frame.minY < scroll.maxY - 1 && $0.frame.maxY > scroll.maxY + 1 }
        XCTAssertNotNil(cut, "\(device): a row is cut by the grid's foot \(scroll)")
        if let cut, device == "tv" {
            let badge = any["\(cut.prefix).0.badge"].firstMatch.frame
            XCTAssertGreaterThan(scroll.maxY, badge.minY + 1, "\(device): the foot \(scroll.maxY) is below the badge's top \(badge)")
            XCTAssertLessThan(scroll.maxY, badge.maxY - 1, "\(device): and above its foot \(badge)")
            record["cut"] = ["id": cut.prefix, "badge": Self.rect(badge), "foot": Double(scroll.maxY)]
        }
        let data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        save(app, "live-grid-\(device)", frames: String(decoding: data, as: UTF8.self))
    }
}
