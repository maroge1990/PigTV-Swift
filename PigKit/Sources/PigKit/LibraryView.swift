import SwiftUI
import GuideUI
import PigBase
import PigState
import PlayerUI
import RecordingsCore
import RecordingsUI
import SearchUI
import SettingsUI
import SportCore
import SportUI

struct LibraryView: View {
    let model: AppModel
    /// The tab the app opens on (nil: `LibraryView.openingTab`; the offline fixtures may pick their own).
    var initialTab: String? = nil
    @State private var tab: String?
    /// The viewer (or a link) chose a tab: the opening decision never overrides it.
    @State private var chosen = false

    /// D-39 (Apple 89): the app opens on Sport when the server has it. #216 (D-44, Apple 102): Home ("TV") is retired,
    /// so without sport it opens on the TV Guide.
    nonisolated static func openingTab(sportEnabled: Bool) -> String { sportEnabled ? "sport" : "guide" }
    /// D-44: the tab bar's order by tag, as `body` builds it: Sport (when the server has it), TV Guide, Recordings, Settings.
    /// Build 2 (D5): on the Apple TV, Search is a tab of its own before Settings.
    /// 1.9.0 (iPad, SPEC-1.8.0 A3 and SPEC-1.9.0): the iPad has the Search tab too.
    nonisolated static func tabOrder(sportEnabled: Bool, search: Bool = hasSearchTab) -> [String] {
        (sportEnabled ? ["sport"] : []) + ["guide", "recordings"] + (search ? ["search"] : []) + ["settings"]
    }
    #if os(tvOS)
    nonisolated static var hasSearchTab: Bool { true }
    #else
    nonisolated static var hasSearchTab: Bool { PadIdiom.isPad }
    #endif
    /// The tab a request lands on: itself when the bar has it, else the opening tab (`pigtv://home`'s Sport without
    /// sport, or the retired "home").
    nonisolated static func tab(for requested: String, sportEnabled: Bool) -> String {
        tabOrder(sportEnabled: sportEnabled).contains(requested) ? requested : openingTab(sportEnabled: sportEnabled)
    }

    /// The tab's name, as its bar shows it (Search's "‹ Sport" on the TV).
    nonisolated static func title(of tab: String) -> String {
        switch tab {
        case "sport": "Sport"
        case "guide": "TV Guide"
        case "recordings": "Recordings"
        case "search": "Search"
        default: "Settings"
        }
    }

    /// D-66 (#57): the page headers' magnifier opens Search above every tab, once signed in.
    private var openSearch: (@MainActor () -> Void)? {
        guard model.browse != nil else { return nil }
        // 1.9.0 (iPad): Search is a tab, so the magnifier goes to it.
        if Self.hasSearchTab {
            let app = model
            return { app.requestedTab = "search" }
        }
        #if os(iOS)
        return { showSearch(true) }
        #else
        return nil
        #endif
    }

    /// 1.12.0 (fix 4): a selection of the Recordings tab (again while on it, or coming back from another tab) takes its page
    /// back to the home (no pushed page, filter All).
    @MainActor static func tabSelected(_ tab: String, recordings: RecordingsNavigation?) {
        if tab == "recordings" { recordings?.showHome() }
    }

    #if os(tvOS)
    /// D3/D4: the system tab bar's frame and opacity, for the corner pig.
    @State private var tabBarState = PigTabBarState()
    #endif
    #if os(iOS)
    /// The iPhone's Search page is over the tabs (the iPad's is a tab).
    @State private var searching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func showSearch(_ shown: Bool) {
        withAnimation(PigMotion.animation(moves: false, reduceMotion: reduceMotion)) { searching = shown }
    }

    /// 1.11.1 (items 13-14): the iPad's one pop-up host (PigPopUpHost), over every tab.
    @State private var popUps = PigPopUpHost.forLaunch()
    #endif

    /// The tab shown: the chosen one, else the opening tab (Settings until signed in).
    private var selection: String {
        tab ?? model.browse.map { initialTab ?? Self.openingTab(sportEnabled: $0.sportEnabled) } ?? "settings"
    }

    /// Moves when the session or whether it has sport changes.
    private var openingKey: String {
        model.browse.map { "\(ObjectIdentifier($0))|\($0.sportEnabled)" } ?? ""
    }

    #if DEBUG
    /// Tests (#50): every `LibraryView.body` evaluation.
    static var bodyEvaluationsForTesting = 0
    #endif

