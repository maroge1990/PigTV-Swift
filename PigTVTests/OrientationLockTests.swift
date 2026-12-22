#if os(iOS)
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsUI

/// #336: the iPhone crashed (_dispatch_assert_queue_fail) when UIKit called `requestGeometryUpdate`'s error handler on a
/// background queue: the handler was a closure written inside `OrientationLock`, main-actor isolated under the target's
/// default isolation, so the runtime's isolation check trapped. The handler is now a nonisolated function.
final class OrientationLockTests: XCTestCase {
    /// Called the way UIKit calls it: off the main thread. Main-actor isolated, this would not compile here (a synchronous
    /// call from a nonisolated context); as a closure it would trap at run time.
    func testTheGeometryErrorHandlerRunsOffTheMainThread() {
        let done = expectation(description: "handler returned")
        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread)
            OrientationLock.geometryUpdateFailed(NSError(domain: "UISceneErrorDomain", code: 101))
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    /// The function is what is handed to UIKit: it must be usable as a Sendable error handler.
    func testTheHandlerIsASendableErrorHandler() {
        let handler: @Sendable (any Error) -> Void = OrientationLock.geometryUpdateFailed
        let done = expectation(description: "detached call returned")
        Task.detached {
            handler(CocoaError(.featureUnsupported))
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    /// 1.6.1 (B2): a Guide test screen's hold lasts until its Guide first shows, never for the life of the process.
    func testAGuideFixtureHoldsOnlyUntilItsGuideShows() {
        XCTAssertTrue(OrientationLock.fixtureHolds(true, guideShowing: false), "another tab reported before the fixture loads")
        XCTAssertFalse(OrientationLock.fixtureHolds(true, guideShowing: true), "the Guide showed: released")
        XCTAssertFalse(OrientationLock.fixtureHolds(false, guideShowing: false))
    }

    /// TestFlight 504 (Mark): an iPhone is portrait only, except the full-screen player (landscape) and the TV Guide (it
    /// may turn); an iPad turns every way everywhere. A large iPhone turned sideways drew the iPad's landscape page.
    func testAnIPhoneIsPortraitExceptThePlayerAndTheGuide() {
        XCTAssertEqual(OrientationLock.policy(phone: true, player: false, guide: false), .portrait)
        XCTAssertEqual(OrientationLock.policy(phone: true, player: false, guide: true), .allButUpsideDown)
        XCTAssertEqual(OrientationLock.policy(phone: true, player: true, guide: false), .landscape)
        XCTAssertEqual(OrientationLock.policy(phone: true, player: true, guide: true), .landscape, "the player over the guide")
        for player in [false, true] {
            for guide in [false, true] {
                XCTAssertEqual(OrientationLock.policy(phone: false, player: player, guide: guide), .all, "an iPad")
            }
        }
    }
}
#endif
