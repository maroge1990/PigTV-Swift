import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// Round 50 (9 Dec 2026, boards R50TvTennis, R50TvGolf): tennis and golf in the sport skeleton, and the full-list screens of
// the event pages (rule 51: golf's whole field, a fight night's bouts, a tennis event's matches). Tennis: the strip is
// the event's rounds with short labels (Qualifying, R1, Round 2, Quarters, Semis, Final, Other), the main area the
// selected round and the one before it as two columns, the side its draw. Golf: the strip is R1–R4, the main area one
// wide leaderboard (nine and "All 78 players ›"), the side This week and Next; between events, the last final board
// (rules 45, 49). The server's `periods` and `periodEvent` win when sent (C-AA as built). Rules: SportEventsSkeletonRules
// (tests `SportSkeletonTests`).

nonisolated enum SportEventsSkeletonRules {
    // MARK: The event

    /// The event the strip belongs to: the server's `periodEvent`, else the focus event (live, next, latest).
    static func event(_ page: SportEventsPage) -> SportEventsEvent? {
        if let id = page.periodEvent, let hit = page.events.first(where: { $0.id == id }) { return hit }
        return SportEventsText.focus(page.events)
    }

    static func phase(_ status: String) -> SportSkeletonText.Phase { SportFightSkeletonRules.phase(status) }

    /// H3: the event's action word from its C-R card: "Watch" while on, "Record" before it; nil once over.
    static func eventAction(_ card: SportsGame, now: Date) -> String? {
        let word = SportFrontText.actionLabel(card, now: now)
        return word.isEmpty ? nil : word
    }

    /// Round 2 H2: what the event header's button does: the C-R card's Watch or Record, or a finished event's recording.
    enum EventPress: Equatable, Sendable {
        case card(SportsGame)
        /// Play the event's recording (by its C-R card id), chosen again from a fresh list at the press.
        case recording(String)
    }

    struct EventAction: Equatable, Sendable {
        let word: String
        let press: EventPress
    }

    /// Round 2 H2: the header's action from the event page's state and the front card's, either of which may lag: once
    /// either knows the event is over (the page's status, or the card's), its recording by the event's id ("Watch",
    /// the recording), else nothing; never the card's channel, which may still be airing the coverage after it (a
    /// spoiler). Before that, the card's Watch (on now) or Record (before it).
    static func eventAction(card: SportsGame?, eventID: String, eventDone: Bool, now: Date,
                            recordings: [Recording]) -> EventAction? {
        if eventDone || card?.terminal == true {
            guard SportCardRules.recording(ofGameId: eventID, in: recordings) != nil else { return nil }
            return EventAction(word: "Watch", press: .recording(eventID))
        }
        guard let card, let word = eventAction(card, now: now) else { return nil }
        return EventAction(word: word, press: .card(card))
    }

    /// C-AA (rule 12): while results are hidden (the account, the page's spoiler, the event's own `hidden` or the
    /// server's `resultsWithheld`), no set, no winner, and a match is nameless unless its round is affirmatively the
    /// draw's opening round (its players say who won before), whatever the answer holds (an older C-V server, a cached
    /// answer). The main view and the full list draw this one page.
    static func sanitised(_ page: SportEventsPage, hidden: Bool) -> SportEventsPage {
        var page = page
        let pageHides = hidden || page.skeleton.spoiler?.hidden == true
        page.events = page.events.map { event in
            guard pageHides || event.hidesResults else { return event }
            var event = event
            // A bout's winner and result too (a withheld fight night).
            event.bouts = event.bouts.map { bout in
                var bout = bout
                bout.result = nil
                bout.fighters = bout.fighters.map { var f = $0; f.winner = nil; return f }
                return bout
            }
            let qualifiers = qualifierNames(event)
            event.matches = event.matches.map { match in
                var match = match
                match.sets = nil
                match.players = match.players.map { player in
                    var player = player
                    player.winner = nil
                    if !keepsName(player, round: match.round, qualifiers: qualifiers) {
                        player.name = nil; player.seed = nil; player.country = nil; player.entry = nil
                    }
                    return player
                }
                return match
            }
            return event
        }
        return page
    }

    /// Round 2 H1, the server's rule after Codex's review (defence in depth for any answer): while results are withheld
    /// a player keeps their name only in an opening round known by its name, never by its place in the payload:
    /// qualifying's first round, every name; a main-draw first round ("Round 1", "1st Round", "First Round", "Round
    /// Robin"), only a player who is seeded or has an explicit DA, WC, SE or PR entry, has no Q or LL entry, and plays no
    /// qualifying round in this answer (a pair, neither partner). Every other name is TBD, whatever the qualifying state.
    static let mainOpeningRounds: Set<String> = ["round 1", "1st round", "first round", "round robin"]
    static let qualifyingOpeningRounds: Set<String> = ["qualifying 1st round", "qualifying round 1", "qualifying first round"]
    static let directEntries: Set<String> = ["DA", "WC", "SE", "PR"]

    static func roundWords(_ name: String?) -> String? {
        name.map { $0.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") }
    }

    static func isOpeningRound(_ name: String?) -> Bool {
        guard let words = roundWords(name) else { return false }
        return mainOpeningRounds.contains(words) || qualifyingOpeningRounds.contains(words)
    }

    static func keepsName(_ player: TennisMatch.Player, round: String?, qualifiers: Set<String>) -> Bool {
        guard let words = roundWords(round), let name = player.name else { return false }
        if qualifyingOpeningRounds.contains(words) { return true }
        guard mainOpeningRounds.contains(words) else { return false }
        let entry = player.entry?.uppercased()
        if entry == "Q" || entry == "LL" { return false }
        guard player.seed != nil || entry.map(directEntries.contains) == true else { return false }
        return !partners(name).contains { qualifiers.contains($0) }
    }

    /// The names of everyone in a qualifying round of this answer (each partner of a pair).
    static func qualifierNames(_ event: SportEventsEvent) -> Set<String> {
        var names = Set<String>()
        for match in event.matches where roundWords(match.round)?.hasPrefix("qualif") == true {
            for player in match.players { if let name = player.name { names.formUnion(partners(name)) } }
        }
        return names
    }

    static func partners(_ name: String) -> [String] {
        name.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Tennis

    /// A round's short label for a chip (rules 32, 42: never cut): "Quarterfinal" → "Quarters", "Semifinal" → "Semis",
    /// "Round of 16" → "R16", "Round 1" → "R1", any qualifying round → "Qualifying"; unknown → "Other".
    static func shortRound(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return "Other" }
        let lower = name.lowercased()
        if lower.hasPrefix("qualif") { return "Qualifying" }
        if lower.hasPrefix("quarter") { return "Quarters" }
        if lower.hasPrefix("semi") { return "Semis" }
        if lower == "final" || lower == "finals" { return "Final" }
        if lower.hasPrefix("round of "), let n = lower.split(separator: " ").last { return "R\(n)" }
        if lower.hasPrefix("round "), let n = lower.split(separator: " ").last, Int(n) != nil { return "R\(n)" }
        return "Other"
    }

    /// The rounds' order on the strip.
    static func roundOrder(_ short: String) -> Int {
        switch short {
        case "Qualifying": return 0
        case "Quarters": return 200
        case "Semis": return 300
        case "Final": return 400
        case "Other": return 500
        default:
            let n = Int(short.dropFirst()) ?? 0
            // R1 R2 R3 before R16, R32, R64 in their own order (R128 first).
            return n <= 8 ? 10 + n : 100 - n / 8
        }
    }

    /// M6 (C-AA): a match's round key: its raw round name (the server's period key), "Other" without one.
    static func roundKey(_ match: TennisMatch) -> String { match.round ?? "Other" }

    /// M6: the event's rounds in draw order (the draws' own rounds, qualifying first), unknown names after by kind.
    static func roundRank(_ key: String, in event: SportEventsEvent) -> Int {
        var order: [String] = []
        for draw in event.draws { for round in draw.rounds where !order.contains(round.name) { order.append(round.name) } }
        if let index = order.firstIndex(of: key) { return index }
        return order.count + roundOrder(shortRound(key == "Other" ? nil : key))
    }

    /// The strip for a tennis event: the server's periods, else its matches' rounds in order.
    static func tennisPeriods(_ page: SportEventsPage, event: SportEventsEvent, chosen: String?) -> [SportPeriod] {
        if let server = page.skeleton.periods, !server.isEmpty { return serverPeriods(server, chosen: chosen) }
        let groups = Dictionary(grouping: event.matches, by: roundKey)
        let keys = groups.keys.sorted { roundRank($0, in: event) < roundRank($1, in: event) }
        let current = keys.last { key in groups[key]?.contains { phase($0.status) == .live } == true }
            ?? keys.last { key in groups[key]?.contains { phase($0.status) == .finished } == true } ?? keys.first
        let sources = keys.map { key in
            let matches = groups[key] ?? []
            return SportSkeletonText.PeriodSource(key: key, label: shortRound(key == "Other" ? nil : key), phases: matches.map { phase($0.status) },
                                                  starts: matches.map(\.start), current: key == current, recs: matches.map(\.rec))
        }
        return SportSkeletonText.periods(from: sources, selected: chosen)
    }

    /// M6, M7: the full list's matches: the round's (by its raw key) when opened on one, else every match by draw order.
    static func fullMatches(_ event: SportEventsEvent, round: String?) -> [TennisMatch] {
        let scoped = round.map { key in event.matches.filter { roundKey($0) == key } } ?? event.matches
        return scoped.sorted {
            let (a, b) = (roundRank(roundKey($0), in: event), roundRank(roundKey($1), in: event))
            return a != b ? a < b : $0.start < $1.start
        }
    }

    /// The selected round's matches and the round before it (by the strip's order).
    static func tennisRounds(_ event: SportEventsEvent, periods: [SportPeriod]) -> (current: [TennisMatch], label: String,
                                                                                   previous: [TennisMatch], previousLabel: String?,
                                                                                   key: String) {
        let groups = Dictionary(grouping: event.matches, by: roundKey)
        let selected = SportSkeletonText.selected(periods)
        // The chip's key is the raw round (C-AA); an older chip's short label still finds its round.
        let key = selected.map { chip in
            groups[chip.key] != nil ? chip.key : groups.keys.first { shortRound($0) == shortRound(chip.label) } ?? chip.key
        } ?? "Other"
        let keys = groups.keys.sorted { roundRank($0, in: event) < roundRank($1, in: event) }
        let before = keys.last { roundRank($0, in: event) < roundRank(key, in: event) }
        let sort: ([TennisMatch]) -> [TennisMatch] = { $0.sorted { $0.start < $1.start } }
        return (sort(groups[key] ?? []), selected?.label ?? shortRound(key), sort(before.flatMap { groups[$0] } ?? []),
                before.map { shortRound($0 == "Other" ? nil : $0) }, key)
    }

    /// A match's row status: live red; finished, "Finished" grey; before, its start.
    static func matchStatus(_ match: TennisMatch, hidden: Bool, now: Date, calendar: Calendar = .current) -> SportSkeletonStatus {
        switch phase(match.status) {
        case .live: return SportSkeletonStatus(text: "Live", tone: .live, detail: match.court)
        case .finished: return SportSkeletonStatus(text: "Finished", tone: .finished, detail: match.court)
        case .upcoming: return SportSkeletonStatus(text: SportSkeletonText.when(match.start, now: now, calendar: calendar),
                                                   tone: .upcoming, detail: match.court)
        }
    }

    // MARK: Golf

    /// R1–R4: the server's periods (keys r1–r4), else from the event's round: before it finished, it live (while the
    /// event is), after it to come; a finished event's four all finished.
    static func golfPeriods(_ page: SportEventsPage, event: SportEventsEvent, chosen: String?) -> [SportPeriod] {
        if let server = page.skeleton.periods, !server.isEmpty { return serverPeriods(server, chosen: chosen) }
        let round = event.round ?? 0
        let eventPhase = phase(event.status)
        let selectedKey = chosen ?? (round > 0 ? "r\(round)" : "r1")
        return (1...4).map { n in
            let state: SportPeriod.State
            switch eventPhase {
            case .finished: state = .finished
            case .upcoming: state = .upcoming
            case .live: state = n < round ? .finished : n == round ? .live : .upcoming
            }
            let start = n == 1 ? event.start : nil
            return SportPeriod(key: "r\(n)", label: "R\(n)", state: state, start: start, selected: "r\(n)" == selectedKey)
        }
    }

    /// M8: the iPhone's one score column: the chosen round's (r1–r4 → 1–4), else to par (0).
    static func golfPhoneColumn(_ periods: [SportPeriod]) -> Int {
        guard let key = SportSkeletonText.selected(periods)?.key, key.hasPrefix("r"), let n = Int(key.dropFirst()), (1...4).contains(n)
        else { return 0 }
        return n
    }

    /// The golf table's column heads, by value index.
    static let golfHeads = ["To par", "R1", "R2", "R3", "R4"]

    /// A golf row's values: to par (true minus), then each round's score.
    static func golfLine(_ row: GolfRow, followed: Bool, index: Int) -> SportTableLine {
        SportTableLine(id: "\(index)-\(row.name)", place: row.pos ?? row.status?.uppercased() ?? "–", name: row.name,
                       values: [SportSkeletonText.signed(row.toPar) ?? "–"] + (0..<4).map { i in
                           i < row.rounds.count ? row.rounds[i].map(String.init) ?? "–" : "–"
                       },
                       followed: followed)
    }

    // MARK: Shared

    static func serverPeriods(_ server: [SportPeriod], chosen: String?) -> [SportPeriod] {
        let shown = Array(server.prefix(SportSkeletonMetrics.chips))
        guard let chosen, shown.contains(where: { $0.key == chosen }) else { return shown }
        return shown.map { var p = $0; p.selected = p.key == chosen; return p }
    }

    /// The fields' noun for "All N …".
    static let players = "players"

    /// Round 2 M3: the event a full list draws: the one it was opened on (by id) whatever the refreshed answer's focus
    /// is; that event gone from the answer, unavailable; a list opened with no event (an older route), the page's.
    enum ListEvent: Equatable, Sendable { case event(SportEventsEvent), unavailable, none }

    static func listEvent(_ page: SportEventsPage, eventID: String?) -> ListEvent {
        if let eventID { return page.events.first { $0.id == eventID }.map(ListEvent.event) ?? .unavailable }
        return event(page).map(ListEvent.event) ?? ListEvent.none
    }

    static let listGone = "This event is no longer listed."
}

// MARK: Tennis

struct SportTennisSkeleton: View {
    let page: SportEventsPage
    let sport: String
    let league: String
    let label: String
    let hidden: Bool
    let now: Date
    let select: (SportPeriod) -> Void
    @ObservedObject var navigation: SportNavigation
    @FocusState private var focus: SportFocusKey?
    @Environment(\.sportShape) private var shape
    @State private var opened = false
    /// 1.8.0 C: the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var padPage
    /// 1.8.0 C8: the round whose full list shows as a card (iPad).
    @State private var padList: PadList?

    /// Which round the card lists, resolved from the page's current (sanitised) answer each time it draws, never a copy
    /// taken when it opened (Codex round 2: a copy kept results the page had since withheld).
    struct PadList: Identifiable {
        let title: String
        /// The event and round the card was opened on (Codex fix check: a column can hold another round after a refresh).
        let eventID: String
        let round: String?
        /// 1.12.0 (item 9): the TV card's title under the event's kicker ("All 32 Round 1 matches").
        var all: String = ""
        var id: String { title }
    }

    /// The card's matches from the current answer: the round it was opened on, in the event it was opened on, else none
    /// (the card then closes).
    private func padMatches(_ list: PadList?, event: SportEventsEvent,
                            rounds: (current: [TennisMatch], label: String, previous: [TennisMatch],
                                     previousLabel: String?, key: String)) -> [TennisMatch] {
        guard let list, list.eventID == event.id else { return [] }
        if rounds.key == list.round { return rounds.current }
        if rounds.previous.first.map(SportEventsSkeletonRules.roundKey) == list.round { return rounds.previous }
        return []
    }

    var body: some View {
        if let event = SportEventsSkeletonRules.event(page) {
            let periods = SportEventsSkeletonRules.tennisPeriods(page, event: event, chosen: navigation.periods[league])
            let rounds = SportEventsSkeletonRules.tennisRounds(event, periods: periods)
            let place = [event.venue?.name, event.venue?.city].compactMap { $0 }.joined(separator: ", ")
            SportSkeletonLayout {
                SportStrip(title: event.name, detail: place.isEmpty ? nil : place, eventID: event.id,
                           eventDone: SportEventsSkeletonRules.phase(event.status) == .finished, periods: periods,
                           selected: periods.first(where: \.selected)?.key, now: now, focus: $focus) { period in
                    navigation.periods[league] = period.key
                    select(period)
                }
                SportHeadingLine(title: rounds.label, identifier: "sport.tennis.heading")
                    .padding(.top, SportSkeletonMetrics.gapAbove)
                SportTwoColumns {
                    column(rounds.label, rounds.current, event: event, id: "current", round: rounds.key)
                } right: {
                    if let previous = rounds.previousLabel {
                        column(previous, rounds.previous, event: event, id: "previous", round: rounds.previous.first.map(SportEventsSkeletonRules.roundKey))
                    }
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
            } side: {
                SportHeadingLine(title: "Draw", note: event.draws.first?.name, identifier: "sport.tennis.draw.heading")
                draw(event).padding(.top, SportSkeletonMetrics.stripGap)
            }
            .sportPadListCover(isPresented: Binding(get: { padList != nil }, set: { if !$0 { padList = nil } })) {
                #if os(tvOS)
                // 1.12.0 (item 9, Q3 A): the TV's round as a card in columns (live first, across).
                SportTVListCard(kicker: event.name, title: padList?.all ?? "",
                                items: padMatches(padList, event: event, rounds: rounds).sorted { $0.start < $1.start },
                                live: { SportEventsSkeletonRules.phase($0.status) == .live },
                                upcoming: { SportEventsSkeletonRules.phase($0.status) == .upcoming }, start: { $0.start }) { match in
                    SportTennisRow(match: match, event: event, hidden: hidden, now: now)
                }
                .environment(\.sportShape, shape)
                #else
                SportPadListCard(title: padList?.title ?? "",
                                 items: padMatches(padList, event: event, rounds: rounds).sorted { $0.start < $1.start },
                                 rowHeight: CGFloat(SportPadPageLayout.gameRow), close: { padList = nil }) { match in
                    SportTennisRow(match: match, event: event, hidden: hidden, now: now)
                }
                .environment(\.sportPadPage, padPage)
                .environment(\.sportShape, shape)
                #endif
            }
            .onChange(of: padList != nil && padMatches(padList, event: event, rounds: rounds).isEmpty) { _, gone in
                if gone { padList = nil }
            }
            .task(id: event.id) {
                guard !opened else { return }
                try? await Task.sleep(for: .milliseconds(250))
                opened = true
                // N4: the live match, else the followed player's next, else the first row; never a chip.
                if let id = SportSkeletonText.arrival(rounds.current.sorted { $0.start < $1.start }, id: \.id, key: { match in
                    SportSkeletonText.PickKey(start: match.start, followed: match.players.contains { SportEventsText.followed($0.name, in: event) },
                                              phase: SportEventsSkeletonRules.phase(match.status))
                }) { focus = .row(id) }
            }
        } else {
            SportSkeletonLayout {
                SportHeadingLine(title: PageWords.offSeasonTitle(label), identifier: "sport.league.empty")
            } side: { EmptyView() }
        }
    }

    private func column(_ title: String, _ matches: [TennisMatch], event: SportEventsEvent, id: String, round: String?) -> some View {
        let slots = shape.rowsPerColumn
        // 1.8.0 C8: on the iPad every slot is a match and "All N … matches ›" is a link below the column.
        let trimmed = SportSkeletonText.pick(matches, slots: slots, link: padPage != nil) {
            SportSkeletonText.PickKey(start: $0.start, followed: $0.players.contains { SportEventsText.followed($0.name, in: event) },
                                      phase: SportEventsSkeletonRules.phase($0.status))
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(SportSkeletonType.note).foregroundStyle(Color.pigSecondary)
                .frame(height: SportSkeletonMetrics.headingHeight, alignment: .bottomLeading)
                .accessibilityAddTraits(.isHeader)
            if matches.isEmpty {
                SportSkeletonNote(text: "No matches listed.")
            } else {
                SportSkeletonCard {
                    ForEach(Array(trimmed.shown.enumerated()), id: \.element.id) { offset, match in
                        if offset > 0 { SportRowLine() }
                        SportTennisRow(match: match, event: event, hidden: hidden, now: now)
                            .focused($focus, equals: .row(match.id))
                    }
                    if trimmed.trimmed && padPage == nil {
                        SportRowLine()
                        Button {
                            // 1.12.0 (item 9, Q3 A): on the TV the row slot opens the round as a card; over ~45 a page.
                            if SportListCardRules.opensOnTV(trimmed.total) {
                                padList = PadList(title: [event.name, title].joined(separator: " · "), eventID: event.id,
                                                  round: round, all: "All \(trimmed.total) \(title) matches")
                                return
                            }
                            navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .matches,
                                                                                                 group: round, event: event.id)))
                        } label: {
                            SportMoreRowLabel(text: "All \(trimmed.total) \(title) matches")
                        }
                        .sportRowButton()
                        .accessibilityIdentifier("sport.tennis.\(id).all")
                    }
                }
                if trimmed.trimmed && padPage != nil {
                    SportPadAllLink(text: "All \(trimmed.total) \(title) matches", identifier: "sport.tennis.\(id).all") {
                        padList = PadList(title: [event.name, title].joined(separator: " · "), eventID: event.id, round: round)
                    }
                    .padding(.top, CGFloat(SportPadPageLayout.gap))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.tennis.round.\(id)")
    }

    /// The draw: each round's matches as one-line rows (singles first), as many as fit.
    private func draw(_ event: SportEventsEvent) -> some View {
        let byId = Dictionary(event.matches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let lines: [(String, String, String)] = event.draws.flatMap { draw in
            draw.rounds.flatMap { round in
                round.matchIds.compactMap { byId[$0] }.map { match in
                    let names = match.players.map { SportEventsText.surname(SportEventsText.playerName($0)) }.joined(separator: " v ")
                    let winner = hidden || event.hidesResults ? nil : match.players.firstIndex { $0.winner == true }
                        .map { SportEventsText.surname(SportEventsText.playerName(match.players[$0])) }
                    return (match.id, "\(SportEventsSkeletonRules.shortRound(round.name))  \(names)", winner ?? "")
                }
            }
        }
        return Group {
            if event.hidesResults || hidden {
                SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.tennis.draw.hidden")
            } else if lines.isEmpty {
                SportSkeletonNote(text: "No draw yet.")
            } else if let padPage {
                // 1.8.0 C7: the draw splits into columns before it would run past the screen's foot (portrait: below
                // the main area, two columns of six).
                let shown = Array(lines.prefix(12))
                let count = padPage.listColumns(lines: shown.count, row: SportPadPageLayout.listRow + 1,
                                                top: padPage.eventSideTop)
                HStack(alignment: .top, spacing: CGFloat(SportPadPageLayout.gap)) {
                    ForEach(Array(SportSkeletonText.columns(shown, per: (shown.count + count - 1) / count).enumerated()),
                            id: \.offset) { _, column in
                        drawCard(column).frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
                    }
                }
            } else {
                drawCard(Array(lines.prefix(12)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.tennis.draw")
    }

    /// The draw's one-line rows in one card.
    private func drawCard(_ lines: [(String, String, String)]) -> some View {
        SportSkeletonCard {
            ForEach(Array(lines.enumerated()), id: \.offset) { offset, line in
                if offset > 0 { SportRowLine() }
                HStack(spacing: PigSpacing.s) {
                    Text(line.1).font(SportSkeletonType.table).lineLimit(1).pigMinimumScale(0.8, size: PigType.secondary)
                    Spacer(minLength: PigSpacing.xs)
                    if !line.2.isEmpty {
                        Text(line.2).font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: SportSkeletonMetrics.listRow)
            }
        }
    }
}

/// A tennis match's row: each player's name and sets, the winner's rose tick, the loser dimmed.
struct SportTennisRow: View {
    let match: TennisMatch
    let event: SportEventsEvent
    let hidden: Bool
    let now: Date

    var body: some View {
        let finished = SportEventsSkeletonRules.phase(match.status) == .finished
        let winner = hidden ? nil : match.players.firstIndex { $0.winner == true }
        let sides = match.players.enumerated().map { index, player in
            let sets = SportEventsText.sets(match, player: index, spoilerFree: hidden)
            return SportSkeletonSide(name: SportEventsText.playerName(player),
                                     score: sets.isEmpty ? (hidden && finished ? "–" : nil) : sets.joined(separator: " "),
                                     followed: SportEventsText.followed(player.name, in: event),
                                     dimmed: finished && winner != nil && winner != index, tick: finished && winner == index, badge: false)
        }
        SportSkeletonRowLabel(sides: sides, league: "Tennis",
                              status: SportEventsSkeletonRules.matchStatus(match, hidden: hidden, now: now),
                              rec: match.rec, client: nil)
            .sportDisplayRow()
            .accessibilityIdentifier("sport.tennis.match.\(match.id)")
    }
}

// MARK: Golf

struct SportGolfSkeleton: View {
    let page: SportEventsPage
    let sport: String
    let league: String
    let label: String
    let hidden: Bool
    let now: Date
    /// This week's other events (the page's and the sport's other followed golf leagues').
    let others: [SportEventsEvent]
    let select: (SportPeriod) -> Void
    @ObservedObject var navigation: SportNavigation
    @FocusState private var focus: SportFocusKey?
    @Environment(\.sportShape) private var shape
    @State private var opened = false
    /// 1.8.0 C: the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var padPage
    /// 1.8.0 C8: the whole field as a card (iPad).
    @State private var padList = false

    var body: some View {
        if let event = SportEventsSkeletonRules.event(page) {
            let periods = SportEventsSkeletonRules.golfPeriods(page, event: event, chosen: navigation.periods[league])
            let board = event.leaderboard
            let shownHidden = hidden || event.hidesResults
            let field = event.fieldCount ?? board.count
            let place = [event.venue?.name, event.venue?.city].compactMap { $0 }.joined(separator: ", ")
            SportSkeletonLayout {
                SportStrip(title: event.name, detail: place.isEmpty ? nil : place, eventID: event.id,
                           eventDone: SportEventsSkeletonRules.phase(event.status) == .finished, periods: periods,
                           selected: periods.first(where: \.selected)?.key, now: now, focus: $focus) { period in
                    navigation.periods[league] = period.key
                    select(period)
                }
                SportHeadingLine(title: "Leaderboard",
                                 note: [periods.first(where: \.selected).map { "round \($0.label.dropFirst())" },
                                        field > 0 ? "\(field) players" : nil].compactMap { $0 }.joined(separator: " · "),
                                 identifier: "sport.golf.heading")
                    .padding(.top, SportSkeletonMetrics.gapAbove)
                Group {
                    if shownHidden {
                        SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.golf.hidden")
                    } else if board.isEmpty {
                        SportSkeletonNote(text: "No scores yet.")
                    } else {
                        leaderboard(event, field: field, column: SportEventsSkeletonRules.golfPhoneColumn(periods))
                    }
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
            } side: {
                SportHeadingLine(title: "This week", identifier: "sport.golf.week.heading")
                SportEventLines(events: others, now: now, hidden: hidden, identifier: "sport.alsoThisWeek",
                                empty: "Nothing else this week.")
                    .padding(.top, SportSkeletonMetrics.stripGap)
                if let next = page.next {
                    SportHeadingLine(title: "Next").padding(.top, SportSkeletonMetrics.gapAbove)
                    SportSkeletonCard {
                        HStack(spacing: PigSpacing.s) {
                            Text(next.name).font(SportSkeletonType.table).lineLimit(1)
                            Spacer(minLength: PigSpacing.xs)
                            if let start = next.start {
                                Text(SportSkeletonText.when(start, now: now)).font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary)
                            }
                        }
                        .padding(.horizontal, SportSkeletonMetrics.rowInset)
                        .frame(height: SportSkeletonMetrics.listRow)
                    }
                    .padding(.top, SportSkeletonMetrics.stripGap)
                    .accessibilityIdentifier("sport.golf.next")
                }
            }
            .sportPadListCover(isPresented: $padList) {
                #if os(tvOS)
                // 1.12.0 (Codex R1 #13, item 9 Q3 A): the TV's field of ~45 or fewer as a card in columns, as every other
                // list; the spoiler decision holds (hidden results list nobody). Rows are display only, focusable to read.
                SportTVListCard(kicker: event.name,
                                title: SportSkeletonText.moreLabel(max(field, board.count), noun: SportEventsSkeletonRules.players),
                                items: shownHidden ? [] : event.leaderboard.enumerated().map {
                                    SportGolfCardRow(line: SportEventsSkeletonRules.golfLine(
                                        $0.element, followed: SportEventsText.followed($0.element.name, in: event), index: $0.offset))
                                },
                                live: { _ in false }, upcoming: { _ in false }, start: { _ in 0 }) { row in
                    SportGolfTable(rows: [row.line], header: false)
                        .sportDisplayRow()
                }
                .environment(\.sportShape, shape)
                #else
                // The page's spoiler decision holds in the card too (Codex round 1): hidden results list nobody.
                SportPadListCard(title: event.name, items: shownHidden ? [] : event.leaderboard.enumerated().map {
                    SportEventsSkeletonRules.golfLine($0.element, followed: SportEventsText.followed($0.element.name, in: event),
                                                      index: $0.offset)
                }, rowHeight: CGFloat(SportPadPageLayout.listRow), minColumn: SportGolfTable.padRowWidth, tiles: false,
                   close: { padList = false }) { row in
                    SportGolfTable(rows: [row], header: false)
                }
                .environment(\.sportPadPage, padPage)
                .environment(\.sportShape, shape)
                #endif
            }
            .onChange(of: shownHidden) { _, hides in if hides { padList = false } }
            .task(id: event.id) {
                guard !opened else { return }
                try? await Task.sleep(for: .milliseconds(250))
                opened = true
                // N4: never a chip; the leaderboard's rows are display only, so its "All N players" row.
                if event.leaderboard.count > 10 || (event.fieldCount ?? 0) > 10 { focus = .more(league) }
            }
        } else {
            SportSkeletonLayout {
                SportHeadingLine(title: PageWords.offSeasonTitle(label), identifier: "sport.league.empty")
            } side: { EmptyView() }
        }
    }

    /// One wide board: nine rows (the followed first, then the top, shown by place) and "All N players ›".
    private func leaderboard(_ event: SportEventsEvent, field: Int, column: Int) -> some View {
        let indexed = Array(event.leaderboard.enumerated())
        let followed = indexed.filter { SportEventsText.followed($0.element.name, in: event) }
        // The iPhone shows every player (rule 31).
        let fits = shape == .phone || (indexed.count <= 10 && field <= 10)
        // 1.8.0 C8: on the iPad ten players and "All N players ›" as a link below the board (never a row).
        let shown: [(offset: Int, element: GolfRow)] = fits ? indexed
            : Array((followed + indexed.filter { row in !followed.contains { $0.offset == row.offset } }).prefix(padPage.map { $0.golfRows } ?? 9))
                .sorted { $0.offset < $1.offset }
        let rows = shown.map { SportEventsSkeletonRules.golfLine($0.element, followed: SportEventsText.followed($0.element.name, in: event),
                                                                 index: $0.offset) }
        return VStack(alignment: .trailing, spacing: CGFloat(SportPadPageLayout.gap)) {
          SportSkeletonCard {
            SportGolfTable(rows: rows, column: column)
            if !fits && padPage == nil {
                SportRowLine()
                Button {
                    // 1.12.0 (Codex R1 #13, item 9): on the TV the row slot opens the field as a card; over ~45 a page.
                    if SportListCardRules.golfOpensOnTV(field: field, rows: indexed.count) { padList = true; return }
                    navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .players, event: event.id)))
                } label: {
                    SportMoreRowLabel(text: SportSkeletonText.moreLabel(max(field, indexed.count), noun: SportEventsSkeletonRules.players),
                                      height: SportSkeletonMetrics.listRow)
                }
                .sportRowButton()
                .focused($focus, equals: .more(league))
                .accessibilityIdentifier("sport.golf.all")
            }
          }
          if !fits && padPage != nil {
              SportPadAllLink(text: SportSkeletonText.moreLabel(max(field, indexed.count), noun: SportEventsSkeletonRules.players),
                              identifier: "sport.golf.all") { padList = true }
          }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.golf.leaderboard")
    }
}

#if os(tvOS)
/// 1.12.0 (Codex R1 #13): one golf line as an item of the TV's full-list card (its items are Identifiable).
struct SportGolfCardRow: Identifiable {
    let line: SportTableLine
    var id: String { line.id }
}
#endif

/// Golf's rows: place, name and star, to par (bold), R1–R4; `listRow` points each.
struct SportGolfTable: View {
    let rows: [SportTableLine]
    var header = true
    /// M8: the iPhone shows one score column (this value index) beside the position and the player.
    var column = 0
    @Environment(\.sportShape) private var shape

    private var shown: [Int] { shape == .phone ? [column] : Array(SportEventsSkeletonRules.golfHeads.indices) }

    var body: some View {
        VStack(spacing: 0) {
            if header { head }
            ForEach(Array(rows.enumerated()), id: \.element.id) { offset, row in
                if header || offset > 0 { SportRowLine() }
                line(row)
            }
        }
    }

    private var head: some View {
            HStack(spacing: PigSpacing.s) {
                Text("Pos").frame(width: SportSkeletonMetrics.statusWidth / 3, alignment: .leading)
                Text("Player")
                Spacer(minLength: PigSpacing.xs)
                ForEach(shown, id: \.self) { Text(SportEventsSkeletonRules.golfHeads[$0]).frame(width: Self.value, alignment: .trailing) }
            }
            .font(SportSkeletonType.tableHead).foregroundStyle(Color.pigSecondary)
            .padding(.horizontal, SportSkeletonMetrics.rowInset)
            .frame(height: SportSkeletonMetrics.tableRow)
            .accessibilityHidden(true)
    }

    private func line(_ row: SportTableLine) -> some View {
                HStack(spacing: PigSpacing.s) {
                    Text(row.place).font(SportSkeletonType.table).foregroundStyle(Color.pigSecondary).pigFigures()
                        .frame(width: SportSkeletonMetrics.statusWidth / 3, alignment: .leading)
                    Text(row.name).font(SportSkeletonType.name).lineLimit(1)
                    if row.followed {
                        Image(systemName: "star.fill").font(SportSkeletonType.detail).foregroundStyle(Color.pigAccentText)
                            .accessibilityLabel("Following")
                    }
                    Spacer(minLength: PigSpacing.xs)
                    ForEach(shown, id: \.self) { index in
                        Text(index < row.values.count ? row.values[index] : "–")
                            .font(index == 0 ? SportSkeletonType.score : SportSkeletonType.table).pigFigures()
                            .frame(width: Self.value, alignment: .trailing)
                    }
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: SportSkeletonMetrics.listRow)
                .background(row.followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sport.golf.player.\(row.name)")
    }

    #if os(tvOS)
    static let value: CGFloat = 92
    #else
    static let value: CGFloat = 56
    #endif

    /// The narrowest an iPad row reads at: its insets, the place, a 120 pt name, the five scores and the gaps between.
    static var padRowWidth: Double {
        let values = Double(SportEventsSkeletonRules.golfHeads.count)
        return Double(2 * SportSkeletonMetrics.rowInset + SportSkeletonMetrics.statusWidth / 3) + 120
            + values * Double(value) + (values + 2) * Double(PigSpacing.s)
    }
}

/// Side lines for other events: name and the state or leader.
struct SportEventLines: View {
    let events: [SportEventsEvent]
    let now: Date
    let hidden: Bool
    let identifier: String
    let empty: String

    var body: some View {
        Group {
            if events.isEmpty {
                SportSkeletonNote(text: empty)
            } else {
                SportSkeletonCard {
                    ForEach(Array(events.prefix(5).enumerated()), id: \.element.id) { offset, event in
                        if offset > 0 { SportRowLine() }
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            Text(event.name).font(SportSkeletonType.table).lineLimit(1)
                            Text(SportEventsText.alsoLine(event, now: now, spoilerFree: hidden || event.hidesResults))
                                .font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                        .padding(.horizontal, SportSkeletonMetrics.rowInset)
                        .frame(maxWidth: .infinity, minHeight: SportSkeletonMetrics.sideRow, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("sport.also.event.\(event.id)")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: The events' full-list screens (rule 51)

/// One full list under the page's header: golf's whole field (it scrolls there, rule 51), a fight night's bouts in
/// running order, a tennis event's matches by round (6 + 6 + 4 across).
struct SportEventsFullList: View {
    let page: SportEventsPage
    let kind: SportListRoute.Kind
    let hidden: Bool
    let now: Date
    let league: String
    /// M6, M7: the tennis round (and event) the list was opened on.
    var round: String? = nil
    var eventID: String? = nil
    @Environment(\.sportShape) private var shape

    var body: some View {
        switch SportEventsSkeletonRules.listEvent(page, eventID: eventID) {
        case .event(let event):
            switch kind {
            case .players: players(event)
            case .bouts: bouts(event)
            default: matches(event)
            }
        case .unavailable:
            // M3: the event left the answer (a new week): said, never another event's list in its place.
            VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
                SportHeadingLine(title: "Not available", identifier: "sport.list.heading")
                SportSkeletonNote(text: SportEventsSkeletonRules.listGone, identifier: "sport.list.unavailable")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sport.list.\(league)")
        case .none:
            EmptyView()
        }
    }

    private func players(_ event: SportEventsEvent) -> some View {
        let rows = event.leaderboard.enumerated().map {
            SportEventsSkeletonRules.golfLine($0.element, followed: SportEventsText.followed($0.element.name, in: event), index: $0.offset)
        }
        return VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
            SportHeadingLine(title: event.name, identifier: "sport.list.heading")
            if hidden || event.hidesResults {
                SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden)
            } else {
                SportGolfTable(rows: [], header: true)
                ScrollView(.vertical) {
                    // Each row focusable, so the remote scrolls the field.
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.id) { row in
                            SportGolfTable(rows: [row], header: false)
                                .sportDisplayRow()
                        }
                    }
                    .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                }
                .scrollClipDisabled()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.\(league)")
    }

    private func bouts(_ event: SportEventsEvent) -> some View {
        let cards = SportFightSkeletonRules.cards(event)
        let all = cards.early + cards.prelims + cards.main
        let mainEvent = cards.main.last?.id
        return grid(title: event.name, items: all) { bout in
            let winner = SportEventsText.winner(bout, spoilerFree: hidden)
            SportSkeletonRowLabel(sides: bout.fighters.enumerated().map { index, fighter in
                SportSkeletonSide(name: fighter.name, followed: SportEventsText.followed(fighter.name, in: event),
                                  dimmed: winner != nil && winner != index, tick: winner == index, badge: false)
            }, league: league, status: SportFightSkeletonRules.status(bout, isMainEvent: bout.id == mainEvent, hidden: hidden, now: now),
            rec: bout.rec, kicker: bout.weightClass, client: nil)
            .sportDisplayRow()
            .accessibilityIdentifier("sport.bout.\(bout.id)")
        }
    }

    private func matches(_ event: SportEventsEvent) -> some View {
        let all = SportEventsSkeletonRules.fullMatches(event, round: round)
        let title = round.map { [event.name, SportEventsSkeletonRules.shortRound($0 == "Other" ? nil : $0)].joined(separator: " · ") } ?? event.name
        return grid(title: title, items: all) { match in
            SportTennisRow(match: match, event: event, hidden: hidden, now: now)
        }
    }

    /// 6 + 6 + 4 across the main and side columns, as the fixture list.
    private func grid<T: Identifiable, Row: View>(title: String, items: [T], @ViewBuilder row: @escaping (T) -> Row) -> some View {
        let columns = shape.fullList(items)
        return VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
            SportHeadingLine(title: title, identifier: "sport.list.heading")
            // Round 2 M5 (validation): bounded by the height it is given, not a count: a short window scrolls even 7 rows;
            // each row takes focus, so touch and the remote reach the last.
            SportBounded(identifier: "sport.list.scroll") { _ in gridColumns(columns, row: row) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.\(league)")
    }

    @ViewBuilder
    private func gridColumns<T: Identifiable, Row: View>(_ columns: [[T]], @ViewBuilder row: @escaping (T) -> Row) -> some View {
            Group {
                switch shape {
                case .tv, .padLandscape:
                    // 1.3.1: three equal columns with equal gaps (before, the main halves and the side: 551 | 24 | 551 | 64 | 570).
                    SportThreeColumns(width: shape == .tv ? SportSkeletonMetrics.fullListWidth : nil) {
                        listColumn(columns.first ?? [], row: row)
                    } second: {
                        listColumn(columns.count > 1 ? columns[1] : [], row: row)
                    } third: {
                        listColumn(columns.count > 2 ? Array(columns[2...].joined()) : [], row: row)
                    }
                case .padPortrait:
                    HStack(alignment: .top, spacing: SportSkeletonMetrics.columnGap) {
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                            listColumn(column, row: row).frame(maxWidth: .infinity)
                        }
                    }
                case .phone:
                    listColumn(columns.first ?? [], row: row)
                }
            }
            .tvFocusSection()
    }

    private func listColumn<T: Identifiable, Row: View>(_ items: [T], @ViewBuilder row: @escaping (T) -> Row) -> some View {
        VStack(spacing: 0) {
            if !items.isEmpty {
                SportSkeletonCard {
                    ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                        if offset > 0 { SportRowLine() }
                        row(item)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
