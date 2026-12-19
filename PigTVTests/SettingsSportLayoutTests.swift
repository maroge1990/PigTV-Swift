import XCTest
@testable import PigTV

/// 1.19.0: Settings › Sport's layout metrics (Apple TV and iPad): the focus room of its grids and lists (#422).
final class SettingsSportLayoutTests: XCTestCase {
    private typealias M = SettingsSportHomeMetrics

    /// #422: My favourites' grid keeps room on each side for a focused card's lift and ring (cards narrower than a wide
    /// row lift by `.card`'s full growth). Fails before 1.19.0: the grid filled the page's width and had no room.
    func testMyFavouritesKeepsRoomForTheFocusedCard() {
        #if os(tvOS)
        for width in [CGFloat(280), 360, 520] {
            let growth = (PigFocusLift.card.scale(forWidth: width) - 1) * width / 2
            XCTAssertGreaterThanOrEqual(M.gridRoom, PigFocus.ringOutset + growth, "a \(width) pt card")
        }
        XCTAssertGreaterThanOrEqual(M.gridGap, M.gridRoom, "a focused card's ring never reaches its neighbour")
        #else
        XCTAssertEqual(M.gridRoom, 0, "touch draws no focus")
        #endif
    }

    /// #422 (audit): Choose competitions' and Add favourite's lists keep room inside their scroll view for a focused row.
    func testThePopUpListsKeepRoomForTheFocusedRow() {
        #if os(tvOS)
        let rowWidth = M.popUpWidth - 2 * PigSpacing.xl - 2 * M.listRoom
        let growth = (PigFocusLift.card.scale(forWidth: rowWidth) - 1) * rowWidth / 2
        XCTAssertGreaterThanOrEqual(M.listRoom, PigFocus.ringOutset + growth)
        XCTAssertGreaterThan(M.listRoom, 0)
        #else
        XCTAssertEqual(M.listRoom, 0)
        #endif
    }
}
