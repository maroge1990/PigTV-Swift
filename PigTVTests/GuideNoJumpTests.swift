import XCTest

/// 1.12.0 (item 11, T4; Mark 05:58Z): "just remove the jump to button, keep the remainder of tv-guide exactly as it is".
/// The Jump to… button and the page's jump mode are gone, app-wide (the iPad dropped Jump to in 1.9.0 G4). Now, Earlier,
/// Later and Search stay, and the Guide's Search page stays a page. Source scans (the Guide's views are SwiftUI).
final class GuideNoJumpTests: XCTestCase {
    private let files = ["GuideView.swift", "GuideDayStrip.swift", "GuideSheets.swift", "GuidePages.swift",
                         "AppSearchHost.swift", "AppPresenter.swift", "PigTVApp.swift", "GuideChrome.swift", "LibraryView.swift"]

    func testNoJumpToRemains() throws {
        for file in files {
            let text = try SourceFiles.text(file)
            XCTAssertFalse(text.contains("Jump to"), "\(file) still mentions Jump to")
            XCTAssertFalse(text.contains("guide.jump"), "\(file) still has the Jump to identifier")
            for word in ["GuideJump", "guideJump", "startWithJump", "canJump", "pendingJump", "jumpFocus"] {
                XCTAssertFalse(text.contains(word), "\(file) still has \(word)")
            }
        }
    }

    func testTheGuideRouteHasNoJumpCase() throws {
        let pages = try SourceFiles.text("GuidePages.swift")
        XCTAssertFalse(pages.contains("search(jump"), "GuideRoute.search has no jump flag")
        XCTAssertTrue(pages.contains("case search"), "the Search page stays a page")
        let view = try SourceFiles.text("GuideView.swift")
        XCTAssertFalse(view.contains("jump: true") || view.contains("jump: false"))
        for tool in ["\"Now\"", "\"Earlier\"", "\"Later\"", "\"Search\""] {
            XCTAssertTrue(view.contains(tool), "\(tool) stays")
        }
    }

    func testTheTVStripHasASearchChipAndNoJump() throws {
        let strip = try SourceFiles.text("GuideDayStrip.swift")
        XCTAssertTrue(strip.contains("searchChip"), "the strip's last chip is Search")
        XCTAssertTrue(strip.contains("Text(\"Search\")") && strip.contains("\"guide.search\""))
        XCTAssertFalse(strip.contains("jump") || strip.contains("Jump"))
        let view = try SourceFiles.text("GuideView.swift")
        XCTAssertTrue(view.contains("search: { path.append(.search) })"), "the chip opens the Guide's Search page")
    }

    func testTheJumpFixtureScreenIsGone() throws {
        let app = try SourceFiles.text("PigTVApp.swift")
        XCTAssertFalse(app.contains("\"jump\""), "PIGTV_UI_TEST_SCREEN=jump is gone")
    }
}
