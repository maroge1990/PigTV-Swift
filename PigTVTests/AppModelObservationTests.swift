import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigState

/// maroge1990/PigTV#50: AppModel is @Observable, so a root view is re-evaluated only by the AppModel properties its body
/// reads. As an ObservableObject, any change re-evaluated every view holding it: a channel change in the player
/// (`switchPlayback`) re-evaluated the tab bar (LibraryView) and the whole TV Guide page beneath the player, and so did
/// a player notice or any other unrelated property. Each count below was one or more on 392.
@MainActor
final class AppModelObservationTests: XCTestCase {
    private var window: UIWindow?
    private var deadline: Duration?

    override func setUp() async throws {
        deadline = AppModel.playerAppearDeadline
        AppModel.playerAppearDeadline = nil // no player screen here: the unseen play must not be ended meanwhile
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        AppModel.playerAppearDeadline = deadline
    }

    /// The tab bar on the TV Guide over a play (the player fixture's: a zap list, a channel playing, nothing resolving),
    /// in a window, settled.
    private func hostPlaying() async throws -> AppModel {
        #if os(iOS)
        // As GuideQuietTests: the upright iPhone's Guide is the On now list; the iPad runs this.
        if UIDevice.current.userInterfaceIdiom == .phone { throw XCTSkip("the iPhone's Guide has no grid") }
        #endif
        let app = AppModel()
        app.injectPlayerFixture(media: nil)
        XCTAssertNotNil(app.playback)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIHostingController(rootView: LibraryView(model: app, initialTab: "guide"))
        window.makeKeyAndVisible()
        self.window = window
        try await until("the Guide is on screen") { GuidePerf.bodyEvaluationsForTesting > 0 }
        // maroge1990/PigTV#419: the Guide's `.task` reads the favourites from the fixture's address (127.0.0.1:3000, nothing
        // listens), and the refused read publishes `favouritesError` and `favouritesAnswered`, which GuideView reads. On a
        // loaded simulator that answer came more than a second after the first screen's last redraw, so the quiet second
        // below passed before it and the refusal's redraw landed in the channel change's window. Wait for the answer itself.
        let browse = try XCTUnwrap(app.browse)
        try await until("the Guide's favourites read has answered", timeout: 30) {
            browse.library.favouritesAnswered && !browse.favouritesBusy
        }
        try await settle()
        return app
    }

    private func until(_ what: String, timeout: TimeInterval = 10, _ ok: @MainActor () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !ok() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(ok(), what)
    }

    /// Until neither body has been evaluated for a whole second: the first screen's own steps are done. #419: up to 30 s,
    /// and a screen that never goes quiet fails here, as a setup fault, rather than being measured anyway.
    private func settle() async throws {
        var last = counts()
        var quietSince = Date()
        let end = Date().addingTimeInterval(30)
        while Date() < end {
            try await Task.sleep(for: .milliseconds(100))
            let now = counts()
            if now != last { last = now; quietSince = Date() } else if Date().timeIntervalSince(quietSince) >= 1 { return }
        }
        XCTFail("setup: the Guide and the tab bar never stayed unredrawn for a second within 30 s")
    }

    private func counts() -> [Int] { [GuidePerf.bodyEvaluationsForTesting, LibraryView.bodyEvaluationsForTesting] }

    /// Body evaluations of GuideView and LibraryView while `event` runs, and for a second after it.
    private func evaluations(during event: () -> Void) async throws -> (guide: Int, library: Int) {
        let before = counts()
        event()
        try await Task.sleep(for: .seconds(1))
        let after = counts()
        return (after[0] - before[0], after[1] - before[1])
    }

    /// A channel change in the player: a new `playback` and `previousChannel`, nothing either page reads.
    private func zap(_ app: AppModel) throws {
        let playing = try XCTUnwrap(app.playback)
        let next = try XCTUnwrap(app.zapList.first { $0.id != playing.channel.id })
        app.switchPlayback(to: next)
        XCTAssertFalse(app.playback === playing, "the channel changed")
    }

    /// #419: on a loaded iPad simulator a stray redraw (a late answer from the first screen's reads) could still land in
    /// the one-second window. A channel change that GuideView observed redraws it on every change, so the test zaps up to
    /// three times, settling between, and fails only if every one of them redrew the Guide.
    func testAChannelChangeDoesNotReevaluateTheGuide() async throws {
        let app = try await hostPlaying()
        var redraws: [Int] = []
        for _ in 0..<3 {
            let seen = try await evaluations { try? zap(app) }
            redraws.append(seen.guide)
            if seen.guide == 0 { break }
            try await settle()
        }
        XCTAssertEqual(redraws.last, 0, "every channel change re-evaluated GuideView.body: \(redraws)")
    }

    func testAChannelChangeDoesNotReevaluateTheTabBar() async throws {
        let app = try await hostPlaying()
        let seen = try await evaluations { try? zap(app) }
        XCTAssertEqual(seen.library, 0, "a channel change re-evaluated LibraryView.body")
    }

    /// The player's notice and Sign in's server step: AppModel properties neither page reads. Up to three times, as above:
    /// a late answer from the first screen's reads can land in the window, but a change the Guide reads redraws it each time.
    func testAnUnrelatedChangeDoesNotReevaluateTheGuide() async throws {
        let app = try await hostPlaying()
        var redraws: [Int] = []
        for turn in 0..<3 {
            let seen = try await evaluations {
                app.playerNotice = "That game is no longer on (\(turn))"
                app.signInAtServer.toggle()
            }
            XCTAssertEqual(seen.library, 0, "an unrelated AppModel change re-evaluated LibraryView.body")
            redraws.append(seen.guide)
            if seen.guide == 0 { break }
            try await settle()
        }
        XCTAssertEqual(redraws.last, 0, "every unrelated AppModel change re-evaluated GuideView.body: \(redraws)")
    }

    /// What the pages do read still redraws them: the categories (the Guide's chips) and a requested tab (the tab bar).
    func testWhatThePagesReadStillReevaluatesThem() async throws {
        let app = try await hostPlaying()
        let guide = try await evaluations { app.requestedTab = "guide" }
        XCTAssertGreaterThan(guide.library, 0, "a requested tab re-evaluates LibraryView")
        let ended = try await evaluations { app.playback = nil }
        XCTAssertGreaterThan(ended.guide, 0, "the end of the play re-evaluates GuideView (it refocuses the grid)")
    }
}
