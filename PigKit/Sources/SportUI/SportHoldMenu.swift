import SwiftUI
#if os(iOS)
import UIKit
#endif

// 1.12.1 (FIXES.md items E and F, Mark 17 Dec 2026): a game card's hold menu on the Apple TV and iPad is exactly two rows,
// no section header: "Record" (opens the Record pop-up, where Mark sets extras and quality; "Change recording" once it
// is set to record) and "Choose quality" (when the game is on more than one feed now: the quality-first list of feeds,
// the player's Quality list's words, ✓ on the current one; the pick is kept for the game in `AppModel.chosenFeeds` and
// it plays as Select plays it, through `SportFeeds.pick`). Remind me and a page's own items (Make this the hero) stay
// below. Before, the TV drew a "Record" header row that could not be chosen, then "Record this game" and "More options…"
// (both Record), and 1.12.0 had taken away its only way to pick a feed before playing (Watch another channel). No channel
// pop-up returns. The iPhone keeps its menu until its parity build.

/// The hold menu's rows. Pure; tested (`SportHoldMenuTests`).
nonisolated package enum SportHoldMenu {
    package enum Row: Equatable, Sendable {
        case record
        case changeRecording
        case chooseQuality

        package var title: String {
            switch self {
            case .record: "Record"
            case .changeRecording: "Change recording"
            case .chooseQuality: "Choose quality"
            }
        }

        package var systemImage: String {
            switch self {
            case .record: "record.circle"
            case .changeRecording: "checkmark.circle"
            case .chooseQuality: "dial.medium"
            }
        }

        package var id: String {
            switch self {
            case .record: "record"
            case .changeRecording: "changeRecording"
            case .chooseQuality: "chooseQuality"
            }
        }
    }

    /// Whether a device draws the two-row menu: the Apple TV and the iPad; the iPhone keeps its own.
    package static func twoRows(phone: Bool) -> Bool { !phone }

    /// The rows for a card whose RECORD items (`SportRecordFlow.menuItems`: none once it has ended, or while an earlier
    /// recording of it is being cancelled) are `recordItems` and whose feeds on air now read as `qualityRows`.
    package static func rows(recordItems: [ProgrammeMenuItem], qualityRows: [FeedQualityLabel.Row]) -> [Row] {
        var rows: [Row] = []
        if recordItems.contains(where: { if case .changeRecording = $0 { true } else { false } }) {
            rows.append(.changeRecording)
        } else if recordItems.contains(where: { if case .recordThis = $0 { true } else { false } }) {
            rows.append(.record)
        }
        if FeedQualityLabel.isChoice(qualityRows) { rows.append(.chooseQuality) }
        return rows
    }

    /// The feeds airing the game now (the ones Select could play, `SportFeeds.pick`), best first.
    package static func feedsOnAir(_ event: SportEvent, now: Date) -> [SportEventChannel] {
        event.channels.filter { event.isLive(on: $0, at: now) }
    }

    /// The Choose quality list's rows: quality first, the channel's name under it (no numbers), one per feed on air.
    package static func qualityRows(_ feeds: [SportEventChannel], event: SportEvent) -> [FeedQualityLabel.Row] {
        FeedQualityLabel.rows(feeds.map {
            FeedQualityLabel.Feed(measured: $0.measured, server: $0.quality, channelName: $0.name,
                                  start: event.start(on: $0).timeIntervalSince1970 * 1000)
        })
    }

    /// The feed the ✓ starts on: the one Select would play now (the feed kept for the game, else the best on air).
    package static func current(_ feeds: [SportEventChannel], event: SportEvent, kept: String?, now: Date) -> Int? {
        guard let pick = SportFeeds.pick(event, kept: kept, now: now) else { return nil }
        return feeds.firstIndex { $0.id == pick.feed.id }
    }

    /// The ids a pick is kept under, so the next Select on the game (by its event or its card) plays it.
    package static func keptIDs(event: SportEvent, gameID: String?) -> [String] {
        [event.id, gameID ?? ""].filter { !$0.isEmpty }
    }

    /// Codex 1.12.1 R1/R2: a pick is kept only while its feed still airs the game at `now` (checked as the row is pressed
    /// and again as the play starts, after the card has closed); false: nothing kept, nothing to play (never another feed).
    package static func keep(_ feed: SportEventChannel, event: SportEvent, gameID: String?, now: Date,
                     in chosen: inout [String: String]) -> Bool {
        guard feedsOnAir(event, now: now).contains(where: { $0.id == feed.id }) else { return false }
        PlayerQualityList.keep(feed.id, forEvents: keptIDs(event: event, gameID: gameID), in: &chosen)
        return true
    }
}

