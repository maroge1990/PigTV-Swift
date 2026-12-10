import SwiftUI
import XCTest
@testable import PigTV

/// D-85 rollout batch C (APP-STANDARDS-ROLLOUT.md §1, §5, §6, §7, §9): the players and the Top Shelf. Before build 464 the
/// touch player drew the playing row with a rose tint and ring, the TV bar pills were solid white when the remote was on
/// them, the touch buttons were outlined and the Top Shelf card drew a LIVE capsule.
@MainActor
final class PlayerRowPanelTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("PigTV")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.sources.appendingPathComponent(name), encoding: .utf8)
    }

    func testTouchDrawsNoRingForPlaying() {
        #if os(tvOS)
        XCTAssertTrue(PlayerRowPanel.drawsHighlight(true), "the TV's remote cursor is its focus")
        #else
        XCTAssertFalse(PlayerRowPanel.drawsHighlight(true), "rule 26: no selected row on touch")
        #endif
        XCTAssertFalse(PlayerRowPanel.drawsHighlight(false))
    }

    #if os(tvOS)
    func testTheTVBarPillIsRoseWhenTheRemoteIsOnIt() {
        XCTAssertEqual(PlayerBarPill.fill(selected: true, destructive: false), Color.pigMediaAccent)
        XCTAssertEqual(PlayerBarPill.glyph(selected: true, destructive: false), Color.pigOnAccent)
        XCTAssertEqual(PlayerBarPill.fill(selected: true, destructive: true), Color.pigDanger, "D-67: Go to live stays red")
    }

    // Codex review of 465 (finding 12), N10: the bar pills and the round actions' names take the TV button type.
    func testThePlayerBarFollowsN10() throws {
        XCTAssertGreaterThanOrEqual(PlayerBarPill.minHeight, 56)
        let text = try source("PlayerControls.swift")
        XCTAssertFalse(text.contains(".font(.system(size: PigType.body, weight: .semibold))"), "the 23 pt pill")
        XCTAssertFalse(text.contains("Text(item.label).font(.system(size: PigType.caption"), "the 23 pt caption")
        XCTAssertEqual(text.components(separatedBy: ".font(PigButtonType.tv)").count - 1, 2)
    }
    #endif

    func testTouchPlayerButtonsAreAFillNotAnOutline() throws {
        let text = try source("PlayerExtras.swift")
        XCTAssertFalse(text.contains("strokeBorder("), "rule 33: no outlined player controls")
        #if os(iOS)
        XCTAssertEqual(PlayerButtonFill.restOpacity, 0.18)
        #endif
    }

    func testTheLiveHeadingCountsTheGamesUnderWay() {
        XCTAssertEqual(PlayerGames.heading(.liveGames, live: 3), "Live games · 3 live")
        XCTAssertEqual(PlayerGames.heading(.liveGames, live: 0), "Live games")
        XCTAssertEqual(PlayerGames.heading(.otherChannels, live: 3), "Other channels")
    }

    // Codex review of 465 (finding 10): the touch panel has the section pills (switching in place) and the live count,
    // which leaves out coverage on air before play.
    func testTheTouchPanelHasTheSectionPillsAndTheLiveCount() throws {
        let game = try XCTUnwrap(PlayerGames.list(PlayerGamesFixture.front(), hidden: false).first)
        var pre = game
        pre.live = false
        XCTAssertEqual(PlayerGames.liveCount([game, game, pre]), 2)
        let text = try source("PlayerExtras.swift")
        XCTAssertTrue(text.contains("PlayerSectionTabs(sections: sections(games), current: current"), "the pills on touch")
        // Codex review of 478 (finding F): the header and the rows share one observed snapshot.
        XCTAssertTrue(text.contains("observingGames { games in"), "the header reads the observed games")
        XCTAssertTrue(text.contains("PlayerChannelPanel(app: app, section: current, games: games"), "the rows get the same games")
        XCTAssertTrue(text.contains("{ shown = $0 }"), "a pill switches the list without closing the panel")
    }

    func testTheTopShelfCardDrawsADotAndLiveNotABadge() throws {
        XCTAssertGreaterThanOrEqual(TopShelfCardLayout.version, 2, "the cached cards are drawn again")
        let text = try source("TopShelfCards.swift")
        XCTAssertTrue(text.contains("PigLiveLabel(text: \"Live\""))
        XCTAssertFalse(text.contains("\"LIVE\""))
    }
}
