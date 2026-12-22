import XCTest
@testable import PigBase
@testable import SportCore

/// 1.12.0 (item 7, T9): a standings table on the Apple TV (and the iPad, 1.8.0 C4/C5) has no "Table" heading: its head
/// row (#, Team, Pts) is enough. A group's name, a frozen table's label and a hidden table's words keep their heading.
/// The iPhone keeps its heading above the top ten.
final class SportTableHeadingTests: XCTestCase {
    func testAPlainSingleTableHasNoHeadingOnTheTVAndIPad() {
        for shape in [SportShape.tv, .padLandscape, .padPortrait] {
            XCTAssertFalse(shape.showsTableHeading(groups: 1, hasNote: false, plain: true), "\(shape)")
        }
        XCTAssertTrue(SportShape.phone.showsTableHeading(groups: 1, hasNote: false, plain: true))
    }

    func testAGroupNameANoteOrHiddenWordsKeepTheirHeading() {
        for shape in [SportShape.tv, .padLandscape, .padPortrait, .phone] {
            XCTAssertTrue(shape.showsTableHeading(groups: 2, hasNote: false, plain: true), "a group's name, \(shape)")
            XCTAssertTrue(shape.showsTableHeading(groups: 1, hasNote: true, plain: false), "a frozen table's label, \(shape)")
            XCTAssertTrue(shape.showsTableHeading(groups: 1, hasNote: false, plain: false), "hidden / missing words, \(shape)")
        }
    }

    func testTheSideColumnAsksTheRule() throws {
        let text = try SourceFiles.text("SportFixtureSkeleton.swift")
        XCTAssertTrue(text.contains("shape.showsTableHeading(groups: tables.count"), "the fixture side draws its heading by the rule")
        XCTAssertFalse(text.contains("let heading = padPage == nil ||"), "the TV no longer always draws the Table heading")
    }
}
