import XCTest

#if os(iOS)
/// App 1.10.0 (SPEC-1.10.0, iPad parity part 3: the players), run on the 13-inch in landscape and the 11-inch upright
/// (the `ios` tier's two iPads; on an iPhone every test skips): one tap shows the card, the pills and the middle transport
/// (P1); each list button opens its list above itself (P6); a row tap closes the list; the card sits inside the screen
/// both ways. `testShots` is T3's: the three players in both orientations, before and after (it runs on main too).
/// Needs the review movie (Tools/generate-brand-review-media.sh).
final class PadPlayerUITests: XCTestCase {
    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String, orientation: UIDeviceOrientation, _ env: [String: String] = [:]) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad players only") }
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = Self.media
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    /// This device's natural way for the spec's checks: the 13-inch in landscape, the 11-inch upright.
    private var specOrientation: UIDeviceOrientation {
        let screen = XCUIScreen.main.screenshot().image.size
        return max(screen.width, screen.height) >= 1376 ? .landscapeLeft : .portrait
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// The screen: the player sits in its own window, so `windows.firstMatch` can be an empty one; the largest window.
    private func screenFrame(_ app: XCUIApplication) -> CGRect {
        app.windows.allElementsBoundByIndex.map(\.frame).max { $0.width * $0.height < $1.width * $1.height } ?? app.frame
    }

    /// A tap on the picture away from the card, the pills and the transport.
    private func tapPicture(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25)).tap()
    }

    /// maroge1990/PigTV#395: the controls hide after 4 idle seconds, and on the 13-inch a few queries can take that long.
    /// Bring them up (a tap only while `element` is absent) and wait for it, instead of assuming they are still up.
    private func controlsUp(_ app: XCUIApplication, showing element: XCUIElement, timeout: TimeInterval = 20) -> Bool {
        waitUntil(timeout) {
            if element.exists { return true }
            self.tapPicture(app)
            return element.waitForExistence(timeout: 1)
        }
    }

    /// The card, the pills and the transport are up (P1).
    private func assertChromeShown(_ app: XCUIApplication, pause: String, close: String, _ context: String) {
        XCTAssertTrue(element(app, "player.pad.card").waitForExistence(timeout: 5), "\(context): no card")
        XCTAssertTrue(app.buttons[close].exists, "\(context): no Close pill")
        XCTAssertTrue(app.buttons[pause].exists, "\(context): no middle transport")
        let window = screenFrame(app)
        let card = element(app, "player.pad.card").frame
        XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(card), "\(context): card \(card) is off the screen \(window)")
        // P4: Close top-left, aligned to the card's left edge.
        XCTAssertEqual(app.buttons[close].frame.minX, card.minX, accuracy: 2, "\(context): Close is not on the card's left edge")
        XCTAssertLessThan(app.buttons[close].frame.maxY, window.height * 0.2, "\(context): Close is not at the top")
        // P4: Pause mid-picture (upright, 120 above).
        let pauseFrame = app.buttons[pause].frame
        XCTAssertEqual(pauseFrame.midX, window.midX, accuracy: 2, "\(context): Pause is not centred")
        let lift: CGFloat = window.height > window.width ? 120 : 0
        XCTAssertEqual(pauseFrame.midY, window.midY - lift, accuracy: 4, "\(context): Pause is not at the picture's centre")
    }

    /// A list sits above its button: inside the screen, its bottom above the card, its middle near the button's.
    private func assertListAbove(_ app: XCUIApplication, list: String, button: String, _ context: String) {
        let listElement = element(app, list)
        XCTAssertTrue(listElement.waitForExistence(timeout: 3), "\(context): \(list) did not open")
        let frame = listElement.frame, card = element(app, "player.pad.card").frame, buttonFrame = app.buttons[button].frame
        XCTAssertLessThanOrEqual(frame.maxY, card.minY + 1, "\(context): \(list) \(frame) is not above the card \(card)")
        XCTAssertTrue(screenFrame(app).insetBy(dx: -1, dy: -1).contains(frame), "\(context): \(list) is off the screen")
        XCTAssertTrue(frame.minX - 1 <= buttonFrame.midX && buttonFrame.midX <= frame.maxX + 1,
                      "\(context): \(list) \(frame) is not over its button \(buttonFrame)")
    }

    // MARK: P1

    @MainActor
    func testOneTapShowsCardPillsAndTransportAndASecondHidesThem() throws {
        for screen in ["player", "player-games", "recording-player"] {
            let app = try launch(screen, orientation: specOrientation)
            let recording = screen.hasPrefix("recording")
            let pause = recording ? "recording.playPause" : "player.playPause"
            let close = recording ? "recording.close" : "player.close"
            // Codex 1.10.0: the sport fixture opens Live games, which hides Pause, so wait for the card or a list.
            // 1.11.1: the controls hide after 4 idle seconds, which on a loaded Mac (Xcode 27.3) passed before the first
            // query: the picture was playing with the controls already hidden. Tap them back up, as the card test does.
            let up = waitUntil(20) {
                if self.element(app, "player.pad.card").exists || self.element(app, "player.pad.list.liveGames").exists { return true }
                self.tapPicture(app)
                return self.element(app, "player.pad.card").waitForExistence(timeout: 1)
            }
            XCTAssertTrue(up, "\(screen): the player did not show its controls")
            if element(app, "player.pad.list.liveGames").exists { tapPicture(app) } // the fixture opened Live games
            // 1.11.1: start from hidden whichever way it gets there (a tap, or the 4 s idle hide racing a slow query), then
            // one tap brings everything back together and a second, at once, hides it again.
            if !waitUntil(6, { !self.element(app, "player.pad.card").exists }) { tapPicture(app) }
            XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.card").exists }, "\(screen): the controls did not hide")
            XCTAssertFalse(app.buttons[close].exists, "\(screen): the pills stayed")
            tapPicture(app)
            assertChromeShown(app, pause: pause, close: close, screen)
            XCTAssertFalse(element(app, "player.pad.list.liveGames").exists, "\(screen): a list opened on the first tap")
            // #395: the checks above can outlast the 4 s idle hide on the 13-inch, so a second tap then brought the
            // controls back. From hidden again: one tap up and the second at once, only the card's wait between them.
            if element(app, "player.pad.card").exists { tapPicture(app) }
            XCTAssertTrue(waitUntil(6) { !self.element(app, "player.pad.card").exists }, "\(screen): the controls did not hide")
            tapPicture(app)
            XCTAssertTrue(element(app, "player.pad.card").waitForExistence(timeout: 5), "\(screen): one tap did not show the card")
            tapPicture(app)
            XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.card").exists }, "\(screen): a second tap did not hide")
            app.terminate()
        }
    }

    // MARK: P2, P3, P6 (live sport)

    @MainActor
    func testSportButtonsOpenTheirListsAboveThemAndARowCloses() throws {
        let app = try launch("player-games", orientation: specOrientation, ["PIGTV_UI_TEST_GAME_CHANNELS": "1"])
        XCTAssertTrue(element(app, "player.pad.card").waitForExistence(timeout: 20))
        // P3: no Favourite, no Next on the sport card.
        XCTAssertFalse(app.buttons["player.pad.favourite"].exists, "the sport card has Favourite")
        XCTAssertFalse(element(app, "player.card.next").exists, "the sport card has Next")
        // The fixture opened Live games; the button again closes it.
        assertListAbove(app, list: "player.pad.list.liveGames", button: "player.pad.liveGames", "Live games")
        // P2: the game playing is not listed.
        XCTAssertFalse(app.buttons["player.pad.game.fixture:nfl-gb-chi"].exists, "Live games lists the game playing")
        app.buttons["player.pad.liveGames"].tap()
        XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.list.liveGames").exists }, "the button again did not close it")
        // Quality: this match's feeds, the one playing ringed (selected).
        app.buttons["player.pad.quality"].tap()
        assertListAbove(app, list: "player.pad.list.quality", button: "player.pad.quality", "Quality")
        XCTAssertTrue(app.buttons["player.pad.feed.0"].isSelected, "the feed playing has no ring")
        XCTAssertFalse(app.buttons["player.pad.quality"].value as? String == "", "the Quality circle is empty")
        // A row tap switches and closes.
        app.buttons["player.pad.feed.1"].tap()
        XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.list.quality").exists }, "a row tap did not close Quality")
        // Codex: the switch happened: a new play replaced the picture (offline it tunes, so the card leaves), well inside
        // the 4 s idle hide that the row tap restarted.
        XCTAssertTrue(waitUntil(2.5) { !self.element(app, "player.pad.card").exists }, "the feed tapped did not start a play")
        app.terminate()
    }

    // MARK: P6 (live TV)

    @MainActor
    func testChannelsOpensAboveItsButtonAndARowCloses() throws {
        let app = try launch("player", orientation: specOrientation)
        // 1.11.1: the 4 s idle hide can pass before the first query on a loaded Mac: tap the controls back up.
        XCTAssertTrue(controlsUp(app, showing: app.buttons["player.channels"]), "the general card's Channels button never showed")
        XCTAssertTrue(app.buttons["player.pad.favourite"].exists, "the general card keeps Favourite")
        XCTAssertTrue(controlsUp(app, showing: app.buttons["player.channels"]), "#395: the controls hid before Channels")
        app.buttons["player.channels"].tap()
        assertListAbove(app, list: "player.pad.list.channels", button: "player.channels", "Channels")
        let playing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.pad.channel.' AND selected == true"))
        XCTAssertEqual(playing.count, 1, "the channel playing has no ring")
        // A tap on the picture closes the list and leaves the card.
        tapPicture(app)
        XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.list.channels").exists }, "the picture did not close Channels")
        XCTAssertTrue(element(app, "player.pad.card").exists, "closing the list took the card")
        // #395: the list closed restarts the 4 s idle hide; on the 13-inch it can pass before the next query.
        XCTAssertTrue(controlsUp(app, showing: app.buttons["player.channels"]), "the controls did not come back for Channels")
        app.buttons["player.channels"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.pad.channel.' AND selected == false")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        let chosen = row.identifier
        row.tap()
        XCTAssertTrue(waitUntil(3) { !self.element(app, "player.pad.list.channels").exists }, "a row tap did not close Channels")
        // Codex: the switch happened: a new play replaced the picture (offline it tunes, so the card leaves), well inside
        // the 4 s idle hide that the row tap restarted.
        XCTAssertTrue(waitUntil(2.5) { !self.element(app, "player.pad.card").exists }, "\(chosen) did not start a play")
        app.terminate()
    }

    // MARK: Card frames, both ways

    @MainActor
    func testTheCardIsInsideTheScreenBothWays() throws {
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            for screen in ["player", "player-games", "recording-player"] {
                let app = try launch(screen, orientation: orientation)
                let card = element(app, "player.pad.card")
                // The controls hide after 4 idle seconds, which can pass before the movie is ready: tap them back up.
                // #395: the frame is read once, as soon as the card is up (a second read could find it hidden).
                var frame = CGRect.zero
                let shown = waitUntil(20) {
                    if !card.exists {
                        self.tapPicture(app)
                        guard card.waitForExistence(timeout: 1) else { return false }
                    }
                    frame = card.frame
                    return !frame.isEmpty
                }
                XCTAssertTrue(shown, "\(screen) \(orientation.rawValue): no card")
                let window = screenFrame(app)
                XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(frame),
                              "\(screen) \(orientation.rawValue): card \(frame) off the screen \(window)")
                XCTAssertEqual(window.maxY - frame.maxY, 24, accuracy: 2, "\(screen): the card is not 24 above the bottom")
                app.terminate()
            }
        }
    }

    // MARK: T3 (PadPlayerShotsUITests, the visual tier)
}