// MARK: A hold inside a full list (#429)

// 1.19.0 (#429, FIXES items 11 + 12; pack §3: Back returns to the launching surface): a hold on a game inside a full list
// (All live games, Coming up) opens the hold menu over the list, and the list stays up. A menu action that opens another
// pop-up (Record, Change recording, Choose quality, More options…) still closes the list first (pop-ups never stack:
// `sportMenuGate`), and once that pop-up has gone the list opens again with the held row focused, unless a play took
// over meanwhile (Choose quality's pick) or another list was opened (a Top Shelf link). Actions that act in place
// (Remind me, Record when it's listed) never touch the list. A hold never also fires the row's press: before, a hold
// whose menu had no rows ended as a press, which closed the list.

/// A row's press, as its button style saw it (`SportGameTileStyle`'s `press`). Pure; tested (`SportHoldMenuTests`).
nonisolated package struct SportListPress: Equatable, Sendable {
    /// When the remote's (or the finger's) press began, and when it ended.
    package var began: Date?
    package var ended: Date?

    /// A press held at least this long is a hold (the system's long press), never a press.
    package static let holdTime: TimeInterval = 0.5
    /// An end older than this belongs to an earlier press (one the hold menu took), not the one firing now.
    package static let staleAfter: TimeInterval = 1

    mutating package func note(pressed: Bool, at now: Date) {
        if pressed {
            began = now
            ended = nil
        } else if began != nil {
            ended = now
        }
    }

    /// Whether the row's action runs now: not at the end of a hold. No press seen (VoiceOver, a keyboard), or only an
    /// earlier one: it runs.
    package func fires(now: Date) -> Bool {
        guard let began else { return true }
        let end = ended ?? now
        guard end >= began, now.timeIntervalSince(end) <= Self.staleAfter else { return true }
        return end.timeIntervalSince(began) < Self.holdTime
    }

    /// The row's action is asked to run: whether it may (`fires`), and the press is spent.
    mutating package func take(now: Date) -> Bool {
        let runs = fires(now: now)
        self = SportListPress()
        return runs
    }
}

/// The list waiting to open again once the pop-up a hold-menu action opened has gone. Pure; tested (`SportHoldMenuTests`).
nonisolated struct SportListReturn: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        /// The action's pop-up is still up (or closing, queued, or about to act once closed): look again later.
        case wait
        /// It has gone (or the action opened nothing): open the list again, focus on `row`.
        case reopen
        /// A play took over, or a list is open again: the list stays closed.
        case drop
    }

    /// Which list (`SportHomeList`'s raw value) and the held row's id.
    let list: String
    let row: String

    /// One look: `covered` another pop-up is up, closing, queued or waiting to act once closed; `played` a play started
    /// since the action ran (a player is up, or the playback changed); `listUp` a list has been opened meanwhile.
    func step(covered: Bool, played: Bool, listUp: Bool) -> Step {
        if played || listUp { return .drop }
        return covered ? .wait : .reopen
    }

    /// 1.19.0 Codex R1 (medium): the row a reopened iPad list (All live games, Upcoming) scrolls into view once it has
    /// laid out: the held row (`row`, the page's arrival) when the list shows it; nil: none, the list starts at its top.
    /// The Apple TV moves focus there instead (its lists' default focus).
    static func scrollTarget(_ row: String?, in ids: [String]) -> String? {
        guard let row, ids.contains(row) else { return nil }
        return row
    }

    /// How All live games opens again (`reopen`): with this sport filter (nil: All sports), on `row` (nil: the top).
    enum Reopen: Equatable, Sendable {
        case open(sport: String?, row: String?)
        /// No live games left: the list stays closed.
        case skip
    }

    /// 1.19.0 Codex R2 (medium): All live games reopened against the latest front data, not as it closed (a refresh
    /// while Record or Choose quality was up did not reach the closed list): a sport filter whose games have all ended
    /// goes (All sports), no live games at all keeps the list closed, and a held row that has gone lands on the first.
    /// `sport` the filter it closed with; `available` the sports among its games now (`SportHomeRules.sports`); `rows`
    /// its rows' ids under a filter. Upcoming keeps itself in step (its own filters, an empty state, a gone row's
    /// neighbour), so it reopens on its held row as before.
    func reopen(sport: String?, available: [String], rows: (String?) -> [String]) -> Reopen {
        let all = rows(nil)
        let filter: String?
        switch SportHomeRules.listAfterRefresh(sport: sport, available: available, count: all.count) {
        case .close: return .skip
        case .allSports: filter = nil
        case .keep: filter = sport
        }
        let ids = filter == nil ? all : rows(filter)
        guard let first = ids.first else { return .skip }
        return .open(sport: filter, row: Self.scrollTarget(row, in: ids) ?? first)
    }
}

