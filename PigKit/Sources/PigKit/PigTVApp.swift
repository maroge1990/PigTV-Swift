//
//  PigTVApp.swift
//  PigTV
//
//  Created by Mark Rogers on 13/9/2026.
//

import SwiftUI
import GuideUI
import PigBase
import PigShared
import PigState
import PlayerUI
import RecordingsCore
import RecordingsUI
import SearchUI
import SettingsUI
import SportCore
import SportUI
#if os(tvOS)
import AVKit
#endif

// Restructure (phase 2): the app target's entry point (PigTV/PigTVMain.swift) runs this; it is PigKit's only public type.
public struct PigTVApp: App {
    #if os(tvOS)
    // AVKit must be loaded on tvOS even though no AVKit player is used any more:
    // `UIWindow.avDisplayManager` (HDR / frame-rate switching in PlayerLayerView)
    // and `AVPlayerItem.externalMetadata` are AVKit categories. After build 21
    // removed the last AVKit player, nothing referenced AVKit, so it was never
    // loaded and the first channel start crashed with "unrecognized selector"
    // (test block 1.9). The app target links AVKit explicitly for tvOS
    // (OTHER_LDFLAGS[sdk=appletv*] = -framework AVKit); a class reference alone
    // was stripped. A test asserts the categories exist.
    public init() {
        _ = AVPlayerViewController.self
        TabBarStyle.apply()
        AppPopUpPages.install()
    }
    #endif

    #if os(iOS)
    // 1.8.0 (iPad parity): the layout rules read the device's idiom from here (`PadIdiom`).
    public init() {
        PadIdiom.detect()
    }

    // Orientation lock for full-screen playback on iPhone (PlaybackWindow.swift).
    @UIApplicationDelegateAdaptor(PigTVAppDelegate.self) private var appDelegate
    #endif

    // Appearance is owned by ContentView (a View), where an @AppStorage change
    // re-renders immediately; the Settings test screen sets its own.
    public var body: some Scene {
        WindowGroup {
            // Build 32: the window itself is the page colour (PageBackdrop.swift).
            root.background(WindowBackdrop().accessibilityHidden(true))
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "settings" {
            SettingsTestScreen()
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "settings-sport" {
            SportSettingsTestScreen()
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "guide" {
            GuideTestScreen()
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "home" {
            HomeTestScreen()
        } else if ["tab-guide", "tab-recordings", "tab-search", "tab-settings"].contains(ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? "") {
            // The library fixture inside the tab bar, opened on that tab (design checks).
            HomeTestScreen(initialTab: String((ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? "").dropFirst(4)))
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "splash" {
            BrandSplashView()
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "topshelf-cards" {
            TopShelfCardsTestScreen()
        } else if (ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? "").hasPrefix("player") {
            PlayerTestScreen()
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] == "front" {
            SportFrontTestScreen()
        } else if let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"],
                  DesignTestScreen.screens.contains(screen) {
            DesignTestScreen(screen: screen)
        } else if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LAUNCH"] == "clear" {
            Color.clear.onAppear { LaunchFixture.clear() }
        } else if ProcessInfo.processInfo.environment["PIGTV_SYNTHETIC_TESTS"] == "1" {
            Color.clear
        } else {
            ContentView()
        }
        #else
        ContentView()
        #endif
    }
}

#if DEBUG
// Isolated UI fixture: no restoration, authentication or server requests.
private struct SettingsTestScreen: View {
    @State private var model = AppModel()
    var body: some View {
        LibraryView(model: model)
            #if os(tvOS)
            .buttonStyle(PigSecondaryButtonStyle())
            #endif
            .preferredColorScheme(fixtureScheme)
    }
}

// C-U (#200): Settings › Sport offline, PIGTV_UI_TEST_SCREEN=settings-sport: Settings in the tab bar, signed in, with two
// followed sports, a league suggestion and a "Record every game" (SportFollowFixtures).
private struct SportSettingsTestScreen: View {
    @State private var model = AppModel()
    var body: some View {
        LibraryView(model: model, initialTab: "settings")
            #if os(tvOS)
            .buttonStyle(PigSecondaryButtonStyle())
            #endif
            .task {
                model.injectHomeFixture(sportFollows: true)
                SportFollowFixtures.apply(to: model.browse?.sportFollows)
                PageStateFixtures.apply(model)
            }
            // 1.16.0 (Q4): the Undo toast Settings › Sport offers, as the app root draws it.
            .overlay(alignment: .bottom) { UndoToast(presenter: model.presenter) }
            .preferredColorScheme(fixtureScheme)
    }
}

// Offline guide with synthetic data, for iterating the grid layout/scroll.
private struct GuideTestScreen: View {
    @State private var model = AppModel()
    var body: some View {
        LibraryView(model: model, initialTab: "guide")
            .task {
                model.injectGuideFixture()
                PageStateFixtures.apply(model)
            }
            // PIGTV_UI_TEST_APPEARANCE=light|dark: the tvOS simulator cannot
            // switch its own appearance (simctl ui appearance is unsupported).
            .preferredColorScheme(fixtureScheme)
    }
}

/// maroge1990/PigTV#412 (UI tests, DEBUG only): with PIGTV_UI_TEST_GAME_LINK=<game id> on the `front` screen, each Darwin
/// notification `name` the test runner posts delivers `pigtv://game?id=<game id>` through `AppModel.open`, as the Top
/// Shelf carousel's game button does, at the moment the test has put the page where it wants it (another tab, a list
/// open). Without the variable nothing is observed.
@MainActor
enum UITestGameLink {
    nonisolated static let name = "au.markrogers.PigTV.uiTest.gameLink"
    private static weak var model: AppModel?
    private static var observing = false

    static func attach(_ model: AppModel) {
        guard let id = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GAME_LINK"], !id.isEmpty else { return }
        self.model = model
        guard !observing else { return }
        observing = true
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { UITestGameLink.deliver() } }
        }, name as CFString, nil, .deliverImmediately)
    }

    private static func deliver() {
        guard let id = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GAME_LINK"], !id.isEmpty else { return }
        model?.open(PigTVLink.gameURL(id: id))
    }
}

/// #489 (UI tests, DEBUG only): with PIGTV_UI_TEST_FRONT_NEXT_JSON (base64, a second `/front` answer) on the `front` screen,
/// the Darwin notification `name` replaces the answer on screen with it, as a refresh does: a game goes live or ends while
/// the page is in use. Without the variable nothing is observed.
@MainActor
enum UITestFrontNext {
    nonisolated static let name = "au.markrogers.PigTV.uiTest.frontNext"
    private static weak var model: SportFrontModel?
    private static var observing = false

    static func attach(_ model: SportFrontModel) {
        guard ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRONT_NEXT_JSON"] != nil else { return }
        self.model = model
        guard !observing else { return }
        observing = true
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { UITestFrontNext.deliver() } }
        }, name as CFString, nil, .deliverImmediately)
    }

    private static func deliver() {
        guard let base64 = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRONT_NEXT_JSON"],
              let data = Data(base64Encoded: base64),
              let front = try? JSONDecoder().decode(SportFront.self, from: data) else { return }
        model?.setFixture(front)
    }
}

