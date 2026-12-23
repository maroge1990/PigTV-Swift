import XCTest
@testable import PigBase
@testable import RecordingsCore
@testable import SportUI

/// 1.12.0 (items 2 and 12, Mark 06:04Z): a game's Record pop-up on the Apple TV has no plan pills (it records this game;
/// every game of a followed team lives in Settings › Sport), a show keeps its three choices in one row, never cut. Before
/// 1.12.0 a game offered This game / Every <team> game / Every <league> game, and the four pills were cut ("Every Pant…").
final class RecordPopUpRulesTests: XCTestCase {
    func testAGameOffersNoPlanChoicesOnTheTelevision() {
        XCTAssertFalse(RecordPopUpRules.offersPlans(isGame: true, choices: 4, gamePills: false), "a game: no pills")
        XCTAssertTrue(RecordPopUpRules.offersPlans(isGame: false, choices: 3, gamePills: false), "a show keeps its three")
        XCTAssertTrue(RecordPopUpRules.offersPlans(isGame: true, choices: 4, gamePills: true), "the iPhone's design")
        XCTAssertFalse(RecordPopUpRules.offersPlans(isGame: false, choices: 1, gamePills: false), "one choice: no switch")
    }

    /// 1.12.1 (I1, RECORD-POPUP-SPEC.md): the iPad's Record pop-up takes the Apple TV design: no game plan pills (S17), a
    /// show's choices as pills (not the segmented switch), Quality not Channel, filled rows with no border, words only on
    /// the buttons and no Cancel (a tap outside or Escape closes it). The iPhone keeps its own design until its parity
    /// build. Before 1.12.1 the iPad drew the iPhone's: game pills, the segmented switch, Channel, outlined rows, symbols
    /// and Cancel.
    func testTheIPadTakesTheAppleTVDesign() {
        for look in [RecordPopUpLook.tv, .pad] {
            XCTAssertTrue(look.tvDesign && look.kicker && look.pills && look.qualityRow, "\(look): the TV's design")
            XCTAssertFalse(look.gamePlanPills, "\(look): a game has no plan pills")
            XCTAssertFalse(look.groupBorder || look.listDividers, "\(look): filled rows, no border, no dividers")
            XCTAssertFalse(look.cancelButton, "\(look): no Cancel button")
            XCTAssertFalse(look.buttonSymbols, "\(look): words only")
        }
        let phone = RecordPopUpLook.phone
        XCTAssertFalse(phone.tvDesign || phone.kicker || phone.pills || phone.qualityRow, "the iPhone keeps its own design")
        XCTAssertTrue(phone.gamePlanPills && phone.groupBorder && phone.listDividers && phone.cancelButton && phone.buttonSymbols)
    }

    /// 1.12.1 (I1): the page chooses its look by the device (the TV; the iPad; the iPhone), draws no form-sheet size on
    /// the iPad, and gives the iPad its pill style and the Quality ✓ list (no longer tvOS only).
    func testTheRecordPageDrawsTheIPadInTheTVDesign() throws {
        let page = try SourceFiles.text("RecordPage.swift")
        XCTAssertTrue(page.contains("compact ? .phone : .pad"), "the iPad's look")
        XCTAssertFalse(page.contains("presentationSizing(.form)"), "no form sheet on the iPad: the card hugs its content")
        XCTAssertTrue(page.contains(".buttonStyle(RecordPadPillStyle(selected: what == option))"), "the iPad's pills")
        XCTAssertTrue(page.contains("if look.qualityRow { qualityPage(now: now) } else { channelPage(now: now) }"),
                      "Quality, not Channel, on the iPad")
        XCTAssertTrue(page.contains("} else if look.cancelButton {"), "Cancel only where the look has it")
        XCTAssertFalse(page.contains("#if os(tvOS)\n    // MARK: Quality page"), "the Quality list is not tvOS only")
    }

