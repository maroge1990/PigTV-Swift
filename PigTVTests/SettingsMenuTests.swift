import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// D-44 batch 6 (Apple 128): what the Settings menu lists beside its page, and the summary under each item.
final class SettingsMenuTests: XCTestCase {
    func testTheMenuOrderSportOnlyWithFollowsAndDiagnosticsOnlyOnTheTV() {
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, isTV: true, isPad: false), [.sport, .account, .appearance, .labs, .diagnostics, .about])
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, isTV: false, isPad: false), [.sport, .account, .appearance, .labs, .about],
                       "no Diagnostics on the iPad or iPhone")
        XCTAssertEqual(SettingsMenu.pages(sportFollows: false, isTV: true, isPad: false), [.account, .appearance, .labs, .diagnostics, .about],
                       "an older server keeps no sports for the account")
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: true, isPad: false),
                       [.sport, .tvGuide, .account, .appearance, .labs, .diagnostics, .about], "1.2.0: TV Guide after Sport")
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: false, isPad: false),
                       [.sport, .account, .appearance, .labs, .about], "not on the iPhone")
        XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: false, isPad: true),
                       [.sport, .tvGuide, .account, .appearance, .labs, .about],
                       "1.9.0: the iPad's Edit categories… opens it (SPEC-1.9.0 G3)")
    }

    /// 1.16.0 (SPEC-sport-home.md Mock 8): no Recording item on any device; Record all games is in Settings › Sport's team
    /// pop-up.
    func testRecordingIsNoLongerASettingsItem() {
        XCTAssertNil(SettingsPage(rawValue: "recording"), "1.16.0: Record all games is in the team pop-up")
        for (isTV, isPad) in [(true, false), (false, true), (false, false)] {
            XCTAssertEqual(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: isTV, isPad: isPad).first, .sport)
            XCTAssertFalse(SettingsMenu.pages(sportFollows: true, guideCategories: true, isTV: isTV, isPad: isPad).map(\.title).contains("Recording"))
        }
    }

    func testTheSplitViewOpensOnTheFirstPageAndThePhoneOnTheMenu() {
        let pages = SettingsMenu.pages(sportFollows: true, isTV: false, isPad: false)
        XCTAssertEqual(SettingsMenu.opening(pages, compact: false), .sport)
        XCTAssertNil(SettingsMenu.opening(pages, compact: true))
    }

    func testSummaries() throws {
        let follows = SportFollows(spoilerFree: false, sports: [
            .init(sport: "Football", leagues: ["Premier League"], teams: ["Liverpool", "Arsenal"]),
            .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"]),
        ])
        XCTAssertEqual(SettingsMenu.sportSummary(follows), "2 sports · 3 follows")
        XCTAssertEqual(SettingsMenu.sportSummary(SportFollows(spoilerFree: true, sports: [.init(sport: "Golf", leagues: ["PGA"])])),
                       "1 sport · 0 follows")
        XCTAssertNil(SettingsMenu.sportSummary(nil))
        // 1.4.1: the TV Guide row had no line.
        XCTAssertEqual(SettingsMenu.guideSummary(5, loaded: true), "5 categories shown")
        XCTAssertEqual(SettingsMenu.guideSummary(1, loaded: true), "1 category shown")
        XCTAssertEqual(SettingsMenu.guideSummary(0, loaded: true), "No categories shown")
        XCTAssertNil(SettingsMenu.guideSummary(0, loaded: false), "before the list is read")
        XCTAssertEqual(SettingsMenu.accountSummary(user: "mark", server: "http://pigtv.local:3000"), "mark · pigtv.local")
        XCTAssertEqual(SettingsMenu.accountSummary(user: nil, server: "http://pigtv.local:3000"), "pigtv.local")
        XCTAssertEqual(SettingsMenu.appearanceSummary("dark"), "Dark")
        let one = [Labs.Toggle(key: "a", title: "Stream info overlay", detail: "")]
        XCTAssertEqual(SettingsMenu.labsSummary(one) { _ in true }, "Stream info overlay: On")
        XCTAssertEqual(SettingsMenu.labsSummary(one) { _ in false }, "Stream info overlay: Off")
        let two = one + [Labs.Toggle(key: "b", title: "Other", detail: "")]
        XCTAssertEqual(SettingsMenu.labsSummary(two) { $0 == "b" }, "1 on")
        XCTAssertEqual(SettingsMenu.labsSummary(two) { _ in false }, "All off")
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1,"features":{}}"#.utf8))
        XCTAssertEqual(SettingsMenu.aboutSummary(appBuild: "128", server: info), "App 128 · Server 0503")
        XCTAssertEqual(SettingsMenu.aboutSummary(appBuild: "128", server: nil), "App 128")
    }

    /// #279 (owner, 11 Nov 2026): on the Apple TV the summary follows focus and only a press opens a page. Before Apple 201
    /// moving focus down the menu opened each page in turn.
    func testFocusShowsTheSummaryAndOnlyAPressOpensThePage() {
        var detail = SettingsTVDetail(open: .sport)
        XCTAssertEqual(detail.shown(focused: nil), .summary(.sport), "nothing pressed yet: the first section's summary")
        detail.focus(.sport)
        XCTAssertEqual(detail.shown(focused: .sport), .summary(.sport))
        detail.focus(.account)
        detail.focus(.appearance)
        XCTAssertEqual(detail.open, .sport, "moving focus never selects")
        XCTAssertEqual(detail.shown(focused: .appearance), .summary(.appearance), "two rows down: that section's summary")
        detail.press(.appearance)
        XCTAssertEqual(detail.open, .appearance)
        XCTAssertEqual(detail.shown(focused: .appearance), .page(.appearance), "a press opens it")
        detail.focus(nil)
        XCTAssertEqual(detail.shown(focused: nil), .page(.appearance), "focus inside the page")
        detail.back()
        XCTAssertEqual(detail.shown(focused: .appearance), .summary(.appearance), "Menu: back to the row and its summary")
        XCTAssertEqual(detail.open, .appearance, "the row stays selected")
        detail.press(.about)
        detail.focus(.labs)
        XCTAssertEqual(detail.shown(focused: .labs), .summary(.labs), "another row: its summary; the page closes")
        XCTAssertEqual(detail.shown(focused: .about), .summary(.about))
    }

    func testInformationPagesKeepTheFocusOnTheMenu() {
        XCTAssertFalse(SettingsTVDetail.takesFocus(.diagnostics, isTab: true))
        XCTAssertFalse(SettingsTVDetail.takesFocus(.about, isTab: true))
        XCTAssertTrue(SettingsTVDetail.takesFocus(.about, isTab: false), "About's Done outside the tab")
        for page in [SettingsPage.sport, .account, .appearance, .labs] { XCTAssertTrue(SettingsTVDetail.takesFocus(page, isTab: true)) }
    }

    func testSportFactsForTheSummary() {
        let follows = SportFollows(spoilerFree: true, sports: [.init(sport: "Football", leagues: ["EPL"], teams: ["Arsenal", "Liverpool"]),
                                                              .init(sport: "Cricket", leagues: ["Tests"])])
        XCTAssertEqual(SettingsMenu.sportFacts(follows), ["Football: Arsenal, Liverpool", "Cricket"])
        XCTAssertEqual(SettingsMenu.sportFacts(nil), ["Your sport loads when the page opens"])
    }

    /// Round 53, F5 A (R53TvSettings): the TV summary is plain lines: each sport with its starred teams, its leagues, or
    /// "No follows" (muted), then Hide scores.
    func testTheSportSummaryLines() {
        let follows = SportFollows(spoilerFree: false, sports: [
            .init(sport: "Football", leagues: ["EPL"], teams: ["Sydney FC", "Arsenal"]),
            .init(sport: "Cricket", leagues: ["Tests"]),
            .init(sport: "Tennis", leagues: [])])
        XCTAssertEqual(SettingsMenu.sportLines(follows), [
            SettingsSummaryLine(label: "Football", starred: ["Sydney FC", "Arsenal"]),
            SettingsSummaryLine(label: "Cricket", value: "Tests"),
            SettingsSummaryLine(label: "Tennis", value: "No follows", muted: true),
            SettingsSummaryLine(label: "Hide scores", value: "Off")])
        XCTAssertEqual(SettingsMenu.sportLines(follows)[0].spoken, "Football: Sydney FC, Arsenal")
        XCTAssertEqual(SettingsMenu.sportLines(nil), [SettingsSummaryLine(label: "Your sport loads when the page opens")])
        XCTAssertEqual(SettingsMenu.sportLines(follows, scoreDelay: 30).last, SettingsSummaryLine(label: "Score delay", value: "30 s"),
                       "R53: Score delay under Hide scores once sports/preferences answered")
    }

    /// Codex review of 478 (finding C): with five sports the summary's six lines keep Hide scores and Score delay; the
    /// sports share what is left, the last line saying how many more.
    func testFiveSportsKeepHideScoresAndScoreDelayInTheSummary() {
        let follows = SportFollows(spoilerFree: true, sports: ["Football", "Cricket", "Tennis", "Golf", "Rugby"].map {
            SportFollows.Entry(sport: $0, leagues: ["L"])
        })
        let lines = SettingsMenu.sportLines(follows, scoreDelay: 40)
        XCTAssertLessThanOrEqual(lines.count, SettingsMenu.summaryLines)
        XCTAssertEqual(lines.map(\.label), ["Football", "Cricket", "Tennis", "and 2 more", "Hide scores", "Score delay"])
        XCTAssertEqual(lines.last, SettingsSummaryLine(label: "Score delay", value: "40 s"))
        // Without a score delay one more sport fits; four sports with a delay all fit.
        XCTAssertEqual(SettingsMenu.sportLines(follows).map(\.label), ["Football", "Cricket", "Tennis", "Golf", "Rugby", "Hide scores"])
        let four = SportFollows(spoilerFree: false, sports: Array(follows.sports.prefix(4)))
        XCTAssertEqual(SettingsMenu.sportLines(four, scoreDelay: 0).map(\.label),
                       ["Football", "Cricket", "Tennis", "Golf", "Hide scores", "Score delay"])
    }
}