    var body: some View {
        #if DEBUG
        let _ = Self.bodyEvaluationsForTesting += 1
        #endif
        // Accent tint on the TabView so the selected tab reads pink — the
        // white selection was hard to distinguish from unselected tabs.
        // Until the opening tab is written (below), the selection is what it will be, so a selection the tab bar writes
        // back at launch is the opening tab, not the first in the bar.
        TabView(selection: Binding(get: { selection },
                                   set: { new in
                                       if new != selection { chosen = true }
                                       PigTVSignpost.tabSelected(new)
                                       Self.tabSelected(new, recordings: model.browse?.recordingsNavigation)
                                       tab = new
                                   })) {
            if let browse = model.browse {
                // C-I (build 30): only when the server has sport events. D-39 (Apple 89): first, as the app opens on it.
                // Five tabs fit the iPhone's bar, so it is a tab there too.
                if browse.sportEnabled {
                    SportsLandingView(app: model, browse: browse)
                        .id(ObjectIdentifier(browse))
                        .pigPopUpCoveredPage()
                        .tabItem { Label("Sport", systemImage: "sportscourt") }
                        .tag("sport")
                    .onAppear { PigTVSignpost.tabContentAppeared("sport") }
                }
                // #216 (D-44): no Home ("TV") tab; Favourites on now is the TV Guide's Favourites filter.
                GuideView(app: model, model: browse)
                    .pigPopUpCoveredPage()
                    .tabItem { Label("TV Guide", systemImage: "calendar") }
                    .tag("guide")
                .onAppear { PigTVSignpost.tabContentAppeared("guide") }
                RecordingsView(model: browse, presenter: model.presenter, openGuide: { model.requestedTab = "guide" })
                    .pigPopUpCoveredPage()
                    .tabItem { Label("Recordings", systemImage: "record.circle") }
                    .tag("recordings")
                .onAppear { PigTVSignpost.tabContentAppeared("recordings") }
                #if os(tvOS)
                // Build 2 (D5, D8): Search is its own tab (system keyboard, filter pills, one ranked list).
                SearchTabPage(app: model, browse: browse)
                    .id(ObjectIdentifier(browse))
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag("search")
                .onAppear { PigTVSignpost.tabContentAppeared("search") }
                #else
                // 1.9.0 (iPad, A3): Search is a tab, before Settings, as on the TV (the Guide has no Search button).
                // 1.11.0 R8: the TV's design (the field, counted pills, one ranked list, one action a row).
                if Self.hasSearchTab {
                    SearchTabPad(app: model, browse: browse)
                        .id(ObjectIdentifier(browse))
                        .pigPopUpCoveredPage()
                        .tabItem { Label("Search", systemImage: "magnifyingglass") }
                        .tag("search")
                    .onAppear { PigTVSignpost.tabContentAppeared("search") }
                }
                #endif
            }
            LibrarySettings(model: model, isTab: true)
                .pigPopUpCoveredPage()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag("settings")
                .onAppear { PigTVSignpost.tabContentAppeared("settings") }
        }
        .environment(\.pigOpenSearch, openSearch)
        .tint(Color("AccentColor"))
        #if os(tvOS)
        // Build 2 (D3, D4): the one corner pig, outside the pages, centred on the tab bar and shown with it; the splash lands
        // on it (the opening tab's title is its landing key). A tab switch (D11, TabPush) never moves it.
        .overlay { PigCornerMark(title: Self.title(of: selection), state: tabBarState) }
        .pigTabBarProbe(tabBarState)
        #endif
        #if os(iOS)
        // Under the pop-ups and the players, so closing what a result opened comes back to the results.
        .overlay {
            if searching, let browse = model.browse {
                SearchPhonePage(app: model, browse: browse) { showSearch(false) }
                    .id(ObjectIdentifier(browse))
                    .transition(.opacity)
            }
        }
        #endif
        // #49 groundwork: the app-level presentation layer's page, above every tab.
        .appPresentations(model.presenter, app: model, browse: model.browse)
        #if os(iOS)
        // 1.11.1 (items 13-14): every pop-up on the iPad and the iPhone, in one overlay over the blurred tabs.
        .pigPopUpHost(popUps)
        #endif
        #if DEBUG
        .overlay(alignment: .bottomTrailing) {
            if TabSwitchProbe.enabled { TabSwitchProbeLabel() }
            if GuidePerfProbe.testHooks { GuidePerfProbeLabel().frame(width: 8, height: 8) } // #362
            #if os(tvOS)
            if TabPushProbe.enabled { TabPushProbeLabel() } // D11
            #endif
        }
        // Deciding the opening tab (nil → a tab) is not a switch.
        .onChange(of: tab) { old, _ in if old != nil && TabSwitchProbe.enabled { TabSwitchProbe.shared.tabChanged() } }
        #endif
        #if os(iOS)
        // TestFlight 504 (Mark): an iPhone is portrait except on the TV Guide (and in the player, `OrientationLock`).
        .onChange(of: selection, initial: true) { _, shown in OrientationLock.guide(showing: shown == "guide") }
        .onDisappear { OrientationLock.guide(showing: false) }
        #endif
        // D-39: the opening tab is written when the session's browse model and its sport availability are known, and again
        // only if that availability changes before the viewer has chosen a tab: a chosen tab is never overridden.
        .onChange(of: openingKey, initial: true) {
            #if os(iOS)
            searching = false
            #endif
            guard !chosen, let browse = model.browse else { return }
            tab = initialTab ?? Self.openingTab(sportEnabled: browse.sportEnabled)
        }
        .task {
            guard ProcessInfo.processInfo.environment["PIGTV_TRIAL671"] == "bar" else { return }
            try? await Task.sleep(for: .seconds(14))
            model.requestedTab = "recordings"
        }
        .onChange(of: model.requestedTab, initial: true) { _, requested in
            guard let requested else { return }
            model.requestedTab = nil
            // Before sign-in there is only Settings; the opening tab follows sign-in anyway.
            guard let browse = model.browse else { return }
            #if os(iOS)
            searching = false
            #endif
            chosen = true
            tab = Self.tab(for: requested, sportEnabled: browse.sportEnabled)
            Self.tabSelected(tab ?? "", recordings: browse.recordingsNavigation)
        }
    }
}
