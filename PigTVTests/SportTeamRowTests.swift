import XCTest
@testable import PigState
@testable import SportCore
@testable import SportUI

/// 1.12.0 (item 12, Q5 A + Q5b C): a followed team's row in Settings › Sport is the switch for "record every game".
final class SportTeamRowTests: XCTestCase {
    private func row(on: Bool, records: Bool = true, canEdit: Bool = true, busy: Bool = false, by: String = "") -> SportTeamRow {
        SportTeamRow(name: "Arsenal", records: records, on: on, canEdit: canEdit, busy: busy, by: by)
    }

    func testSelectFlipsRecordEveryGameWithTheExistingRequest() {
        XCTAssertEqual(row(on: false).select, .setRecording(on: true), "ring -> filled: sends On (enable or add the team rule)")
        XCTAssertEqual(row(on: true).select, .setRecording(on: false), "filled -> ring: sends Off (asks, then deletes the rule)")
    }

    func testSelectDoesNothingBusyReadOnlyOrWithoutRules() {
        XCTAssertEqual(row(on: false, busy: true).select, .none)
        XCTAssertEqual(row(on: false, canEdit: false).select, .none)
        XCTAssertEqual(row(on: false, records: false).select, .none, "people and sports without rules: no switch")
    }

    func testHoldIsUnfollowAndNeedsEditing() {
        XCTAssertTrue(row(on: true).canUnfollow)
        XCTAssertTrue(row(on: false, records: false).canUnfollow, "unfollow is the hold even where there is no switch")
        XCTAssertFalse(row(on: true, canEdit: false).canUnfollow)
        XCTAssertEqual(SportTeamRow.unfollowActionName, "Unfollow")
    }

    func testRowHasNoButtonsAndNoStar() {
        XCTAssertEqual(SportTeamRow.buttonTitles, [])
        XCTAssertFalse(SportTeamRow.showsStar)
    }

    func testMarkIsFilledWhenOnRingWhenOffNoneWithoutRules() {
        XCTAssertEqual(row(on: true).mark, .filled)
        XCTAssertEqual(row(on: false).mark, .ring)
        XCTAssertNil(row(on: true, records: false).mark)
    }

    func testRowIsAToggleForVoiceOver() {
        XCTAssertEqual(row(on: true).accessibilityValue, "On")
        XCTAssertEqual(row(on: false).accessibilityValue, "Off")
        XCTAssertEqual(row(on: true, by: " (set by Sam)").accessibilityLabel, "Arsenal, Records every game (set by Sam)")
        XCTAssertNil(row(on: true, records: false).accessibilityValue)
        XCTAssertEqual(row(on: true, records: false).accessibilityLabel, "Arsenal")
    }

    /// Codex R1 #9: Q5b C is "Apple TV and iPad"; the iPhone keeps its previous row.
    func testTheRowIsTheSwitchOnTheTVAndThePadOnly() {
        XCTAssertTrue(SportTeamRow.isSwitch(isPad: true), "the iPad's (and the TV's) row is the switch")
        #if os(tvOS)
        XCTAssertTrue(SportTeamRow.isSwitch(isPad: false), "the Apple TV's row is the switch")
        #else
        XCTAssertFalse(SportTeamRow.isSwitch(isPad: false), "the iPhone keeps its toggle and Unfollow")
        #endif
    }

    /// Source scan: on the Apple TV the team row keeps no Unfollow or Record button and no star (BrandRulesTests style).
    func testViewSourceHasNoUnfollowButtonOrStarOnTheTVTeamRow() throws {
        let source = SourceScope.appleTV(try SourceFiles.text("SportFollowSettingsView.swift"))
        XCTAssertFalse(source.contains("SportRowAction(title: \"Unfollow\""), "Unfollow is hold Select, not a row button")
        XCTAssertFalse(source.contains("Record every game\\(by): "), "no wide Record every game: On/Off button")
        XCTAssertFalse(source.contains("Label { Text(name) } icon: { Image(systemName: \"star.fill\")"), "no star on the team row")
    }

    /// Codex R2 #12 (Q5b C): no ★ anywhere in Settings › Sport on the Apple TV and the iPad, the overview's followed
    /// names (`FollowedNames`) included; the iPhone keeps its ★. Before, the overview appended ★ on every device.
    func testTheOverviewsFollowedNamesHaveAStarOnTheIPhoneOnly() throws {
        XCTAssertFalse(SportTeamRow.overviewShowsStar(isPad: true), "no ★ on the iPad's overview")
        #if os(tvOS)
        XCTAssertFalse(SportTeamRow.overviewShowsStar(isPad: false), "no ★ on the Apple TV's overview")
        #else
        XCTAssertTrue(SportTeamRow.overviewShowsStar(isPad: false), "the iPhone keeps its ★")
        #endif
        let source = try SourceFiles.text("SportFollowSettingsView.swift")
        let start = try XCTUnwrap(source.range(of: "private struct FollowedNames: View {")).upperBound
        let end = try XCTUnwrap(source.range(of: "\n}\n", range: start..<source.endIndex)).lowerBound
        let overview = String(source[start..<end])
        XCTAssertFalse(overview.contains("+ Text(\" ★\")"), "the overview's ★ is never unconditional")
        XCTAssertTrue(overview.contains("SportTeamRow.overviewShowsStar(isPad: PadIdiom.isPad) ? \" ★\" : \"\""),
                      "the overview's ★ follows the device rule")
    }

    /// Codex R1 #9: touch draws the switch row on the iPad only; the iPhone's row (star, Unfollow, the toggle) is back.
    func testTheIPhoneKeepsItsTeamRow() throws {
        let source = try SourceFiles.text("SportFollowSettingsView.swift")
        XCTAssertTrue(source.contains("if SportTeamRow.isSwitch(isPad: PadIdiom.isPad) {"), "the iPad's switch row is iPad only")
        let phone = try XCTUnwrap(source.range(of: "private func phoneTeamRow(")).upperBound
        let body = String(source[phone...].prefix(1400))
        XCTAssertTrue(body.contains("Label { Text(name) } icon: { Image(systemName: \"star.fill\")"), "the iPhone's star")
        XCTAssertTrue(body.contains("SportRowAction(title: \"Unfollow\""), "the iPhone's Unfollow")
        XCTAssertTrue(body.contains("Toggle(\"Record every game\\(row.by)\""), "the iPhone's Record every game toggle")
        XCTAssertTrue(body.contains(".accessibilityIdentifier(\"settings.sport.name.\\(name).record\")"))
    }
}
