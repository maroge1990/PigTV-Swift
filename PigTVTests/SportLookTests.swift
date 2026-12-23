import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// The look review's Sport fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Sport").
final class SportLookTests: XCTestCase {
    /// A badge draws the drawing's main object alone: a ball is round, never a wide pitch.
    func testABadgeDrawsTheMainObjectOfTheLineArt() throws {
        for (sport, chosen) in SportLineArtRules.badgeStrokes {
            let all = SportLineArtRules.strokes(sport)
            XCTAssertTrue(chosen.allSatisfy(all.indices.contains), "\(sport): every stroke exists")
            XCTAssertEqual(Set(chosen).count, chosen.count, "\(sport): each once")
            XCTAssertLessThan(chosen.count, all.count, "\(sport): not the whole drawing")
        }
        let ball = try XCTUnwrap(SportLineArtRules.bounds("Football"))
        XCTAssertEqual(ball.width / ball.height, 1, accuracy: 0.1, "the ball, not the pitch")
        XCTAssertEqual(SportLineArtRules.badgeArt("Golf").count, SportLineArtRules.strokes("Golf").count, "one object already: whole")
    }

    /// The motorsport badge was three ovals, a target: it is a round wheel with spokes, the first straight up.
    func testTheMotorsportBadgeIsAWheelWithSpokes() throws {
        let box = try XCTUnwrap(SportLineArtRules.bounds("Motorsport"))
        XCTAssertEqual(box.width, 100, accuracy: 0.01)
        XCTAssertEqual(box.height, 100, accuracy: 0.01)
        let spokes = SportLineArtRules.badgeArt("Motorsport").filter { $0.count == 2 }
        XCTAssertEqual(spokes.count, 5)
        XCTAssertEqual(try XCTUnwrap(spokes.first?.last).y, -33, accuracy: 0.01)
        XCTAssertNotNil(SportLineArtRules.badgePath("Motorsport", side: 24))
    }

    /// Mark, 23 Dec: the hold menu says what the press does, as the Recordings menu.
    func testTheHoldMenuSaysMarkAsWatched() throws {
        let page = try SourceFiles.text("SportHomePage.swift")
        XCTAssertFalse(page.contains("Button(\"Watched\")"))
        XCTAssertTrue(page.contains("Button(RecordingActions.watchedLabel(watched: false))"))
    }

    /// The star stands beside the event's name, not after its session line.
    func testAFollowedEventsStarIsBesideItsName() throws {
        let source = try SourceFiles.text("SportHomeCards.swift")
        let start = try XCTUnwrap(source.range(of: "struct SportHomeEventLines"))
        let lines = source[start.upperBound...]
        let star = try XCTUnwrap(lines.range(of: "star.fill")), subtitle = try XCTUnwrap(lines.range(of: "if let subtitle"))
        XCTAssertLessThan(star.lowerBound, subtitle.lowerBound)
    }

    /// The channel picker's numbers read on the recommended row's tint.
    func testTheChannelPickersNumbersAreNotTertiary() throws {
        for file in ["SportPages.swift", "SportChannelCard.swift"] {
            let text = try SourceFiles.text(file)
            XCTAssertTrue(text.contains("SportChannelNumber(number: number)"), file)
            XCTAssertFalse(text.contains("ChannelNumberText(number:"), file)
        }
    }
}
