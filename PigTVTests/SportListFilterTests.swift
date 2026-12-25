import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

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

    /// Fails before the iPhone review's fix: a sport whose last game ended as the pop-up closed was still chosen, and the
    /// list was empty.
    func testAChoiceThatWentWhileThePopUpClosedFallsBackToAll() {
        let golf = SportListFilter.Option(title: "Golf", value: "Golf", chosen: false)
        XCTAssertEqual(SportListFilter.applied(golf, choices: ["Football", "Golf"]), "Golf")
        XCTAssertNil(SportListFilter.applied(golf, choices: ["Football"]))
        XCTAssertNil(SportListFilter.applied(.init(title: "All sports", value: nil, chosen: false), choices: ["Football"]))
    }

    func testAFilterWithoutAllHasOnlyItsChoices() {
        let order = SportListFilter.options(all: nil, choices: SportHomeRules.Order.allCases.map(\.title),
                                            value: SportHomeRules.Order.startTime.title)
        XCTAssertEqual(order.map(\.title), SportHomeRules.Order.allCases.map(\.title))
        XCTAssertEqual(order.filter(\.chosen).map(\.value), [SportHomeRules.Order.startTime.title])
    }

    /// #451 (1.21.0, Mark): at rest the pill says the filter's name ("Sport", "League", "Team"), once a value is chosen the
    /// value; one rule for the TV and the iPad (it takes no platform). The list still starts with the "All …" row that
    /// clears it. Fails before 1.21.0: no `SportListFilter.Kind`, and the pill said "All sports" / "All leagues" / "All teams".
    func testThePillSaysTheFiltersNameAtRestAndTheValueOnceChosen() {
        let rest: [SportListFilter.Kind: String] = [.sport: "Sport", .league: "League", .team: "Team"]
        for (kind, words) in rest {
            XCTAssertEqual(SportListFilter.label(kind, value: nil), words, "\(kind) at rest")
            XCTAssertFalse(SportListFilter.label(kind, value: nil).hasPrefix("All"), "never its All … on the pill")
        }
        XCTAssertEqual(SportListFilter.label(.sport, value: "American football"), "American football")
        XCTAssertEqual(SportListFilter.label(.league, value: "NFL"), "NFL")
        XCTAssertEqual(SportListFilter.label(.team, value: "Arsenal"), "Arsenal")
        XCTAssertEqual(SportListFilter.label(.order, value: "Following first"), "Following first", "the order always has a value")
        XCTAssertEqual(SportListFilter.Kind.sport.all, "All sports")
        XCTAssertEqual(SportListFilter.Kind.league.all, "All leagues")
        XCTAssertEqual(SportListFilter.Kind.team.all, "All teams")
        XCTAssertNil(SportListFilter.Kind.order.all)
        let teams = SportListFilter.options(all: SportListFilter.Kind.team.all, choices: ["Arsenal"], value: nil)
        XCTAssertEqual(teams.map(\.title), ["All teams", "Arsenal"], "the list's first row still clears the filter")
        // Both pop-ups pass the kind, so both say the name (the identifiers stay as the UI tests know them).
        guard let upcoming = SourceFiles.textIfAvailable("SportScheduleViews.swift"),
              let pills = SourceFiles.textIfAvailable("SportListFilter.swift") else { return }
        for kind in [".sport", ".league", ".team"] {
            XCTAssertTrue(upcoming.contains("filterMenu(\(kind), value: chosen."), "Coming up's \(kind) filter")
        }
        XCTAssertTrue(upcoming.contains("identifier: \"sport.upcoming.filter.\\(kind.rawValue)\""))
        XCTAssertTrue(pills.contains("SportListFilterPill(kind: .sport, choices: sports, value: sport"), "All live games' Sport")
        XCTAssertEqual(PigSwitchTests.code(pills).components(separatedBy: "SportListFilter.label(kind, value: value)").count - 1, 1,
                       "one label for both platforms")
    }

    /// #451 (1.21.0, Mark): tvOS draws a Menu's label in its own grey whatever style it is given (1.20.1's
    /// `.menuStyle(.button)` + pill style did nothing), so on the TV the filter is a plain button in the S5 pill style that
    /// opens the app's own choice pop-up (`pigPopUp`, the Recordings pop-ups' rows, ✓ on the chosen one); the iPad keeps
    /// the system Menu. Fails before 1.21.0: no `SportListFilter.Presentation`, and the TV pill was a `Menu`.
    func testOnTheTVTheFilterIsAButtonAndPopUpNotAMenu() throws {
        XCTAssertEqual(SportListFilter.presentation(tv: true), .buttonAndPopUp)
        XCTAssertEqual(SportListFilter.presentation(tv: false), .menu)
        XCTAssertEqual(SportListFilter.presentation(tv: false, phone: true), .buttonAndPopUp, "the iPhone's is a sheet")
        let source = try SourceFiles.text("SportListFilter.swift")
        let pill = try XCTUnwrap(source.range(of: "struct SportListFilterPill: View {")).upperBound
        let end = try XCTUnwrap(source.range(of: "nonisolated enum SportListFilterLook {")).lowerBound
        let tv = BrandRulesTests.tvOSCode(PigSwitchTests.code(String(source[pill..<end])))
        XCTAssertNil(tv.range(of: Self.menu, options: .regularExpression), "no Menu on the TV")
        XCTAssertFalse(tv.contains(".menuStyle("), "no Menu style on the TV")
        for part in ["Button { choosing = true } label: { words }", ".buttonStyle(SportListFilterPillStyle())",
                     ".pigPopUp(isPresented: $choosing, afterClose: { applyPicked() })",
                     "SportListFilterChoiceCard(kind: kind, options: options", ".buttonStyle(RecordedRowStyle())",
                     "Image(systemName: \"checkmark\")", ".defaultFocus($focus, first)"] {
            XCTAssertTrue(tv.contains(part), "the TV pill and its pop-up: \(part)")
        }
        XCTAssertNotNil(PigSwitchTests.code(String(source[pill..<end])).range(of: Self.menu, options: .regularExpression),
                        "the iPad keeps its Menu")
    }

    #if os(tvOS)
    /// PigTV#672: a filter keeps its width whatever is chosen, so the filters beside it keep theirs and their words. Fails
    /// before: a pill was as wide as its words, and choosing American football cut League to "Leag…".
    @MainActor
    func testAFilterKeepsItsWidthWhateverIsChosen() {
        func width(_ view: some View) -> CGFloat {
            UIHostingController(rootView: AnyView(view)).sizeThatFits(in: CGSize(width: 4_000, height: 1_000)).width
        }
        func pill(_ kind: SportListFilter.Kind, _ value: String?) -> CGFloat {
            width(SportListFilterPill(kind: kind, choices: [], value: value, identifier: "pill") { _ in })
        }
        let long = "American football and every other sport with a very long name indeed"
        for kind in SportListFilter.Kind.allCases {
            for value in [nil, "NFL", "American football", long] {
                XCTAssertEqual(pill(kind, value), SportListFilter.tvWidth(kind), accuracy: 0.5, "\(kind), \(value ?? "at rest")")
            }
        }
        // The chosen value itself is readable: these fit whole beside the arrow.
        let font = UIFont.systemFont(ofSize: SportUpcomingMetrics.pill, weight: .semibold)
        for (kind, value) in [(SportListFilter.Kind.sport, "American football"), (.league, "UEFA Champions League"),
                              (.team, "Wolverhampton Wanderers"), (.team, "Minnesota Timberwolves"), (.order, "Following first")] {
            let words = (value as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThan(words, SportListFilter.tvWidth(kind) - 2 * SportUpcomingMetrics.pillInset - 36, value)
        }
        // The scope switch and the three filters side by side inside the card.
        let scope = width(PigTwoWayChoice(options: SportScheduleRules.Scope.allCases.map {
            PigChoiceOption(value: $0, title: $0.title, identifier: "scope.\($0.rawValue)")
        }, selection: .constant(SportScheduleRules.Scope.following)))
        let row = [SportListFilter.Kind.sport, .league, .team].map(SportListFilter.tvWidth).reduce(scope) {
            $0 + SportUpcomingMetrics.controlGap + $1
        }
        XCTAssertLessThanOrEqual(row, SportScheduleRowMetrics.cardWidth - 2 * PigSpacing.xl)
    }
    #endif

    /// Item 17: one name for the list, the home column's.
    func testThePopUpsTitleIsTheColumnsName() {
        XCTAssertEqual(SportScheduleRules.title, "Coming up")
        XCTAssertEqual(SportScheduleRules.title, SportHomeRules.Column.comingUp.title)
    }

    /// #451 (1.20.1, FIXES item 17, S5): the Apple TV pill at rest is translucent white with white words, focused the rose
    /// with dark words and a 1.05 lift; never rose at rest. Fails before 1.20.1: the TV pill had no style (the bare system
    /// Menu label: dim grey words on nothing), and there was no `SportListFilterLook`.
    func testTheTVPillIsTranslucentAtRestAndRoseWhenFocused() throws {
        XCTAssertEqual(SportListFilterLook.fill(focused: false), .rest)
        XCTAssertEqual(SportListFilterLook.ink(focused: false), .rest)
        XCTAssertEqual(SportListFilterLook.fill(focused: true), .focus)
        XCTAssertEqual(SportListFilterLook.ink(focused: true), .focus)
        XCTAssertEqual(SportListFilterLook.Fill.rest.rawValue, "pigFillSecondary", "white 10 % on dark")
        XCTAssertEqual(SportListFilterLook.Fill.focus.rawValue, "pigAccent")
        XCTAssertEqual(SportListFilterLook.Ink.rest.rawValue, "pigText")
        XCTAssertEqual(SportListFilterLook.Ink.focus.rawValue, "pigOnAccent", "dark words on the rose")
        XCTAssertEqual(SportListFilterLook.lift.scale, 1.05)
        let source = PigSwitchTests.code(try SourceFiles.text("SportListFilter.swift"))
        let start = try XCTUnwrap(source.range(of: "struct SportListFilterPillStyle: ButtonStyle {")).upperBound
        let style = String(source[start...])
        for part in [".frame(height: SportUpcomingMetrics.pillHeight)", ".pigTarget()",
                     ".padding(.horizontal, SportUpcomingMetrics.pillInset)",
                     ".background(SportListFilterLook.fill(focused: focused).color, in: Capsule())",
                     ".foregroundStyle(SportListFilterLook.ink(focused: focused).color)",
                     ".pigFocus(focused, in: Capsule(), lift: SportListFilterLook.lift)"] {
            XCTAssertTrue(style.contains(part), "the TV pill style: \(part)")
        }
        let pill = try XCTUnwrap(source.range(of: "struct SportListFilterPill: View {")).upperBound
        let body = String(source[pill..<start])
        // #451 (1.21.0): the TV pill is a plain button in this style (tvOS ignored it on a Menu).
        XCTAssertTrue(body.contains(".buttonStyle(SportListFilterPillStyle())"), "the TV button draws with the pill style")
        XCTAssertTrue(body.contains(".background(Color.pigRaised, in: Capsule())"), "the iPad keeps its raised capsule")
    }

    /// A `Menu {` of its own (not `.contextMenu {`, the rows' hold menu).
    private static let menu = #"(?<![A-Za-z])Menu \{"#

    /// Item 16: both pop-ups draw their filters with the one pill; Upcoming no longer draws "Upcoming" or a menu of its own.
    func testBothPopUpsUseTheSharedPill() throws {
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains("SportListFilterPill(kind: kind, choices: choices, value: value"), "Upcoming's filters")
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

#if os(iOS)
/// The pill and its pop-up as an iPhone draws them.
@MainActor
final class SportListFilterHostedTests: XCTestCase {
    private var wasPad = false
    private var screen: HostedScreen?

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
    }

    @Observable final class List {
        var teams = ["Arsenal"]
        var set: [String?] = []
    }

    private struct Page: View {
        let list: List
        let host: PigPopUpHost
        var body: some View {
            SportListFilterPill(kind: .team, choices: list.teams, value: nil, identifier: "pill") { list.set.append($0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pigPopUpHost(host)
        }
    }

    /// #579: a choice that arrived while the pop-up was up. Before: it was checked against the choices the pop-up opened
    /// with, so choosing it went back to All.
    func testAChoiceThatArrivesWhileThePopUpIsUpCanBeChosen() async throws {
        let list = List()
        let shown = try HostedScreen(Page(list: list, host: PigPopUpHost()), size: CGSize(width: 390, height: 844))
        screen = shown
        let pill = try await shown.find("pill")
        XCTAssertTrue(pill.press())
        try await shown.find("sport.filter.option.value:Arsenal")
        list.teams = ["Arsenal", "Chelsea"] // the first page has come
        let chelsea = try await shown.find("sport.filter.option.value:Chelsea")
        XCTAssertTrue(chelsea.press())
        try await shown.until("the choice is made") { !list.set.isEmpty }
        XCTAssertEqual(list.set, ["Chelsea"])
    }

    /// #579: one that went while the pop-up was closing. Before: it was applied, and the list was empty.
    func testAChoiceThatGoesWhileThePopUpClosesIsAll() async throws {
        let list = List(), host = PigPopUpHost()
        let shown = try HostedScreen(Page(list: list, host: host), size: CGSize(width: 390, height: 844))
        screen = shown
        let pill = try await shown.find("pill")
        XCTAssertTrue(pill.press())
        let arsenal = try await shown.find("sport.filter.option.value:Arsenal")
        // The close waits until the choice has gone.
        let closing = Locked(true)
        host.sleep = { _ in while closing.value { try await Task.sleep(for: .milliseconds(20)) } }
        XCTAssertTrue(arsenal.press())
        list.teams = ["Chelsea"]
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(list.set.isEmpty, "still closing")
        closing.value = false
        try await shown.until("the choice is made") { !list.set.isEmpty }
        XCTAssertEqual(list.set, [nil])
    }
}
#endif
