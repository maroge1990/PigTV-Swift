import SwiftUI
import Combine

// D-43 (1 Nov): what the Apple TV front page and the sport pages share below and inside the banner: a game card (the
// mock-up's 334 × 132: two team rows with badges and scores, or a session's kicker and title, then the state and the
// channel), the hero's buttons, and Record's channel choice (#204). A followed team is marked by its star alone (brand
// 1.8); spoiler-free hides scores and situations (`SportFrontText.drawn`). Every play started here keeps the
// front page's origin ("sport-front").

enum SportCardMetrics {
    #if os(tvOS)
    static let width: CGFloat = 334
    static let height: CGFloat = 132
    static let spacing: CGFloat = PigSpacing.s
    static let radius = PigRadius.card
    static let padding = EdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
    static let badge: CGFloat = 32
    static let team: Font = .system(size: PigType.secondary, weight: .bold)
    static let score: Font = .system(size: PigType.body, weight: .heavy)
    static let detail: Font = .system(size: PigType.caption)
    static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
    static let title: Font = .system(size: PigType.secondary, weight: .bold)
    static let small: Font = .system(size: PigType.caption)
    #else
    static let width: CGFloat = 260
    static let height: CGFloat = 112
    static let spacing: CGFloat = PigSpacing.m
    static let radius = PigRadius.card
    static let padding = EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
    static let badge: CGFloat = 26
    static let team: Font = .subheadline.weight(.bold)
    static let score: Font = .headline.weight(.heavy)
    static let detail: Font = .caption
    static let kicker: Font = .caption2.weight(.bold)
    static let title: Font = .subheadline.weight(.bold)
    static let small: Font = .caption
    #endif
}

/// Type shared by the front page and the sport pages.
enum SportSectionMetrics {
    #if os(tvOS)
    static let sectionTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let sectionLine: Font = .system(size: PigType.caption)
    #else
    static let sectionTitle: Font = .title3.bold()
    static let sectionLine: Font = .subheadline
    #endif
}

/// D-44 batch 5 (Apple 114–115): a Sport screen's recording. Record opens the record page (every channel carrying the
/// game, best first, each on its own airing: #204, C-I #20) through the app's presentation layer; a card's long press
/// offers the one menu's RECORD section (this game or Change recording, every <team> game, More options…) and, #345,
/// Remind me.
@MainActor
final class SportRecordFlow: ObservableObject {
    private weak var app: AppModel?

    func attach(_ app: AppModel) { self.app = app }

    /// The record page (Change recording when one of its channels has it scheduled).
    func record(_ event: SportEvent, game: SportsGame? = nil, team: String? = nil, card: String? = nil) {
        app?.record(event, game: game, team: team, card: card)
    }

    /// #345: the record page of a game the guide does not list yet (Record when it's listed).
    func recordWhenListed(_ game: SportsGame, team: String? = nil, presenter: SportPresenter?) {
        app?.recordWhenListed(game, team: team, presenter: presenter)
    }

    /// #345: the hold menu's Remind me: watch the preferred channel when it starts.
    func remind(_ event: SportEvent) { app?.watchWhenStarts(event, now: Date()) }

    /// The menu's RECORD items for a card: the same items as the Guide's (`ProgrammeMenu`), for its best channel.
    /// `team`: the follow the menu is for (#49), so "Record every <team> game" is that team's.
    func menuItems(_ event: SportEvent, game: SportsGame?, team: String? = nil, card: String? = nil,
                   now: Date = Date()) -> [ProgrammeMenuItem] {
        guard let browse = app?.browse else { return [] }
        let request = browse.recordRequest(event: event, game: game, team: team, now: now, card: card)
        // Mark, 19 Nov 2026: while an earlier recording of it is being cancelled, the hold menu has no Record.
        // The quick Record acts on the first airing (C-R #353: other airings, another day, stay recordable on the page).
        // 1.12.0 (Codex R1 #2): not for this device's own cancel held by its open Undo (`quickRecordWaits`): the quick
        // Record (`run`, through `BrowseModel.record`) commits it first, as the record pop-up's does.
        if let request, browse.quickRecordWaits(request) { return [] }
        return Self.menuItems(request, now: now, teamRule: Self.holdMenuOffersTeamRule)
    }

