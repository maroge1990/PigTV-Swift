import SwiftUI
import Combine
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore

// A game's recording (Record, its channel choice #204) and its card's hold menu. Every play started here keeps the Sport
// tab's origin ("sport-front").

/// D-44 batch 5 (Apple 114–115): a Sport screen's recording. Record opens the record page (every channel carrying the
/// game, best first, each on its own airing: #204, C-I #20) through the app's presentation layer; a card's long press
/// offers the one menu's RECORD section (this game or Change recording, every <team> game, More options…) and, #345,
/// Remind me.
@MainActor
final package class SportRecordFlow: ObservableObject {
    private weak var app: AppModel?

    package func attach(_ app: AppModel) { self.app = app }

    /// The record page (Change recording when one of its channels has it scheduled).
    package func record(_ event: SportEvent, game: SportsGame? = nil, team: String? = nil, card: String? = nil) {
        app?.record(event, game: game, team: team, card: card)
    }

    /// #345: the record page of a game the guide does not list yet (Record when it's listed).
    package func recordWhenListed(_ game: SportsGame, team: String? = nil, presenter: SportPresenter?) {
        app?.recordWhenListed(game, team: team, presenter: presenter)
    }

    /// #345: the hold menu's Remind me: asks whether to watch the preferred channel when it starts (PigTV#626).
    package func remind(_ event: SportEvent, gameID: String?) { app?.remindWhenStarts(event, gameID: gameID, now: Date()) }

    /// The menu's RECORD items for a card: the same items as the Guide's (`ProgrammeMenu`), for its best channel.
    /// `team`: the follow the menu is for (#49), so "Record every <team> game" is that team's.
    package func menuItems(_ event: SportEvent, game: SportsGame?, team: String? = nil, card: String? = nil,
                   now: Date = Date()) -> [ProgrammeMenuItem] {
        guard let browse = app?.browse else { return [] }
        let request = browse.recordRequest(event: event, game: game, team: team, now: now, card: card)
        // Mark, 19 Nov 2026: while an earlier recording of it is being cancelled, the hold menu has no Record.
        // The quick Record acts on the first airing (C-R #353: other airings, another day, stay recordable on the page).
        // 1.12.0 (Codex R1 #2): not for this device's own cancel held by its open Undo (`quickRecordWaits`): the quick
        // Record (`run`, through `BrowseModel.record`) commits it first, as the record pop-up's does.
        if let request, browse.quickRecordWaits(request) { return [] }
        return Self.menuItems(request, now: now)
    }

    /// Pure; tested (RecordPageTests, SportCardRulesTests). The programme's own actions; "Record every <team>
    /// game" lives only in Settings › Sport (1.12.0, SPEC-1.12.0 item 12, Q5 = A; the iPhone too since its sheets).
    nonisolated package static func menuItems(_ request: RecordRequest?, now: Date) -> [ProgrammeMenuItem] {
        guard let request, let first = request.airings.first else { return [] }
        let subject = ProgrammeMenuSubject(channelName: first.channel.name, programme: first.programme,
                                           recordingStatus: request.schedule?.statusWord, isGame: true)
        return ProgrammeMenu.items(subject, now: now).filter(\.isRecordSection)
    }

    /// A menu item chosen: Record this game at once on the best channel (with the game's id, the usual padding), a team
    /// rule, or the record page. A quick one that fails opens the page with its error.
    /// `card` (#347): a sport page item's front card id, the recording's `gameId` when there is no `game`.
    /// `pages` (#452, Codex fix check): the screen's sport presenter (its channel picker), whose state at the press is
    /// kept with the app presenter's.
    package func run(_ item: ProgrammeMenuItem, event: SportEvent, game: SportsGame?, team: String? = nil, card: String? = nil,
             pages: SportPresenter? = nil) {
        guard let app, let browse = app.browse,
              let request = browse.recordRequest(event: event, game: game, team: team, card: card),
              let first = request.airings.first else { return }
        // #452 (Codex R2, medium): what was on screen at the press, so a failure that answers late opens its Record page
        // only while that is still so (`lateFailureShows`).
        let pressed = app.presenter.generation
        // #452 (Codex fix check): and the screen's channel picker (the iPhone's Watch another channel), opened or closed.
        let pagesPressed = pages?.generation
        switch item {
        case .recordThis:
            // #357 (Codex review of 359-360): through the record page's own press, so the scheduled list is read at the
            // press (a superseded read once more), and nothing is sent without a usable answer.
            Task {
                guard await browse.record(request, airing: first, before: nil, after: nil) else {
                    // Signed out or switched meanwhile (#357): no page for a session that has gone. #452 (Codex R2,
                    // medium): nor over (or in place of) a pop-up opened or closed since the press.
                    guard SportRecordFlow.lateFailureShows(pressed: pressed, presenter: app.presenter, browse: browse, current: app.browse,
                                                           pages: pages, pagesPressed: pagesPressed) else {
                        return SportRecordFlow.sayNotSet(event, airing: first, game: game, card: card, app: app, browse: browse)
                    }
                    app.record(event, game: game, error: browse.actionError ?? SportRecordFlow.notScheduled, card: card)
                    return
                }
            }
        case .recordEvery:
            guard let team = request.everyGameTeam,
                  let rule = RecordPlan.rule(.everyTeam(team), request: request, before: nil, after: nil) else { return }
            Task {
                guard await browse.addRule(rule) else {
                    // #452 (Codex R2, medium): the same session, with nothing opened or closed since the press.
                    guard SportRecordFlow.lateFailureShows(pressed: pressed, presenter: app.presenter, browse: browse, current: app.browse,
                                                           pages: pages, pagesPressed: pagesPressed) else {
                        let why = browse.actionError ?? "The rule could not be added."
                        return app.say(SportRecordFlow.notSetTitle, "Every \(team) game. \(why)", for: browse)
                    }
                    app.record(event, game: game, team: team, error: browse.actionError ?? "The rule could not be added.", card: card)
                    return
                }
            }
        default:
            app.record(event, game: game, team: team, card: card)
        }
    }

    /// #452 (Codex R2, medium): a hold menu's quick Record (or the iPhone's team rule) that failed opens the Record page
    /// with its error only while the context it was pressed in still owns the screen: the same session (not signed out
    /// or switched, #357), and nothing put up, closed or swapped by the app presenter since the press (`pressed`, its
    /// `generation` then). Else it never closes or queues behind a newer pop-up (another game's Record card opened
    /// meanwhile, whose choices would be lost): PigTV#623: it is said once that has gone (`sayNotSet`; before, it was dropped).
    /// #452 (Codex fix check): nor once the screen's sport presenter (`pages`) has opened, closed or replaced its channel
    /// picker since the press (`pagesPressed`, its `generation` then): the iPhone's Watch another channel, up now or gone.
    package static func lateFailureShows(pressed: Int, presenter: AppPresenter, browse: BrowseModel, current: BrowseModel?,
                                 pages: SportPresenter? = nil, pagesPressed: Int? = nil) -> Bool {
        guard !browse.isRetired, current === browse else { return false }
        guard pages?.generation == pagesPressed else { return false }
        return presenter.generation == pressed
    }

    package static let notSetTitle = "Not set to record"
    package static let notScheduled = "The recording could not be scheduled."

    /// PigTV#623: a Record of `airing` that failed after the viewer moved on: said once no pop-up is open, unless that
    /// airing (on any feed) has been set to record meanwhile, in that very pop-up; another day's booking does not count.
    package static func sayNotSet(_ event: SportEvent, airing: RecordRequest.Airing, game: SportsGame?, card: String? = nil,
                                  app: AppModel, browse: BrowseModel) {
        app.say(notSetTitle, "\(event.title). \(browse.actionError ?? notScheduled)", for: browse) { [weak browse] in
            guard let now = browse?.recordRequest(event: event, game: game, card: card) else { return false }
            return isSet(airing, in: now)
        }
    }

    package static func isSet(_ airing: RecordRequest.Airing, in request: RecordRequest) -> Bool {
        if request.airings.count == 1, request.schedule != nil { return true }
        let at = airing.programme
        return request.airings.contains {
            $0.programme.startTime < at.endTime && at.startTime < $0.programme.endTime && request.airingSchedules?[$0.id] != nil
        }
    }
}

