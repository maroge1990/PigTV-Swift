import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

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

    /// #461 (1.21.0): a sport tile draws no switch on the iPad or the Apple TV; whether it is followed shows by its fade
    /// alone (full when followed, muted when not, dimmer for one not followed while another is lifted). Fails before
    /// 1.21.0: every tile drew `PigSwitch` (`M.tileFace` did not exist).
    func testASportTileShowsNoSwitchAndFadesWhenNotFollowed() {
        for followed in [true, false] {
            for dimmed in [true, false] {
                XCTAssertFalse(M.tileFace(followed: followed, dimmed: dimmed).showsSwitch, "no switch on a tile")
            }
        }
        XCTAssertEqual(M.tileFace(followed: true, dimmed: false).opacity, 1, "a followed tile is drawn in full")
        XCTAssertEqual(M.tileFace(followed: false, dimmed: false).opacity, M.tileMuted, "one not followed is faded")
        XCTAssertLessThan(M.tileMuted, 1)
        XCTAssertEqual(M.tileFace(followed: false, dimmed: true).opacity, M.tileDimmed, "dimmer while another is lifted")
        XCTAssertLessThan(M.tileDimmed, M.tileMuted)
    }

    /// #462 (1.21.0): on the Apple TV a lifted sport tile draws no ring of its own: it stays focused, so the focus ring is
    /// its one ring (the lift adds shadow and raise). The iPad has no focus ring, so its lift keeps the rose ring. Fails
    /// before 1.21.0: the TV's `SportReorderLift` always drew its 4 pt ring over the focus ring (`M.tileLiftRing` did not
    /// exist).
    func testALiftedTileOnTheTVHasTheFocusRingAlone() {
        #if os(tvOS)
        XCTAssertFalse(M.tileLiftRing, "one ring: the focus ring")
        XCTAssertGreaterThan(M.liftRaise, 0, "the lift still rises")
        #else
        XCTAssertTrue(M.tileLiftRing, "the iPad's lift ring is its only cue")
        #endif
    }

    /// #447 (1.20.1): Settings › Sport fills the iPad's landscape detail column (up to 1040; pages of text rows keep 680),
    /// its tiles stay four to a row (wider), and My favourites goes from three to four across when four cards fit. Fails
    /// before 1.20.1: every iPad Settings page was capped at 680 and the favourites were always three across
    /// (`widePageWidth` and `favouriteColumns` did not exist).
    func testTheSportPageFillsTheLandscapeWidthAndItsFavouritesGoFourAcross() {
        #if os(iOS)
        XCTAssertEqual(SettingsMetrics.pageWidth, 680, "text-row pages keep 680")
        XCTAssertEqual(SettingsMetrics.widePageWidth, 1040, "Settings › Sport fills a 13-inch landscape's detail column")
        #else
        XCTAssertEqual(SettingsMetrics.widePageWidth, SettingsMetrics.pageWidth, "the Apple TV's page is unchanged")
        #endif
        XCTAssertEqual(SettingsSportHome.tileColumns, 4, "the tiles stay four to a row, wider")
        let gap = 12.0
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 0, gap: gap), 3, "not measured yet: as before")
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 640, gap: gap), 3, "the 680 page (portrait, 11-inch)")
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 835, gap: gap), 3, "four cards of 200 need 836")
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 836, gap: gap), 4)
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 1000, gap: gap), 4, "a 13-inch in landscape")
        XCTAssertEqual(SettingsSportHome.favouriteColumns(width: 2000, gap: gap), 4, "never more than four")
    }
}