    /// 1.12.0 (Codex R1 #10; SPEC-1.12.0 item 12, Q5 = A): "Record every <team> game" lives only in Settings › Sport on
    /// the Apple TV and the iPad, so their hold menu has no team rule; the iPhone keeps its own until its parity build.
    /// The programme's own actions (Record this game, Change recording, More options…) stay.
    nonisolated static func offersTeamRule(tv: Bool, phone: Bool) -> Bool { !tv && phone }

    /// This device's answer (`offersTeamRule`).
    static var holdMenuOffersTeamRule: Bool {
        #if os(tvOS)
        offersTeamRule(tv: true, phone: false)
        #else
        offersTeamRule(tv: false, phone: UIDevice.current.userInterfaceIdiom == .phone)
        #endif
    }

    /// Pure; tested (RecordPageTests, SportCardRulesTests). `teamRule`: the hold menu offers "Record every <team> game"
    /// (`holdMenuOffersTeamRule`: the iPhone only, Codex R1 #10).
    nonisolated static func menuItems(_ request: RecordRequest?, now: Date, teamRule: Bool) -> [ProgrammeMenuItem] {
        guard let request, let first = request.airings.first else { return [] }
        let subject = ProgrammeMenuSubject(channelName: first.channel.name, programme: first.programme,
                                           recordingStatus: request.schedule?.statusWord,
                                           everyGameTeam: teamRule ? request.everyGameTeam : nil, isGame: true)
        return ProgrammeMenu.items(subject, now: now).filter(\.isRecordSection)
    }

    /// A menu item chosen: Record this game at once on the best channel (with the game's id, the usual padding), a team
    /// rule, or the record page. A quick one that fails opens the page with its error.
    /// `card` (#347): a sport page item's front card id, the recording's `gameId` when there is no `game`.
    /// `pages` (#452, Codex fix check): the screen's sport presenter (its channel picker), whose state at the press is
    /// kept with the app presenter's.
    func run(_ item: ProgrammeMenuItem, event: SportEvent, game: SportsGame?, team: String? = nil, card: String? = nil,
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
                                                           pages: pages, pagesPressed: pagesPressed) else { return }
                    app.record(event, game: game, error: browse.actionError ?? "The recording could not be scheduled.", card: card)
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
                                                           pages: pages, pagesPressed: pagesPressed) else { return }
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
    /// `generation` then). Else the failure is dropped: it never closes or queues behind a newer pop-up (another game's
    /// Record card opened meanwhile, whose choices would be lost).
    /// #452 (Codex fix check): nor once the screen's sport presenter (`pages`) has opened, closed or replaced its channel
    /// picker since the press (`pagesPressed`, its `generation` then): the iPhone's Watch another channel, up now or gone.
    static func lateFailureShows(pressed: Int, presenter: AppPresenter, browse: BrowseModel, current: BrowseModel?,
                                 pages: SportPresenter? = nil, pagesPressed: Int? = nil) -> Bool {
        guard !browse.isRetired, current === browse else { return false }
        guard pages?.generation == pagesPressed else { return false }
        return presenter.generation == pressed
    }
}

/// A card's long-press RECORD section (put inside its `contextMenu`).
struct SportRecordMenu: View {
    let flow: SportRecordFlow
    let event: SportEvent
    var game: SportsGame? = nil
    var team: String? = nil
    /// #347: a sport page item's front card id (when there is no `game`).
    var card: String? = nil
    @Environment(\.sportMenuGate) private var gate
    /// #452 (Codex fix check): the screen's sport presenter, whose channel picker a late failure never opens behind.
    @Environment(\.sportPresenter) private var pages

