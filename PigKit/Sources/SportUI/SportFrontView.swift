import SwiftUI
import PigBase
import PigState
import PlayerUI
import SportCore

// C-R (#21, D-39): the Sport tab. The Apple TV and the iPad draw the three-column Sport home (`SportHomePage`, 1.14.0),
// the iPhone `SportFrontPhonePage` (sport-followed-redesign, 8 Dec 2026), whose sports open a page on the tab's stack
// (`SportRoute`). The per-sport pages are the iPhone's only (Mark, 21 Dec 2026). Every play started here is recorded with
// origin "sport-front".

struct SportFrontView: View {
    static let origin = "sport-front"
    #if DEBUG && os(iOS)
    @MainActor static var openedTestSport = false
    #endif
    let app: AppModel
    let browse: BrowseModel
    #if os(iOS)
    /// D-43: the iPhone's sport pages pushed from the front page. #214: the session's, so the tab bar can return it to
    /// the front page.
    @ObservedObject private var navigation: SportNavigation
    #endif

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        #if os(iOS)
        _navigation = ObservedObject(wrappedValue: browse.sportNavigation)
        #endif
    }

    var body: some View {
        page
            // The event page and channel picker belong to the screen (SportPresenter), with the plays' origin.
            .sportPages(app: app, browse: browse, clock: Date(), origin: Self.origin)
    }

    #if os(tvOS)
    private var page: some View {
        // 1.14.0 (SPEC-sport-home.md, Mock 4): the three-column Sport home (Catch up, Live now, Coming up).
        NavigationStack {
            SportHomePage(app: app, browse: browse)
                .pigTabRootBackdrop() // A19: the canvas is pinned behind the tabs on the TV
        }
    }
    #else
    /// By device, never by width (Mark, 21 Dec 2026): an iPhone always draws the iPhone's pages.
    @ViewBuilder
    private var page: some View {
        if PadIdiom.isPad {
            // 1.14.0 (Mock 4): the three-column Sport home, its sections stacked in portrait.
            NavigationStack {
                SportHomePage(app: app, browse: browse)
                    .pigTabRootBackdrop()
                    .toolbar(.hidden, for: .navigationBar)
            }
            // 1.8.0 (A3, Mark 14 Dec: Sport screens only): no header row; the pig sits on the tab line, top-left.
            .overlay(alignment: .topLeading) { SportPadPig() }
        } else {
            phone
        }
    }

    private var phone: some View {
        NavigationStack(path: $navigation.path) {
            SportFrontPhonePage(app: app, browse: browse) { sport in navigation.path.append(SportRoute(sport: sport)) }
                .pigTabRootBackdrop()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: SportRoute.self) { route in
                    // D-44: the iPhone's sport pages follow its front page (R5-*-iPhone), the extra content a page of its own.
                    if let league = route.league {
                        SportPhoneLeaguePage(app: app, browse: browse, sport: route.sport, league: league)
                    } else {
                        SportPageView(app: app, browse: browse, sport: route.sport, list: route.list)
                    }
                }
        }
        #if DEBUG
        // UI tests (Apple 99): PIGTV_UI_TEST_OPEN_SPORT=<sport> opens that sport's page once the front page is up, once
        // per launch (#214: the task runs again each time the tab reappears, and coming back to Sport shows the front page).
        .task {
            guard let sport = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_SPORT"], navigation.path.isEmpty,
                  !SportFrontView.openedTestSport else { return }
            SportFrontView.openedTestSport = true
            try? await Task.sleep(for: .milliseconds(800))
            navigation.path.append(SportRoute(sport: sport))
            // D-44 (Apple 142): PIGTV_UI_TEST_OPEN_LEAGUE=<league> also pushes that league's iPhone page (#177).
            if let league = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_LEAGUE"] {
                try? await Task.sleep(for: .milliseconds(600))
                navigation.path.append(SportRoute(sport: sport, league: league))
            }
        }
        #endif
    }
    #endif
}