/// #453 (1.20.1, UI tests, DEBUG only): the Sport fixture's appearance (PIGTV_UI_TEST_APPEARANCE), which the test runner
/// switches (Dark to Light, and back) with each Darwin notification `name` it posts while PIGTV_UI_TEST_APPEARANCE_SWITCH=1,
/// as Settings › Appearance switches the app's (`simctl ui appearance` is unsupported here), so a test can switch it with
/// a pop-up up. Without the variable nothing is observed.
@MainActor @Observable
final class UITestAppearance {
    nonisolated static let name = "au.markrogers.PigTV.uiTest.appearance"
    static let shared = UITestAppearance()
    private(set) var scheme: ColorScheme? = fixtureScheme
    @ObservationIgnored private var observing = false

    func attach() {
        guard ProcessInfo.processInfo.environment["PIGTV_UI_TEST_APPEARANCE_SWITCH"] == "1", !observing else { return }
        observing = true
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { UITestAppearance.shared.toggle() } }
        }, Self.name as CFString, nil, .deliverImmediately)
    }

    private func toggle() { scheme = scheme == .light ? .dark : .light }
}

// C-R (#21, D-39, Apple 89): the app on the Home fixture with the server's Sport front page, opening where the app opens
// (Sport), on the server's own answer given base64 in PIGTV_UI_TEST_FRONT_JSON (PigTVTests/Fixtures/sport-front-0381.json).
// C-S (Apple 90): with PIGTV_UI_TEST_CRICKET_JSON (the Cricket page's answer, base64) the server also has the Cricket
// page, and a Watch reaches the real player, whose resolve goes to a non-routable TEST-NET address (the tuning card).
// D-43 (Apple 99): with PIGTV_UI_TEST_PAGES_JSON (PigTVTests/Fixtures/sport-pages-d43.json, base64: `front`, `leagues`,
// `events`, `cricket`) every sport page has its server page: the C-T leagues, the C-V events and two cricket leagues, the
// catalogue's labels and the followed names; PIGTV_UI_TEST_SPOILERS=1 turns spoiler-free on.
private struct SportFrontTestScreen: View {
    static let cricket = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_CRICKET_JSON"].flatMap { Data(base64Encoded: $0) }
    static let pages = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_PAGES_JSON"].flatMap { Data(base64Encoded: $0) }
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    @State private var model = AppModel()