    var body: some View {
        let items = flow.menuItems(event, game: game, team: team, card: card)
        if !items.isEmpty {
            Section("Record") {
                ForEach(items) { item in
                    Button {
                        let run: @MainActor () -> Void = { flow.run(item, event: event, game: game, team: team, card: card, pages: pages) }
                        if let gate { gate(run) } else { run() }
                    } label: {
                        Label {
                            Text(item.title)
                            if let detail = item.detail { Text(detail) }
                        } icon: { Image(systemName: item.systemImage) }
                    }
                    .accessibilityIdentifier("menu.\(item.id)")
                }
            }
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
enum SportGamePress {
    static func select(_ game: SportsGame, app: AppModel, presenter: SportPresenter?) {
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
            break
        }
    }

    /// A finished game known by its C-R card id (an F1 session's tile, #345 review): its recording, from a fresh list,
    /// else nothing.
    @discardableResult
    static func playFinished(gameId: String?, app: AppModel) -> Task<Void, Never>? {
        guard let gameId, let browse = app.browse else { return nil }
        return choose(from: browse, app: app) { SportCardRules.finished(gameId: gameId, recordings: $0) }
    }

    /// Validation (cricket tour chips): a finished game's press that reports what happened (`SportCardRules.FinishedResult`),
    /// so the caller can say it. Nil when the session changed meanwhile.
    static func playFinishedReporting(gameId: String, app: AppModel) async -> SportCardRules.FinishedResult? {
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
            guard let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge) else { return }
            guard app.browse === browse else { return }
            play(rule(fresh), app: app, in: fresh)
        }
    }

    /// How old the recordings list may be when a finished game's card is pressed.
    static let recordingsMaxAge: TimeInterval = 5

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
    static func watch(_ game: SportsGame, event: SportEvent, app: AppModel, presenter: SportPresenter?) {
        guard let live = SportFrontText.playable(game, at: Date()) else {
            if SportCardRules.select(event, now: Date()) == .record { app.record(event, game: game) }
            return
        }
        if let presenter { presenter.play(live) } else { app.playSportEvent(live, origin: SportFrontView.origin) }
    }
}

/// #345: a game card's hold menu, the same on every card: Watch another channel (live, several channels), the RECORD
/// section, Remind me (before); a page's own items (Make this the hero) follow it. Decided when it opens.
/// 1.12.1 (items E and F): on the Apple TV and iPad, Record (or Change recording: the Record pop-up) and Choose quality
/// (`SportHoldMenu`), then Remind me; the iPhone keeps the menu above.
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

    var body: some View {
        let now = Date()
        let shown = SportCardRules.menuEvent(game: game, event: event)
        let hold = SportCardRules.menuHold(game: game, event: event, watchEvent: watchEvent, now: now)
        if let shown, SportHoldMenu.twoRowsHere {
            let watching = watchEvent ?? shown
            // 1.12.1 (items E and F): the Apple TV and iPad: Record (or Change recording) and Choose quality, no header.
            let items = hold.record ? flow.menuItems(shown, game: game, team: team, card: card, now: now) : []
            let feeds = SportHoldMenu.feedsOnAir(watching, now: now)
            let quality = presenter == nil ? [] : SportHoldMenu.qualityRows(feeds, event: watching)
            ForEach(SportHoldMenu.rows(recordItems: items, qualityRows: quality), id: \.id) { row in
                Button(row.title, systemImage: row.systemImage) {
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
                Button("Remind me", systemImage: "bell") { flow.remind(shown) }
                    .accessibilityIdentifier("menu.remind")
            }
        } else if let shown {
            // 1.12.0 (item 12, Q7 B): not on Apple TV (Select plays the best feed; the player's Quality list chooses).
            if hold.watchAnother, SportPage.offersChoice, let presenter {
                Button("Watch another channel", systemImage: "play.rectangle.on.rectangle") {
                    let open: @MainActor () -> Void = { presenter.open(watchEvent ?? shown, .channels, gameID: game?.id ?? card) }
                    if let gate { gate(open) } else { open() }
                }
                    .accessibilityIdentifier("menu.watchAnother")
            }
            if hold.record { SportRecordMenu(flow: flow, event: shown, game: game, team: team, card: card) }
            if hold.remind {
                Button("Remind me", systemImage: "bell") { flow.remind(shown) }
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
                Button(offer == .record ? SportFutureRecord.recordTitle : SportFutureRecord.cancelTitle,
                       systemImage: offer == .record ? "record.circle" : "xmark.circle",
                       role: offer == .record ? nil : .destructive) { presenter.answerFuture(game) }
                    .accessibilityIdentifier("menu.recordWhenListed")
                Button(ProgrammeMenuItem.moreOptions.title, systemImage: ProgrammeMenuItem.moreOptions.systemImage) {
                    let open: @MainActor () -> Void = { flow.recordWhenListed(game, team: team, presenter: presenter) }
                    if let gate { gate(open) } else { open() }
                }
                .accessibilityIdentifier("menu.moreOptions")
            }
        }
    }
}

