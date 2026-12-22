import SwiftUI
import PigBase
import PigState
import PlayerUI
import SportCore

// Round 50 (9 Dec 2026, board R50TvUFC): a fight league (UFC) in the sport skeleton. The strip: the week's events (the
// server's `periods`, else the answer's events; the event shown selected). The main area: the event's main card and its
// prelims as two columns of 116 pt bout rows (weight class above the names; the winner's rose tick; spoiler-free, "–"),
// past five a column keeps four and "All N bouts ›" (rule 47). The side: the event's facts (where, when, how many
// bouts) and the early prelims. Rules: SportFightSkeletonRules (tests `SportSkeletonTests`).

nonisolated enum SportFightSkeletonRules {
    static func phase(_ status: String) -> SportSkeletonText.Phase {
        if SportEventsText.ongoing.contains(status) { return .live }
        return ["finished", "done", "final", "post", "cancelled", "postponed"].contains(status) ? .finished : .upcoming
    }

    /// The strip: the server's periods, else one chip per event (the focus event selected).
    static func periods(_ page: SportEventsPage, chosen: String?) -> [SportPeriod] {
        if let server = page.skeleton.periods, !server.isEmpty {
            guard let chosen, server.contains(where: { $0.key == chosen }) else { return Array(server.prefix(SportSkeletonMetrics.chips)) }
            return Array(server.prefix(SportSkeletonMetrics.chips)).map { var p = $0; p.selected = p.key == chosen; return p }
        }
        let focus = SportEventsText.focus(page.events)?.id
        let events = page.events.sorted { $0.start < $1.start }
        let sources = events.map { event in
            SportSkeletonText.PeriodSource(key: event.id, label: event.name,
                                           phases: event.bouts.isEmpty ? [phase(event.status)] : event.bouts.map { phase($0.status) },
                                           starts: [event.start], current: event.id == focus,
                                           recs: [event.rec] + event.bouts.map(\.rec))
        }
        return SportSkeletonText.periods(from: sources, selected: chosen)
    }

    static func event(_ page: SportEventsPage, periods: [SportPeriod]) -> SportEventsEvent? {
        // M4 (C-AA): the server's chips are one event's card parts; the event is `periodEvent`.
        if page.skeleton.periods?.isEmpty == false {
            if let id = page.periodEvent, let hit = page.events.first(where: { $0.id == id }) { return hit }
            return SportEventsText.focus(page.events)
        }
        if let selected = SportSkeletonText.selected(periods), let hit = page.events.first(where: { $0.id == selected.key }) { return hit }
        return SportEventsText.focus(page.events)
    }

    /// M4: the server's part keys (C-AA `periods[].key`, each bout's `part`).
    static let partKeys = ["early", "prelims", "main"]

    /// M4: the part chip chosen (the server's periods), else nil (one chip per event, an older server).
    static func part(_ page: SportEventsPage, periods: [SportPeriod]) -> String? {
        guard page.skeleton.periods?.isEmpty == false, let key = SportSkeletonText.selected(periods)?.key,
              partKeys.contains(key) else { return nil }
        return key
    }

    /// M4: the main area's two columns: the chosen part's bouts first, then its neighbour.
    static func columns(_ event: SportEventsEvent, part: String?) -> [(title: String, bouts: [FightBout], id: String)] {
        let cards = cards(event)
        let main = (title: "Main card", bouts: cards.main, id: "main")
        let prelims = (title: "Prelims", bouts: cards.prelims, id: "prelims")
        let early = (title: "Early prelims", bouts: cards.early, id: "early")
        switch part {
        case "prelims": return [prelims, cards.early.isEmpty ? main : early]
        case "early": return [early, prelims]
        default: return [main, prelims]
        }
    }

    /// The early prelims (the server's `card: "early"`), the prelims, and the main card in running order.
    static func cards(_ event: SportEventsEvent) -> (main: [FightBout], prelims: [FightBout], early: [FightBout]) {
        (event.bouts.filter { $0.card == "main" || ($0.card != "prelims" && $0.card != "early") },
         event.bouts.filter { $0.card == "prelims" }, event.bouts.filter { $0.card == "early" })
    }

    /// A bout's status column: live in red; finished, the method's round and clock (spoiler-free, "–"); before, its
    /// start or "Main event".
    static func status(_ bout: FightBout, isMainEvent: Bool, hidden: Bool, now: Date, calendar: Calendar = .current) -> SportSkeletonStatus {
        switch phase(bout.status) {
        case .live: return SportSkeletonStatus(text: "Live", tone: .live)
        case .finished:
            guard !hidden else { return SportSkeletonStatus(text: "–", tone: .finished, detail: "Finished") }
            let result = bout.result.map { r in [r.round.map { "R\($0)" }, r.clock].compactMap { $0 }.joined(separator: " ") }
            return SportSkeletonStatus(text: (result?.isEmpty == false ? result : nil) ?? "Finished", tone: .finished,
                                       detail: result?.isEmpty == false ? "Finished" : nil)
        case .upcoming:
            if isMainEvent { return SportSkeletonStatus(text: "Main event", tone: .upcoming,
                                                        detail: bout.start.map { SportSkeletonText.when($0, now: now, calendar: calendar) }) }
            return SportSkeletonStatus(text: bout.start.map { SportSkeletonText.when($0, now: now, calendar: calendar) } ?? "To come",
                                       tone: .upcoming)
        }
    }
}

