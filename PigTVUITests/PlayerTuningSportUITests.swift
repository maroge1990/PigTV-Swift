import XCTest

/// 1.12.0 (item 4, T17; SPEC-1.12.0 tuning-screen TC1-TC4): a play started from Sport tunes on a card that shows the
/// game, not the channel, and never "Next". PIGTV_UI_TEST_SCREEN=player-tuning with PIGTV_UI_TEST_TUNING_SPORT=1: the
/// play is PlayerGamesFixture's game (Packers v Bears, the household shows scores), and the resolve never answers, so
/// the card stays. Apple TV has no Close player under it; touch keeps one.
final class PlayerTuningSportUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func testAPlayFromSportTunesOnTheGame() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "player-tuning"
        app.launchEnvironment["PIGTV_UI_TEST_TUNING_SPORT"] = "1"
        app.launch()
        let card = app.descendants(matching: .any)["tuning.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the tuning card")
        let showing = { (words: String) in
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).count > 0
        }
        XCTAssertTrue(waitUntil(5) { showing("Green Bay Packers") && showing("Chicago Bears") }, "the game's teams")
        XCTAssertFalse(showing("Next:"), "no Next row")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tuning-sport"
        shot.lifetime = .keepAlways
        add(shot)
        #if os(tvOS)
        XCTAssertFalse(app.buttons["Close player"].exists, "no Close player under the card on Apple TV")
        #else
        XCTAssertTrue(app.buttons["Close player"].exists, "touch keeps Close player")
        #endif
    }
}