/// The hero's buttons: Watch (on now), Record, and a way to the hero's sport page (#345: Remind me is in the hold menu).
struct SportHeroButtons: View {
    let game: SportsGame?
    let now: Date
    let app: AppModel
    let flow: SportRecordFlow
    /// #49: the follow the hero shows (the front page's flipped follow), so Record's team rules are that team's.
    var team: String? = nil
    /// "Open Football" (the front page); nil on a sport page.
    var open: (label: String, action: () -> Void)? = nil
    /// The page's default focus: the first button (Watch, else Record, else the sport's page).
    var focus: FocusState<Bool>.Binding? = nil
    @Environment(\.sportPresenter) private var presenter

    var body: some View {
        let event = game.flatMap { $0.terminal ? nil : SportFrontText.event($0) }
        let action = game.map { SportFrontText.action($0, now: now) } ?? .none
        let primary = event != nil && action == .watch
        if let game, let event {
            // #345: Remind me is in the cards' hold menu only.
            if action == .watch {
                Button("Watch", systemImage: "play.fill") {
                    SportGamePress.watch(game, event: event, app: app, presenter: presenter)
                }
                .pigPrimaryButton()
                .modifier(HeroFocus(focus: focus))
                .accessibilityIdentifier("sport.banner.hero.watch")
            }
            Button("Record", systemImage: "record.circle") { flow.record(event, game: game, team: team) }
                .pigSecondaryButton()
                .modifier(HeroFocus(focus: primary ? nil : focus))
                .accessibilityIdentifier("sport.banner.hero.record")
        }
        if let open {
            Button(open.label, systemImage: "chevron.right") { open.action() }
                .pigSecondaryButton()
                .modifier(HeroFocus(focus: event == nil ? focus : nil))
                .accessibilityIdentifier("sport.banner.hero.open")
        }
    }
}

private struct HeroFocus: ViewModifier {
    let focus: FocusState<Bool>.Binding?
    func body(content: Content) -> some View {
        if let focus { content.focused(focus) } else { content }
    }
}

/// maroge1990/PigTV#310 (owner, 14 Nov): a record mark is an icon in the card's top-trailing corner, never a row, so a card
/// with one is exactly as tall as one without. Round 50 (rules 14, 41: red means live only): a rose mark on a dark disc.
/// Recording: a filled dot; Set to record: a ring; #234 "Records when it's listed": a dashed ring; a clash turns the mark
/// `pigWarning`. The words stay for VoiceOver.
struct SportCardMark: Equatable {
    enum Shape: Equatable { case recording, set, waiting }
    let shape: Shape
    let clash: Bool
    let label: String
    let identifier: String

    /// `waiting`: a `game` rule waits for the guide (this device's answer or the card's `recordWhenListed`, #234).
    init?(_ game: SportsGame, waiting: Bool) {
        if let mark = game.recordingMark {
            shape = mark.isRecording ? .recording : .set
            clash = mark.clashLine != nil
            label = [mark.label, mark.clashLine].compactMap { $0 }.joined(separator: ", ")
            identifier = "sport.card.recording.\(game.id)"
        } else if waiting {
            shape = .waiting
            clash = false
            label = SportFutureRecord.waitingLabel
            identifier = "sport.card.recordWhenListed.\(game.id)"
        } else {
            return nil
        }
    }

    /// 1.11.1 (item 5): the mark a card draws, with this device's own waiting-rule answer (`answered`, the presenter's) ahead
    /// of the card's: Record on a game whose provider is not known shows the dashed ring at once.
    init?(_ game: SportsGame, answered: SportFutureRecord.Answer?) {
        self.init(game, waiting: SportFutureRecord.waiting(game, answered: answered) != nil)
    }

