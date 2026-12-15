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

    /// The TV card's content is 976 pt wide (1120 less 72 a side), pills 18 apart: a show's three fit one row; a label too
    /// wide for its share puts the pills two per row instead of cutting it.
    func testAShowsThreePillsStayOneRowAndNeverCut() {
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 300, width: 976, count: 3, spacing: 18), 3, "one row")
        let share = (976.0 - 2 * 18) / 3
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: share, width: 976, count: 3, spacing: 18), 3, "exactly its share")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: share + 0.1, width: (share + 0.1) * 3 + 36, count: 3, spacing: 18), 3,
                       "a row measured at its own width still fits")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: share + 20, width: 976, count: 3, spacing: 18), 2, "too wide: 2 + 1")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 300, width: 976, count: 4, spacing: 18), 2, "four that do not fit: 2 × 2")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 200, width: 976, count: 4, spacing: 18), 4)
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 600, width: 976, count: 2, spacing: 18), 2, "two stay a row")
        XCTAssertEqual(RecordPopUpRules.pillsPerRow(widest: 600, width: nil, count: 3, spacing: 18), 3, "no width offered")
    }
}
