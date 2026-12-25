import XCTest
@testable import PigBase

/// PigTV #627: after a phone call or Siri, what was playing carries on; what was paused stays paused.
final class PlaybackInterruptionTests: XCTestCase {
    func testItPlaysOnOnlyIfTheInterruptionStoppedIt() {
        var rule = PlaybackInterruption()
        rule.stopped() // the player's own word, before the interruption is told
        rule.began(playing: false)
        XCTAssertTrue(rule.ended(mayResume: true, onScreen: true))
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: true), "once")

        rule.began(playing: true) // told while it still plays
        XCTAssertTrue(rule.ended(mayResume: true, onScreen: true))

        rule.changed() // the viewer paused it before the call
        rule.began(playing: false)
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: true))
    }

    func testOnlyWhenTheSystemSaysItMay() {
        var rule = PlaybackInterruption()
        rule.began(playing: true)
        XCTAssertFalse(rule.ended(mayResume: false, onScreen: true))
        XCTAssertFalse(rule.cameOnScreen())
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: true), "that interruption is over")
    }

    func testAPressDuringTheCallIsTheViewers() {
        var rule = PlaybackInterruption()
        rule.began(playing: true)
        rule.changed()
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: true))
    }

    func testBehindAnotherAppItWaitsUntilItIsOnScreen() {
        var rule = PlaybackInterruption()
        XCTAssertFalse(rule.cameOnScreen())
        rule.began(playing: true)
        XCTAssertFalse(rule.cameOnScreen(), "the call is still on")
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: false))
        XCTAssertTrue(rule.cameOnScreen())
        XCTAssertFalse(rule.cameOnScreen(), "once")
        rule.began(playing: true)
        XCTAssertFalse(rule.ended(mayResume: true, onScreen: false))
        rule.began(playing: false) // a second call before it was back
        XCTAssertFalse(rule.cameOnScreen())
        XCTAssertTrue(rule.ended(mayResume: true, onScreen: true), "after the second")
    }
}