/// The fight skeleton (tvOS today; iPad and iPhone in phase 3).
struct SportFightSkeleton: View {
    let page: SportEventsPage
    var sport = ""
    let league: String
    let label: String
    let hidden: Bool
    let now: Date
    let client: APIClient?
    @ObservedObject var navigation: SportNavigation
    @FocusState private var focus: SportFocusKey?
    @Environment(\.sportShape) private var shape
    @State private var opened = false
    /// 1.8.0 C: the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var padPage
    /// 1.8.0 C8: the event's bouts as a card (iPad).
    @State private var padList = false

    var body: some View {
        let periods = SportFightSkeletonRules.periods(page, chosen: navigation.periods[league])
        if let event = SportFightSkeletonRules.event(page, periods: periods) {
            let cards = SportFightSkeletonRules.cards(event)
            let part = SportFightSkeletonRules.part(page, periods: periods)
            let columns = SportFightSkeletonRules.columns(event, part: part)
            let place = [event.venue?.name, event.venue?.city].compactMap { $0 }.joined(separator: ", ")
            SportSkeletonLayout {
                SportStrip(title: label, detail: place.isEmpty ? nil : place, eventID: event.id,
                           eventDone: SportEventsSkeletonRules.phase(event.status) == .finished, periods: periods, selected: part ?? event.id, now: now,
                           focus: $focus) { period in navigation.periods[league] = period.key }
                SportHeadingLine(title: event.name, identifier: "sport.fight.heading")
                    .padding(.top, SportSkeletonMetrics.gapAbove)
                SportTwoColumns {
                    column(columns[0].title, columns[0].bouts, event: event,
                           mainEvent: columns[0].id == "main" ? cards.main.last?.id : nil, id: columns[0].id)
                } right: {
                    column(columns[1].title, columns[1].bouts, event: event,
                           mainEvent: columns[1].id == "main" ? cards.main.last?.id : nil, id: columns[1].id)
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
            } side: {
                SportHeadingLine(title: "Event", identifier: "sport.fight.facts.heading")
                facts(event)
                    .padding(.top, SportSkeletonMetrics.stripGap)
                if !cards.early.isEmpty && !columns.contains(where: { $0.id == "early" }) {
                    SportHeadingLine(title: "Early prelims").padding(.top, SportSkeletonMetrics.gapAbove)
                    SportSkeletonCard {
                        ForEach(Array(cards.early.prefix(3).enumerated()), id: \.element.id) { offset, bout in
                            if offset > 0 { SportRowLine() }
                            row(bout, event: event, mainEvent: nil)
                        }
                    }
                    .padding(.top, SportSkeletonMetrics.stripGap)
                    .accessibilityIdentifier("sport.fight.early")
                }
            }
            .sportPadListCover(isPresented: $padList) {
                #if os(tvOS)
                // 1.12.0 (item 9, Q3 A): the TV's bouts as a card in columns (live first, then running order, across).
                SportTVListCard(kicker: event.name, title: SportSkeletonText.moreLabel(event.bouts.count, noun: "bouts"),
                                items: cards.early + cards.prelims + cards.main,
                                live: { SportFightSkeletonRules.phase($0.status) == .live },
                                upcoming: { SportFightSkeletonRules.phase($0.status) == .upcoming }, start: { _ in 0 }) { bout in
                    row(bout, event: event, mainEvent: cards.main.last?.id, inCard: true)
                }
                .environment(\.sportShape, shape)
                #else
                SportPadListCard(title: event.name, items: cards.early + cards.prelims + cards.main,
                                 rowHeight: CGFloat(SportPadPageLayout.gameRow), close: { padList = false }) { bout in
                    row(bout, event: event, mainEvent: cards.main.last?.id)
                }
                .environment(\.sportPadPage, padPage)
                .environment(\.sportShape, shape)
                #endif
            }
            .task(id: event.id) {
                guard !opened else { return }
                try? await Task.sleep(for: .milliseconds(250))
                opened = true
                // N4: the live bout, else the followed fighter's next, else the first; never a chip.
                if let id = SportSkeletonText.arrival(event.bouts, id: \.id, key: { bout in
                    SportSkeletonText.PickKey(start: 0, followed: bout.fighters.contains { SportEventsText.followed($0.name, in: event) },
                                              phase: SportFightSkeletonRules.phase(bout.status))
                }) { focus = .row(id) }
            }
        } else {
            SportSkeletonLayout {
                SportHeadingLine(title: PageWords.offSeasonTitle(label), identifier: "sport.league.empty")
            } side: {
                EmptyView()
            }
        }
    }

    private func column(_ title: String, _ bouts: [FightBout], event: SportEventsEvent, mainEvent: String?, id: String) -> some View {
        let slots = shape.rowsPerColumn
        // Running order: the main card ends with the main event.
        // 1.8.0 C8: on the iPad every slot is a bout and "All N bouts ›" is a link below the column.
        let shown = bouts.count > slots ? Array(bouts.suffix(padPage == nil ? slots - 1 : slots)) : bouts
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(SportSkeletonType.note).foregroundStyle(Color.pigSecondary)
                .frame(height: SportSkeletonMetrics.headingHeight, alignment: .bottomLeading)
                .accessibilityAddTraits(.isHeader)
            if bouts.isEmpty {
                SportSkeletonNote(text: "No bouts listed.")
            } else {
                SportSkeletonCard {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { offset, bout in
                        if offset > 0 { SportRowLine() }
                        row(bout, event: event, mainEvent: mainEvent)
                    }
                    if shown.count < bouts.count && padPage == nil {
                        SportRowLine()
                        Button {
                            // 1.12.0 (item 9, Q3 A): on the TV the row slot opens the bouts as a card; over ~45 a page.
                            if SportListCardRules.opensOnTV(event.bouts.count) { padList = true; return }
                            navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .bouts, event: event.id)))
                        } label: {
                            SportMoreRowLabel(text: SportSkeletonText.moreLabel(event.bouts.count, noun: "bouts"))
                        }
                        .sportRowButton()
                        .focused($focus, equals: .more(id))
                        .accessibilityIdentifier("sport.fight.\(id).all")
                    }
                }
                if shown.count < bouts.count && padPage != nil {
                    SportPadAllLink(text: SportSkeletonText.moreLabel(event.bouts.count, noun: "bouts"),
                                    identifier: "sport.fight.\(id).all") { padList = true }
                        .padding(.top, CGFloat(SportPadPageLayout.gap))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.fight.\(id)")
    }

