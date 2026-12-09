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

    func testTheTopShelfCardDrawsADotAndLiveNotABadge() throws {
        XCTAssertGreaterThanOrEqual(TopShelfCardLayout.version, 2, "the cached cards are drawn again")
        let text = try source("TopShelfCards.swift")
        XCTAssertTrue(text.contains("PigLiveLabel(text: \"Live\""))
        XCTAssertFalse(text.contains("\"LIVE\""))
    }
}
