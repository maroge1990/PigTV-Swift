import SwiftUI
import Combine
import GuideCore
import GuideUI
import PigBase
import PigShared
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

/// What the menu lists and the one-line summary under each item (pure, `SettingsMenuTests`).
nonisolated enum SettingsMenu {
    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif

    /// Sport only where the server keeps the account's sports (C-U `sportFollows`); TV Guide (its Categories)
    /// where the server keeps the account's categories (C-AB `guideCategories`); Diagnostics only on the Apple TV.
    /// 1.9.0 (iPad, SPEC-1.9.0 G3): on touch too (the Guide's Edit categories… opens it), drawn for touch.
    static func pages(sportFollows: Bool, guideCategories: Bool = false, notifications: Bool = false,
                      isTV: Bool = isTV) -> [SettingsPage] {
        SettingsPage.allCases.filter { page in
            switch page {
            case .sport: sportFollows
            case .tvGuide: guideCategories
            case .notifications: notifications && !isTV
            case .diagnostics: isTV
            default: true
            }
        }
    }

    /// The page shown beside the menu when Settings opens (split view); the iPhone opens on the menu itself (nil).
    static func opening(_ pages: [SettingsPage], compact: Bool) -> SettingsPage? { compact ? nil : pages.first }

    /// "6 sports · 9 follows"; nil before the account's sports have loaded (#341).
    static func sportSummary(_ follows: SportFollows?) -> String? {
        guard let follows else { return nil }
        let sports = follows.sports.count, names = follows.sports.reduce(0) { $0 + $1.teams.count }
        return "\(count(sports, "sport")) · \(count(names, "follow"))"
    }

    /// The Sport section's facts for the television's summary (#279): each sport with its names.
    /// Round 53, F5 A (R53TvSettings): the Sport summary's plain lines: each followed sport and its teams (starred), "No
    /// follows" where it has none, then Hide scores and Score delay.
    /// Codex review of 478 (finding C): the summary draws `summaryLines` lines; Hide scores and Score delay are always
    /// among them, and the sports share the rest (the last one says how many more when they do not all fit).
    static func sportLines(_ follows: SportFollows?, scoreDelay: Int? = nil) -> [SettingsSummaryLine] {
        guard let follows else { return [SettingsSummaryLine(label: "Your sport loads when the page opens")] }
        let settings = [SettingsSummaryLine(label: "Hide scores", value: follows.spoilerFree ? "On" : "Off")]
            + (scoreDelay.map { [SettingsSummaryLine(label: "Score delay", value: ScoreDelay.text($0))] } ?? [])
        let room = summaryLines - settings.count
        let shown = follows.sports.count > room ? room - 1 : follows.sports.count
        let sports = follows.sports.prefix(shown).map { entry in
            if !entry.teams.isEmpty { return SettingsSummaryLine(label: entry.sport, starred: entry.teams) }
            if !entry.leagues.isEmpty { return SettingsSummaryLine(label: entry.sport, value: entry.leagues.joined(separator: ", ")) }
            return SettingsSummaryLine(label: entry.sport, value: "No follows", muted: true)
        }
        let rest = follows.sports.count > shown ? [SettingsSummaryLine(label: "and \(follows.sports.count - shown) more")] : []
        return sports + rest + settings
    }

    /// Round 53, F5 A: the most lines a TV Settings summary draws.
    static let summaryLines = 6

    static func sportFacts(_ follows: SportFollows?) -> [String] {
        guard let follows else { return ["Your sport loads when the page opens"] }
        let sports = follows.sports.prefix(3).map { entry in
            entry.teams.isEmpty ? entry.sport : "\(entry.sport): \(entry.teams.joined(separator: ", "))"
        }
        let rest = follows.sports.count > 3 ? ["and \(follows.sports.count - 3) more"] : []
        return sports + rest
    }

    /// C5: the TV Guide summary beside the menu: the account's shown categories, in its order (as many as fit).
    static func guideLines(_ shown: [PigBase.Category]) -> [SettingsSummaryLine] {
        guard !shown.isEmpty else { return [SettingsSummaryLine(label: "Categories", value: "None shown", muted: true)] }
        let room = summaryLines
        let listed = shown.count > room ? Array(shown.prefix(room - 1)) : shown
        return listed.map { SettingsSummaryLine(label: "", value: $0.name) }
            + (shown.count > room ? [SettingsSummaryLine(label: "and \(shown.count - listed.count) more")] : [])
    }

    /// 1.4.1: the TV Guide row's line, as every other row has one: "5 categories shown". Nil until the list is read.
    static func guideSummary(_ shown: Int, loaded: Bool) -> String? {
        guard loaded else { return nil }
        return shown == 0 ? "No categories shown" : "\(shown) \(shown == 1 ? "category" : "categories") shown"
    }

    /// "mark · pigtv.local": the account and the server's host.
    static func accountSummary(user: String?, server: String) -> String {
        let host = URL(string: server)?.host ?? server
        return [user, host].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    static func appearanceSummary(_ value: String) -> String { value.capitalized }

    /// One switch: "Stream info overlay: Off"; several: "2 on" (or "All off").
    static func labsSummary(_ toggles: [Labs.Toggle], isOn: (String) -> Bool) -> String {
        if toggles.count == 1, let only = toggles.first { return "\(only.title): \(isOn(only.key) ? "On" : "Off")" }
        let on = toggles.filter { isOn($0.key) }.count
        return on == 0 ? "All off" : "\(on) on"
    }

    /// "App 128 · Server 0444" (the server's build, else its version).
    static func aboutSummary(appBuild: String, server: ServerInfo?) -> String {
        let app = "App \(appBuild)"
        guard let server else { return app }
        return "\(app) · Server \(server.build ?? server.version ?? "?")"
    }

    private static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
}

/// #279 (owner, 11 Nov 2026: "A short read-only summary of the section follows focus; the real page opens on a press and
/// focus moves into it"): what the Apple TV's Settings shows beside its menu. Pure (`SettingsMenuTests`). Moving focus never
/// selects (brand 1.8 §15): only a press opens a page.
nonisolated struct SettingsTVDetail: Equatable, Sendable {
    enum Shown: Equatable, Sendable { case summary(SettingsPage), page(SettingsPage), nothing }

    /// The page last opened by a press (the selected row).
    var open: SettingsPage?
    /// Whether that page is shown: from its press until focus moves to another row or Menu returns from it.
    var active = false

    /// What the detail area shows with focus on `focused` (a menu row; nil: focus is in the page or outside Settings).
    func shown(focused: SettingsPage?) -> Shown {
        if let focused { return active && focused == open ? .page(focused) : .summary(focused) }
        guard let open else { return .nothing }
        return active ? .page(open) : .summary(open)
    }

    /// Focus moved to a menu row (or out of the menu, nil). It never opens or selects anything.
    mutating func focus(_ focused: SettingsPage?) {
        if let focused, focused != open { active = false }
    }

    /// A press on a menu row opens its page.
    mutating func press(_ page: SettingsPage) {
        open = page
        active = true
    }

    /// Menu from inside the page: back to its row, which shows the summary again.
    mutating func back() { active = false }

    /// Whether a page has anything to focus (About and Diagnostics are information only: a press opens them and focus
    /// stays on the menu row).
    static func takesFocus(_ page: SettingsPage, isTab: Bool) -> Bool {
        switch page {
        case .diagnostics: false
        case .about: !isTab
        default: true
        }
    }
}

package struct LibrarySettings: View {
    package let model: AppModel
    package var isTab: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("pigtv.appearance") private var appearance = "system"
    @AppStorage(Labs.streamInfo) private var streamInfo = false
    @State private var page: SettingsPage?
    @State private var opened = false
    /// #368: the follows the Sport row's sub text is built from; filled by the model's own answers (`.onReceive` below),
    /// so the menu shows them without the Sport page having been opened.
    @State private var sportFollows: SportFollows?
    /// Round 53, F5 A: the account's score delay for the TV summary, read from `sports/preferences` when Settings opens
    /// (nil: not loaded, or the server keeps none). Codex review of 478 (finding B): it follows the Sport model's own
    /// `scoreDelay`, the one the Sport page edits, so a change shows in the summary on Back.
    @State private var scoreDelay: Int?
    #if os(iOS)
    /// The iPhone's pushed page (a fixture may push one).
    @State private var phonePath: [SettingsPhoneRoute] = []
    #endif
    /// 1.11.0 R9 (iPad): the page beside the menu and the deeper steps opened from it, drawn in its place.
    @State private var padDetail = SettingsPadDetail()
    #if os(iOS)
    /// The window (the page and its safe area), for its margin.
    @State private var padSize = CGSize.zero
    #endif
    #if os(tvOS)
    @FocusState private var focusedPage: SettingsPage?
    /// #279: the opened page and whether it is shown (the summary follows focus otherwise).
    @State private var tvDetail = SettingsTVDetail()
    /// A press asks the opened page's first control to take focus (`settingsFirstFocus()`); 0 once focus is inside.
    @State private var focusIntoPage = 0
    /// #438 (1.20.0): the opened page holds the focus (a Sport tile lifted to move): the menu takes none until it lets go.
    @State private var menuLocked = false
    #endif

    private var pages: [SettingsPage] {
        SettingsMenu.pages(sportFollows: model.browse?.sportFollowsEnabled == true,
                           guideCategories: model.browse?.guideCategoriesEnabled == true,
                           notifications: AlertCenter.shared.available)
    }

    private var compact: Bool {
        #if os(tvOS)
        false
        #else
        // By the device: a large iPhone turned sideways (the player, the Guide) reports the iPad's width.
        !PadIdiom.isPad || sizeClass == .compact
        #endif
    }

    #if os(tvOS)
    /// The Sport model's score delay as the summary shows it: its seconds, nil until read or when the server keeps none.
    private var scoreDelayAnswers: AnyPublisher<Int?, Never> {
        guard let delay = model.browse?.sportFollows.scoreDelay else { return Empty().eraseToAnyPublisher() }
        return delay.$preferences.combineLatest(delay.$shown)
            .map { preferences, shown in shown ? preferences?.scoreDelaySeconds : nil }
            .eraseToAnyPublisher()
    }
    #endif

    package var body: some View {
        content
            .onAppear(perform: open)
            // #368: the row's follows are read when Settings opens (not when the Sport page does); nothing is asked when held.
            .task(id: model.browse?.sportFollowsEnabled == true) {
                guard let follows = model.browse?.sportFollows, model.browse?.sportFollowsEnabled == true else { return }
                sportFollows = follows.follows
                #if os(tvOS)
                await follows.scoreDelay.load()
                #endif
                await follows.loadFollowsIfNeeded()
            }
            .onReceive(model.browse?.sportFollows.$follows.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { sportFollows = $0 }
            #if os(tvOS)
            .onReceive(scoreDelayAnswers) { scoreDelay = $0 }
            #endif
            .onChange(of: pages) { _, now in if let page, !now.contains(page) { self.page = SettingsMenu.opening(now, compact: compact) } }
            // R9: the iPad's right side follows the chosen page, from its top.
            .onChange(of: page, initial: true) { _, now in if let now, padDetail.page != now { padDetail.choose(now) } }
            // #280: a page asked for from elsewhere (the Sport page's "Choose your sport") opens as a press on its row would.
            .onChange(of: model.requestedSettingsPage, initial: true) { _, requested in
                guard isTab, let requested else { return }
                model.requestedSettingsPage = nil
                guard pages.contains(requested) else { return }
                opened = true
                #if os(iOS)
                if compact { phonePath = [.page(requested)] }
                #endif
                #if os(tvOS)
                // Codex round 1 on 1.2.0: the requested row takes focus, so a row focused before cannot show its summary
                // in place of the page.
                focusedPage = requested
                #endif
                choose(requested)
            }
    }

    /// The opening page, once (a fixture may name one: PIGTV_UI_TEST_SETTINGS_PAGE).
    private func open() {
        guard !opened else { return }
        opened = true
        #if DEBUG
        if let name = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SETTINGS_PAGE"], let named = SettingsPage(rawValue: name),
           pages.contains(named) {
            page = named
            #if os(iOS)
            if compact { phonePath = [.page(named)] }
            #endif
            #if os(tvOS)
            tvDetail.press(named)
            #endif
            return
        }
        #endif
        page = SettingsMenu.opening(pages, compact: compact)
        #if os(tvOS)
        tvDetail.open = page
        #endif
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        if compact { phoneMenu } else { splitView }
        #else
        splitView
        #endif
    }

    #if os(iOS)
    /// The iPhone (and a narrow iPad window): the menu alone, a tap moving to its page.
    private var phoneMenu: some View {
        NavigationStack(path: $phonePath) {
            VStack(alignment: .leading, spacing: 0) {
                PigPageHeader(title: "Settings")
                SettingsPhoneMenu(rows: SettingsMenu.rows(pages, menuFacts)) { phonePath = [.page($0)] }
            }
            .toolbar(.hidden, for: .navigationBar)
            .background(SettingsSwipeBack())
            .navigationDestination(for: SettingsPhoneRoute.self) { route in phonePage(route) }
            .pigPageBackdrop()
        }
    }

    /// A page under its own "‹ Settings" and name. A swipe from the left edge goes back too.
    private func phonePage(_ route: SettingsPhoneRoute) -> some View {
        VStack(spacing: 0) {
            switch route {
            case .page(let item):
                SettingsPhonePageHeader(back: "Settings", title: item.title) { back(from: route) }
                pageView(item)
                    .environment(\.settingsSteps, SettingsStepActions(open: { phonePath.append(.step($0)) }, close: {}))
            case .step(let step, _):
                SettingsPhonePageHeader(back: SettingsPage.sport.title, title: stepTitle(step)) { back(from: route) }
                stepView(step).settingsPushedPage()
                    .environment(\.settingsSteps, SettingsStepActions(open: { phonePath.append(.step($0)) },
                                                                      close: { back(from: route) }))
            }
        }
        .environment(\.defaultMinListRowHeight, SettingsPhoneMetrics.row)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PigPageBackground())
        .background(SettingsSwipeBack())
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Leaves `route` when it is the one shown (a save that ends after it was left changes nothing).
    private func back(from route: SettingsPhoneRoute) {
        if phonePath.last == route { phonePath.removeLast() }
    }
    #endif

    private var splitView: some View {
        Group {
            VStack(alignment: .leading, spacing: 0) {
                // tvOS 27's NavigationSplitView inside the tab bar drew its sidebar across the whole screen and never the
                // page beside it (checked on the simulator), so the TV puts the two columns side by side itself, each a
                // focus section: Right from the menu enters the page, Left from the page returns to the menu.
                // #258 (iPad): the system split view dropped the tab bar's 64 pt top inset when Settings was opened a
                // second time, so the header jumped to the top of the screen; the iPad lays the columns out the same way.
                HStack(alignment: .top, spacing: SettingsMetrics.columnSpacing) {
                    menu.frame(width: SettingsMetrics.menuWidth)
                        #if os(tvOS)
                        // The rows' focus room hangs outside the page's edge, so the rows themselves stand on it.
                        .padding(.leading, -SettingsMetrics.menuPadding.leading)
                        #endif
                    #if os(tvOS)
                    tvDetailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .focusSection()
                        .environment(\.settingsFocusIntoPage, focusIntoPage)
                        .environment(\.settingsHoldFocus, SettingsFocusHold { menuLocked = $0 })
                        // Menu inside an open page: back to its row (focus memory), which shows the summary again.
                        .onExitCommand {
                            tvDetail.back()
                            focusIntoPage = 0
                            focusedPage = tvDetail.open
                        }
                    #else
                    NavigationStack {
                        detail
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .toolbar(.hidden, for: .navigationBar)
                            // #317: no background of its own; the stack is kept clear over the page's backdrop.
                            .background(ClearStackBackdrop())
                    }
                    #endif
                }
                #if os(tvOS)
                // #57: Down from the header's magnifier (top right, above a page that may have nothing to focus yet)
                // enters the two columns as one section, so it lands on the menu instead of going nowhere.
                .focusSection()
                // 1.3.1 (Mark's photo): the tab bar stays on screen while a page scrolls (Settings › Sport with many sports),
                // so both columns end just under it, as the Sport page's content does (#263), instead of showing through.
                .mask(alignment: .top) {
                    SportPageTopMask(overdraw: SportPageTopMask.tvOverdraw)
                        .padding(.top, isTab ? -SettingsMetrics.barClearance : -SportPageTopMask.tvOverdraw)
                }
                #endif
            }
            // D2: the menu and the page start at y 140 under the tab bar (a tab on the Apple TV).
            .pigTabRootTop("settings", isTabRoot: isTab)
            // 1.11.1 (R1): the iPad's columns start at y 100 and the corner pig sits on the tab line.
            .padTabRootTop("settings")
            #if os(iOS)
            .overlay(alignment: .topLeading) { SportPadPig() }
            .onGeometryChange(for: CGSize.self) { proxy in
                let safe = proxy.safeAreaInsets
                return CGSize(width: proxy.size.width + safe.leading + safe.trailing,
                              height: proxy.size.height + safe.top + safe.bottom)
            } action: { padSize = $0 }
            #endif
            // The app's page, not the system's blurred backdrop (build 28).
            .pigTabRootBackdrop(isTab) // A19: pinned behind the tabs on the TV when a tab
        }
    }

    /// The page beside the menu (nothing until one is chosen).
    private var detail: some View {
        Group {
            #if os(iOS)
            padDetailView
            #else
            if let page { pageView(page).id(page) } else { Color.clear }
            #endif
        }
    }

    #if os(iOS)
    /// R9 (iPad): the live page, or a deeper step in its place with "‹ <where back goes>" above it. Nothing is pushed, so
    /// the tab bar stays on every step.
    @ViewBuilder
    private var padDetailView: some View {
        Group {
            switch padDetail.shown {
            case .page(let shown):
                pageView(shown).id(shown)
                    .environment(\.settingsSteps, SettingsStepActions(open: { padDetail.open($0) }, close: {}))
            case .step(let step, let back):
                // Codex r1: the step's finish closes this opening of it only (a save that ends after it was left, or
                // a second finish, changes nothing).
                let id = padDetail.currentID
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    SettingsBackLink(title: back) { padDetail.back() }
                        .padding(.horizontal, SettingsMetrics.pagePadding)
                    Text(stepTitle(step)).font(SettingsType.pageTitle).foregroundStyle(Color.pigText)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("settings.step.title")
                        .padding(.horizontal, SettingsMetrics.pagePadding)
                    stepView(step).settingsPushedPage()
                        .frame(maxWidth: SettingsMetrics.pageWidth, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.top, PigSpacing.xxs)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.settingsSteps, SettingsStepActions(open: { padDetail.open($0) },
                                                                  close: { if let id { padDetail.close(id) } }))
                .id(id)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settings.step")
            case .nothing: Color.clear
            }
        }
    }

    /// A step's heading: the sport, "Add a sport", or the sport's "Follow a team…".
    private func stepTitle(_ step: SettingsPadStep) -> String {
        guard case .follow(let sport) = step, let follows = model.browse?.sportFollows, let entry = follows.entry(sport) else {
            return step.title
        }
        return SportFollowLogic.followTitle(sport, people: follows.followsPeople(entry))
    }

    @ViewBuilder
    private func stepView(_ step: SettingsPadStep) -> some View {
        if let follows = model.browse?.sportFollows {
            switch step {
            // 1.12.0 (Codex R2 #1): the iPad split view's sport page gets the cached logos too.
            case .sport(let sport): SportFollowScreen(model: follows, sport: sport, me: model.user?.username,
                                                      frontFollows: model.browse?.sportFront.front?.follows ?? [])
            case .addSport: SportAddSportScreen(model: follows) { _ in }
            case .follow(let sport): SportNameSearchScreen(model: follows, sport: sport)
            }
        }
    }
    #endif

    /// The split view's menu: one row per page; the page shown is selected (14 % pink and a short bar, never a tick).
    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsMetrics.menuSpacing) {
                ForEach(pages) { item in
                    Button { choose(item) } label: {
                        SettingsMenuLabel(page: item, summary: summary(item), selected: page == item)
                    }
                    .buttonStyle(SettingsMenuRowStyle(selected: page == item))
                    #if os(tvOS)
                    // #279: focus shows the section's summary beside the menu; a press opens the page.
                    .focused($focusedPage, equals: item)
                    #endif
                    .accessibilityIdentifier("settings.menu.\(item.rawValue)")
                    .accessibilityValue(page == item ? "Selected" : "")
                }
            }
            .padding(SettingsMetrics.menuPadding)
            #if os(iOS)
            .padding(.leading, SettingsMetrics.menuLeading(margin: padMargin))
            #endif
        }
        #if os(tvOS)
        .focusSection()
        // #438 (1.20.0): nothing here takes focus while the page holds it (a Sport tile lifted to move).
        .disabled(menuLocked)
        // Entering the menu lands on the page shown.
        .defaultFocus($focusedPage, page)
        .onChange(of: focusedPage) { _, focused in
            tvDetail.focus(focused)
            // Focus has left the menu (into the page): the request is done.
            if focused == nil { focusIntoPage = 0 }
        }
        #endif
    }

    #if os(iOS)
    /// The page's margin for this window (`PadMetrics`), as the corner pig's.
    private var padMargin: Double { PadMetrics(width: Double(padSize.width), height: Double(padSize.height)).margin }
    #endif

    /// A press on a menu row: the page opens (on the television focus moves into it when it has anything to focus).
    private func choose(_ item: SettingsPage) {
        page = item
        padDetail.choose(item) // R9: a menu row opens its page at its top (any step closes)
        #if os(tvOS)
        tvDetail.press(item)
        if SettingsTVDetail.takesFocus(item, isTab: isTab) { focusIntoPage += 1 }
        #endif
    }

    #if os(tvOS)
    /// Beside the menu: the focused section's read-only summary, or the page a press opened.
    @ViewBuilder
    private var tvDetailView: some View {
        switch tvDetail.shown(focused: focusedPage) {
        case .page(let shown): pageView(shown).id(shown)
        case .summary(let shown): SettingsSummaryView(page: shown, line: summary(shown), facts: facts(shown))
        case .nothing: Color.clear
        }
    }

    /// Round 53, F5 A: a section's plain lines (a grey label, its value), from what the app already holds (no request is
    /// made for them).
    private func facts(_ item: SettingsPage) -> [SettingsSummaryLine] {
        switch item {
        case .sport:
            return SettingsMenu.sportLines(sportFollows, scoreDelay: scoreDelay)
        case .tvGuide:
            return SettingsMenu.guideLines(model.categories)
        case .account:
            return [SettingsSummaryLine(label: "Signed in as", value: model.user?.username ?? "Not signed in"),
                    SettingsSummaryLine(label: "Server", value: model.serverText)]
        case .appearance:
            return [SettingsSummaryLine(label: "Appearance", value: SettingsMenu.appearanceSummary(appearance))]
        case .labs:
            return Labs.toggles.map { toggle in
                SettingsSummaryLine(label: toggle.title,
                                    value: (toggle.key == Labs.streamInfo ? streamInfo : Labs.isOn(toggle.key)) ? "On" : "Off")
            }
        case .notifications:
            return [] // not on the Apple TV
        case .diagnostics:
            return [SettingsSummaryLine(label: "Home screen row", value: "When PigTV last updated it"),
                    SettingsSummaryLine(label: "Apple TV", value: "When it last asked for it")]
        case .about:
            return [SettingsSummaryLine(label: "App", value: "\(Self.appVersion) (\(Self.appBuild))"),
                    SettingsSummaryLine(label: "Server", value: model.serverInfo?.identity ?? "unknown")]
        }
    }
    #endif

    /// The value line under a menu row (R9: `SettingsMenu.value`).
    private func summary(_ item: SettingsPage) -> String? {
        SettingsMenu.value(item, menuFacts)
    }

    private var menuFacts: SettingsMenuFacts {
        SettingsMenuFacts(sportFollows: sportFollows, guideShown: model.categories.count, guideLoaded: model.categoriesLoaded,
                          user: model.user?.username, server: model.serverText, appearance: appearance,
                          labsOn: Set(Labs.toggles.map(\.key).filter { $0 == Labs.streamInfo ? streamInfo : Labs.isOn($0) }),
                          appBuild: Self.appBuild, serverInfo: model.serverInfo,
                          alertsOn: AlertCenter.shared.deviceOn)
    }

    package static var appBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
    package static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }

    // MARK: Pages

    @ViewBuilder
    private func pageView(_ item: SettingsPage) -> some View {
        switch item {
        case .sport:
            if let browse = model.browse {
                // 1.16.0 (Mock 8): My sports, My favourites, Scores; the iPhone's two across, Scores first.
                SettingsSportHomePage(app: model, browse: browse, title: item.title, showsTitle: !compact,
                                      frontFollows: browse.sportFront.front?.follows ?? [],
                                      frontGames: browse.sportFront.front?.games ?? [], phone: compact)
            }
        case .tvGuide:
            #if os(tvOS)
            if let browse = model.browse { GuideCategoriesSettingsPage(model: browse.guideCategories) }
            #else
            // 1.9.0: the same list for touch (switches, and the shown ones dragged into their order).
            if let browse = model.browse { GuideCategoriesTouchPage(model: browse.guideCategories, oneColumn: compact) }
            #endif
        case .notifications:
            #if os(iOS)
            NotificationsSettingsPage(showsTitle: !compact)
            #else
            EmptyView() // not on the Apple TV
            #endif
        case .account:
            SettingsAccountPage(model: model, showsTitle: !compact) { if !isTab { dismiss() } }
        case .appearance:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                #if os(iOS)
                if PadIdiom.isPad { Section { SettingsPadGrid { appearanceRows } } } else { Section { appearanceRows } }
                #else
                Section { appearanceRows }
                #endif
            }
        case .labs:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                #if os(iOS)
                if PadIdiom.isPad {
                    Section { SettingsPadGrid { ForEach(Labs.toggles) { LabsToggleRow(toggle: $0).padding(.vertical, PigSpacing.s).settingsPadCard() } } }
                } else {
                    Section { ForEach(Labs.toggles) { LabsToggleRow(toggle: $0) } }
                }
                #else
                Section { ForEach(Labs.toggles) { LabsToggleRow(toggle: $0).settingsFirstFocus($0.id == Labs.toggles.first?.id) } }
                #endif
            }
        case .diagnostics:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                #if os(tvOS)
                // Build 31: whether the Top Shelf snapshot was written and whether tvOS asked the extension for it.
                Section { TopShelfDiagnosticsRows() }
                #endif
            }
        case .about:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                #if os(iOS)
                if PadIdiom.isPad {
                    Section {
                        SettingsPadGrid {
                            SettingsPadValueRow("App", value: "\(Self.appVersion) (\(Self.appBuild))").settingsPadCard()
                            SettingsPadValueRow("Server", value: model.serverInfo?.identity ?? "Unknown").settingsPadCard()
                        }
                    }
                    Section { GuideSpeedReadoutRows() }
                } else {
                    aboutRows
                }
                #else
                aboutRows
                #endif
                if !isTab {
                    Section { Button("Done") { dismiss() } }
                }
            }
        }
    }

    private var aboutRows: some View {
        Section {
            SettingsRow("App", value: "\(Self.appVersion) (\(Self.appBuild))")
            SettingsRow("Server", value: model.serverInfo?.identity ?? "Unknown")
            GuideSpeedReadoutRows() // #362
        }
    }

    private var appearanceRows: some View {
        ForEach(["system", "light", "dark"], id: \.self) { value in
            Button { appearance = value } label: {
                // Q3 A, rule 26 (D-85): the chosen one is a rose tick and rose name, never a tinted row.
                HStack {
                    Text(value.capitalized)
                        .foregroundStyle(appearance == value ? Color.pigAccentText : Color.pigText)
                    Spacer()
                    if appearance == value {
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.pigAccentText)
                            .accessibilityHidden(true)
                    }
                }
                #if os(tvOS)
                .font(.system(size: PigType.body))
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
                #else
                .modifier(SettingsPadCardOnPad())
                #endif
                .contentShape(Rectangle())
            }
            #if os(iOS)
            .buttonStyle(.borderless)
            .listRowBackground(Color.pigRaised)
            #else
            .buttonStyle(PigSurfaceButtonStyle())
            #endif
            .settingsFirstFocus(value == "system")
            .accessibilityIdentifier("appearance.\(value)")
            .accessibilityValue(appearance == value ? "Selected" : "Not selected")
        }
    }

    package init(model: AppModel, isTab: Bool = false) {
        self.model = model
        self.isTab = isTab
    }
}