extension View {
    /// Attaches the screen's record flow to the app (its presentation layer and models).
    func sportRecordFlow(_ flow: SportRecordFlow, app: AppModel) -> some View {
        onAppear { flow.attach(app) }
    }
}

/// What pressing a game does, revalidated at the press (C-R, #345: `SportCardRules`): Watch while its channel airs it,
/// the record page before (Record when it's listed without a listing), its recording once finished, else nothing.
@MainActor
package enum SportGamePress {
    package static func select(_ game: SportsGame, app: AppModel, presenter: SportPresenter?) {
        let browse = app.browse
        // A finished game: its recording is chosen from a list at most a few seconds old (one may have finished, or
        // started, since the list was loaded).
        if game.terminal, let browse, !browse.isFixture {
            choose(from: browse, app: app) { SportCardRules.select(game, now: Date(), recordings: $0) }
            return
        }
        let choice = SportCardRules.select(game, now: Date(), recordings: browse?.recordings ?? [])
        switch choice {
        case .watch:
            if let event = SportFrontText.event(game) { watch(game, event: event, app: app, presenter: presenter) }
        case .record:
            if let event = SportFrontText.event(game) { app.record(event, game: game) }
        case .recordWhenListed:
            app.recordWhenListed(game, presenter: presenter)
        case .playRecording, .playRecordingFromStart:
            play(choice, app: app)
        case .none:
            // PigTV#652: nothing to watch, and too late to set to record: say so (before, a press did nothing).
            if let browse, SportCardRules.startedUnlisted(game, now: Date()) {
                app.say(game.title, SportCardRules.startedUnlistedWords, for: browse)
            }
        }
    }

    /// A finished game known by its C-R card id (an F1 session's tile, #345 review): its recording, from a fresh list,
    /// else nothing.
    @discardableResult
    package static func playFinished(gameId: String?, app: AppModel) -> Task<Void, Never>? {
        guard let gameId, let browse = app.browse else { return nil }
        return choose(from: browse, app: app) { SportCardRules.finished(gameId: gameId, recordings: $0) }
    }

    /// Validation (cricket tour chips): a finished game's press that reports what happened (`SportCardRules.FinishedResult`),
    /// so the caller can say it. Nil when the session changed meanwhile.
    package static func playFinishedReporting(gameId: String, app: AppModel) async -> SportCardRules.FinishedResult? {
        guard let browse = app.browse else { return .failed }
        let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge)
        guard app.browse === browse else { return nil }
        let choice = fresh.map { SportCardRules.finished(gameId: gameId, recordings: $0) }
        if let choice, let fresh { play(choice, app: app, in: fresh) }
        return SportCardRules.finishedResult(choice)
    }

    /// A finished game's choice from a fresh recordings answer (none: nothing is chosen from a stale list), dropped when
    /// the session changed meanwhile (signed out, or another account or server: #345, Codex sign-off).
    @discardableResult
    private static func choose(from browse: BrowseModel, app: AppModel,
                               _ rule: @escaping ([Recording]) -> SportCardRules.Select) -> Task<Void, Never> {
        Task {
            guard let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge) else { return sayUnread(app, browse) }
            guard app.browse === browse else { return }
            play(rule(fresh), app: app, in: fresh)
        }
    }

    package static let unreadTitle = "Can’t open the recording"
    package static let unreadWords = "PigTV couldn’t read your recordings. Try again in a moment."

    /// PigTV#623: the recordings list could not be read at the press, so nothing plays: say so (before, a press did nothing).
    static func sayUnread(_ app: AppModel, _ browse: BrowseModel) { app.say(unreadTitle, unreadWords, for: browse) }

    /// How old the recordings list may be when a finished game's card is pressed.
    package static let recordingsMaxAge: TimeInterval = 5

    /// A finished game's recording: a finished one as Recordings' Play does; one still recording (finishing late) from
    /// its start, never near its live edge (that is the coverage after the game: a spoiler).
    private static func play(_ choice: SportCardRules.Select, app: AppModel, in list: [Recording]? = nil) {
        let id: Int, fromStart: Bool
        switch choice {
        case .playRecording(let found): id = found; fromStart = false
        case .playRecordingFromStart(let found): id = found; fromStart = true
        default: return
        }
        guard let recording = (list ?? app.browse?.recordings ?? []).first(where: { $0.id == id }) else { return }
        // From a sport card: from the beginning, never a Resume question (a saved position can be past the result), and
        // no Go to live (the live edge is the coverage after the game). Recordings keeps both.
        app.presenter.present(fromStart ? .recordingPlayer(recording, noLive: true) : .playRecording(recording, fromBeginning: true))
    }

    /// An answer drawn earlier (or kept after a failed refresh) may describe an airing that has ended, and the player
    /// would tune the channel whatever it shows now: then the record page instead, while there is an airing to record.
    /// #345 review: live on any of its channels, the best of those on air plays.
    package static func watch(_ game: SportsGame, event: SportEvent, app: AppModel, presenter: SportPresenter?) {
        guard let live = SportFrontText.playable(game, at: Date()) else {
            if SportCardRules.select(event, now: Date()) == .record { app.record(event, game: game) }
            return
        }
        if let presenter { presenter.play(live) } else { app.playSportEvent(live, origin: SportFrontView.origin) }
    }
}

