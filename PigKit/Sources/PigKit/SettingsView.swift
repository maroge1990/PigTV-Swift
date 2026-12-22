import SwiftUI
import Combine

// D-44 (batch 6, R5-Settings-*): Settings is a menu beside its page. On the Apple TV and the iPad (regular width) the
// system split view holds the menu in its sidebar and the chosen page beside it; on the iPhone (compact width) the menu is
// a list whose rows push their pages. Diagnostics (the Top Shelf) is on the Apple TV only.

/// One page of Settings, in the menu's order.
nonisolated package enum SettingsPage: String, CaseIterable, Hashable, Identifiable, Sendable {
    /// 1.16.0 (SPEC-sport-home.md, Mock 8): no Recording item; a team's Record all games is in Settings › Sport's team
    /// pop-up.
    case sport, tvGuide, account, appearance, labs, diagnostics, about
    package var id: String { rawValue }

    package var title: String {
        switch self {
        case .sport: "Sport"
        case .tvGuide: "TV Guide"
        case .account: "Account"
        case .appearance: "Appearance"
        case .labs: "Labs"
        case .diagnostics: "Diagnostics"
        case .about: "About"
        }
    }

    package var systemImage: String {
        switch self {
        case .sport: "sportscourt"
        case .tvGuide: "calendar"
        case .account: "person.crop.circle"
        case .appearance: "circle.lefthalf.filled"
        case .labs: "flask"
        case .diagnostics: "waveform.path.ecg"
        case .about: "info.circle"
        }
    }
}

