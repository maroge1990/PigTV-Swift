import XCTest
import Foundation

/// Polls `condition` until it holds or `timeout` passes; true when it held. For UI tests
/// that would otherwise sleep a fixed time and then assert: instant when the app is quick,
/// patient when the simulator is loaded (a fixed sleep fails then, and wastes time when not).
func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return condition()
}

#if os(iOS)
/// Pauses, which keeps the controls up. They hide after 4 idle seconds, and a tap on the picture shows or hides them,
/// so on a slow machine they can go between looking for Pause and the tap on it: tried again until it reads Play.
func pausePlayer(_ app: XCUIApplication, _ id: String) {
    let button = app.buttons[id]
    let paused = app.buttons.matching(identifier: id).matching(NSPredicate(format: "label == 'Play'")).firstMatch
    for _ in 0..<8 where !paused.exists {
        // Its place from one reading: a tap on the element itself fails the test when the controls have just gone, while
        // one at its place brings them back.
        if let frame = (try? button.snapshot())?.frame {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
            _ = paused.waitForExistence(timeout: 6)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            _ = button.waitForExistence(timeout: 3) // pressed as soon as it is there, before the controls go again
        }
    }
    XCTAssertTrue(paused.exists, "not paused with the controls up")
}
#endif

extension XCUIElementQuery {
    /// Build 2 (D9/D12): the banners are one strip of whole cards, the neighbours drawn too but disabled, so the banner's
    /// title is the current card's: the enabled one.
    var bannerTitle: XCUIElement {
        matching(NSPredicate(format: "identifier == 'sport.front.banner.title' AND enabled == true")).firstMatch
    }
}
