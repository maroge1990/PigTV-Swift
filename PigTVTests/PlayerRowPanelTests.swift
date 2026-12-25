import SwiftUI
import XCTest
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI

/// D-85 rollout batch C (APP-STANDARDS-ROLLOUT.md §1, §5, §6, §7, §9): the players and the Top Shelf. Before build 464 the
/// touch player drew the playing row with a rose tint and ring, the TV bar pills were solid white when the remote was on
/// them, the touch buttons were outlined and the Top Shelf card drew a LIVE capsule.
@MainActor
final class PlayerRowPanelTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        try SourceFiles.text(name)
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

    // Codex review of 465 (finding 12), N10: the bar pills take the TV button type. (The round actions of the old button
    // row did too, until that row, drawn by nothing, was removed.)
    func testThePlayerBarFollowsN10() throws {
        XCTAssertGreaterThanOrEqual(PlayerBarPill.minHeight, 56)
        let text = try source("PlayerControls.swift")
        XCTAssertFalse(text.contains(".font(.system(size: PigType.body, weight: .semibold))"), "the 23 pt pill")
        XCTAssertEqual(text.components(separatedBy: ".font(PigButtonType.tv)").count - 1, 1)
    }
    #endif

    func testTouchPlayerButtonsAreAFillNotAnOutline() throws {
        for file in ["PlayerExtras.swift", "PlayerPhone.swift"] {
            XCTAssertFalse(try source(file).contains("strokeBorder("), "rule 33: no outlined player controls (\(file))")
        }
        #if os(iOS)
        XCTAssertEqual(PlayerButtonFill.restOpacity, 0.18)
        #endif
    }

    func testTheLiveHeadingCountsTheGamesUnderWay() {
        XCTAssertEqual(PlayerGames.heading(.liveGames, live: 3), "Live games · 3 live")
        XCTAssertEqual(PlayerGames.heading(.liveGames, live: 0), "Live games")
        XCTAssertEqual(PlayerGames.heading(.otherChannels, live: 3), "Other channels")
    }

    /// The heading's count leaves out coverage on air before play.
    func testTheLiveCountLeavesOutCoverageBeforePlay() throws {
        let game = try XCTUnwrap(PlayerGames.list(PlayerGamesFixture.front(), hidden: false).first)
        var pre = game
        pre.live = false
        XCTAssertEqual(PlayerGames.liveCount([game, game, pre]), 2)
    }

    func testTheTopShelfCardDrawsADotAndOnNowNotABadge() throws {
        XCTAssertGreaterThanOrEqual(TopShelfCardLayout.version, 4, "the cached cards are drawn again")
        let text = try source("TopShelfCards.swift")
        XCTAssertTrue(text.contains("PigLiveLabel(text: \"On now\""))
        XCTAssertFalse(text.contains("\"LIVE\"") || text.contains("\"Live\""), "a replay is not live")
    }
}