/// #279 (Apple TV): the focused section's read-only summary beside the menu: its name, the menu's one line and a few
/// facts. Nothing in it is focusable; pressing the row opens the page.
/// Round 53, F5 A: one plain line of a Settings summary: a grey label, then its value (or starred follows).
nonisolated struct SettingsSummaryLine: Equatable, Sendable {
    var label: String
    var value: String? = nil
    var starred: [String] = []
    var muted = false

    /// What VoiceOver reads.
    var spoken: String {
        [label.isEmpty ? nil : label, value, starred.isEmpty ? nil : starred.joined(separator: ", ")].compactMap { $0 }.joined(separator: ": ")
    }
}

/// #279 / round 53 F5 A: beside the TV menu, the focused section's read-only summary as plain lines (label, value,
/// a hairline under each); no heading, no card. Select on the row opens the page.
struct SettingsSummaryView: View {
    let page: SettingsPage
    let line: String?
    let facts: [SettingsSummaryLine]

    static let labelWidth: CGFloat = 220
    static let rowHeight: CGFloat = 70

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(facts.prefix(SettingsMenu.summaryLines).enumerated()), id: \.offset) { _, fact in
                HStack(spacing: PigSpacing.l) {
                    // A line with no label (a TV Guide category) is a value alone, in the values' colour from the edge.
                    if !fact.label.isEmpty {
                        Text(fact.label).foregroundStyle(Color.pigSecondary).lineLimit(1)
                            .frame(width: fact.value == nil && fact.starred.isEmpty ? nil : Self.labelWidth, alignment: .leading)
                    }
                    if let value = fact.value {
                        Text(value).fontWeight(fact.muted ? .regular : .semibold)
                            .foregroundStyle(fact.muted ? Color.pigSecondary : Color.pigText).lineLimit(1)
                    }
                    ForEach(fact.starred, id: \.self) { name in
                        HStack(spacing: PigSpacing.xs) {
                            Text(name).fontWeight(.semibold).lineLimit(1)
                            Image(systemName: "star.fill").font(.system(size: PigType.caption))
                                .foregroundStyle(Color.pigAccentText).accessibilityHidden(true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .font(SettingsType.menuTitle.weight(.regular))
                .frame(height: Self.rowHeight)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.pigBorder).frame(height: 1) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(fact.spoken)
            }
        }
        .padding(.horizontal, SettingsMetrics.pagePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.summary.\(page.rawValue)")
    }
}

/// A menu item: its icon, its name and the one-line summary of its page.
private struct SettingsMenuLabel: View {
    let page: SettingsPage
    /// nil: the page has no summary line (#341), only its name.
    let summary: String?
    let selected: Bool

    var body: some View {
        HStack(spacing: SettingsMetrics.icon * 0.6) {
            Image(systemName: page.systemImage)
                .font(.system(size: SettingsMetrics.icon * 0.8, weight: .semibold))
                .frame(width: SettingsMetrics.icon)
                .foregroundStyle(selected ? Color.pigAccentText : Color.pigSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(page.title).font(SettingsType.menuTitle)
                    .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
                if let summary {
                    Text(summary).font(SettingsType.menuSummary).pigFigures()
                        .foregroundStyle(Color.pigSecondary).lineLimit(1)
                } else if PadIdiom.isPad {
                    // R9: every iPad row has its value line; until it is read the line keeps its place.
                    Text(" ").font(SettingsType.menuSummary).accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([page.title, summary].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A row of the split view's menu: selected, the 14 % pink shading alone (no line); focused (tvOS), the shared
/// focus treatment (PigFocus.swift); pressed (touch), 22 % pink.
private struct SettingsMenuRowStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let lit = focused || configuration.isPressed
        configuration.label
            .padding(SettingsMetrics.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pigTarget()
            .background(lit ? PigFocus.fill : selected ? Color.pigSelection : Color.pigRaised, in: shape)
            .contentShape(shape)
            #if os(tvOS)
            .pigFocus(focused, in: shape, lift: .row)
            #else
            .overlay { shape.stroke(focused ? Color.pigAccent : .clear, lineWidth: 3) }
            #endif
    }
}

/// Settings › Account: who is signed in, to which server, and Sign out. D-44: Sign out is the one action that confirms,
/// and it confirms inside its own row (never a dialog): the row becomes "Sign out of PigTV?" with Stay signed in (the
/// rose primary, focused) and Sign out. "Use a different server" needs the same sign-out, so it opens the same row.
struct SettingsAccountPage: View {
    let model: AppModel
    var showsTitle = true
    /// Called once signing out has begun (a Settings sheet closes itself).
    var signedOut: () -> Void = {}
    /// The row's confirmation, and why it was opened.
    @State private var confirm: SignOutReason?
    #if os(tvOS)
    @FocusState private var focus: AccountFocus?
    private enum AccountFocus: Hashable { case signOut, stay }
    #endif

    enum SignOutReason { case signOut, changeServer }

    var body: some View {
        SettingsPageBody(title: "Account", showsTitle: showsTitle) {
            #if os(iOS)
            if PadIdiom.isPad { padAccount } else { accountRows }
            if let unseen = model.unseenDownloads {
                Section { UnseenDownloadsRow(unseen: unseen) { model.deleteUnseenDownloads($0) } }
            }
            #else
            accountRows
            #endif
            Section {
                Text("App \(LibrarySettings.appVersion) (\(LibrarySettings.appBuild))"
                     + (model.serverInfo.map { " · Server \($0.build ?? $0.version ?? "?")" } ?? ""))
                    .font(SettingsType.footnote).pigFigures()
                    .foregroundStyle(Color.pigSecondary)
                    #if os(iOS)
                    .listRowBackground(Color.clear)
                    #endif
            }
        }
        #if os(tvOS)
        .onChange(of: confirm != nil) { _, open in focus = open ? .stay : .signOut }
        #endif
    }

    #if os(iOS)
    /// iPad: who and where on one card, the two actions on the other (side by side when wide). Sign out's question takes
    /// the actions' place.
    private var padAccount: some View {
        Section {
            SettingsPadGrid {
                VStack(spacing: 0) {
                    SettingsPadValueRow("Signed in as", value: model.user?.username ?? "")
                    Divider().overlay(Color.pigBorder)
                    SettingsPadValueRow("Server", value: model.serverText, monospaced: true)
                }
                .settingsPadCard()
                Group {
                    if let confirm {
                        confirmation(confirm).padding(.vertical, PigSpacing.m)
                    } else {
                        VStack(spacing: 0) {
                            padAction("Use a different server", id: "settings.account.changeServer") { open(.changeServer) }
                            Divider().overlay(Color.pigBorder)
                            padAction("Sign out", id: "settings.account.signOut") { open(.signOut) }
                        }
                    }
                }
                .settingsPadCard()
            }
        }
    }

    private func padAction(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).foregroundStyle(Color.pigText)
                .frame(maxWidth: .infinity, minHeight: SettingsPadColumns.rowHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(PigPressStyle())
        .disabled(model.playbackBusy)
        .accessibilityIdentifier(id)
    }
    #endif

    @ViewBuilder
    private var accountRows: some View {
        Section {
            SettingsRow("Signed in as", value: model.user?.username ?? "")
            SettingsRow("Server", value: model.serverText, monospaced: true)
            Button { open(.changeServer) } label: {
                HStack {
                    Text("Use a different server")
                    Spacer()
                    // R9: no icons on touch.
                    #if os(tvOS)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    #endif
                }
                #if os(tvOS)
                .font(.system(size: PigType.body))
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.l)
                #endif
                .contentShape(Rectangle())
            }
            #if os(tvOS)
            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
            #else
            .foregroundStyle(Color.pigText)
            .listRowBackground(Color.pigRaised)
            #endif
            .disabled(model.playbackBusy || confirm != nil)
            .settingsFirstFocus()
            .accessibilityIdentifier("settings.account.changeServer")
        }
        Section {
            if let confirm { confirmation(confirm) } else { signOutRow }
        }
    }

    private func open(_ reason: SignOutReason) {
        withAnimation(PigMotion.standard) { confirm = reason }
    }

    private func close() {
        withAnimation(PigMotion.standard) { confirm = nil }
    }

    /// R9: on touch, Sign out in the text colour (red only for live and Recording), words only.
    #if os(iOS)
    private static let plain = true
    /// The question's two buttons: side by side on an iPhone too.
    private var pair: CGFloat { PadIdiom.isPad ? SettingsPadButtons.pair : SettingsPadButtons.phonePair }
    #else
    private static let plain = false
    #endif

    private var signOutRow: some View {
        Button(role: Self.plain ? nil : .destructive) { open(.signOut) } label: {
            SignOutLabel()
                #if os(tvOS)
                .font(.system(size: PigType.body))
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                #endif
        }
        #if os(tvOS)
        // Codex round 47: on the surface, not the raised grey (darker since round 47), so the red keeps 4.5:1
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, restingFill: Color.pigSurface))
        .focused($focus, equals: .signOut)
        #else
        .listRowBackground(Color.pigSurface)
        #endif
        .disabled(model.playbackBusy)
        .accessibilityIdentifier("settings.account.signOut")
    }

    private func signOut(_ reason: SignOutReason) {
        let changeServer = reason == .changeServer
        confirm = nil
        signedOut()
        Task { await model.logout(chooseServer: changeServer) }
    }

    /// Stay signed in (the rose primary) and Sign out: red on the Apple TV; on touch one width, in the text colour (R9).
    @ViewBuilder
    private func confirmButtons(_ reason: SignOutReason) -> some View {
        #if os(tvOS)
        Button("Stay signed in") { close() }
            .pigPrimaryButton()
            .focused($focus, equals: .stay)
            .accessibilityIdentifier("settings.account.stay")
        Button("Sign out", role: .destructive) { signOut(reason) }
            .foregroundStyle(Color.pigDanger)
            .disabled(model.playbackBusy)
            .accessibilityIdentifier("settings.account.confirmSignOut")
        #else
        SettingsPadPair {
            Button("Stay signed in") { close() }
                .buttonStyle(SettingsPadButtonStyle(width: pair, primary: true))
                .accessibilityIdentifier("settings.account.stay")
            Button("Sign out") { signOut(reason) }
                .buttonStyle(SettingsPadButtonStyle(width: pair))
                .disabled(model.playbackBusy)
                .accessibilityIdentifier("settings.account.confirmSignOut")
        }
        #endif
    }

    /// The row asking: Stay signed in first (the safe choice takes the focus), then Sign out.
    private func confirmation(_ reason: SignOutReason) -> some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.confirmSpacing) {
            Text("Sign out of PigTV?").font(SettingsType.confirmTitle).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
            Text(reason == .changeServer
                 ? "To use a different server, sign out first. You will need to pair or sign in again on this device."
                 : "You will need to pair or sign in again on this device.")
                .font(SettingsType.confirmBody).foregroundStyle(Color.pigSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.keepsDownloadsAtSignOut {
                Text("Your downloads stay on this device, hidden, and come back when you sign in again.")
                    .font(SettingsType.confirmBody).foregroundStyle(Color.pigSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.account.downloadsStay")
            }
            HStack(spacing: PigSpacing.s) {
                confirmButtons(reason)
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(SettingsMetrics.confirmPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
        // S7 (D-85): a surface card, no outline.
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        // Menu answers "Stay signed in".
        .onExitCommand { close() }
        #else
        .listRowBackground(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.pigSurface))
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.account.confirm")
    }
}

#if os(iOS)
/// The downloads on this device that this account cannot see: how many and how large, never what they are. Delete asks in
/// the row, as Sign out does.
struct UnseenDownloadsRow: View {
    let unseen: RecordingDownloads.Unseen
    let delete: (RecordingDownloads.Unseen) -> Void
    /// What the row is asking about: what it says, and what Delete deletes.
    @State private var asking: RecordingDownloads.Unseen?

    var body: some View {
        Group {
            // Only while it is still what is there (the list may read again, or a sign-in may tell whose they are).
            if let asking, asking == unseen { question(asking) } else { summary }
        }
        .listRowBackground(Color.pigRaised)
    }

    private var summary: some View {
        HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(UnseenDownloadsText.title(unseen)).foregroundStyle(Color.pigText)
                Text(UnseenDownloadsText.detail(unseen)).font(.subheadline).pigFigures().foregroundStyle(Color.pigSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.account.unseenDownloads")
            Button("Delete") { ask(unseen) }
                .buttonStyle(SettingsPadButtonStyle(width: SettingsPadButtons.rowAction))
                .accessibilityLabel("Delete: \(UnseenDownloadsText.title(unseen))")
                .accessibilityIdentifier("settings.account.deleteDownloads")
        }
    }

    private func question(_ asked: RecordingDownloads.Unseen) -> some View {
        let width = PadIdiom.isPad ? SettingsPadButtons.pair : SettingsPadButtons.phonePair
        return VStack(alignment: .leading, spacing: SettingsMetrics.confirmSpacing) {
            Text(UnseenDownloadsText.question(asked)).font(SettingsType.confirmTitle).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
            Text(UnseenDownloadsText.consequence(asked)).font(SettingsType.confirmBody).foregroundStyle(Color.pigSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SettingsPadPair {
                Button("Keep") { ask(nil) }
                    .buttonStyle(SettingsPadButtonStyle(width: width, primary: true))
                    .accessibilityIdentifier("settings.account.keepDownloads")
                Button("Delete") {
                    ask(nil)
                    delete(asked)
                }
                .buttonStyle(SettingsPadButtonStyle(width: width))
                .accessibilityIdentifier("settings.account.confirmDeleteDownloads")
            }
        }
        .padding(SettingsMetrics.confirmPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.account.deleteDownloads.confirm")
    }

    private func ask(_ asked: RecordingDownloads.Unseen?) {
        withAnimation(PigMotion.standard) { asking = asked }
    }
}
#endif

/// The words for the downloads this account cannot see: never a title.
nonisolated enum UnseenDownloadsText {
    static func title(_ unseen: RecordingDownloads.Unseen) -> String {
        switch unseen {
        case .others: "Downloads from another account or server"
        case .unreadable: "Downloads that can’t be read"
        }
    }

    static func detail(_ unseen: RecordingDownloads.Unseen) -> String {
        switch unseen {
        case .others(let count, let bytes): "\(count) · \(RecordingDownloadRules.bytes(bytes))"
        case .unreadable: "This device couldn’t read its list of downloads."
        }
    }

    static func question(_ unseen: RecordingDownloads.Unseen) -> String {
        switch unseen {
        case .others(count: 1, bytes: _): "Delete 1 download?"
        case .others(let count, _): "Delete \(count) downloads?"
        case .unreadable: "Delete every download on this device?"
        }
    }

    static func consequence(_ unseen: RecordingDownloads.Unseen) -> String {
        switch unseen {
        case .others: "Downloaded with another account or at another server address. Nothing is deleted from the server."
        case .unreadable: "Yours too: PigTV can’t tell whose they are. Nothing is deleted from the server."
        }
    }
}

// C-F: one persistent Labs switch (default off) with its one-line
// explanation. #405: the app's switch (`PigSwitch`), never "On"/"Off" words: on
// the TV a surface row (Select flips it), on touch the whole row is tapped.
private struct LabsToggleRow: View {
    let toggle: Labs.Toggle
    @AppStorage private var isOn: Bool
    init(toggle: Labs.Toggle) {
        self.toggle = toggle
        _isOn = AppStorage(wrappedValue: false, toggle.key)
    }
    var body: some View {
        #if os(tvOS)
        Button { isOn.toggle() } label: {
            HStack(spacing: PigSpacing.l) {
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(toggle.title)
                    Text(toggle.detail).font(.system(size: PigType.secondary)).foregroundStyle(.secondary)
                }
                Spacer()
                PigSwitch(on: isOn)
            }
            .font(.system(size: PigType.body))
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle())
        .pigSwitchAccessibility(toggle.title, on: isOn, hint: toggle.detail)
        .accessibilityIdentifier(toggle.key)
        #else
        PigTouchSwitchRow(on: isOn, action: { isOn.toggle() }) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(toggle.title)
                Text(toggle.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Color.pigRaised)
        .pigSwitchAccessibility(toggle.title, on: isOn, hint: toggle.detail)
        .accessibilityIdentifier(toggle.key)
        #endif
    }
}

#if os(tvOS)
/// Settings → Diagnostics: "Home screen row: Updated 25 Sep 2026 at 5:01 pm, 12
/// items, 12 pictures" and what the extension did when tvOS last asked.
/// Read off the main actor each time the page appears.
private struct TopShelfDiagnosticsRows: View {
    @State private var lines: TopShelfDiagnostics.Lines?
    var body: some View {
        Group {
            SettingsRow("Home screen row", value: lines?.snapshot ?? "Checking…", wraps: true)
            SettingsRow("Apple TV", value: lines?.extensionStatus ?? "Checking…", wraps: true)
        }
        .task {
            lines = await Task.detached(priority: .utility) { TopShelfDiagnostics.lines() }.value
        }
    }
}
#endif


#if os(iOS)
/// An Appearance choice draws its own card in the iPad's grid; on the iPhone it is a Form row.
private struct SettingsPadCardOnPad: ViewModifier {
    func body(content: Content) -> some View {
        if PadIdiom.isPad { content.settingsPadCard() } else { content }
    }
}
#endif

/// Codex sign-off (round 47): the red label reads on the surface at rest; on the focus fill it would not (3.4-3.8:1), so a
/// focused row's label takes the text colour (the ring and fill still say it is focused).
private struct SignOutLabel: View {
    @Environment(\.isFocused) private var focused

    var body: some View {
        #if os(iOS)
        // R9: words only, in the text colour (red only for live and Recording).
        Text("Sign out").foregroundStyle(Color.pigText)
        #else
        Text("Sign out")
            .foregroundStyle(focused ? Color.pigText : Color.pigDanger)
        #endif
    }
}
