import XCTest
@testable import PigTV

/// 1.12.0 (items 2 and 12, Mark 06:04Z): a game's Record pop-up on the Apple TV has no plan pills (it records this game;
/// every game of a followed team lives in Settings › Sport), a show keeps its three choices in one row, never cut. Before
/// 1.12.0 a game offered This game / Every <team> game / Every <league> game, and the four pills were cut ("Every Pant…").
final class RecordPopUpRulesTests: XCTestCase {
    func testAGameOffersNoPlanChoicesOnTheTelevision() {
        XCTAssertFalse(RecordPopUpRules.offersPlans(isGame: true, choices: 4, gamePills: false), "a game: no pills")
        XCTAssertTrue(RecordPopUpRules.offersPlans(isGame: false, choices: 3, gamePills: false), "a show keeps its three")
        XCTAssertTrue(RecordPopUpRules.offersPlans(isGame: true, choices: 4, gamePills: true), "the iPad until 1.12.1")
        XCTAssertFalse(RecordPopUpRules.offersPlans(isGame: false, choices: 1, gamePills: false), "one choice: no switch")
        #if os(tvOS)
        XCTAssertFalse(RecordPopUpRules.gamePlanPills)
        #else
        XCTAssertTrue(RecordPopUpRules.gamePlanPills)
        #endif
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
