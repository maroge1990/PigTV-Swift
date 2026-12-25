import XCTest

#if os(iOS)
/// #58 option B on iPad and iPhone (Apple 406-407; run by the `ios` tier on one iPad and one iPhone): Skip break and Go to
/// live at the scrub bar's end with the controls up, Auto-skip breaks there and working, Go to live on the
/// live bar; and (Codex review of 406) a finger held on Skip break past the 4 s idle deadline keeps the controls, so the
/// press still skips. Needs the review movie (Tools/generate-brand-review-media.sh).
final class TouchPlayerButtonsUITests: XCTestCase {
    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String, _ env: [String: String] = [:]) throws -> XCUIApplication {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = Self.media
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    /// `button` sits at the scrub bar's end: right of the bar, on its line.
    private func atBarsEnd(_ button: XCUIElement, _ bar: XCUIElement, _ name: String) {
        XCTAssertGreaterThanOrEqual(button.frame.minX, bar.frame.maxX - 1, "\(name) \(button.frame) is not after the bar \(bar.frame)")
        XCTAssertLessThan(abs(button.frame.midY - bar.frame.midY), 30, "\(name) \(button.frame) is not on the bar's line \(bar.frame)")
    }

    /// Pauses, which keeps the controls up. They hide after 4 idle seconds, and a tap on the picture shows or hides them,
    /// so on a slow machine they can go between looking for Pause and the tap on it: tried again until it reads Play.
    private func pause(_ app: XCUIApplication, _ id: String) {
        let button = app.buttons[id]
        let paused = app.buttons.matching(identifier: id).matching(NSPredicate(format: "label == 'Play'")).firstMatch
        for _ in 0..<8 where !paused.exists {
            // Its place from one reading: a tap on the element itself fails the test when the controls have just gone, while
            // one at its place brings them back.
            if let frame = (try? button.snapshot())?.frame {
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            }
            _ = paused.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(paused.exists, "not paused with the controls up")
    }

    @MainActor
    func testARecordingsSkipBreakIsAtTheBarsEndAndAHeldPressOutlastsTheIdleTimer() throws {
        let app = try launch("recording-player")
        // Paused, then moved to the start of the break (10-20 s of 120): waiting for it to come round leaves a slow machine
        // too little of it to pause in.
        pause(app, "recording.playPause")
        app.descendants(matching: .any)["player.scrub"].coordinate(withNormalizedOffset: CGVector(dx: 11.0 / 120, dy: 0.5)).tap()
        let skip = app.buttons["recording.skipBreak"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "no Skip break with the controls up")
        XCTAssertTrue(skip.isHittable, "Skip break can't be pressed: \(skip.frame)")
        atBarsEnd(skip, app.descendants(matching: .any)["player.scrub"], "Skip break")
        XCTAssertTrue(app.buttons["recording.autoSkip"].exists, "Auto-skip breaks on touch (#369)")
        // Playing, held past the idle deadline: the controls stay, and the release skips the break.
        app.buttons["recording.playPause"].tap()
        skip.press(forDuration: 5.5)
        XCTAssertTrue(app.buttons["recording.playPause"].exists, "the controls hid under the finger")
        XCTAssertTrue(waitUntil(3) { !app.buttons["recording.skipBreak"].exists }, "the held press did not skip the break")
        // Auto-skip flips.
        pause(app, "recording.playPause")
        let auto = app.buttons["recording.autoSkip"]
        XCTAssertTrue(auto.label.hasSuffix("Off"), auto.label)
        auto.tap()
        XCTAssertTrue(waitUntil(3) { app.buttons["recording.autoSkip"].label.hasSuffix("On") }, app.buttons["recording.autoSkip"].label)
        app.buttons["recording.autoSkip"].tap() // leave it off for the next run
        app.terminate()
    }

    @MainActor
    func testARecordingStillBeingMadeHasGoToLiveAtTheBarsEnd() throws {
        let app = try launch("recording-player-golive")
        let live = app.buttons["recording.goLive"]
        pause(app, "recording.playPause")
        // Back to 30 s of the 120, past the break: a slow machine may have played on to near the live point, where Go to
        // live is rightly not offered.
        let bar = app.descendants(matching: .any)["player.scrub"]
        let reached = bar.value as? String ?? "no time"
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(live.waitForExistence(timeout: 20), "no Go to live, paused at \(reached), now \(bar.value ?? "no time"): "
                      + "\(app.buttons.allElementsBoundByIndex.map(\.identifier))")
        XCTAssertTrue(live.isHittable)
        atBarsEnd(live, app.descendants(matching: .any)["player.scrub"], "Go to live")
        XCTAssertFalse(app.descendants(matching: .any)["recording.goLive"].frame.minY < app.frame.height * 0.3,
                       "Go to live is no longer in the top bar")
        app.terminate()
    }

    @MainActor
    func testLiveTVBehindLiveHasGoToLiveAtTheBarsEnd() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        let app = try launch("player")
        pause(app, "player.playPause") // and the play is behind live
        let goLive = app.buttons["player.goToLive"]
        XCTAssertTrue(goLive.waitForExistence(timeout: 5), "no Go to live")
        atBarsEnd(goLive, app.descendants(matching: .any)["player.scrub"], "Go to live")
        // Its middle: the 44 pt it answers to reach a little past the card's edge.
        let card = app.descendants(matching: .any)["player.pad.card"].firstMatch.frame
        XCTAssertTrue(card.contains(CGPoint(x: goLive.frame.midX, y: goLive.frame.midY)), "\(goLive.frame) is not on the card \(card)")
        XCTAssertFalse(app.buttons["player.startOver"].exists, "the iPad has no Start over, nor does the iPhone")
        app.terminate()
    }
}
#endif
