import XCTest

#if os(tvOS)
/// #58, #308 (option B, Apple 406): the Apple TV players' two lines of buttons on the remote: the row (Pause first) and
/// the progress bar (Start over at its start; Go to live at its end). Before: one row, no Pause in the live row, no Start
/// over, and Down hid the chrome. Item 30: a recording's Skip break and Go to live join its row instead (its left and its
/// right end). Needs the review movie (Tools/generate-brand-review-media.sh).
final class PlayerButtonsUITests: XCTestCase {
    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String, _ env: [String: String] = [:]) throws -> (XCUIApplication, XCUIElement) {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = Self.media
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        let surface = app.buttons[screen.hasPrefix("player") ? "review.livePlayer" : "review.recordingPlayer"]
        XCTAssertTrue(surface.waitForExistence(timeout: 20))
        return (app, surface)
    }

    private func state(_ element: XCUIElement) -> String { element.value as? String ?? "" }

    private func expect(_ element: XCUIElement, _ part: String, _ message: String = "", timeout: TimeInterval = 3) {
        XCTAssertTrue(waitUntil(timeout) { self.state(element).contains(part) }, "\(message) wanted \(part): \(state(element))")
    }

    @MainActor
    func testLiveTVRowStartsOnPauseAndDownReachesStartOverAndGoToLive() throws {
        let (app, surface) = try launch("player", ["PIGTV_UI_TEST_START_OVER": "1"])
        expect(surface, "line=row; button=playPause", "the chrome opens on Pause", timeout: 5)
        XCUIRemote.shared.press(.select) // Pause, from the row: Go to live joins the bar
        XCUIRemote.shared.press(.down)
        expect(surface, "line=bar; button=goLive", "Down lands on the bar's right end")
        XCUIRemote.shared.press(.left)
        expect(surface, "line=bar; button=startOver")
        XCUIRemote.shared.press(.up)
        expect(surface, "line=row; button=playPause", "Up returns where the row was left")
        XCUIRemote.shared.press(.up)
        expect(surface, "hidden", "Up from the row hides")
        XCUIRemote.shared.press(.select)
        expect(surface, "info; action=0; line=row; button=playPause", "the chrome opens on the row's first button again")
        // #308: Start over ends the live play (the recording of the programme plays from its start).
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.left)
        expect(surface, "button=startOver")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(10) { !surface.exists }, "Start over did not end the live play")
        app.terminate()
    }

    /// #378 (SPEC §6): from the picture Down opens the info card and Up the switcher; Play/Pause pauses with the scrub
    /// strip, as Apple's player. Before, Down opened the channel list and Play/Pause opened the info.
    @MainActor
    func testDownOpensTheInfoUpTheSwitcherAndPauseTheStrip() throws {
        let (app, surface) = try launch("player")
        expect(surface, "info", timeout: 5)
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        XCUIRemote.shared.press(.down)
        expect(surface, "info; action=0; line=row; button=playPause", "Down opens the info card")
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        XCUIRemote.shared.press(.up)
        expect(surface, "channels", "Up opens the switcher")
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        XCUIRemote.shared.press(.playPause)
        expect(surface, "scrub", "Play/Pause pauses and shows the strip")
        XCUIRemote.shared.press(.playPause)
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        app.terminate()
    }

    /// 1.12.0 (item 5, Q9 C): a play from Sport's card is Pause · Record · Quality · … with no Favourite; Select on Quality
    /// opens the game's feeds above it on the feed playing, Back returns to the card on Quality; Up opens Live games and
    /// Left/Right find no other section. Before, the card had Favourite and no Quality, and Up's stack had This game.
    @MainActor
    func testTheLiveSportCardHasQualityAndNoFavouriteAndUpIsLiveGamesOnly() throws {
        let (app, surface) = try launch("player-games", ["PIGTV_UI_TEST_MEASURED": "1"])
        expect(surface, "info; action=0; line=row; button=playPause", "the card opens on Pause", timeout: 8)
        expect(surface, "row=playPause,record,quality")
        XCTAssertFalse(state(surface).contains("favourite"), "no Favourite on the live sport card: \(state(surface))")
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        expect(surface, "button=quality")
        XCUIRemote.shared.press(.select)
        expect(surface, "quality; ", "Select on Quality opens its list")
        XCTAssertTrue(app.descendants(matching: .any)["player.quality"].waitForExistence(timeout: 3), "the list is drawn")
        expect(surface, "quality=2", "the list opens on the feed playing (the fixture plays the third channel)")
        Self.save("player-sport-quality-list")
        XCUIRemote.shared.press(.up)
        expect(surface, "quality=1", "Up moves in the list")
        XCUIRemote.shared.press(.menu)
        expect(surface, "info; ", "Back returns to the card")
        expect(surface, "button=quality", "on Quality")
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        XCUIRemote.shared.press(.up)
        expect(surface, "channels", "Up opens Live games")
        XCTAssertFalse(app.descendants(matching: .any)["player.section.otherChannels"].exists, "no This game pill")
        XCTAssertFalse(app.descendants(matching: .any)["player.section.liveGames"].exists, "no pills at all")
        Self.save("player-sport-live-games")
        XCUIRemote.shared.press(.menu)
        expect(surface, "hidden")
        app.terminate()
    }

    private func position(_ element: XCUIElement) -> Int {
        state(element).components(separatedBy: "at=").last.flatMap { Int($0.prefix { $0.isNumber }) } ?? -1
    }

    /// 1.4.1 (R2): the recording's card opens on its progress bar: Left/Right there seek, Up reaches Pause. Before, it
    /// opened on Pause and Left/Right moved between the buttons.
    @MainActor
    func testTheRecordingCardOpensOnTheBarWhereRightSeeksAndUpReachesPause() throws {
        let (app, surface) = try launch("recording-player", ["PIGTV_UI_TEST_NO_BREAKS": "1"])
        expect(surface, "info; action=0; line=track", "the card opens on the bar", timeout: 5)
        XCUIRemote.shared.press(.playPause)
        expect(surface, "paused=true")
        let before = position(surface)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1) // the seeks land
        XCUIRemote.shared.press(.select) // not scrubbing: plays
        expect(surface, "paused=false", "Select on the bar plays")
        XCTAssertTrue(waitUntil(3) { self.position(surface) >= before + 19 }, "Right did not seek: \(before), \(state(surface))")
        expect(surface, "info; action=0; line=track", "still on the bar, the card open")
        XCUIRemote.shared.press(.up)
        expect(surface, "line=row; button=playPause", "Up reaches Pause")
        XCUIRemote.shared.press(.down)
        expect(surface, "line=track", "Down returns to the bar")
        // Holding Right scans: the thumbnail and time ride above the card (a picture to look at: mac-gate --shots).
        XCUIRemote.shared.press(.right, forDuration: 1.5)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "recording-card-scan"; attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("recording-card-scan.png"))
        }
        expect(surface, "info; action=0; line=track", "a scan on the bar keeps the card open")
        app.terminate()
    }

    /// Item 30 (board PQ8 A): Skip break and Go to live are round buttons in the row, Skip break at its left and Go to live
    /// at its right end; nothing is Down from the bar. Before, they were pills on the progress row, Down from the bar.
    /// Paused inside the break, so nothing hides or ends meanwhile.
    @MainActor
    func testSkipBreakAndGoToLiveJoinTheRow() throws {
        let (app, surface) = try launch("recording-player-golive", ["PIGTV_UI_TEST_SEEK": "12"])
        expect(surface, "break=1", timeout: 5)
        XCUIRemote.shared.press(.playPause)
        expect(surface, "paused=true")
        expect(surface, "info; action=0; line=track", "a break leaves the remote on the bar")
        Self.save("recording-card-break-golive") // the busiest card: both joined buttons (mac-gate --shots)
        XCUIRemote.shared.press(.up)
        expect(surface, "line=row; button=playPause", "Up lands on Pause")
        XCUIRemote.shared.press(.left)
        expect(surface, "action=0; line=row; button=skipBreak", "Skip break at the row's left")
        Self.save("recording-card-skip-break-focused")
        for _ in 0..<5 { XCUIRemote.shared.press(.right) }
        expect(surface, "line=row; button=goLive", "Go to live at the row's right end")
        XCUIRemote.shared.press(.down)
        expect(surface, "line=track")
        XCUIRemote.shared.press(.down)
        expect(surface, "hidden", "nothing below the bar")
        XCUIRemote.shared.press(.select) // nothing on screen in a break: Select skips it
        XCTAssertTrue(waitUntil(5) { !self.state(surface).contains("break=1") }, "Select skips the break: \(state(surface))")
        app.terminate()
    }

    /// With the remote on the row, a break starting still selects Skip break (now in the row, at its left).
    @MainActor
    func testABreakStartingSelectsSkipBreakFromTheRow() throws {
        let (app, surface) = try launch("recording-player-golive", ["PIGTV_UI_TEST_SEEK": "5"])
        expect(surface, "line=track", timeout: 5)
        XCUIRemote.shared.press(.up)
        expect(surface, "line=row; button=playPause")
        // The card hides after a few idle seconds, about when the break (at 10 s) starts: presses along the row keep it open.
        var right = true
        XCTAssertTrue(waitUntil(8) {
            XCUIRemote.shared.press(right ? .right : .left)
            right.toggle()
            return self.position(surface) >= 8
        }, "the recording plays up to the break: \(state(surface))")
        expect(surface, "line=row; button=skipBreak", "a break starting selects Skip break", timeout: 8)
        XCUIRemote.shared.press(.down)
        expect(surface, "line=track", "Down from the row reaches the bar")
        app.terminate()
    }

    /// A screenshot for `mac-gate --shots` (PIGTV_SCREENSHOT_DIR), kept as an attachment too.
    @MainActor
    private static func save(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCUIScreen.main.screenshot()
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
#endif