    /// The width a row reserves beside it (the icon and a gap).
    static var reserved: CGFloat { icon + PigSpacing.s }
    /// The first row's height the icon centres on: a team row (its logo) or a session card's kicker line.
    static let teamRow: CGFloat = 40
    static let sessionRow: CGFloat = 14
    /// How far below the card's top padding the icon sits, centred on the first row.
    static func topInset(teams: Bool) -> CGFloat { max(0, ((teams ? teamRow : sessionRow) - icon) / 2) }
    static func topInset(for game: SportsGame) -> CGFloat { topInset(teams: game.competitors.count == 2) }
    #if os(tvOS)
    static let icon: CGFloat = 22
    #else
    static let icon: CGFloat = 16
    #endif
    /// The mark inside the disc (rule 14: 12 pt in a 22 pt disc).
    static var markSize: CGFloat { icon * 12 / 22 }
}

struct SportCardMarkIcon: View {
    let mark: SportCardMark

    var body: some View {
        let colour = mark.clash ? Color.pigWarning : Color.pigAccent
        ZStack {
            Circle().fill(Color.pigMediaCanvas.opacity(0.7))
            Group {
                switch mark.shape {
                case .recording: Circle().fill(colour)
                case .set: Circle().strokeBorder(colour, lineWidth: 2.5)
                case .waiting: Circle().strokeBorder(colour, style: StrokeStyle(lineWidth: 2, dash: [2, 2]))
                }
            }
            .frame(width: SportCardMark.markSize, height: SportCardMark.markSize)
        }
        .frame(width: SportCardMark.icon, height: SportCardMark.icon)
        .accessibilityElement()
        .accessibilityLabel(mark.label)
        .accessibilityIdentifier(mark.identifier)
    }
}

/// Reads the presenter's answers, so the mark (and the room it reserves) changes at once when this device answers (Apple 154).
struct SportCardMarkReader<Content: View>: View {
    @ObservedObject var presenter: SportPresenter
    let game: SportsGame
    @ViewBuilder let content: (SportCardMark?) -> Content

    var body: some View { content(SportCardMark(game, answered: presenter.futureAnswer(game))) }
}

/// A game card in a rail or a league's games.
struct SportGameCard: View {
    /// #234: this device's "Record when it's listed" answers (Apple 154).
    @Environment(\.sportPresenter) private var presenter
    let game: SportsGame
    let front: SportFront
    let hidden: Bool
    let now: Date
    let client: APIClient?
    let onSelect: () -> Void
    /// Long press "Make this the hero" (the front page).
    var onPin: (() -> Void)? = nil
    /// Apple 115: the long press's RECORD section (nil: none, e.g. a finished game).
    var flow: SportRecordFlow? = nil

    var body: some View {
        if let presenter {
            SportCardMarkReader(presenter: presenter, game: game) { card($0) }
        } else {
            card(SportCardMark(game, waiting: game.recordWhenListed != nil))
        }
    }

