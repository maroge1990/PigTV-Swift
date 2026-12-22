import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigKit
@testable import RecordingsUI

/// Build 2 (D2, D3, D4; BUILD2-SPEC.md › 1): the Apple TV's one corner pig, owned by the tab view: 66 high at x 80,
/// vertically centred on the system tab bar, shown and hidden with the bar; the splash lands on it; each tab root's content
/// starts at y 140 under the bar.
@MainActor
final class PigCornerMarkTests: XCTestCase {
    /// The pig: x 80, 66 high (the mark's 80 wide footprint), its middle on the bar's middle.
    func testThePigSitsAt80CentredOnTheTabBar() {
        let bar = CGRect(x: 520, y: 36, width: 880, height: 76) // the M1 board's bar
        let mark = PigCornerMarkLayout.frame(bar: bar)
        XCTAssertEqual(mark, CGRect(x: 80, y: 41, width: 80, height: 66))
        XCTAssertEqual(mark.midY, bar.midY, accuracy: 0.5, "centred on the bar")
        XCTAssertEqual(PigCornerMarkLayout.height, 66)
        XCTAssertEqual(PigCornerMarkLayout.width, PigRootHeaderMetrics.markWidth)
        // A whole-width bar view (the capsule centred in it) gives the same middle.
        XCTAssertEqual(PigCornerMarkLayout.frame(bar: CGRect(x: 0, y: 30, width: 1920, height: 88)).midY, 74, accuracy: 0.5)
        // The bar sliding up takes the pig with it.
        XCTAssertEqual(PigCornerMarkLayout.frame(bar: bar.offsetBy(dx: 0, dy: -60)).minY, -19)
    }

    /// Shown with the bar, at its opacity; hidden when the bar is hidden, has no size or is off the screen.
    func testThePigShowsAndHidesWithTheBar() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let bar = CGRect(x: 0, y: 30, width: 1920, height: 88)
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar, hidden: false, alpha: 1, screen: screen), 1)
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar, hidden: false, alpha: 0.4, screen: screen), 0.4, "fading with the bar")
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar, hidden: true, alpha: 1, screen: screen), 0, "the bar hidden")
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar.offsetBy(dx: 0, dy: -200), hidden: false, alpha: 1, screen: screen), 0,
                       "the bar slid off the top")
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: .zero, hidden: false, alpha: 1, screen: screen), 0, "no bar")
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar, hidden: false, alpha: 1.5, screen: screen), 1, "never over 1")
        XCTAssertEqual(PigCornerMarkLayout.opacity(bar: bar.offsetBy(dx: 0, dy: -100), hidden: false, alpha: 1, screen: screen), 1,
                       "partly on screen: still shown")
    }

    /// 1.4.1: the splash lands on the bar's settled place. The samples are those the simulator gave (the bar 46...114, then
    /// the glide's 32.4 pt and the bar laid out 32 pt higher inside the tab view): before, the last one won.
    func testTheSplashLandsOnTheSettledBarWhateverTheGlideDoes() {
        let still = CGRect(x: 0, y: 46, width: 1920, height: 68)
        let raised = still.offsetBy(dx: 0, dy: -32)
        var landing = PigLandingBar()
        XCTAssertNil(landing.frame, "no bar yet")
        landing.sample(bar: still, glide: 0, opacity: 1)
        landing.sample(bar: still, glide: 32.4, opacity: 1)
        landing.sample(bar: raised, glide: 32.4, opacity: 1)
        XCTAssertEqual(landing.frame, still)

        // First seen while it glides: its place on the screen.
        var late = PigLandingBar()
        late.sample(bar: raised, glide: 32, opacity: 1)
        XCTAssertEqual(late.frame, still)

        // Hidden, fading, or sliding up: never the landing spot.
        landing.sample(bar: still.offsetBy(dx: 0, dy: -150), glide: 0, opacity: 0)
        landing.sample(bar: still.offsetBy(dx: 0, dy: -60), glide: 0, opacity: 1)
        landing.sample(bar: still.offsetBy(dx: 0, dy: -20), glide: 0, opacity: 0.4)
        XCTAssertEqual(landing.frame, still)
    }

    /// D2: the content starts at y 140 in window coordinates, whatever the page's own top.
    func testTheContentStartsAt140() {
        XCTAssertEqual(PigTabRootLayout.contentTop, 140)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 0), 140)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 60), 80)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 140), 0)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 170), -30, "a page starting lower reaches up to 140")
        XCTAssertEqual(60 + PigTabRootLayout.topPadding(pageMinY: 60.4), 140, accuracy: 0.5)
    }

    /// #441 (1.20.0; fails before: Recorded added its own 100 below the iPad's top inset, its strip near y 216): the iPad's
    /// Recordings page adds no top of its own and is placed by `padTabRootTop`, whose padding puts its content at y 100 in
    /// window points whatever the page's own top (the status bar and tab bar inset, or none).
    func testTheIPadRecordingsStartAt100InTheWindow() throws {
        XCTAssertEqual(RecordedLayout.top, 0, "no top of its own")
        for pageMinY: CGFloat in [0, 24, 74, 116] {
            XCTAssertEqual(pageMinY + PigTabRootLayout.topPadding(pageMinY: pageMinY, contentTop: CGFloat(PadMetrics.contentTop)),
                           100, accuracy: 0.5, "a page from y \(pageMinY): the strip at y 100")
        }
        let recordings = try SourceFiles.text("RecordingsView.swift")
        XCTAssertTrue(recordings.contains(#".padTabRootTop("recordings")"#), "the iPad's Recorded page is placed like Settings")
        let recorded = try SourceFiles.text("RecordedPage.swift")
        XCTAssertFalse(recorded.contains("static let top = CGFloat(PadMetrics.contentTop)"), "no screen-top constant under the inset")
    }

    /// D4 (spec test): the splash's landing rect is the corner mark's frame on every tab root it can open on, and the flight
    /// ends at 66 high.
    func testTheSplashLandsOnTheCornerMarkOnEveryTabRoot() {
        let bar = CGRect(x: 0, y: 30, width: 1920, height: 88)
        let mark = PigCornerMarkLayout.frame(bar: bar)
        for tab in LibraryView.tabOrder(sportEnabled: true) {
            let title = LibraryView.title(of: tab)
            let handoff = SplashHandoff(playing: true, contentRise: 18)
            handoff.landingTitle = title
            handoff.report(title: title, frame: mark)
            XCTAssertEqual(handoff.target, mark, "\(title): the landing rect is the corner mark's frame")
        }
        let splash = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let landing = SplashFlight.landing(mark: mark, splash: splash, pigInkWidth: 300)
        XCTAssertEqual(landing.offset.width, mark.midX - 960, accuracy: 0.01, "ends top-left")
        XCTAssertEqual(landing.offset.height, mark.midY - 540, accuracy: 0.01)
        XCTAssertEqual(landing.scale * 300, min(80, 66 * 1000 / 797), accuracy: 0.01, "the 66 high mark's ink")
    }

    /// D3/D4 (structural): the tab view owns the corner pig and the splash lands on it, not on a page header.
    func testTheTabViewOwnsTheCornerPig() throws {
        let library = try SourceFiles.text("LibraryView.swift")
        XCTAssertTrue(library.contains("PigCornerMark(title: Self.title(of: selection), state: tabBarState)"))
        let corner = try SourceFiles.text("PigCornerMark.swift")
        XCTAssertTrue(corner.contains(".splashLandingSpot(title)"))
        let header = try SourceFiles.text("PigRootHeader.swift")
        XCTAssertFalse(header.contains(".splashLandingSpot("), "no header pig lands the splash")
    }
}
