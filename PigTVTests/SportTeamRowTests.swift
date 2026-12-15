import XCTest
@testable import PigTV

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

    /// Source scan: the team row keeps no Unfollow or Record button and no star (BrandRulesTests style).
    func testViewSourceHasNoUnfollowButtonOrStarOnTheTeamRow() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("PigTV/SportFollowSettingsView.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        XCTAssertFalse(source.contains("SportRowAction(title: \"Unfollow\""), "Unfollow is hold Select, not a row button")
        XCTAssertFalse(source.contains("Record every game\\(by): "), "no wide Record every game: On/Off button")
        XCTAssertFalse(source.contains("Label { Text(name) } icon: { Image(systemName: \"star.fill\")"), "no star on the team row")
    }
}