    private func card(_ mark: SportCardMark?) -> some View {
        let drawn = SportFrontText.drawn(game, in: front, hidden: hidden)
        let followed = game.followed == true
        let live = SportFrontText.showsLive(game) // #203: on air before play takes the live dot too
        return Button(action: onSelect) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                if game.competitors.count == 2 { teams(drawn, reserve: mark != nil) } else { session(drawn, reserve: mark != nil) }
                Spacer(minLength: 0)
                bottom(drawn, live: live)
            }
            .padding(SportCardMetrics.padding)
            .frame(width: SportCardMetrics.width, alignment: .leading)
            .frame(minHeight: SportCardMetrics.height, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                if let mark {
                    SportCardMarkIcon(mark: mark)
                        .padding(.top, SportCardMetrics.padding.top + SportCardMark.topInset(for: game))
                        .padding(.trailing, SportCardMetrics.padding.trailing)
                }
            }
            .background {
                // S4/S7 (D-85): your team's card is on the follow tint (its star says it too); no outline, and no live
                // outline (the status says live, S1).
                if followed {
                    RoundedRectangle(cornerRadius: SportCardMetrics.radius, style: .continuous)
                        .fill(Color.pigAccent.opacity(SportSkeletonMetrics.followTint))
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: SportCardMetrics.radius))
        .contextMenu {
            if let flow { SportCardMenu(flow: flow, game: game) }
            if let onPin { Button("Make this the hero", systemImage: "star") { onPin() } }
        }
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    /// `reserve`: the room the mark's icon takes at the trailing edge of the first row, so it never covers the text.
    private func teams(_ drawn: SportFrontText.Drawn, reserve: Bool) -> some View {
        // 176 Codex round 1 (high): every followed side is starred (both, when both teams are followed).
        #if os(tvOS)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true)
        #else
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: false)
        #endif
        return ForEach(Array(game.competitors.prefix(2).enumerated()), id: \.offset) { index, team in
            HStack(spacing: PigSpacing.s) {
                SportBadge(name: team.name, logo: team.cachedLogo, league: game.league, client: client,
                           size: SportCardMetrics.badge)
                if stars.sides.contains(index) {
                    Image(systemName: "star.fill").font(SportCardMetrics.small).foregroundStyle(Color.pigAccentText)
                        .accessibilityLabel(stars.unknown ? "Following" : "Your team")
                }
                Text(team.name).font(SportCardMetrics.team).lineLimit(1)
                Spacer(minLength: 6)
                if let scores = drawn.scores, scores.indices.contains(index) {
                    Text(scores[index]).font(SportCardMetrics.score).pigFigures()
                }
            }
            // both rows keep the room, so the scores stay in one column
            .padding(.trailing, reserve ? SportCardMark.reserved : 0)
            .frame(height: 40)
        }
    }

    private func session(_ drawn: SportFrontText.Drawn, reserve: Bool) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            Text((game.session ?? drawn.kicker).uppercased()).font(SportCardMetrics.kicker).tracking(1.4)
                .foregroundStyle(.secondary).lineLimit(1)
                .padding(.trailing, reserve ? SportCardMark.reserved : 0)
            HStack(spacing: PigSpacing.xs) {
                if game.followed == true {
                    Image(systemName: "star.fill").font(SportCardMetrics.small).foregroundStyle(Color.pigAccentText)
                        .accessibilityLabel("Your team")
                }
                Text(game.title).font(SportCardMetrics.title).lineLimit(1)
            }
            Text([game.status == "scheduled" ? SportFrontText.startLine(game, now: now) : nil,
                  SportFrontText.isNextRound(game) ? nil : game.channels.first?.name].compactMap { $0 }.joined(separator: " · "))
                .font(SportCardMetrics.small).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// The state on the left (live: the red dot and the neutral progress; a result; the start time) and the channel or
    /// the action on the right.
    @ViewBuilder
    private func bottom(_ drawn: SportFrontText.Drawn, live: Bool) -> some View {
        HStack(spacing: PigSpacing.s) {
            if live {
                // #211: the card's clock is short ("Q4 0:17", "OT1 10:00"); the situation is the banner's.
                Circle().fill(Color.pigDanger).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(SportFrontText.cardClock(game, in: front, hidden: hidden, startShown: game.competitors.count != 2)).font(SportCardMetrics.detail.weight(.bold)).pigFigures()
                    .foregroundStyle(Color.pigDanger).lineLimit(1).pigMinimumScale(0.75, size: PigType.caption).layoutPriority(1)
            } else if game.terminal {
                Text(drawn.status).font(SportCardMetrics.detail.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            } else if game.competitors.count == 2 {
                Text(SportFrontText.startLine(game, now: now)).font(SportCardMetrics.detail.weight(.bold))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if game.competitors.count == 2 {
                // Whole words where they fit, else the short ones; a long channel name is cut as a last resort
                ViewThatFits(in: .horizontal) {
                    Text(SportFrontText.channelLine(game)).fixedSize()
                    Text(SportFrontText.shortChannelLine(game)).fixedSize()
                    Text(SportFrontText.shortChannelLine(game)).lineLimit(1)
                }
                .font(SportCardMetrics.detail).foregroundStyle(.secondary)
            } else {
                Text(SportFrontText.actionLabel(game, now: now)).font(SportCardMetrics.small.weight(.bold))
                    .foregroundStyle(Color.pigAccentText).lineLimit(1).fixedSize().layoutPriority(2)
            }
        }
    }
}
