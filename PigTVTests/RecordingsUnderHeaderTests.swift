import XCTest
@testable import PigBase
@testable import RecordingsUI

/// maroge1990/PigTV#670: the Recordings lists end under the page's header.
final class RecordingsUnderHeaderTests: XCTestCase {
    /// Recorded, Scheduled and Recurring each use the top edge, and no list draws past its frame without it. Fails before
    /// the fix: the three were `.scrollClipDisabled()` with nothing at the top, so cards passed over the header.
    func testTheThreeListsEndUnderTheHeader() throws {
        let page = try SourceFiles.text("RecordedPage.swift")
        let sections = try SourceFiles.text("ScheduledSection.swift")
        let use = ".recordingsUnderHeader(phone: phone)"
        XCTAssertEqual(page.components(separatedBy: use).count - 1, 1, "Recorded")
        XCTAssertEqual(sections.components(separatedBy: use).count - 1, 2, "Scheduled and Recurring")
        XCTAssertFalse(sections.contains(".scrollClipDisabled()"), "a list with no top edge")
        XCTAssertTrue(page.contains("SportPageTopMask(overdraw: SportPageTopMask.tvOverdraw, fade: !phone, fadeHeight: RecordingsTopEdge.fade)"), "the edge itself")
        XCTAssertTrue(page.contains(".padding(.top, -RecordingsTopEdge.rise)"), "risen into the gap under the header")
    }

    /// A card or row the Apple TV brings to the list's top keeps its ring clear of the fade (the Recorded cards grow
    /// by `.tile`'s points, the most on this page), and the edge never passes the header: the list sits `PigSpacing.m`
    /// under it.
    func testAFocusedCardAtTheTopKeepsItsRing() {
        #if os(tvOS)
        XCTAssertGreaterThanOrEqual(RecordingsTopEdge.rise - RecordingsTopEdge.fade,
                                    PigFocus.ringOutset + PigFocusLift.tile.maxGrowth)
        XCTAssertLessThanOrEqual(RecordingsTopEdge.rise, PigSpacing.m)
        #else
        XCTAssertEqual(RecordingsTopEdge.rise, 0, "touch draws no focus")
        #endif
    }
}