/// What the menu lists and the one-line summary under each item (pure, `SettingsMenuTests`).
nonisolated enum SettingsMenu {
    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif

    /// Sport only where the server keeps the account's sports (C-U `sportFollows`); TV Guide (its Categories) on the Apple
    /// TV where the server keeps the account's categories (C-AB `guideCategories`); Diagnostics only on the Apple TV.
    /// 1.9.0 (iPad, SPEC-1.9.0 G3): the iPad has TV Guide too (the Guide's Edit categories… opens it), drawn for touch.
    static func pages(sportFollows: Bool, guideCategories: Bool = false, isTV: Bool = isTV,
                      isPad: Bool = PadIdiom.isPad) -> [SettingsPage] {
        SettingsPage.allCases.filter { page in
            switch page {
            case .sport: sportFollows
            case .tvGuide: guideCategories && (isTV || isPad)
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
    static func guideLines(_ shown: [Category]) -> [SettingsSummaryLine] {
        guard !shown.isEmpty else { return [SettingsSummaryLine(label: "Categories", value: "None shown", muted: true)] }
        let room = summaryLines
        let listed = shown.count > room ? Array(shown.prefix(room - 1)) : shown
        return listed.map { SettingsSummaryLine(label: $0.name) }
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
    /// The iPhone's pushed page (a fixture may push one).
    @State private var phonePath: [SettingsPage] = []
    /// 1.11.0 R9 (iPad): the page beside the menu and the deeper steps opened from it, drawn in its place.
    @State private var padDetail = SettingsPadDetail()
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
                           guideCategories: model.browse?.guideCategoriesEnabled == true)
    }

    private var compact: Bool {
        #if os(tvOS)
        false
        #else
        sizeClass == .compact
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
                if compact { phonePath = [requested] }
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
            if compact { phonePath = [named] }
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
    private var phoneMenu: some View {
        Group {
            // iPhone: the menu, each row pushing its page.
            NavigationStack(path: $phonePath) {
                VStack(alignment: .leading, spacing: 0) {
                    PigPageHeader(title: "Settings")
                    List {
                        Section {
                            ForEach(pages) { item in
                                NavigationLink(value: item) { SettingsMenuLabel(page: item, summary: summary(item), selected: false) }
                                    .listRowBackground(Color.pigRaised)
                                    .accessibilityIdentifier("settings.menu.\(item.rawValue)")
                            }
                        } footer: {
                            Text("App \(Self.appVersion) (\(Self.appBuild))" + (model.serverInfo.map { " · Server \($0.build ?? $0.version ?? "?")" } ?? ""))
                                .font(.footnote).pigFigures()
                                .frame(maxWidth: .infinity).padding(.top, PigSpacing.m)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: SettingsPage.self) { item in
                    pageView(item).navigationTitle(item.title).navigationBarTitleDisplayMode(.large)
                        .background(PigPageBackground())
                }
                .pigPageBackdrop()
            }
        }
    }
    #endif

    private var splitView: some View {
        Group {
            VStack(alignment: .leading, spacing: 0) {
                // At the page's corner like every tab's header (it insets itself). Build 2 (D2): none on the Apple TV.
                #if !os(tvOS)
                // 1.11.1 (R1): the iPad has the corner pig instead (below) and starts its columns at y 100.
                if !PadIdiom.isPad { PigPageHeader(title: "Settings") }
                #endif
                // tvOS 27's NavigationSplitView inside the tab bar drew its sidebar across the whole screen and never the
                // page beside it (checked on the simulator), so the TV puts the two columns side by side itself, each a
                // focus section: Right from the menu enters the page, Left from the page returns to the menu.
                // #258 (iPad): the system split view dropped the tab bar's 64 pt top inset when Settings was opened a
                // second time, so the header jumped to the top of the screen; the iPad lays the columns out the same way.
                HStack(alignment: .top, spacing: SettingsMetrics.columnSpacing) {
                    menu.frame(width: SettingsMetrics.menuWidth)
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
                #if !os(tvOS)
                .padding(.top, PadIdiom.isPad ? 0 : PigSpacing.m)
                #endif
                #if os(tvOS)
                // #57: Down from the header's magnifier (top right, above a page that may have nothing to focus yet)
                // enters the two columns as one section, so it lands on the menu instead of going nowhere.
                .focusSection()
                // 1.3.1 (Mark's photo): the tab bar stays on screen while a page scrolls (Settings › Sport with many sports),
                // so both columns end just under it, as the Sport page's content does (#263), instead of showing through.
                .mask(alignment: .top) {
                    SportPageTopMask(overdraw: SportFrontTVPage.overdraw)
                        .padding(.top, isTab ? -SettingsMetrics.barClearance : -SportFrontTVPage.overdraw)
                }
                #endif
            }
            // D2: the menu and the page start at y 140 under the tab bar (a tab on the Apple TV).
            .pigTabRootTop("settings", isTabRoot: isTab)
            // 1.11.1 (R1): the iPad's columns start at y 100 and the corner pig sits on the tab line.
            .padTabRootTop("settings")
            #if os(iOS)
            .overlay(alignment: .topLeading) { if PadIdiom.isPad { SportPadPig() } }
            #endif
            // The app's page, not the system's blurred backdrop (build 28).
            .pigTabRootBackdrop(isTab) // A19: pinned behind the tabs on the TV when a tab
        }
    }

    /// The page beside the menu (nothing until one is chosen).
    private var detail: some View {
        Group {
            #if os(iOS)
            if PadIdiom.isPad { padDetailView } else if let page { pageView(page).id(page) } else { Color.clear }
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
        case .diagnostics:
            return [SettingsSummaryLine(label: "Top Shelf snapshot", value: "Written or not"),
                    SettingsSummaryLine(label: "Top Shelf request", value: "Asked by tvOS or not")]
        case .about:
            return [SettingsSummaryLine(label: "App", value: "\(Self.appVersion) (\(Self.appBuild))"),
                    SettingsSummaryLine(label: "Server", value: model.serverInfo?.identity ?? "unknown")]
        }
    }
    #endif

    /// The value line under a menu row (R9: `SettingsMenu.value`). The iPhone shows the versions under the menu, so its
    /// About row says what is there.
    private func summary(_ item: SettingsPage) -> String? {
        SettingsMenu.value(item, menuFacts)
    }

    private var menuFacts: SettingsMenuFacts {
        SettingsMenuFacts(sportFollows: sportFollows, guideShown: model.categories.count, guideLoaded: model.categoriesLoaded,
                          user: model.user?.username, server: model.serverText, appearance: appearance,
                          labsOn: Set(Labs.toggles.map(\.key).filter { $0 == Labs.streamInfo ? streamInfo : Labs.isOn($0) }),
                          appBuild: Self.appBuild, serverInfo: model.serverInfo, compact: compact)
    }

    package static var appBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
    package static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }

    // MARK: Pages

    @ViewBuilder
    private func pageView(_ item: SettingsPage) -> some View {
        switch item {
        case .sport:
            if let browse = model.browse {
                if compact {
                    SportSettingsPage(model: browse.sportFollows, title: item.title, showsTitle: !compact, me: model.user?.username,
                                      frontFollows: browse.sportFront.front?.follows ?? [])
                } else {
                    // 1.16.0 (Mock 8): the Apple TV and the iPad: Scores, My competitions, My favourites.
                    SettingsSportHomePage(app: model, browse: browse, title: item.title, showsTitle: !compact,
                                          frontFollows: browse.sportFront.front?.follows ?? [],
                                          frontGames: browse.sportFront.front?.games ?? [])
                }
            }
        case .tvGuide:
            #if os(tvOS)
            if let browse = model.browse { GuideCategoriesSettingsPage(model: browse.guideCategories) }
            #else
            // 1.9.0 (iPad): the same list for touch (switches, and the shown ones dragged into their order).
            if PadIdiom.isPad, let browse = model.browse { GuideCategoriesTouchPage(model: browse.guideCategories) }
            #endif
        case .account:
            SettingsAccountPage(model: model, showsTitle: !compact) { if !isTab { dismiss() } }
        case .appearance:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                Section { appearanceRows }
            }
        case .labs:
            SettingsPageBody(title: item.title, showsTitle: !compact) {
                Section { ForEach(Labs.toggles) { LabsToggleRow(toggle: $0).settingsFirstFocus($0.id == Labs.toggles.first?.id) } }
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
                Section {
                    SettingsRow("App", value: "\(Self.appVersion) (\(Self.appBuild))")
                    SettingsRow("Server", value: model.serverInfo?.identity ?? "Unknown")
                    GuideSpeedReadoutRows() // #362
                }
                if !isTab {
                    Section { Button("Done") { dismiss() } }
                }
            }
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

nonisolated package enum SettingsMetrics {
    #if os(tvOS)
    package static let menuWidth: CGFloat = 460
    /// What a focused first row may draw over the page's top (its lift and ring) before the fade under the tab bar.
    package static let barClearance: CGFloat = 22
    package static let columnSpacing: CGFloat = 40
    package static let menuSpacing: CGFloat = 10
    package static let menuPadding = EdgeInsets(top: 8, leading: 12, bottom: 24, trailing: 12)
    package static let rowPadding = EdgeInsets(top: 16, leading: 22, bottom: 16, trailing: 22)
    package static let icon: CGFloat = 30
    package static let pageWidth: CGFloat = 1100
    /// #447 (1.20.1): Settings › Sport's page (its tiles and favourites grids); on the Apple TV as wide as any page.
    package static let widePageWidth: CGFloat = pageWidth
    package static let pagePadding: CGFloat = 8
    package static let confirmSpacing: CGFloat = 18
    package static let confirmPadding = EdgeInsets(top: 26, leading: 28, bottom: 26, trailing: 28)
    #else
    package static let menuWidth: CGFloat = 280
    package static let columnSpacing: CGFloat = 12
    package static let menuSpacing: CGFloat = 8
    package static let menuPadding = EdgeInsets(top: 8, leading: 20, bottom: 20, trailing: 4)
    package static let rowPadding = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
    package static let icon: CGFloat = 20
    package static let pageWidth: CGFloat = 680
    /// #447 (1.20.1): Settings › Sport (its tiles and favourites grids) fills the detail column up to this (a 13-inch
    /// landscape's is about 1060); pages of text rows (toggles) keep `pageWidth`.
    package static let widePageWidth: CGFloat = 1040
    package static let pagePadding: CGFloat = 20
    package static let confirmSpacing: CGFloat = 12
    package static let confirmPadding = EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
    #endif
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
        [label, value, starred.isEmpty ? nil : starred.joined(separator: ", ")].compactMap { $0 }.joined(separator: ": ")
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
                    Text(fact.label).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        .frame(width: fact.value == nil && fact.starred.isEmpty ? nil : Self.labelWidth, alignment: .leading)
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

private struct SettingsFocusIntoPageKey: EnvironmentKey { static let defaultValue = 0 }

/// #438 (1.20.0 Mac gate): an Apple TV Settings page holds the focus while true (a Sport tile lifted to move): the menu
/// beside it takes none, so a direction the page does not use never moves focus to the menu, whose focus closes the page.
struct SettingsFocusHold {
    let hold: @MainActor (Bool) -> Void
}

private struct SettingsFocusHoldKey: EnvironmentKey { static let defaultValue: SettingsFocusHold? = nil }

extension EnvironmentValues {
    /// #279: non-zero while a press on the Apple TV's Settings menu asks the opened page to take focus.
    var settingsFocusIntoPage: Int {
        get { self[SettingsFocusIntoPageKey.self] }
        set { self[SettingsFocusIntoPageKey.self] = newValue }
    }

    /// #438: set beside the Apple TV's Settings menu; nil elsewhere.
    var settingsHoldFocus: SettingsFocusHold? {
        get { self[SettingsFocusHoldKey.self] }
        set { self[SettingsFocusHoldKey.self] = newValue }
    }
}

/// #279: a Settings page's first control takes focus when a press on the television's menu opens the page (or presses
/// its row again). Nothing on touch.
private struct SettingsFirstFocus: ViewModifier {
    @Environment(\.settingsFocusIntoPage) private var request
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onAppear { if request > 0 { take() } }
            .onChange(of: request) { _, now in if now > 0 { take() } }
    }

    private func take() {
        Task { @MainActor in
            await Task.yield()
            focused = true
        }
    }
}

extension View {
    /// Marks a Settings page's first control (#279): it takes focus when a press opens the page on the television.
    @ViewBuilder
    func settingsFirstFocus(_ isFirst: Bool = true) -> some View {
        #if os(tvOS)
        if isFirst { modifier(SettingsFirstFocus()) } else { self }
        #else
        self
        #endif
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

nonisolated enum SettingsType {
    #if os(tvOS)
    static let menuTitle: Font = .system(size: PigType.body, weight: .bold)
    static let menuSummary: Font = .system(size: PigType.caption)
    static let pageTitle: Font = .system(size: PigType.display, weight: .heavy)
    static let confirmTitle: Font = .system(size: PigType.cardTitle, weight: .bold)
    static let confirmBody: Font = .system(size: PigType.secondary)
    static let footnote: Font = .system(size: PigType.caption)
    #else
    static let menuTitle: Font = .headline
    static let menuSummary: Font = .footnote
    static let pageTitle: Font = .title2.bold()
    static let confirmTitle: Font = .headline
    static let confirmBody: Font = .subheadline
    static let footnote: Font = .footnote
    #endif
}

/// A page beside the menu: its title (the iPhone's pushed page has the navigation bar's instead), then its sections: on
/// the TV surface rows in a scroll view, on iOS a Form.
/// Settings › Sport's page: watches its model so the follows it loads reach the form.
private struct SportSettingsPage: View {
    @ObservedObject var model: SportFollowSettingsModel
    let title: String
    let showsTitle: Bool
    let me: String?
    let frontFollows: [SportFront.Follow]
    /// The model's own score delay (Codex review of 478, finding B: the TV summary reads the same one).
    @ObservedObject private var delay: ScoreDelaySetting
    @State private var route: SportSettingsRoute?
    #if os(iOS)
    /// R9 (iPad): a row's page opens as a step in place of this one (nil on the iPhone, which pushes it).
    @Environment(\.settingsSteps) private var steps
    #endif

    init(model: SportFollowSettingsModel, title: String, showsTitle: Bool, me: String?, frontFollows: [SportFront.Follow]) {
        self.model = model
        self.title = title
        self.showsTitle = showsTitle
        self.me = me
        self.frontFollows = frontFollows
        _delay = ObservedObject(wrappedValue: model.scoreDelay)
    }

    var body: some View {
        // Round 53 (README departure 3, N12): no page title on the TV; the selected menu row already says Sport.
        #if os(tvOS)
        let drawsTitle = false
        #else
        let drawsTitle = showsTitle
        #endif
        SettingsPageBody(title: title, showsTitle: drawsTitle) {
            SportSettingsSection(model: model, me: me, frontFollows: frontFollows, delay: delay, route: $route)
        }
        #if os(iOS)
        // #317 (Mark): the sports always show their reorder handles, so the order is dragged at any time. In edit mode a
        // NavigationLink does not open, so the rows set `route` and the page pushes it here, outside the Form.
        .environment(\.editMode, .constant(.active))
        .navigationDestination(item: Binding(get: { steps == nil ? route : nil }, set: { route = $0 })) { route in
            SportSettingsSection.destination(route, model: model, delay: delay, me: me, frontFollows: frontFollows)
                .settingsPushedPage()
        }
        // R9 (iPad): the row's page replaces the right side (with its back link) instead of being pushed.
        .onChange(of: route) { _, now in
            guard let steps, let now else { return }
            route = nil
            if let step = SettingsPadStep(now) { steps.open(step) }
        }
        #endif
    }
}

package struct SettingsPageBody<Content: View>: View {
    package let title: String
    package var showsTitle = true
    /// The page's widest: `SettingsMetrics.pageWidth` (text rows); #447 (1.20.1) `widePageWidth` for Settings › Sport.
    package var maxWidth: CGFloat = SettingsMetrics.pageWidth
    /// iPad: the room above the Form's first row, so its text sits level with the menu's first row's text (#227).
    /// #456 (1.20.1): 10 for a page that opens with a section heading (Settings › Sport), whose text is centred in a
    /// taller header than a row's.
    package var topMargin: CGFloat = 5
    @ViewBuilder package var content: Content

    package var body: some View {
        #if os(tvOS)
        ScrollView {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                if showsTitle { Text(title).font(SettingsType.pageTitle).accessibilityAddTraits(.isHeader) }
                content
            }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, SettingsMetrics.pagePadding).padding(.bottom, PigSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("settings.page")
        #else
        // #227 (Mark's iPad test, 4 Nov 2026): beside the menu, the page's first card starts on the menu's first row's
        // line. Before Apple 148 the page drew its own title there, so its content began about 60 pt lower than the menu;
        // the selected menu row already names the page, so the title is only VoiceOver's header now. The iPhone's pages
        // keep the navigation bar's title.
        Form { content }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, topMargin, for: .scrollContent) // the menu rows' text and the first row's on one line
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(showsTitle ? title : "")
            .accessibilityIdentifier("settings.page")
        #endif
    }

    package init(
        title: String,
        showsTitle: Bool = true,
        maxWidth: CGFloat = SettingsMetrics.pageWidth,
        topMargin: CGFloat = 5,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.showsTitle = showsTitle
        self.maxWidth = maxWidth
        self.topMargin = topMargin
        self.content = content()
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
            Section {
                SettingsRow("Signed in as", value: model.user?.username ?? "")
                SettingsRow("Server", value: model.serverText, monospaced: true)
                Button { open(.changeServer) } label: {
                    HStack {
                        Text("Use a different server")
                        Spacer()
                        // R9: no icons on the iPad's buttons.
                        if !PadIdiom.isPad {
                            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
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

    private func open(_ reason: SignOutReason) {
        withAnimation(PigMotion.standard) { confirm = reason }
    }

    private func close() {
        withAnimation(PigMotion.standard) { confirm = nil }
    }

    /// R9 (iPad): Sign out in the text colour (red only for live and Recording), words only.
    private var padPlain: Bool {
        #if os(iOS)
        PadIdiom.isPad
        #else
        false
        #endif
    }

    private var signOutRow: some View {
        Button(role: padPlain ? nil : .destructive) { open(.signOut) } label: {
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

    /// Stay signed in (the rose primary) and Sign out (red) on the Apple TV and the iPhone.
    @ViewBuilder
    private func confirmButtons(_ reason: SignOutReason) -> some View {
        Button("Stay signed in") { close() }
            .pigPrimaryButton()
            #if os(tvOS)
            .focused($focus, equals: .stay)
            #else
            .buttonStyle(.borderless)
            #endif
            .accessibilityIdentifier("settings.account.stay")
        Button("Sign out", role: .destructive) { signOut(reason) }
            #if os(tvOS)
            .foregroundStyle(Color.pigDanger)
            #else
            .buttonStyle(.bordered).tint(Color.pigDanger)
            #endif
            .disabled(model.playbackBusy)
            .accessibilityIdentifier("settings.account.confirmSignOut")
    }

    /// The row asking: Stay signed in first (the safe choice takes the focus), then Sign out.
    private func confirmation(_ reason: SignOutReason) -> some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.confirmSpacing) {
            Text("Sign out of PigTV?").font(SettingsType.confirmTitle).foregroundStyle(padPlain ? Color.pigText : Color.pigDanger)
                .accessibilityAddTraits(.isHeader)
            Text(reason == .changeServer
                 ? "To use a different server, sign out first. You will need to pair or sign in again on this device."
                 : "You will need to pair or sign in again on this device.")
                .font(SettingsType.confirmBody).foregroundStyle(Color.pigSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: PigSpacing.s) {
                #if os(iOS)
                if padPlain {
                    // R9: one width, words only; Sign out in the text colour.
                    Button("Stay signed in") { close() }
                        .buttonStyle(SettingsPadButtonStyle(primary: true))
                        .accessibilityIdentifier("settings.account.stay")
                    Button("Sign out") { signOut(reason) }
                        .buttonStyle(SettingsPadButtonStyle())
                        .disabled(model.playbackBusy)
                        .accessibilityIdentifier("settings.account.confirmSignOut")
                } else {
                    confirmButtons(reason)
                }
                #else
                confirmButtons(reason)
                #endif
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(SettingsMetrics.confirmPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
        // S7 (D-85): a surface card; the red title says what it is, no outline.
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
/// Settings → Diagnostics: "Top Shelf: Written 25 Sep 2026 at 5:01 pm, 12
/// items · App Group OK" and what the extension did when tvOS last asked.
/// Read off the main actor each time the page appears.
private struct TopShelfDiagnosticsRows: View {
    @State private var lines: TopShelfDiagnostics.Lines?
    var body: some View {
        Group {
            SettingsRow("Top Shelf", value: lines?.snapshot ?? "Checking…", wraps: true)
            SettingsRow("Top Shelf extension", value: lines?.extensionStatus ?? "Checking…", wraps: true)
        }
        .task {
            lines = await Task.detached(priority: .utility) { TopShelfDiagnostics.lines() }.value
        }
    }
}
#endif

// Read-only settings value. On TV it sits on the same cell surface as the
// guide so the page matches the other tabs; elsewhere it is a Form row.
package struct SettingsRow: View {
    package let title: String
    package let value: String
    package var wraps = false
    package var monospaced = false
    /// The value's most lines (default: 2 when it wraps, else 1).
    package var lines: Int?
    @Environment(\.colorScheme) private var scheme
    package init(_ title: String, value: String, wraps: Bool = false, monospaced: Bool = false, lines: Int? = nil) {
        self.title = title; self.value = value; self.wraps = wraps; self.monospaced = monospaced; self.lines = lines
    }
    package var body: some View {
        #if os(tvOS)
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.l) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            Spacer()
            Text(value).fontWeight(.semibold).fontDesign(monospaced ? .monospaced : nil)
                .lineLimit(lines ?? (wraps ? 2 : 1)).multilineTextAlignment(.trailing)
        }
        .font(.system(size: PigType.body))
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.l)
        .background(Color.guideCell(scheme), in: RoundedRectangle(cornerRadius: PigRadius.card))
        .accessibilityElement(children: .combine)
        #else
        LabeledContent(title) { Text(value).fontDesign(monospaced ? .monospaced : nil).foregroundStyle(Color.pigText) }
            .listRowBackground(Color.pigRaised)
        #endif
    }
}

#if os(iOS)
extension View {
    /// A page pushed inside Settings: on the iPhone the page canvas, like the menu's pages; on the iPad, beside the menu,
    /// clear over the one backdrop behind both columns (#317, Mark: the right-hand side has no background of its own).
    func settingsPushedPage() -> some View { modifier(SettingsPushedPage()) }
}

private struct SettingsPushedPage: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .compact {
            content.scrollContentBackground(.hidden).background(PigPageBackground())
        } else {
            content.scrollContentBackground(.hidden).background(ClearStackBackdrop())
        }
    }
}
#endif

/// Codex sign-off (round 47): the red label reads on the surface at rest; on the focus fill it would not (3.4-3.8:1), so a
/// focused row's label takes the text colour (the ring and fill still say it is focused).
private struct SignOutLabel: View {
    @Environment(\.isFocused) private var focused

    var body: some View {
        #if os(iOS)
        if PadIdiom.isPad {
            // R9: words only, in the text colour (red only for live and Recording).
            Text("Sign out").foregroundStyle(Color.pigText)
        } else {
            label
        }
        #else
        label
        #endif
    }

    private var label: some View {
        Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
            .foregroundStyle(focused ? Color.pigText : Color.pigDanger)
    }
}
