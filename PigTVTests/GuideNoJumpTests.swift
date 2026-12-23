import XCTest

/// 1.12.0 (item 11, T4; Mark 05:58Z): "just remove the jump to button, keep the remainder of tv-guide exactly as it is".
/// The Jump to… button and the page's jump mode are gone from the Apple TV (the iPad dropped Jump to in 1.9.0 G4), and
/// from the iPhone's Guide too: sideways it has the iPad's day buttons (iPhone design, 22 Dec 2026). The Search page stays.
/// Source scans of what the tvOS build compiles (`SourceScope.appleTV`; the Guide's views are SwiftUI).
final class GuideNoJumpTests: XCTestCase {
    private let files = ["GuideView.swift", "GuideDayStrip.swift", "GuideSheets.swift", "GuidePages.swift",
                         "AppSearchHost.swift", "AppPresenter.swift", "PigTVApp.swift", "GuideChrome.swift", "LibraryView.swift"]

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

    func testTheTVGuideRouteHasNoJumpCase() throws {
        let pages = SourceScope.appleTV(try SourceFiles.text("GuidePages.swift"))
        XCTAssertFalse(pages.contains("search(jump") || pages.contains("case jump"), "the TV's GuideRoute has no jump mode")
        XCTAssertTrue(pages.contains("case search"), "the Search page stays a page")
        let view = SourceScope.appleTV(try SourceFiles.text("GuideView.swift"))
        XCTAssertFalse(view.contains("jump: true") || view.contains("jump: false") || view.contains(".jump"))
    }

    /// The iPhone's Guide moves through the days with the day buttons; the app-level Search keeps its own day and hour
    /// panel and its route to the Guide.
    func testTheGuideHasDayButtonsAndSearchKeepsItsJump() throws {
        let view = try SourceFiles.text("GuideView.swift")
        XCTAssertFalse(view.contains("Jump to…"), "no Jump to… on any Guide")
        XCTAssertTrue(view.contains("app.presenter.guideJump"), "the app-level Search's Show guide reaches the Guide")
        let sheets = try SourceFiles.text("GuideSheets.swift")
        for word in ["nonisolated enum GuideJump", "private var jumpPanel", "Button(\"Show guide\"", "startWithJump && canJump"] {
            XCTAssertTrue(sheets.contains(word), "GuideSheets lost \(word)")
        }
        let host = try SourceFiles.text("AppSearchHost.swift")
        XCTAssertTrue(host.contains("presenter.guideJump = date") && host.contains("canJump: canJump"))
        let pages = try SourceFiles.text("GuidePages.swift")
        XCTAssertTrue(pages.contains("case jump"))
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