extension SportHoldMenu {
    /// This device's answer (`twoRows(phone:)`).
    @MainActor package static var twoRowsHere: Bool {
        #if os(tvOS)
        twoRows(phone: false)
        #else
        twoRows(phone: UIDevice.current.userInterfaceIdiom == .phone)
        #endif
    }
}

/// 1.12.1 (item E): the Choose quality card, a pop-up over the page it came from (the TV's cover, the iPad's card host):
/// the kicker Watch (rose), the game, one meta line, then one row per feed on air, quality first, ✓ on the one Select
/// plays now. Choosing keeps that feed for the game and plays it; Back (Menu), a tap outside or Escape closes it.
struct SportQualityCard: View {
    let event: SportEvent
    let app: AppModel
    let browse: BrowseModel
    let clock: Date
    /// Closes the card, then runs the action (the play).
    let play: (@escaping () -> Void) -> Void
    let close: () -> Void
    var gameID: String? = nil
    /// Codex 1.12.1 R2: focus follows the feed (its id), not the row position, so a refresh that drops a row above keeps it.
    @FocusState private var focus: String?

    var body: some View {
        // Codex 1.12.1 R1: the rows follow the clock while the card is open, so a feed that has gone off air leaves the list
        TimelineView(.periodic(from: .now, by: Metrics.refresh)) { context in
            card(now: max(context.date, clock))
        }
    }

    @ViewBuilder
    private func card(now: Date) -> some View {
        let feeds = SportHoldMenu.feedsOnAir(event, now: now)
        let rows = SportHoldMenu.qualityRows(feeds, event: event)
        let current = SportHoldMenu.current(feeds, event: event, kept: app.chosenFeeds[event.id], now: now)
        let ticked = current.flatMap { FeedQualityLabel.tickedRow(rows, chosen: $0) }
        VStack(alignment: .leading, spacing: Metrics.gap) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Watch").font(Metrics.kicker).foregroundStyle(Color.pigAccentText).lineLimit(1)
                Text("Choose quality").font(Metrics.title).accessibilityAddTraits(.isHeader)
                Text(metaLine(now: now)).font(Metrics.meta).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(2)
                    .accessibilityIdentifier("sport.qualityCard.meta")
            }
            // Codex 1.12.1 R1: many feeds or large text scroll inside the card rather than running off it
            let list = VStack(alignment: .leading, spacing: Metrics.rowGap) {
                // Codex 1.12.1 fix check: each row is keyed by its feed, so a refresh that drops a row above keeps the rest
                ForEach(rows.indices.map { (index: $0, row: rows[$0], feed: feeds[rows[$0].copy]) }, id: \.feed.id) { item in
                    feedRow(item.row, index: item.index, feedID: item.feed.id, on: item.index == ticked) { choose(item.feed) }
                }
            }
            ViewThatFits(in: .vertical) {
                list
                ScrollView(.vertical) { list.padding(.vertical, Metrics.scrollRoom) }.scrollClipDisabled()
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(Metrics.padding)
        .frame(maxWidth: Metrics.cardWidth, alignment: .leading)
        #if os(tvOS)
        .frame(width: Metrics.cardWidth, alignment: .leading)
        #endif
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .onExitCommand(perform: close)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pigPopUpBackground()
        #endif
        .defaultFocus($focus, (ticked.map { rows[$0] } ?? rows.first).map { feeds[$0.copy].id })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Choose quality for \(event.title)")
        .accessibilityIdentifier("sport.qualityCard")
    }

