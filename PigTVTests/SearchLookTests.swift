import XCTest

/// The look review's Search fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md).
final class SearchLookTests: XCTestCase {
    /// The iPad's Search tab stands on the page every tab has.
    func testTheSearchTabHasThePagesBackdrop() throws {
        let page = try SourceFiles.text("SearchTabPad.swift")
        XCTAssertTrue(page.contains(".pigTabRootBackdrop()"))
    }
}