    /// `inCard`: 1.12.0 (item 9), a row in the TV's list card, with its own focus key (never the page's row under it).
    private func row(_ bout: FightBout, event: SportEventsEvent, mainEvent: String?, inCard: Bool = false) -> some View {
        let winner = SportEventsText.winner(bout, spoilerFree: hidden)
        let sides = bout.fighters.enumerated().map { index, fighter in
            SportSkeletonSide(name: fighter.name, followed: SportEventsText.followed(fighter.name, in: event),
                              dimmed: winner != nil && winner != index, tick: winner == index, badge: false)
        }
        let status = SportFightSkeletonRules.status(bout, isMainEvent: bout.id == mainEvent, hidden: hidden, now: now)
        return SportSkeletonRowLabel(sides: sides, league: league, status: status, rec: bout.rec, kicker: bout.weightClass,
                                     client: client)
            .sportDisplayRow()
            .focused($focus, equals: .row(inCard ? SportListCardRules.cardKey(bout.id) : bout.id))
        .accessibilityIdentifier("sport.bout.\(bout.id)")
    }

    private func facts(_ event: SportEventsEvent) -> some View {
        let lines: [(String, String)] = [
            ("Where", [event.venue?.name, event.venue?.city, event.venue?.country].compactMap { $0 }.joined(separator: ", ")),
            ("When", SportSkeletonText.when(event.start, now: now)),
            ("Bouts", "\(event.bouts.count)"),
        ].filter { !$0.1.isEmpty }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { offset, line in
                if offset > 0 { SportRowLine() }
                HStack(spacing: PigSpacing.s) {
                    Text(line.0).font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary)
                    Spacer(minLength: PigSpacing.s)
                    Text(line.1).font(SportSkeletonType.table).lineLimit(1).pigFigures()
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: SportSkeletonMetrics.listRow)
            }
        }
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sport.fight.facts")
    }
}
