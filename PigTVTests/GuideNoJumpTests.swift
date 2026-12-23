import XCTest

/// 1.12.0 (item 11, T4; Mark 05:58Z): "just remove the jump to button, keep the remainder of tv-guide exactly as it is".
/// The Jump to… button and the page's jump mode are gone from the Apple TV (the iPad dropped Jump to in 1.9.0 G4), and
/// from the iPhone too: its Guide has the iPad's day buttons sideways, its Search only searches (iPhone design, 22 Dec 2026).
/// Source scans of what the tvOS build compiles (`SourceScope.appleTV`; the Guide's views are SwiftUI).
final class GuideNoJumpTests: XCTestCase {
    private let files = ["GuideView.swift", "GuideDayStrip.swift", "GuideSheets.swift",
                         "AppPresenter.swift", "PigTVApp.swift", "GuideChrome.swift", "LibraryView.swift"]

    func testNoJumpToRemainsOnTheTV() throws {
        for file in files {
            let text = SourceScope.appleTV(try SourceFiles.text(file))
            XCTAssertFalse(text.contains("Jump to"), "\(file) still mentions Jump to on the TV")
            XCTAssertFalse(text.contains("guide.jump"), "\(file) still has the Jump to identifier")
            for word in ["GuideJump", "guideJump", "startWithJump", "canJump", "pendingJump", "jumpFocus", "showGuide"] {
                XCTAssertFalse(text.contains(word), "\(file) still has \(word) on the TV")
            }
        }
    }

    /// Every device moves through the days with its day buttons, and Search only searches.
    func testNoDeviceHasJumpTo() throws {
        for file in ["GuideView.swift", "GuideSheets.swift", "SearchPhone.swift", "SearchTabPad.swift"] {
            let text = try SourceFiles.text(file)
            XCTAssertFalse(text.contains("Jump to…"), file)
        }
    }

    /// 1.12.0 (item 11, Mark 15 Dec 10:50Z, decision card): the Jump to chip goes entirely and is NOT replaced by a
    /// Search chip; the TV Guide's band is the Category button and the day chips, as before, with no way into Search
    /// in 1.12.0. Before this change the strip drew a `searchChip` ("guide.search") in Jump to's place.
    func testTheTVStripHasNoJumpAndNoSearchChip() throws {
        let strip = try SourceFiles.text("GuideDayStrip.swift")
        XCTAssertFalse(strip.contains("searchChip"), "no Search chip in Jump to's place")
        XCTAssertFalse(strip.contains("\"guide.search\""))
        XCTAssertFalse(strip.contains("jump") || strip.contains("Jump"))
        let view = try SourceFiles.text("GuideView.swift")
        XCTAssertFalse(view.contains("GuideSearchPage("), "the Guide opens no Search page of its own")
    }

    func testTheJumpFixtureScreenIsGone() throws {
        let app = try SourceFiles.text("PigTVApp.swift")
        XCTAssertFalse(app.contains("\"jump\""), "PIGTV_UI_TEST_SCREEN=jump is gone")
    }

    /// The scope itself, on made-up source.
    func testTheTVScopeDropsTouchOnlyLines() {
        let text = """
        a
        #if os(iOS)
        touch
        #else
        tv
        #endif
        #if !os(tvOS) // touch
        touch2
        #endif
        #if os(tvOS)
        tv2
        #else
        touch3
        #endif
        #if DEBUG
        debug
        #else
        release
        #endif
        z
        """
        let tv = SourceScope.appleTV(text)
        XCTAssertEqual(tv.split(separator: "\n"), ["a", "tv", "tv2", "debug", "release", "z"])
    }
}