    /// "Cricket · Live · ends in 25 min" under the game's title.
    private func metaLine(now: Date) -> String {
        let label = browse.sportFront.labels[event.league].flatMap { $0.isEmpty ? nil : $0 } ?? event.league
        return [event.title, label, SportRows.timing(event, now: now)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func feedRow(_ row: FeedQualityLabel.Row, index: Int, feedID: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Metrics.rowGap) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(row.title).font(Metrics.rowTitle).lineLimit(1)
                        .foregroundStyle(on ? Color.pigAccentText : Color.primary)
                    Text(row.channel).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark").font(Metrics.tick).foregroundStyle(Color.pigAccentText)
                    .opacity(on ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(Metrics.rowInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row,
                                           restingFill: on ? Color.pigSelection : Color.pigRaised))
        #if os(iOS)
        .pigTouchTarget()
        #endif
        .focused($focus, equals: feedID)
        .accessibilityLabel("\(row.title), \(row.channel)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("sport.quality.\(index)")
    }

    /// Keeps the feed for the game, then plays the game as Select does (`SportFeeds.pick` reads the kept feed).
    private func choose(_ feed: SportEventChannel) {
        // Codex 1.12.1 R1: a row pressed just as its feed went off air keeps nothing and plays nothing (the list redraws).
        // R2: checked again as the play starts, after the card has closed; only then is the pick kept. Fix check: the play
        // names that feed (a choice plays alone, as Watch another channel did), so it never starts on another one; a feed
        // gone off air meanwhile plays nothing.
        guard SportHoldMenu.feedsOnAir(event, now: max(Date(), clock)).contains(where: { $0.id == feed.id }) else { return }
        let app = self.app, event = self.event, gameID = self.gameID, clock = self.clock
        play {
            guard SportHoldMenu.keep(feed, event: event, gameID: gameID, now: max(Date(), clock), in: &app.chosenFeeds) else { return }
            app.playSportEvent(event, channel: feed, origin: SportFrontView.origin, withinAiring: true)
        }
    }

    private enum Metrics {
        static let refresh: TimeInterval = 15
        #if os(tvOS)
        static let scrollRoom: CGFloat = 12
        static let cardWidth: CGFloat = 900
        static let padding = EdgeInsets(top: 56, leading: 64, bottom: 52, trailing: 64)
        static let gap: CGFloat = 32
        static let rowGap: CGFloat = 12
        static let rowInsets = EdgeInsets(top: 20, leading: 32, bottom: 20, trailing: 32)
        static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
        static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let meta: Font = .system(size: PigType.cardTitle)
        static let rowTitle: Font = .system(size: PigType.sectionTitle, weight: .semibold)
        static let note: Font = .system(size: PigType.caption)
        static let tick: Font = .system(size: PigType.cardTitle, weight: .bold)
        #else
        static let cardWidth: CGFloat = 480
        static let scrollRoom: CGFloat = 0
        static let padding = EdgeInsets(top: 24, leading: 20, bottom: 24, trailing: 20)
        static let gap: CGFloat = 16
        static let rowGap: CGFloat = PigSpacing.s
        static let rowInsets = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        static let kicker: Font = .caption.weight(.bold)
        static let title: Font = .title3.weight(.heavy)
        static let meta: Font = .subheadline
        static let rowTitle: Font = .body.weight(.semibold)
        static let note: Font = .footnote
        static let tick: Font = .body.weight(.bold)
        #endif
    }
}

// Mac gate (1.20.0): here, not in SportFrontModels.swift, which the contract checks compile without SportHoldMenu.
nonisolated extension SportCardRules {
    /// 1.20.0 (Codex R1 of #384, medium): whether an F1 session tile has a hold menu. Its sections (`hold(watching:…)`),
    /// or, where the menu draws Choose quality (`choosesQuality`: the Apple TV and iPad, with a presenter), the same
    /// quality rows `SportCardMenu` renders from `watching`: a live overrun on two untimed feeds of one channel name (Sky
    /// Sports F1 HD and UHD) is one channel, so no Watch another channel, and its airing has ended, so no RECORD, yet it
    /// has two qualities to choose. A finished session still has none.
    static func tileOffersMenu(watching: SportEvent, recording: SportEvent, finished done: Bool, choosesQuality: Bool,
                               now: Date) -> Bool {
        if hold(watching: watching, recording: recording, finished: done, now: now).offersAnything { return true }
        guard !done, choosesQuality else { return false }
        let feeds = SportHoldMenu.feedsOnAir(watching, now: now)
        return FeedQualityLabel.isChoice(SportHoldMenu.qualityRows(feeds, event: watching))
    }
}
