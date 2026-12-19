import XCTest
@testable import PigTV

/// #433 (1.19.0, FIXES items 16 + 17): the All live games and Upcoming pop-ups drew two different filter drop-downs
/// (`SportHomeListPills`: plain words, no ✓; Upcoming's own `filterMenu`: ✓, a capsule on the iPad), and the pop-up said
/// "Upcoming" while the home column it opens from says "Coming up". Fails before 1.19.0: no `SportListFilter`, no
/// `SportScheduleRules.title`.
final class SportListFilterTests: XCTestCase {
    func testTheMenuListsAllFirstThenEachChoiceWithTheTickOnTheChosenOne() {
        let none = SportListFilter.options(all: "All sports", choices: ["Football", "Cricket"], value: nil)
        XCTAssertEqual(none.map(\.title), ["All sports", "Football", "Cricket"])
        XCTAssertEqual(none.map(\.chosen), [true, false, false], "nothing chosen: ✓ on All")
        XCTAssertNil(none[0].value, "All clears the filter")
        let cricket = SportListFilter.options(all: "All sports", choices: ["Football", "Cricket", "Cricket"], value: "Cricket")
        XCTAssertEqual(cricket.map(\.title), ["All sports", "Football", "Cricket"], "each choice once")
        XCTAssertEqual(cricket.filter(\.chosen).map(\.title), ["Cricket"], "S11: ✓ on the chosen one only")
        XCTAssertEqual(Set(cricket.map(\.id)).count, cricket.count, "the rows' ids are unique")
    }

    func testAFilterWithoutAllHasOnlyItsChoices() {
        let order = SportListFilter.options(all: nil, choices: SportHomeRules.Order.allCases.map(\.title),
                                            value: SportHomeRules.Order.startTime.title)
        XCTAssertEqual(order.map(\.title), SportHomeRules.Order.allCases.map(\.title))
        XCTAssertEqual(order.filter(\.chosen).map(\.value), [SportHomeRules.Order.startTime.title])
    }

    func testThePillSaysTheChosenValueElseItsAll() {
        XCTAssertEqual(SportListFilter.label(all: "All teams", value: nil), "All teams")
        XCTAssertEqual(SportListFilter.label(all: "All teams", value: "Arsenal"), "Arsenal")
        XCTAssertEqual(SportListFilter.label(all: nil, value: "Following first"), "Following first")
    }

    /// Item 17: one name for the list, the home column's.
    func testThePopUpsTitleIsTheColumnsName() {
        XCTAssertEqual(SportScheduleRules.title, "Coming up")
        XCTAssertEqual(SportScheduleRules.title, SportHomeRules.Column.comingUp.title)
    }

    /// A `Menu {` of its own (not `.contextMenu {`, the rows' hold menu).
    private static let menu = #"(?<![A-Za-z])Menu \{"#

    /// Item 16: both pop-ups draw their filters with the one pill; Upcoming no longer draws "Upcoming" or a menu of its own.
    func testBothPopUpsUseTheSharedPill() throws {
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains("SportListFilterPill(all: all, choices: choices, value: value"), "Upcoming's filters")
        XCTAssertTrue(upcoming.contains("Text(SportScheduleRules.title)"), "the title")
        XCTAssertFalse(upcoming.contains("Text(\"Upcoming\")"), "never \"Upcoming\" on the pop-up")
        XCTAssertNil(upcoming.range(of: Self.menu, options: .regularExpression), "no menu of its own")
        let pills = try SourceFiles.text("SportListFilter.swift")
        let start = try XCTUnwrap(pills.range(of: "struct SportHomeListPills: View {")).upperBound
        let body = String(pills[start...])
        XCTAssertEqual(body.components(separatedBy: "SportListFilterPill(").count - 1, 2, "All live games' two pills")
        XCTAssertNil(body.range(of: Self.menu, options: .regularExpression), "no menu of its own")
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertFalse(home.contains("struct SportHomeListPills"), "one definition")
    }
}
