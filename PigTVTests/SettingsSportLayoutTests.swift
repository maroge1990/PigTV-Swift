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

    /// #427: every favourite card is one fixed height built from fixed slots: the badge's slot, the name's two lines and
    /// the small line's space, whatever a card has. Fails before 1.19.0: the height was a minimum (`fixedCardHeight` did
    /// not exist), so a card with a badge, a two-line name or a competition line grew.
    func testFavouriteCardsAreOneFixedHeightFromFixedSlots() {
        let text = M.textHeight(nameLine: M.nameLine, smallLine: M.smallLine, spacing: M.textSpacing)
        XCTAssertEqual(text, 2 * M.nameLine + M.textSpacing + M.smallLine, "two name lines and the small line")
        XCTAssertEqual(M.cardText, text)
        XCTAssertEqual(M.cardHeight, 2 * M.cardPadding + max(M.badge, text))
        XCTAssertGreaterThanOrEqual(M.cardHeight, 2 * M.cardPadding + M.badge, "the badge's slot fits")
        XCTAssertGreaterThanOrEqual(M.cardHeight, 2 * M.cardPadding + text, "a two-line name and its small line fit")
        // The same height for a card with and without a badge, one or two name lines, with or without its small line:
        // the slots do not depend on the card.
        XCTAssertEqual(M.fixedCardHeight(badge: 64, padding: 18, nameLine: 29, smallLine: 29, spacing: 3), 126)
        XCTAssertEqual(M.fixedCardHeight(badge: 120, padding: 10, nameLine: 19, smallLine: 17, spacing: 2), 140,
                       "a badge taller than the text sets the height")
    }

    /// #434: on the iPad a Settings › Sport pop-up's content is bound to the card's inner width, and its switch rows sit
    /// inside it. Fails before 1.19.0: the iPad's `settingsPopUpCard()` bound nothing (`SettingsPadPopUp` did not exist).
    func testTheIPadPopUpsRowsStayInsideTheCard() {
        for screen in [1376.0, 1180, 1032, 820, 744] {
            let card = PadCardWidth.medium.fitted(screen: screen)
            let content = SettingsPadPopUp.contentWidth(screen: screen)
            XCTAssertEqual(content, card - 2 * Double(PadCardMetrics.padding), "the card less its padding (\(screen))")
            XCTAssertLessThanOrEqual(content, SettingsPadPopUp.maxContentWidth, "the bound holds on every iPad (\(screen))")
            let row = SettingsPadPopUp.rowWidth(screen: screen)
            XCTAssertLessThan(row, content, "a row is inset inside the content (\(screen))")
            XCTAssertEqual(row + 2 * SettingsPadPopUp.rowInset, content)
        }
        XCTAssertEqual(SettingsPadPopUp.maxContentWidth, 640 - 48)
        XCTAssertEqual(SettingsPadPopUp.contentWidth(screen: 0), 0)
        #if os(iOS)
        XCTAssertEqual(M.listInset, CGFloat(SettingsPadPopUp.rowInset))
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

    /// #447 (1.20.1): an iPad tile's drag begins only once the finger has moved, never at zero distance (a hold still
    /// lifts first). Fails before 1.20.1: the drag's minimum was 0 (`touchDragStart` did not exist), and that drag claimed
    /// every touch that began on a tile, so a swipe from a tile did not scroll the page (the iPad UI test
    /// `testASwipeStartingOnASportTileScrollsThePage` is the end-to-end check).
    func testATilesDragStartsOnlyOnceTheFingerMoves() {
        XCTAssertGreaterThan(SettingsSportHome.touchDragStart, 0)
        XCTAssertLessThanOrEqual(SettingsSportHome.touchDragStart, 10, "small: a hold then a move still drags at once")
    }
}
