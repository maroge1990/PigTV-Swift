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

extension XCUIElementQuery {
    /// Build 2 (D9/D12): the banners are one strip of whole cards, the neighbours drawn too but disabled, so the banner's
    /// title is the current card's: the enabled one.
    var bannerTitle: XCUIElement {
        matching(NSPredicate(format: "identifier == 'sport.front.banner.title' AND enabled == true")).firstMatch
    }
}