    /// One part of the pages fixture, decoded.
    private static func part<T: Decodable>(_ value: Any?) -> T? {
        guard let value, let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    var body: some View {
        LibraryView(model: model)
            #if os(tvOS)
            .buttonStyle(PigSecondaryButtonStyle())
            #endif
            // #453 (1.20.1): PIGTV_UI_TEST_APPEARANCE_SWITCH=1 lets the test switch it with a pop-up up (`UITestAppearance`).
            .preferredColorScheme(UITestAppearance.shared.scheme)
            .task {
                UITestAppearance.shared.attach()
                UITestGameLink.attach(model) // #412: PIGTV_UI_TEST_GAME_LINK
                if let pages = Self.pages { injectPages(pages); return }
                model.injectHomeFixture(sportFront: true, cricket: Self.cricket != nil)
                guard let browse = model.browse,
                      let base64 = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRONT_JSON"],
                      let data = Data(base64Encoded: base64),
                      let front = try? JSONDecoder().decode(SportFront.self, from: data) else { return }
                browse.sportFront.setFixture(front)
                UITestFrontNext.attach(browse.sportFront) // #489: PIGTV_UI_TEST_FRONT_NEXT_JSON
                // C-Z: PIGTV_UI_TEST_BANNERS_JSON gives the front page the server's banners (else they are built from C-R).
                if let banners = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_BANNERS_JSON"].flatMap({ Data(base64Encoded: $0) })
                    .flatMap({ try? JSONDecoder().decode(SportBanners.self, from: $0) }) {
                    browse.sportFront.setFixtureBanners(banners)
                }
                // D-43: PIGTV_UI_TEST_FRONT_F1=1 gives the Motorsport page the F1 fixture's weekend to embed.
                browse.f1Page.setFixture(ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRONT_F1"] == "1"
                                         ? F1PageFixtures.page(live: false, guide: browse.guide) : F1Page(available: false))
                browse.nflPage.setFixture(NFLPage(available: false))
                if let cricket = Self.cricket, let page = try? JSONDecoder().decode(CricketPage.self, from: cricket) {
                    browse.cricketPage.setFixture(page)
                    browse.f1Page.setFixture(F1Page(available: false), preferences: SportPagePreferences(
                        sports: ["Cricket"], teams: ["Cricket": ["Australia"]]))
                    if let address = try? ServerAddress("http://192.0.2.1:3000") {
                        model.configureClientForTesting(APIClient(address: address, token: "fixture", info: model.serverInfo))
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(get: { Self.cricket != nil && model.playerPresented },
                                                  set: { model.playerPresented = $0 })) {
                PlayerHost(app: model).tint(Color("AccentColor"))
                    .environment(\.pigCoveredByPlayer, false)
            }
    }

    private func injectPages(_ pages: [String: Any]) {
        let leagues = pages["leagues"] as? [String: Any] ?? [:]
        let events = pages["events"] as? [String: Any] ?? [:]
        // #280: PIGTV_UI_TEST_SPORT_FOLLOWS=1: the server has per-account follows (C-U), so the empty page offers Settings › Sport.
        model.injectHomeFixture(sportFront: true, cricket: pages["cricket"] != nil,
                                sportFollows: ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SPORT_FOLLOWS"] == "1",
                                pageLeagues: Array(leagues.keys).sorted(), events: !events.isEmpty)
        guard let browse = model.browse, let front: SportFront = Self.part(pages["front"]) else { return }
        browse.sportFront.setFixture(front)
        browse.sportFront.setLabels(["F1": "Formula 1", "NASCAR": "NASCAR Cup", "Cricket": "International (men)",
                                     "Sheffield Shield": "Sheffield Shield", "BBL": "BBL", "EPL": "Premier League"])
        for (league, value) in leagues { if let page: LeaguePage = Self.part(value) { browse.leaguePages.setFixture(page, league: league) } }
        for (league, value) in events { if let page: SportEventsPage = Self.part(value) { browse.eventPages.setFixture(page, league: league) } }
        if let cricket: CricketPage = Self.part(pages["cricket"]) { browse.cricketPage.setFixture(cricket) }
        // #243 (Apple 168): the NFL's page (C-Q) from PIGTV_UI_TEST_NFL_JSON (base64), its followed team from
        // PIGTV_UI_TEST_NFL_FOLLOW; the retired NFLPageView's tests run on the D-43 page.
        let environment = ProcessInfo.processInfo.environment
        if let base64 = environment["PIGTV_UI_TEST_NFL_JSON"], let data = Data(base64Encoded: base64),
           let nfl = try? JSONDecoder().decode(NFLPage.self, from: data) {
            browse.nflPage.setFixture(nfl)
        } else {
            browse.nflPage.setFixture(NFLPage(available: false))
        }
        var teams: [String: [String]] = [:]
        for follow in front.follows { teams[follow.league, default: []].append(follow.name) }
        // PIGTV_UI_TEST_FRONT_F1=1: the F1 fixture's weekend; =live: the same weekend with its race on now.
        let f1Mode = environment["PIGTV_UI_TEST_FRONT_F1"]
        let f1 = f1Mode == "1" || f1Mode == "live"
            ? F1PageFixtures.page(live: f1Mode == "live", guide: browse.guide) : F1Page(available: false)
        browse.f1Page.setFixture(f1, preferences: SportPagePreferences(
            spoilerFree: environment["PIGTV_UI_TEST_SPOILERS"] == "1",
            nflFollowing: environment["PIGTV_UI_TEST_NFL_FOLLOW"],
            sports: front.sports.map(\.league), teams: teams))
        Self.applyStates(browse, front: front, leagues: Array(leagues.keys) + Array(events.keys))
    }

    /// #280: the pages' states for the simulator and UI tests. PIGTV_UI_TEST_SPORT_STATE=loading|empty|failed|stale puts
    /// the front page's answer, and so the front page and every sport page, in that state; PIGTV_UI_TEST_LEAGUE_STATE=
    /// loading|empty|failed|unavailable|stale puts every league's own page (Formula 1, the NFL, cricket, the C-T leagues
    /// and the C-V events) in it, the front page's answer as given.
    static func applyStates(_ browse: BrowseModel, front: SportFront, leagues: [String]) {
        let environment = ProcessInfo.processInfo.environment
        if let state = environment["PIGTV_UI_TEST_SPORT_STATE"] {
            browse.sportFront.setFixtureState(state, front: front)
        }
        guard let state = environment["PIGTV_UI_TEST_LEAGUE_STATE"] else { return }
        browse.f1Page.setFixtureState(state)
        browse.nflPage.setFixtureState(state)
        browse.cricketPage.setFixtureState(state)
        let named = leagues + [environment["PIGTV_UI_TEST_OPEN_LEAGUE"]].compactMap { $0 }
        for league in Set(named) {
            browse.leaguePages.setFixtureState(state, league: league)
            browse.eventPages.setFixtureState(state, league: league)
        }
    }
}

extension AppModel {
    /// #342, T3 only: PIGTV_UI_TEST_LAUNCH=home. The launch has a saved sign-in (LaunchFixture), so the splash plays, and
    /// the restore lands on the Home fixture (HomeTestScreen's) after PIGTV_UI_TEST_LAUNCH_DELAY seconds, to watch the
    /// whole hand-off. false: not asked for (the real restore runs).
    func restoreLaunchFixture() async -> Bool {
        let environment = ProcessInfo.processInfo.environment
        guard environment["PIGTV_UI_TEST_LAUNCH"] == "home" else { return false }
        try? await Task.sleep(for: .seconds(Double(environment["PIGTV_UI_TEST_LAUNCH_DELAY"] ?? "") ?? 0.5))
        injectHomeFixture()
        if let front = HomeTestScreen.front, let sport = browse?.sportFront {
            // #342: PIGTV_UI_TEST_FRONT_DELAY: the Sport answer comes that many seconds after start-up (loading till then).
            if let delay = Double(environment["PIGTV_UI_TEST_FRONT_DELAY"] ?? ""), delay > 0 {
                sport.setFixtureState("loading", front: nil)
                Task { try? await Task.sleep(for: .seconds(delay)); sport.setFixture(front) }
            } else {
                sport.setFixture(front)
            }
        }
        PageStateFixtures.apply(self)
        return true
    }
}

// The offline library (build 28): PIGTV_UI_TEST_SCREEN=home (favourites, sport, recordings, logos), on the app's
// opening tab (Sport; #216 retired Home, the name stays). The Sport tab is the front page on the server's own answer: PIGTV_UI_TEST_FRONT_JSON (base64) when given, else the source tree's
// PigTVTests/Fixtures/sport-front-0381.json (the simulator reads the Mac's files; elsewhere the page shows its error state).
private struct HomeTestScreen: View {
    var initialTab: String? = nil
    static let presentsPlayer = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_DASHBOARD_PLAY"] == "1"
    static let front: SportFront? = {
        // #351: the fixture is in the Debug app's bundle (a membership exception of PigTVTests/Fixtures; the Release
        // configuration excludes it), so a test runner without the source tree has it; the source tree is the fallback.
        let data = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRONT_JSON"].flatMap { Data(base64Encoded: $0) }
            ?? Bundle.main.url(forResource: "sport-front-0381", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            ?? (try? Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("PigTVTests/Fixtures/sport-front-0381.json")))
        return data.flatMap { try? JSONDecoder().decode(SportFront.self, from: $0) }
    }()
    @State private var model = AppModel()
    var body: some View {
        LibraryView(model: model, initialTab: initialTab)
            #if os(tvOS)
            .buttonStyle(PigSecondaryButtonStyle())
            #endif
            // The Undo toast, as ContentView shows it over the tabs (Apple 122).
            .overlay(alignment: .bottom) { UndoToast(presenter: model.presenter) }
            .watchReminderAlert(model)
            .task {
                // The fixture's server search (PIGTV_UI_TEST_LIBRARY_SEARCH=1) with the account's follows, as the
                // record screens have them: AFL and Collingwood followed (Following), so Carlton offers Follow.
                let librarySearch = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LIBRARY_SEARCH"] == "1"
                model.injectHomeFixture(sportFollows: librarySearch)
                if librarySearch, let browse = model.browse { GuideFixtures.applySearchFollows(to: browse) }
                if let front = Self.front { model.browse?.sportFront.setFixture(front) }
                if initialTab == "recordings", let browse = model.browse { GuideFixtures.addSchedules(to: browse) }
                PageStateFixtures.apply(model)
                // PIGTV_UI_TEST_DASHBOARD_PLAY=1: a play reaches the real player, whose resolve goes to a
                // non-routable TEST-NET address, so it stays on the tuning card (as player-tuning does).
                if Self.presentsPlayer, let address = try? ServerAddress("http://192.0.2.1:3000") {
                    model.configureClientForTesting(APIClient(address: address, token: "fixture", info: model.serverInfo))
                }
                WatchReminderFixture.start(model)
                // #179: PIGTV_UI_TEST_OPEN_URL="<seconds>|<pigtv:// link>" delivers that link as a Top Shelf card does
                // (ContentView's onOpenURL -> AppModel.open), after the test has opened a page (OutsidePlayUITests).
                if let spec = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_URL"],
                   let bar = spec.firstIndex(of: "|"), let seconds = Double(spec[..<bar]),
                   let url = URL(string: String(spec[spec.index(after: bar)...])) {
                    try? await Task.sleep(for: .seconds(seconds))
                    model.open(url)
                }
            }
            .fullScreenCover(isPresented: Binding(get: { Self.presentsPlayer && model.playerPresented },
                                                  set: { model.playerPresented = $0 })) {
                PlayerHost(app: model).tint(Color("AccentColor"))
                    .environment(\.pigCoveredByPlayer, false)
            }
            .preferredColorScheme(fixtureScheme)
    }
}

// The player over the Home fixture's data (build 29): PIGTV_UI_TEST_SCREEN=
// player (with PIGTV_UI_TEST_MEDIA=<path to a local movie>) | player-channels
// (the channel panel open) | player-tuning (no media: the tuning card) | player-games (#334: a play from Sport, the
// live games list on PlayerGamesFixture's answer; the touch player opens it). PIGTV_UI_TEST_MEASURED=1 with any of them:
// the channels carry measured qualities (D-67).
private struct PlayerTestScreen: View {
    @State private var model = AppModel()
    var body: some View {
        ZStack {
            PigPageBackground()
            if model.playerPresented { PlayerHost(app: model) }
        }
        .tint(Color("AccentColor"))
        .watchReminderAlert(model)
        .preferredColorScheme(fixtureScheme)
        .task {
            let media = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_MEDIA"].map { URL(fileURLWithPath: $0) }
            let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"]
            // D-67: PIGTV_UI_TEST_MEASURED=1: the channels carry the server's measured quality (the badge in the info
            // overlay, the touch panel and each channel row).
            model.injectPlayerFixture(media: screen == "player-tuning" ? nil : media, sportFront: screen == "player-games",
                                      measured: ProcessInfo.processInfo.environment["PIGTV_UI_TEST_MEASURED"] == "1",
                                      lastChannel: ProcessInfo.processInfo.environment["PIGTV_UI_TEST_NO_LAST"] != "1")
            if screen == "player-games" {
                // #348: PIGTV_UI_TEST_GAME_CHANNELS=1: the game playing is on three channels (the list's first rows).
                if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GAME_CHANNELS"] == "1", let playing = model.playback,
                   let browse = model.browse, browse.guide.count > 6 {
                    model.zapList = [playing.channel, browse.asChannel(browse.guide[5]), browse.asChannel(browse.guide[6])]
                }
                model.injectPlayerGamesFixture(PlayerGamesFixture.front(), playing: PlayerGamesFixture.playing)
            }
            // 1.12.0 (T17): PIGTV_UI_TEST_TUNING_SPORT=1 with player-tuning: the play came from Sport (PlayerGamesFixture's
            // game), so the tuning card shows the game.
            if screen == "player-tuning", ProcessInfo.processInfo.environment["PIGTV_UI_TEST_TUNING_SPORT"] == "1" {
                model.injectPlayerGamesFixture(PlayerGamesFixture.front(), playing: PlayerGamesFixture.playing)
            }
            // #348: PIGTV_UI_TEST_FALLBACK=1: the resolve answered with a `fallback` (the channel was the placeholder).
            if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FALLBACK"] == "1", let playback = model.playback,
               let browse = model.browse, browse.guide.count > 5 {
                let to = browse.guide[5]
                try? await Task.sleep(for: .seconds(1))
                playback.adopt(ResolveFallback(reason: "placeholder",
                                               from: .init(sourceId: playback.channel.sourceId, id: playback.channel.rawID,
                                                           name: playback.channel.name),
                                               to: .init(sourceId: to.sourceId, id: to.rawID, stableId: to.stableId, name: to.name)))
            }
            // #58 (option B): PIGTV_UI_TEST_START_OVER=1: the programme on now is being recorded (Start over shows);
            // PIGTV_UI_TEST_NO_LAST=1: no last channel is remembered (the fewest buttons).
            if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_START_OVER"] == "1", let browse = model.browse,
               let playing = model.playback {
                PlayerButtonsFixture.recordNow(playing.channel, in: browse)
            }
            WatchReminderFixture.start(model)
            model.playback?.applyReviewState(screen ?? "")
            // #348: PIGTV_UI_TEST_PLAYED=1: the picture has shown (the list opens on the TV only then).
            if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_PLAYED"] == "1" { model.playback?.applyReviewState("player-played") }
        }
    }
}

// One secondary screen on the Home fixture's data, for design checks
// (build 28 consistency pass): PIGTV_UI_TEST_SCREEN=programme | programme-later
// | record | schedule | channel | recording | search | unreachable |
// onboarding | sport-channels (the channel picker), with
// PIGTV_UI_TEST_APPEARANCE=light|dark.
private struct DesignTestScreen: View {
    static let screens: Set<String> = ["programme", "programme-later", "record", "record-change", "record-sport", "schedule", "channel", "recording",
                                       "search", "unreachable", "onboarding", "sport-channels", "recording-player", "recording-player-golive", "recordings", "recording-game", "pairing", "recording-loading", "recording-preparing", "recording-error", "recording-resume", "signin-server",
                                       "sport-picker-qualities", "sport-picker-qualities-later", "record-qualities"]
    let screen: String
    @State private var app = AppModel()
    @State private var ready = false

    var body: some View {
        Group {
            if ready, let browse = app.browse { content(browse) } else { Color.clear }
        }
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        #endif
        .tint(Color("AccentColor"))
        .preferredColorScheme(fixtureScheme)
        // The app's presentation layer, as LibraryView hosts it (Record opens through it), and the Undo toast as
        // ContentView shows it.
        .appPresentations(app.presenter, app: app, browse: app.browse)
        .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) }
        .task {
            // The record pages with the server's per-account follows (C-U).
            let librarySearch = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LIBRARY_SEARCH"] == "1"
            app.injectHomeFixture(sportFollows: ["record", "record-change", "record-sport"].contains(screen) || librarySearch)
            // #57: Search's team rows: AFL followed, Collingwood with it (Following), so Carlton offers Follow.
            if librarySearch, let browse = app.browse { GuideFixtures.applySearchFollows(to: browse) }
            app.serverText = "http://pigtv.local:3000"
            if screen == "pairing" { app.injectPairingReview() }
            // D-44 batch 6: Sign in's step 1 (the server), as after "Use a different server".
            if screen == "signin-server" { app.signInAtServer = true }
            if let browse = app.browse { GuideFixtures.addSchedules(to: browse) }
            PageStateFixtures.apply(app)
            ready = true
            // #280: PIGTV_UI_TEST_ACTION_ERROR=1: a page's action did not work (after it has appeared, which clears it).
            if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_ACTION_ERROR"] == "1", let browse = app.browse {
                try? await Task.sleep(for: .seconds(1))
                browse.actionError = PageWords.ruleAddFailed
            }
            // Codex 5a round 1: PIGTV_UI_TEST_RECORD_FLIP=recording | gone changes the scheduled programme's row 6 s after
            // the record page opens (it starts recording, or it is gone), as a refreshed list would. The clock starts
            // once the page is presented, not when this screen appears: on a slow cold launch a fixed timer from here
            // flipped the row before RecordPageUITests had seen it unchanged (flaky
            // testChangeRecordingFollowsItsScheduleWhenItStartsRecording). The tests wait 10 s for the flip.
            if let flip = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORD_FLIP"], let browse = app.browse {
                for _ in 0..<120 {
                    if case .record = app.presenter.presented { break }
                    try? await Task.sleep(for: .milliseconds(250))
                }
                try? await Task.sleep(for: .seconds(6))
                if flip == "gone" {
                    browse.schedules.removeAll { $0.id == 90 }
                } else if let index = browse.schedules.firstIndex(where: { $0.id == 90 }),
                          let data = try? JSONEncoder().encode(GuideFixtures.ScheduleRow(browse.schedules[index], status: flip)),
                          let row = try? JSONDecoder().decode(ScheduledRecording.self, from: data) {
                    browse.schedules[index] = row
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ browse: BrowseModel) -> some View {
        if screen == "search" {
            // Before the others: with PIGTV_UI_TEST_GUIDE_STATE the guide may have no channels (#280).
            searchPage(browse)
        } else {
            screenContent(browse)
        }
    }

    @ViewBuilder
    private func searchPage(_ browse: BrowseModel) -> some View {
        #if os(iOS)
        if PadIdiom.isPad {
            GuideSearchPage(model: browse, openChannel: { _ in }, openProgramme: { _, _ in })
        } else {
            SearchPhonePage(app: app, browse: browse) {}
        }
        #else
        GuideSearchPage(model: browse, openChannel: { _ in }, openProgramme: { _, _ in })
        #endif
    }

    /// Choose a channel for `event`: the page. 1.12.0 (item 12, Q7 B): the Apple TV's pop-up card is gone from the watch
    /// path (Select plays the best feed); the iPad draws `SportChannelCard` in its own card host.
    @ViewBuilder
    private func sportChannels(_ event: SportEvent, _ browse: BrowseModel) -> some View {
        SportChannelPicker(event: event, app: app, browse: browse, clock: Date(), play: { $0() })
    }

    @ViewBuilder
    private func screenContent(_ browse: BrowseModel) -> some View {
        let channel = browse.guide[2]
        let now = Date()
        // Codex validation of 479 (finding A): PIGTV_UI_TEST_LATER=none opens the channel's last listed programme, so
        // Later on has no rows (its heading and Full schedule only).
        let onNow = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LATER"] == "none"
            ? channel.programmes.max { $0.startTime < $1.startTime } ?? channel.programmes[0]
            : channel.programmes.first { $0.isLive(at: now) } ?? channel.programmes[0]
        // Codex review of 478 (finding A): PIGTV_UI_TEST_SHORT_DESCRIPTION=1 drops the description, so the hero is
        // shorter than Later on (the remote must still reach Full schedule).
        let live = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SHORT_DESCRIPTION"] == "1"
            ? GuideProgramme(title: onNow.title, description: nil, startTime: onNow.startTime, endTime: onNow.endTime,
                             liveBroadcast: onNow.liveBroadcast, isNew: onNow.isNew, subtitle: onNow.subtitle,
                             episode: onNow.episode, image: onNow.image)
            : onNow
        let later = GuideFixtures.scheduledProgramme(in: browse.guide)
        switch screen {
        #if os(tvOS)
        case "programme":
            // 1.12.0 (item 8, Q1 B): the programme card, opened as the Guide opens it (the presentation layer's pop-up).
            Color.clear.task { app.presenter.present(.programmeCard(channel, live, origin: "fixture")) }
        case "programme-later":
            Color.clear.task { app.presenter.present(.programmeCard(later.channel, later.programme, origin: "fixture")) }
        case "record":
            ProgrammeDetails(model: browse, presenter: app.presenter, channel: channel, programme: live, watch: {}, openSchedule: {},
                             openProgramme: { _ in })
        case "record-change":
            ProgrammeDetails(model: browse, presenter: app.presenter, channel: later.channel, programme: later.programme, watch: {},
                             openSchedule: {}, openProgramme: { _ in })
        #else
        case "programme", "record":
            ProgrammeDetails(model: browse, presenter: app.presenter, channel: channel, programme: live, watch: {}, openSchedule: {},
                             openProgramme: { _ in })
        case "programme-later", "record-change":
            ProgrammeDetails(model: browse, presenter: app.presenter, channel: later.channel, programme: later.programme, watch: {},
                             openSchedule: {}, openProgramme: { _ in })
        #endif
        case "schedule":
            ChannelPageView(model: browse, presenter: app.presenter, channel: channel, watch: {}, openProgramme: { _ in })
        case "channel":
            #if os(tvOS)
            // 1.12.0 (item 8, T3 = Q1 B): the channel card, opened as the Guide opens it.
            Color.clear.task { app.presenter.present(.channelCard(channel, origin: "fixture")) }
            #else
            ChannelPageView(model: browse, presenter: app.presenter, channel: channel, watch: {}, openProgramme: { _ in })
            #endif
        case "recordings":
            RecordingsView(model: browse, presenter: app.presenter, openGuide: { app.requestedTab = "guide" })
                .pigPinnedTabBackdrop() // A19: outside the tabs, the canvas the tab view pins behind it
        case "recording-player", "recording-player-golive", "recording-loading", "recording-preparing", "recording-error", "recording-resume":
            RecordingPlayerScreen(recording: browse.recordings[1], client: browse.client)
        case "recording":
            RecordingView(model: browse, presenter: app.presenter, original: browse.recordings[1])
        case "recording-game":
            // Apple 121: a game recording, drawn with its two teams.
            if let game = browse.recordings.first(where: { $0.id == 24 }) { RecordingView(model: browse, presenter: app.presenter, original: game) }
        case "record-sport":
            // Apple 114: the record page for a game on three channels, with the game's id (it stops when the game ends).
            Color.clear.task {
                guard let event = browse.sport.soon.first(where: { $0.channels.count > 2 }),
                      var request = browse.recordRequest(event: event) else { return }
                request.gameId = "fixture:\(event.id)"
                app.presenter.present(.record(request))
            }
        case "sport-picker-qualities", "sport-picker-qualities-later":
            // D-65 (#266): one row per channel name with its quality chips; live, or starting in 90 minutes (iPhone: a
            // tap records, touch and hold opens the chips, Record… and Watch at <time>).
            if let event = GuideFixtures.qualityEvent(from: browse.guide, startsIn: screen == "sport-picker-qualities" ? -20 : 90) {
                sportChannels(event, browse)
            }
        case "record-qualities":
            // D-65 (#266): the record page's Record on, one row per channel name with its quality chips.
            Color.clear.task {
                guard let event = GuideFixtures.qualityEvent(from: browse.guide, startsIn: 90),
                      let request = browse.recordRequest(event: event) else { return }
                app.presenter.present(.record(request))
            }
        case "sport-channels":
            if let event = browse.sport.live.first {
                sportChannels(event, browse)
            }
        case "unreachable":
            UnreachableView(model: app, notice: .unreachable, offlineDownloads: .constant(nil))
        default:
            OnboardingView(model: app)
        }
    }
}

// Build 32: PIGTV_UI_TEST_SCREEN=topshelf-cards renders the Home fixture's
// Top Shelf cards through the real export (so it also writes the snapshot
// and cards into the simulator's App Group, for checking the Top Shelf) and
// shows the first four "on now" cards at 1x size (852×480, the focused size).
private struct TopShelfCardsTestScreen: View {
    @State private var app = AppModel()
    @State private var cards: [(String, UIImage)] = []
    @State private var summary = "Rendering…"

    var body: some View {
        ZStack {
            Color(white: 0.2).ignoresSafeArea()
            VStack(spacing: PigSpacing.m) {
                LazyVGrid(columns: [GridItem(.fixed(852), spacing: PigSpacing.l), GridItem(.fixed(852), spacing: PigSpacing.l)], spacing: PigSpacing.l) {
                    ForEach(cards, id: \.0) { card in
                        Image(uiImage: card.1).resizable().frame(width: 852, height: 480)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                Text(summary).font(.system(size: PigType.body)).foregroundStyle(.white.opacity(0.8))
                    .accessibilityIdentifier("topshelf.cards")
            }
        }
        .task {
            app.injectHomeFixture()
            guard let browse = app.browse else { return }
            browse.exportTopShelf()
            await TopShelfCardExport.finish()
            guard let snapshot = TopShelfCardExport.lastRendered else { summary = "No cards"; return }
            let now = Date()
            cards = snapshot.channels.prefix(4).compactMap { entry in
                guard let card = entry.card(at: now), let url = TopShelfCards.fileURL(card.file, in: AppGroupStorage.containerURL),
                      let image = UIImage(contentsOfFile: url.path) else { return nil }
                return (card.file, image)
            }
            let count = TopShelfCards.renderedCount(for: snapshot, in: AppGroupStorage.containerURL)
            let pixels = cards.first.map { "\(Int($0.1.size.width * $0.1.scale))×\(Int($0.1.size.height * $0.1.scale)) px" } ?? "-"
            summary = "\(count) cards rendered · \(pixels) each"
        }
    }
}

/// #280: the other pages' states for the simulator and UI tests, in the style of PIGTV_UI_TEST_SPORT_STATE:
/// PIGTV_UI_TEST_GUIDE_STATE=loading|empty|failed|stale (the TV Guide, and Search, which looks through it),
/// PIGTV_UI_TEST_RECORDINGS_STATE=loading|empty|failed|stale (Recordings and Scheduled),
/// PIGTV_UI_TEST_SETTINGS_SPORT_STATE=loading|empty|failed|stale|many (Settings › Sport) and
/// PIGTV_UI_TEST_SIGNIN_ERROR=server|password|pairing|saved (Sign in's inline note), on the fixtures that show them.
enum PageStateFixtures {
    static func apply(_ app: AppModel) {
        let environment = ProcessInfo.processInfo.environment
        // The Sport front in its state inside the tab bar (the `front` screen applies it itself).
        if let state = environment["PIGTV_UI_TEST_SPORT_STATE"], environment["PIGTV_UI_TEST_SCREEN"] != "front", let browse = app.browse {
            browse.sportFront.setFixtureState(state, front: browse.sportFront.front)
        }
        if let state = environment["PIGTV_UI_TEST_GUIDE_STATE"] { app.browse?.setGuideFixtureState(state) }
        if let state = environment["PIGTV_UI_TEST_RECORDINGS_STATE"] { app.browse?.setRecordingsFixtureState(state) }
        if let state = environment["PIGTV_UI_TEST_SETTINGS_SPORT_STATE"] { app.browse?.sportFollows.setFixtureState(state) }
        if let kind = environment["PIGTV_UI_TEST_SIGNIN_ERROR"] { app.injectSignInError(kind) }
    }
}

private var fixtureScheme: ColorScheme? {
    switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_APPEARANCE"] {
    case "light": return .light
    case "dark": return .dark
    default: return nil
    }
}
#endif
