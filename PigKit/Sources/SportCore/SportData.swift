import Foundation
import PigBase

/// Sport's data: the front page's model and Settings › Sport, made when first asked for,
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
    /// The account's Hide scores choice, for every screen that draws a score.
    private(set) lazy package var hideScores = HideScoresModel(client: client)
    /// C-R (#21, D-39): the Sport front page (the Sport tab).
    private(set) lazy package var sportFront = SportFrontModel(client: client)
    /// C-U (#200): Settings › Sport, only with the server's `sportFollows` flag. A spoiler-free change saved there makes
    /// every screen that draws a score ask for the choice again (`hideScores`).
    private(set) lazy package var sportFollows: SportFollowSettingsModel = {
        let model = SportFollowSettingsModel(client: client)
        // #278: its "Record every game" switches read and change the one set of rules (Scheduled's).
        model.ruleOwner = ruleOwner
        model.onSpoilerFreeChange = { [weak self] in
            guard let self else { return }
            let pages = self.hideScores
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