/// T3 (SPEC-1.10.0): the three iPad players in both orientations, before (run on main first) and after. Visual tier.
final class PadPlayerShotsUITests: XCTestCase {
    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    private func launch(_ screen: String, orientation: UIDeviceOrientation, _ env: [String: String] = [:]) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad players only") }
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = Self.media
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func tapPicture(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25)).tap()
    }

    /// T3 (SPEC-1.10.0): the three players in both orientations (run on main first for "before"): the controls up, and the
    /// sport player with its list open.
    @MainActor
    func testShots() throws {
        let device = max(XCUIScreen.main.screenshot().image.size.width, XCUIScreen.main.screenshot().image.size.height) >= 1376
            ? "13in" : "11in"
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let way = orientation == .portrait ? "portrait" : "landscape"
            for (name, screen, env) in [("live-tv", "player", ["PIGTV_UI_TEST_PLAYER_EPISODE": "1", "PIGTV_UI_TEST_MEASURED": "1"]),
                                        ("live-sport", "player-games", ["PIGTV_UI_TEST_GAME_CHANNELS": "1", "PIGTV_UI_TEST_MEASURED": "1"]),
                                        ("recording", "recording-player", [:])] {
                let app = try launch(screen, orientation: orientation, env)
                sleep(6)
                if name == "live-sport" { shoot(app, "\(device)-\(way)-\(name)-list") }
                // The controls up, nothing open.
                for _ in 0..<2 where !app.buttons["player.playPause"].exists && !app.buttons["recording.playPause"].exists {
                    tapPicture(app)
                    sleep(1)
                }
                if element(app, "player.pad.list.liveGames").exists { tapPicture(app); sleep(1) }
                shoot(app, "\(device)-\(way)-\(name)")
                app.terminate()
            }
        }
    }

    /// To the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
    private func shoot(_ app: XCUIApplication, _ name: String) {
        // The screen, not the app: the player has its own window, whose capture comes out turned and cut in landscape.
        let screenshot = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = "pad-player-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("pad-player-\(name).png"))
        }
    }
}
#endif
