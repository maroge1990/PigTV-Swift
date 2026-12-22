import Foundation
import PigBase

/// Sport's data: each sport page's model, the front page's, the tab's path and Settings › Sport, made when first asked for,
/// and which of them the server has. Its one owner; `BrowseModel` makes it and forwards to it. The models are what screens
/// observe; this object publishes nothing.
@MainActor
final package class SportData {
    /// The client, the offline fixture's flag and whether this session has ended, as every part reads them.
    private let session: AccountSession
    private var client: APIClient { session.client }
    /// Who answers Settings › Sport's "Record every game" (`BrowseModel`, for the recordings' data).
    weak package var ruleOwner: RecordingRuleOwner?
    /// The saved Top Shelf's scores: hidden at once, and its cards written again (`BrowseModel`).
    package var hideShelfScores: @MainActor () -> Void = {}
    package var exportTopShelf: @MainActor () -> Void = {}

    package init(session: AccountSession) { self.session = session }

    /// Sport events (the Guide's "Watch on…").
    private(set) lazy package var sport = SportModel(client: client)
    package var sportEnabled: Bool { client.info?.features.sportsEvents == true }
    /// C-P (#21): the Formula 1 page, only with the server's `sportPages` flag.
    private(set) lazy package var f1Page = F1PageModel(client: client)
    package var sportPagesEnabled: Bool { client.info?.features.sportPages == true }
    /// C-Q (#21): the NFL page, only with the server's `sportPageNfl` flag.
    private(set) lazy package var nflPage = NFLPageModel(client: client)
    package var nflPageEnabled: Bool { client.info?.features.sportPageNfl == true }
    /// C-S (#21): the Cricket page, only with the server's `sportPageCricket` flag.
    private(set) lazy package var cricketPage = CricketPageModel(client: client)
    package var cricketPageEnabled: Bool { client.info?.features.sportPageCricket == true }
    /// C-T (#21, D-43): any team league's page, only for the leagues the server's `sportPageLeagues` lists.
    private(set) lazy package var leaguePages = LeaguePageModel(client: client)
    package var leaguePageLeagues: [String] { client.info?.features.sportPageLeagues?.items ?? [] }
    /// C-V (#197, D-43): the tennis, golf, UFC, IndyCar and NASCAR pages, only with the server's `sportPageEvents` flag.
    private(set) lazy package var eventPages = SportEventsPageModel(client: client)
    package var eventPagesEnabled: Bool { client.info?.features.sportPageEvents == true }
    /// C-R (#21, D-39): the Sport front page (the Sport tab).
    private(set) lazy package var sportFront = SportFrontModel(client: client)
    /// #214: the Sport tab's pushed sport pages (the tab bar returns it to the front page).
    private(set) lazy package var sportNavigation = SportNavigation()
    /// C-U (#200): Settings › Sport, only with the server's `sportFollows` flag. A spoiler-free change saved there makes
    /// the sport pages (whose preferences the F1 page model holds) ask for the choice again.
    private(set) lazy package var sportFollows: SportFollowSettingsModel = {
        let model = SportFollowSettingsModel(client: client)
        // #278: its "Record every game" switches read and change the one set of rules (Scheduled's).
        model.ruleOwner = ruleOwner
        model.onSpoilerFreeChange = { [weak self] in
            guard let self else { return }
            let pages = self.f1Page
            pages.invalidatePreferences()
            // #232 (D-66): the saved Top Shelf drops its scores at once (the choice is unknown until it is read again, and
            // unknown hides); the next export, once the choice is read, writes what it allows.
            self.hideShelfScores()
            Task { [weak self] in
                await pages.revalidatePreferences()
                self?.exportTopShelf()
            }
        }
        return model
    }()
    package var sportFollowsEnabled: Bool { client.info?.features.sportFollows == true }
}
