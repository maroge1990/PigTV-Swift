import XCTest
@testable import PigTV

/// 1.13.0 (team-recording/SPEC.md, B): Settings › Recording on the Apple TV and the iPad: one section, "Record every
/// game", every followed team grouped by sport in the account's order, person sports left out; each row the 1.12.0 switch.
final class SettingsRecordingTests: XCTestCase {
    private let follows = SportFollows(spoilerFree: false, sports: [
        .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"]),
        .init(sport: "Tennis", leagues: ["ATP"], teams: ["Alex de Minaur"]),
        .init(sport: "Football", leagues: ["Premier League"], teams: ["Liverpool", "Arsenal"]),
        .init(sport: "Golf", leagues: ["PGA"], teams: ["Cameron Smith"]),
        .init(sport: "AFL", leagues: ["AFL"]),
        .init(sport: "Combat", leagues: ["UFC"], teams: ["Alex Volkanovski"]),
        .init(sport: "Motorsport", leagues: ["F1"], teams: ["Oscar Piastri"]),
    ])

    /// Spec item 1: second, after Sport; on the Apple TV and the iPad only, where the server keeps the account's sports.
    func testRecordingIsSecondOnTheTVAndThePadOnly() {
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: true, isPad: false),
                       [.sport, .recording, .tvGuide, .account, .appearance, .labs, .diagnostics, .about])
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: false, isPad: true),
                       [.sport, .recording, .tvGuide, .account, .appearance, .labs, .about])
        XCTAssertFalse(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: false, isPad: false).contains(.recording),
                       "the iPhone keeps its toggle under each team")
        XCTAssertFalse(SettingsMenu.pages(sportFollows: false, isTV: true, isPad: false).contains(.recording),
                       "no sports kept by the server: no teams to record")
        XCTAssertEqual(SettingsPage.recording.title, "Recording")
        XCTAssertEqual(SettingsPage.recording.systemImage, "record.circle")
    }

    /// Spec item 2: the team sports in the account's order, each with its teams in order; the person sports and a sport
    /// with no teams have no heading.
    func testGroupsAreTheTeamSportsInTheAccountsOrder() {
        let groups = SettingsRecording.groups(follows)
        XCTAssertEqual(groups.map(\.sport), ["Cricket", "Football"])
        XCTAssertEqual(groups.map(\.teams), [["Australia"], ["Liverpool", "Arsenal"]])
    }

    /// Whether a sport follows people: its leagues' names answers first (league -> kind), then the fixed list.
    func testGroupsFollowTheLeaguesKinds() {
        let groups = SettingsRecording.groups(follows, kinds: ["Cricket": "person", "ATP": "team"])
        XCTAssertEqual(groups.map(\.sport), ["Tennis", "Football"])
    }

    /// Spec item 5: no follows with teams: the one status line.
    func testNoTeamsIsOneStatusLine() {
        let people = SportFollows(spoilerFree: false, sports: [.init(sport: "Golf", leagues: ["PGA"], teams: ["Cameron Smith"]),
                                                               .init(sport: "AFL", leagues: ["AFL"])])
        XCTAssertTrue(SettingsRecording.groups(people).isEmpty)
        XCTAssertEqual(SettingsRecording.noTeams, "Follow a team in Settings › Sport to record all its games.")
        XCTAssertEqual(SettingsRecording.heading, "Record every game")
    }

    /// Spec item 5: until the rules are read (or when they failed) the rows have no mark; where rules are not offered, none.
    func testMarksOnlyOnceTheRulesAreKnown() {
        XCTAssertTrue(SettingsRecording.showsMarks(rulesAvailable: true, rulesKnown: true))
        XCTAssertFalse(SettingsRecording.showsMarks(rulesAvailable: true, rulesKnown: false))
        XCTAssertFalse(SettingsRecording.showsMarks(rulesAvailable: false, rulesKnown: false))
        let unread = SettingsRecording.row("Arsenal", marks: false, rule: nil, canEdit: true, busy: false, me: "mark")
        XCTAssertNil(unread.mark)
        XCTAssertEqual(unread.select, .none)
    }

    /// Spec item 3: the 1.12.0 switch unchanged: filled when on, ring when off, Select flips it, "(set by Name)" for a
    /// rule someone else made, no ★.
    func testRowIsThe112Switch() {
        let on = RecordingRule(id: 1, kind: "team", match: "Arsenal", sport: "Football", createdByName: "sam")
        let off = RecordingRule(id: 2, kind: "team", match: "Arsenal", enabled: false, sport: "Football", createdByName: "mark")
        let a = SettingsRecording.row("Arsenal", marks: true, rule: on, canEdit: true, busy: false, me: "mark")
        XCTAssertEqual(a, SportTeamRow(name: "Arsenal", records: true, on: true, canEdit: true, busy: false, by: " (set by sam)"))
        XCTAssertEqual(a.mark, .filled)
        XCTAssertEqual(a.select, .setRecording(on: false))
        let b = SettingsRecording.row("Arsenal", marks: true, rule: off, canEdit: true, busy: false, me: "mark")
        XCTAssertEqual(b.by, "", "my own rule names nobody")
        XCTAssertEqual(b.mark, .ring)
        XCTAssertEqual(b.select, .setRecording(on: true))
        let none = SettingsRecording.row("Arsenal", marks: true, rule: nil, canEdit: true, busy: false, me: "mark")
        XCTAssertEqual(none.select, .setRecording(on: true), "no rule yet: Select adds one")
        XCTAssertEqual(SettingsRecording.row("Arsenal", marks: true, rule: nil, canEdit: true, busy: true, me: nil).select, .none)
        XCTAssertEqual(SettingsRecording.row("Arsenal", marks: true, rule: nil, canEdit: false, busy: false, me: nil).select, .none)
        XCTAssertFalse(SportTeamRow.showsStar)
    }

    /// The menu row's value line and the Apple TV's summary beside the menu (no ★).
    func testSummaryAndTVLines() {
        XCTAssertEqual(SettingsRecording.summary(follows), "3 teams")
        XCTAssertEqual(SettingsRecording.summary(SportFollows(spoilerFree: false, sports: [.init(sport: "AFL", leagues: ["AFL"], teams: ["Swans"])])),
                       "1 team")
        XCTAssertEqual(SettingsRecording.summary(SportFollows()), "No teams")
        XCTAssertNil(SettingsRecording.summary(nil))
        XCTAssertEqual(SettingsMenu.value(.recording, SettingsMenuFacts(sportFollows: follows)), "3 teams")
        XCTAssertEqual(SettingsRecording.lines(follows), [SettingsSummaryLine(label: "Cricket", value: "Australia"),
                                                          SettingsSummaryLine(label: "Football", value: "Liverpool, Arsenal")])
        XCTAssertEqual(SettingsRecording.lines(SportFollows()), [SettingsSummaryLine(label: "Teams", value: "None followed", muted: true)])
        XCTAssertTrue(SettingsRecording.lines(follows).allSatisfy { $0.starred.isEmpty })
    }
}