/// #345: a game card's hold menu, the same on every card and every device: Record (or Change recording: the Record pop-up)
/// and Choose quality (`SportHoldMenu`), then Remind me (before). A page's own items follow it. Decided when it opens.
struct SportCardMenu: View {
    let flow: SportRecordFlow
    /// The C-R card, or nil for a fixture known only by its event.
    let game: SportsGame?
    var event: SportEvent? = nil
    /// The follow the menu is for (#49).
    var team: String? = nil
    /// #347: a sport page item's front card id (an F1 session, a fixture or a cricket match with no `game`).
    var card: String? = nil
    /// #384: the event to watch when it is not `event` (an F1 session's live overrun, its untimed channels' window
    /// stretched to now): Watch another channel and Choose quality use it; every recording action keeps `event`.
    var watchEvent: SportEvent? = nil
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportMenuGate) private var gate

    /// Whether a hold on `game` has anything to offer now (the iPhone's sheet never opens empty).
    static func offers(flow: SportRecordFlow, game: SportsGame?, event: SportEvent? = nil, presenter: SportPresenter?) -> Bool {
        let now = Date()
        let hold = SportCardRules.menuHold(game: game, event: event, watchEvent: nil, now: now)
        guard let shown = SportCardRules.menuEvent(game: game, event: event) else {
            return hold.record && game.flatMap { presenter?.futureOffer($0) } != nil
        }
        let items = hold.record ? flow.menuItems(shown, game: game, team: nil, card: nil, now: now) : []
        let quality = presenter == nil ? [] : SportHoldMenu.qualityRows(SportHoldMenu.feedsOnAir(shown, now: now), event: shown)
        return hold.remind || !SportHoldMenu.rows(recordItems: items, qualityRows: quality).isEmpty
    }

    var body: some View {
        let now = Date()
        let shown = SportCardRules.menuEvent(game: game, event: event)
        let hold = SportCardRules.menuHold(game: game, event: event, watchEvent: watchEvent, now: now)
        if let shown {
            let watching = watchEvent ?? shown
            // 1.12.1 (items E and F): Record (or Change recording) and Choose quality, no header.
            let items = hold.record ? flow.menuItems(shown, game: game, team: team, card: card, now: now) : []
            let feeds = SportHoldMenu.feedsOnAir(watching, now: now)
            let quality = presenter == nil ? [] : SportHoldMenu.qualityRows(feeds, event: watching)
            ForEach(SportHoldMenu.rows(recordItems: items, qualityRows: quality), id: \.id) { row in
                PigHoldButton(row.title) {
                    let open: @MainActor () -> Void
                    switch row {
                    case .record, .changeRecording:
                        open = { flow.record(shown, game: game, team: team, card: card) }
                    case .chooseQuality:
                        open = { presenter?.open(watching, .quality, gameID: game?.id ?? card) }
                    }
                    if let gate { gate(open) } else { open() }
                }
                .accessibilityIdentifier("menu.\(row.id)")
            }
            if hold.remind {
                PigHoldButton("Remind me") { flow.remind(shown, gameID: game?.id ?? card) }
                    .accessibilityIdentifier("menu.remind")
            }
        } else if let game, hold.record {
            SportListingMenu(flow: flow, game: game, team: team)
        }
    }
}

/// #345: the RECORD section of a game to come that the guide does not list yet (#234): Record when it's listed (or Don't
/// record it, once set) at once, and More options… (the record page).
private struct SportListingMenu: View {
    let flow: SportRecordFlow
    let game: SportsGame
    var team: String? = nil
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportMenuGate) private var gate

    var body: some View {
        if let presenter, let offer = presenter.futureOffer(game) {
            Section("Record") {
                PigHoldButton(offer == .record ? SportFutureRecord.recordTitle : SportFutureRecord.cancelTitle,
                              role: offer == .record ? nil : .destructive) { presenter.answerFuture(game) }
                    .accessibilityIdentifier("menu.recordWhenListed")
                PigHoldButton(ProgrammeMenuItem.moreOptions.title) {
                    let open: @MainActor () -> Void = { flow.recordWhenListed(game, team: team, presenter: presenter) }
                    if let gate { gate(open) } else { open() }
                }
                .accessibilityIdentifier("menu.moreOptions")
            }
        }
    }
}
