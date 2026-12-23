import SwiftUI
import ImageIO
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// D-43 (1 Nov, mock-ups V2-Motor-1, V2-Motor-4; B2 8 Dec: under the pills, its weekend's name first): the Motorsport page's content (rules in
// SportMotorModels.swift). Formula 1: five session tiles and a circuit-stats tile with the map, then the starting grid
// (or the last race), the drivers' and the constructors' standings side by side, ten each. MotoGP and Supercars: their
// C-R cards in the tile row. IndyCar and NASCAR: the entry list, the last winner and the next race (C-V `race`).

enum SportMotorMetrics {
    #if os(tvOS)
    static let tileWidth: CGFloat = 262
    /// Wide enough for "Lap record" and "1:17.774" beside the map (they were cut at 400); five 208 pt tiles and this
    /// still take the 1,590 pt the row had.
    static let circuitWidth: CGFloat = 460
    static let map = CGSize(width: 150, height: 96)
    #else
    static let tileWidth: CGFloat = 190
    static let circuitWidth: CGFloat = 320
    static let map = CGSize(width: 110, height: 70)
    #endif
    static var tileSpacing: CGFloat { PigSpacing.m }
}

/// Formula 1 under the banner.
struct SportF1Content: View {
    let app: AppModel
    let browse: BrowseModel
    @ObservedObject private var model: F1PageModel
    /// Observed for a pending "watch when it starts".
    private let appState: AppModel
    @Environment(\.sportPresenter) private var presenter
    /// #345: the session tiles' hold menu (RECORD, Remind me).
    @StateObject private var flow = SportRecordFlow()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sportNarrow) private var narrow
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        _model = ObservedObject(wrappedValue: browse.f1Page)
        self.appState = app
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible { await model.keepFresh() }
        .sportRecordFlow(flow, app: app)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("f1.page")
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let spoilerFree = SportSpoilers.hidden(preference: model.hidesSpoilers, answer: nil, page: pageHidesSpoilers)
        // #280: the page's state; `available: false` is "not available right now" (before, it spun for ever).
        let state = model.state()
        switch state {
        case .loading:
            SportSkeletonPlaceholder()
        case .failed(let failure):
            PigErrorState(failure: failure, retry: { await model.load() }, identifier: "f1.error", schedule: model.schedule)
        case .empty, .emptyStale:
            VStack(alignment: .leading, spacing: SportPageMetrics.spacing) {
                if state.isStale {
                    PigStaleNotice(since: state.staleSince, retry: { await model.load() }, identifier: "f1.stale")
                }
                SportLeagueEmpty(app: app, title: PageWords.noRaceTitle, text: PageWords.noRaceText, identifier: "f1.empty")
            }
        case .content, .stale:
            if let page = model.page, let weekend = page.weekend {
                // Round 50: the F1 skeleton on every screen (phase 3: the iPad and iPhone too) (SportF1Skeleton); a session chip does what its tile did.
                // Round 2 M6: a failed refresh keeps the weekend with its age and Try again.
                if case .stale(let since) = state {
                    PigStaleNotice(since: since, retry: { await model.load() }, identifier: "f1.stale")
                        .padding(.bottom, PigSpacing.s)
                }
                SportF1Skeleton(page: page, weekend: weekend, followed: SportMotorText.followedDrivers(model.preferences),
                                spoilerFree: spoilerFree, now: now) { session in
                    press(session, event: F1PageText.event(session, in: weekend, now: Date()))
                }
            }
        }
    }

    /// #345: what pressing a session does (the game cards' one rule): live plays, before it records, after its recording.
    private func press(_ session: F1Session, event: SportEvent) {
        if SportMotorText.finished(session, now: Date()) {
            SportGamePress.playFinished(gameId: SportMotorText.gameId(session, in: browse.sportFront.front), app: app)
            return
        }
        switch SportCardRules.select(event, now: Date()) {
        case .watch:
            guard let live = SportCardRules.playable(event, now: Date()) else { return }
            if let presenter { presenter.play(live) } else { app.playSportEvent(live) }
        case .record: app.record(event, card: session.card)
        case .recordWhenListed, .playRecording, .playRecordingFromStart, .none: break
        }
    }

    private func lists(_ page: F1Page, spoilerFree: Bool) -> some View {
        let lists = SportMotorText.lists(page, followed: SportMotorText.followedDrivers(model.preferences), spoilerFree: spoilerFree)
        return SportColumns.layout(narrow: narrow, spacing: SportPageMetrics.gap).callAsFunction {
            SportListCard(title: lists.gridTitle ?? "Last race", identifier: "f1.results") {
                if lists.hidden { SportHiddenNote(title: "Scores hidden") }
                else if lists.grid.isEmpty { emptyNote("No results yet.") }
                else { rows(lists.grid) }
            }
            SportListCard(title: "Drivers", identifier: "f1.standings.drivers") {
                if lists.hidden { SportHiddenNote(title: "Scores hidden") }
                else if lists.drivers.isEmpty { emptyNote("No standings yet.") }
                else { rows(lists.drivers) }
            }
            SportListCard(title: "Constructors", identifier: "f1.standings.constructors") {
                if lists.hidden { SportHiddenNote(title: "Scores hidden") }
                else if lists.constructors.isEmpty { emptyNote("No standings yet.") }
                else { rows(lists.constructors) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .tvFocusSection()
    }

    private func rows(_ rows: [SportMotorText.ListRow]) -> some View {
        VStack(spacing: PigSpacing.xxs) {
            ForEach(rows, id: \.pos) { row in
                HStack(spacing: PigSpacing.s) {
                    Text(String(row.pos)).font(SportPageMetrics.rowPos).foregroundStyle(.secondary).pigFigures()
                        .frame(minWidth: 28, alignment: .trailing)
                    RoundedRectangle(cornerRadius: 3).fill(Color(teamHex: row.teamColor) ?? Color.pigBorder).frame(width: 6, height: 22)
                        .accessibilityHidden(true)
                    SportFollowStar(followed: row.followed)
                    Text(row.name).font(SportPageMetrics.rowName).lineLimit(1)
                    Spacer(minLength: 6)
                    if let detail = row.detail, row.points == nil {
                        Text(detail).font(SportPageMetrics.note).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let points = row.points, !points.isEmpty {
                        Text(points).font(SportPageMetrics.rowPos).pigFigures()
                    }
                }
                .frame(minHeight: SportPageMetrics.row)
                .sportFollowedRow(row.followed)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text).font(SportPageMetrics.rowDetail).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
    }
}

/// MotoGP and Supercars: their C-R cards (sessions, or the event weekend) in the session-tile row, nothing invented.
struct SportMotorCardsContent: View {
    let app: AppModel
    let league: String
    let front: SportFront
    let hidden: Bool
    let now: Date
    let client: APIClient?
    let label: String
    /// Apple 115: the cards' long-press RECORD section.
    var flow: SportRecordFlow? = nil
    @Environment(\.sportPresenter) private var presenter

    var body: some View {
        let games = SportMotorText.cardTiles(SportPageRules.games(league: league, in: front))
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text(label).font(SportSectionMetrics.sectionTitle).accessibilityAddTraits(.isHeader)
            if games.isEmpty {
                // #280 (E1): the league's one action, Open the TV Guide (SportLeagueEmpty).
                SportLeagueEmpty(app: app, title: PageWords.nothingSoonTitle, text: PageWords.nothingSoonText(label),
                                 identifier: "sport.league.empty")
            } else {
                HStack(alignment: .top, spacing: SportCardMetrics.spacing) {
                    ForEach(games) { game in
                        SportGameCard(game: game, front: front, hidden: hidden, now: now, client: client,
                                      onSelect: { SportGamePress.select(game, app: app, presenter: presenter) }, flow: flow)
                    }
                }
            }
        }
        .tvFocusSection()
    }
}

/// IndyCar and NASCAR (C-V `race`, V2-Motor-4): the race's entry list (alphabetical, never a running order), the last
/// winner (hidden when spoiler-free) and the next race. No standings, practice or running order: the feed has none.
struct SportRaceContent: View {
    let app: AppModel
    let page: SportEventsPage
    let label: String
    let front: SportFront
    let hidden: Bool
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportNarrow) private var narrow

    var body: some View {
        let event = SportEventsText.focus(page.events)
        let race = SportEventsText.race(page, event: event, spoilerFree: hidden)
        let followed = Set(event?.followed ?? [])
        SportColumns.layout(narrow: narrow, spacing: SportPageMetrics.gap).callAsFunction {
            SportListCard(title: "Entry list",
                          note: race.entries.isEmpty ? nil : "\(race.entries.count) drivers · alphabetical, not a running order",
                          identifier: "sport.race.entries") {
                if !race.entries.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PigSpacing.s, alignment: .leading), count: narrow ? 2 : 3),
                              alignment: .leading, spacing: PigSpacing.xs) {
                        ForEach(race.entries, id: \.self) { name in
                            HStack(spacing: PigSpacing.s) {
                                SportFollowStar(followed: followed.contains(name))
                                Text(name).font(SportPageMetrics.rowName).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: SportPageMetrics.row, alignment: .leading)
                            .sportFollowedRow(followed.contains(name))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: SportPageMetrics.gap) {
                SportListCard(title: "Last race", note: race.lastRace, identifier: "sport.race.last") {
                    if hidden {
                        Label("Winner hidden", systemImage: "eye.slash").font(SportPageMetrics.rowName).foregroundStyle(.secondary)
                    } else if let winner = race.lastWinner {
                        Text("Won by \(winner)").font(SportPageMetrics.tileTitle)
                    } else {
                        Text("No race yet this season.").font(SportPageMetrics.rowDetail).foregroundStyle(.secondary)
                    }
                }
                SportListCard(title: "Next race", note: SportMotorText.nextLine(race.next), identifier: "sport.race.next",
                              action: { open(race.next) }) {
                    Text(race.next?.name ?? "No race scheduled").font(SportPageMetrics.tileTitle).lineLimit(2)
                }
            }
            .sportSideWidth(560, narrow: narrow)
        }
        .fixedSize(horizontal: false, vertical: true)
        .tvFocusSection()
    }

    /// The next race's C-R card, when the front page has it: its details (Remind me, Record).
    private func open(_ next: SportEventsPage.Next?) {
        guard let next else { return }
        let card = front.games.first { $0.league == page.league && ($0.title == next.name || $0.start == next.start) }
        SportCardActions.select(card: card, event: nil, app: app, presenter: presenter)
    }
}