    /// The TV card's content is 976 pt wide (1120 less 72 a side), pills 18 apart. Codex R1 #14 (spec item 2): a show's
    /// three choices are always one row of equal widths that never runs past the card, however wide the widest label
    /// (its words shrink to fit, `pillMinimumScale`): never 2 + 1. Only four choices go 2 × 2.
    func testAShowsThreePillsStayOneRowAndNeverCut() {
        let share = (976.0 - 2 * 18) / 3
        for widest in [300, share, share + 0.1, share + 20, 600] {
            let perRow = RecordPopUpRules.pillsPerRow(widest: widest, width: 976, count: 3, spacing: 18)
            XCTAssertEqual(perRow, 3, "one row at widest \(widest)")
            let rows = (3 + perRow - 1) / perRow
            XCTAssertEqual(rows, 1, "the three share one vertical position")
            let pill = RecordPopUpRules.pillWidth(widest: widest, width: 976, perRow: perRow, spacing: 18)
            XCTAssertEqual(pill, min(widest, share), accuracy: 0.001, "one width: the widest, at most its share")
            XCTAssertLessThanOrEqual(pill * 3 + 2 * 18, 976 + 0.001, "the row stays inside the card")
        }
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 600, width: nil, count: 3, spacing: 18), 3, "no width offered")
        XCTAssertGreaterThan(RecordPopUpRules.pillMinimumScale, 0)
        XCTAssertLessThan(RecordPopUpRules.pillMinimumScale, 1, "the words may shrink rather than be cut")
    }

    func testOnlyFourChoicesGoTwoByTwo() {
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 300, width: 976, count: 4, spacing: 18), 2, "four that do not fit: 2 × 2")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 200, width: 976, count: 4, spacing: 18), 4)
        XCTAssertEqual(RecordPopUpRules.pillWidth(widest: 300, width: 976, perRow: 2, spacing: 18), 300)
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 600, width: 976, count: 2, spacing: 18), 2, "two stay a row")
    }

    /// Codex R1 #14 follow-up (spec item 2, "never cut"): a show pill's words shrink to fit, then wrap onto two lines;
    /// never "…". The smallest size they shrink to keeps the television's 23 pt floor. Before, the label was one line
    /// with a minimum scale and tail truncation, so a label past that scale was cut.
    func testAShowPillShrinksThenWrapsAndIsNeverCut() throws {
        XCTAssertEqual(RecordPopUpRules.pillMinimumSize(size: 26, floor: 23), 23, "the TV's floor: 26 pt shrinks to 23 at most")
        XCTAssertEqual(RecordPopUpRules.pillMinimumSize(size: 40, floor: 23), 28, accuracy: 0.001, "else the minimum scale")
        XCTAssertEqual(RecordPopUpRules.pillMinimumSize(size: 20, floor: 0), 14, accuracy: 0.001, "touch has no floor")
        XCTAssertEqual(RecordPopUpRules.longFixturePillWords("Every new episode"), "Every new episode of this series")
        let page = try SourceFiles.text("RecordPage.swift")
        let label = try XCTUnwrap(page.range(of: "private struct RecordPillLabel: View {"))
        let rows = try XCTUnwrap(page.range(of: "private struct RecordPillRows: Layout {"))
        let body = String(page[label.upperBound..<rows.lowerBound])
        let fits = try XCTUnwrap(body.range(of: "ViewThatFits(in: .horizontal) {"))
        let options = String(body[fits.upperBound...])
        let one = try XCTUnwrap(options.range(of: "Text(words).lineLimit(1).multilineTextAlignment(.center)\n")).lowerBound
        let shrunk = try XCTUnwrap(options.range(of: ".pigMinimumScale(CGFloat(RecordPopUpRules.pillMinimumScale)")).lowerBound
        let wrapped = try XCTUnwrap(options.range(of: "Text(words).lineLimit(nil)")).lowerBound
        XCTAssertTrue(one < shrunk && shrunk < wrapped, "one line, then shrunk, then wrapped")
        XCTAssertFalse(body.contains("truncationMode"), "the label is never cut short")
        let switchStart = try XCTUnwrap(page.range(of: "private func whatSwitch(")).upperBound
        let whatSwitch = String(page[switchStart...].prefix(2600))
        XCTAssertTrue(whatSwitch.contains("RecordPillLabel(words: words, size: Metrics.pillSize, floor: Metrics.pillFloor)"), "the show pills draw the never-cut label")
        XCTAssertTrue(whatSwitch.contains("PigRootPillStyle(selected: what == option, wraps: true)"), "the pill grows to it")
        XCTAssertTrue(page.contains("widest.height = subviews.map { $0.sizeThatFits(atWidth).height }.max()"),
                      "the row takes the wrapped height")
    }

    /// Codex R2 #10 (Q6 A, "default = best feed airing"): a new game recording's Quality default is the first (best)
    /// airing on now, else the first still to come; never a better feed starting later while the game is on.
    func testTheQualityDefaultIsTheBestFeedAiringNowElseTheFirstToCome() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), hour: TimeInterval = 3600
        func at(_ start: TimeInterval, _ end: TimeInterval) -> (start: Date, end: Date) {
            (now.addingTimeInterval(start * hour), now.addingTimeInterval(end * hour))
        }
        XCTAssertEqual(RecordPopUpRules.defaultFeed([at(1, 3), at(-1, 2), at(-1, 2)], now: now), 1, "the first on now")
        XCTAssertEqual(RecordPopUpRules.defaultFeed([at(-1, 2), at(-1, 2)], now: now), 0, "the best when both are on")
        XCTAssertEqual(RecordPopUpRules.defaultFeed([at(2, 4), at(1, 3)], now: now), 0, "none on now: the first to come")
        XCTAssertEqual(RecordPopUpRules.defaultFeed([at(-3, -2), at(1, 3)], now: now), 1, "an ended one is never the default")
        XCTAssertEqual(RecordPopUpRules.defaultFeed([at(0, 2)], now: now), 0, "starting now is on now")
        XCTAssertNil(RecordPopUpRules.defaultFeed([], now: now))
    }
}
