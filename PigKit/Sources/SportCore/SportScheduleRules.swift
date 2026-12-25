import Foundation
import PigBase

// 1.15.0 (SPEC-sport-home.md › Upcoming (Mock 6), Sessions panel (Mock 7), Consistency review Q1-Q3): the one row of a
// game or event to come that Upcoming, Search's game results and (1.18.0) Scheduled share, and the Upcoming list's rules,
// as pure functions (SportScheduleRulesTests). A row: the day and the start (in the account's time zone), the two sides'
// badges or the competition's logo (none for tennis and golf without one: text only), the title with the S4 star for a
// followed team and its sub-line, the competition, and at the right edge the rose ring when it will record (Q1 A: booked
// by you, by a rule, or waiting for a channel; recording now is the rose dot). No status column, no buttons.

nonisolated package enum SportScheduleRules {

    // MARK: The row

    /// One side's badge: its logo-cache path (the monogram disc when none).
    package struct Badge: Equatable, Sendable {
        package let name: String
        package let logo: String?
        package let monogram: String?
    }

    /// What stands before the title: the two sides' badges, else the competition's logo, else nothing (words only).
    package enum Art: Equatable, Sendable {
        case badges([Badge])
        case logo(String)
        case none
    }

    /// A session or broadcast behind a row: an F1 weekend's sessions (each its own card), a Test's days, a tennis or UFC
    /// event's broadcasts (its airings: no court or bout in the feeds).
    package struct Session: Identifiable, Equatable, Sendable {
        package let id: String
        /// "Practice 1", "Day 2", "Part 1".
        package let name: String
        /// The best feed's start (ms): the panel's time and date, and the airing a press records.
        package let start: Double
        /// Every start among the session's feeds (overlapping alternate feeds): its mark and a press look at all of them.
        package var starts: [Double] = []
        /// The session's own card (an F1 session), else the row's.
        package let game: SportsGame?
        /// The airing's best channel; nil past the guide (no listing yet).
        package let channel: SportEventChannel?
    }

    package struct Row: Identifiable, Equatable, Sendable {
        package let id: String
        /// ms.
        package let start: Double
        /// "Fri 5 Mar", "12:30 pm".
        package let day: String
        package let time: String
        /// On now (Search only: Upcoming lists nothing live).
        package let live: Bool
        package let art: Art
        package let title: String
        package let subtitle: String?
        /// S4 (Q2 A): a followed team's game: the rose star after the title and the follow tint.
        package let followed: Bool
        /// The competition in words ("Premier League").
        package let competition: String
        package let league: String
        /// The sport the filters group it under ("Football").
        package let sport: String
        /// The sides' names (the teams filter).
        package let teams: [String]
        /// Q1 A: the rose ring (will record) or dot (recording now); nil when nothing will record.
        package let mark: PigRecordingState?
        /// Two or more: pressing opens the sessions panel; one or none: the Record pop-up.
        package let sessions: [Session]
        /// The C-R card behind it, when there is one; else the C-I event.
        package let game: SportsGame?
        package let event: SportEvent?
        /// #437 (1.20.0, C-AC): a season-schedule or calendar card past the near window (no listing yet): date and time
        /// only; what a press and a hold do is `SportPlannedRecord` (#540). Nil for a card or event that can be acted on.
        package var planned: Planned? = nil

        package var multiSession: Bool { sessions.count > 1 }

        /// The two-sided game the iPhone's row draws as two lines, a badge and a name each, however many airings it has to
        /// come (PigTV#676: a match shown in parts, or over days, had lost its badges). Nil: an event, drawn by its title.
        package var twoSided: SportsGame? { game.flatMap { $0.competitors.count == 2 ? $0 : nil } }

        package init(
            id: String,
            start: Double,
            day: String,
            time: String,
            live: Bool,
            art: Art,
            title: String,
            subtitle: String?,
            followed: Bool,
            competition: String,
            league: String,
            sport: String,
            teams: [String],
            mark: PigRecordingState?,
            sessions: [Session],
            game: SportsGame?,
            event: SportEvent?,
            planned: Planned? = nil
        ) {
            self.id = id
            self.start = start
            self.day = day
            self.time = time
            self.live = live
            self.art = art
            self.title = title
            self.subtitle = subtitle
            self.followed = followed
            self.competition = competition
            self.league = league
            self.sport = sport
            self.teams = teams
            self.mark = mark
            self.sessions = sessions
            self.game = game
            self.event = event
            self.planned = planned
        }
    }

    /// #437: what a planned row is: a followed team's season game (`schedule`) or an event of a followed driver's or
    /// player's calendar (`calendar`: F1, tennis, golf).
    package enum Planned: Equatable, Sendable { case schedule, calendar }

    /// What the row builders need besides the item.
    package struct Context: Sendable {
        package var labels: [String: String] = [:]
        package var timeZone: TimeZone = .current
        package var now: Date = Date()
        /// The sport a league belongs to (`SportFrontLayout.sport(of:in:)`).
        package var sport: @Sendable (String) -> String = { $0 }

        package var calendar: Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar
        }

        package init(
            labels: [String: String] = [:],
            timeZone: TimeZone = .current,
            now: Date = Date(),
            sport: @escaping @Sendable (String) -> String = { $0 }
        ) {
            self.labels = labels
            self.timeZone = timeZone
            self.now = now
            self.sport = sport
        }
    }

    // MARK: Rows from the front page's cards

    /// The row for a card (or an F1 weekend's cards, `group`, soonest first). `mark`: the card's own mark
    /// (`SportHomeRules.mark`, which counts a rule waiting for the guide).
    package static func row(_ group: [SportsGame], context: Context, mark: (SportsGame) -> PigRecordingState?) -> Row? {
        guard let game = group.first else { return nil }
        let top = SportHomeRules.topLine(game, labels: context.labels)
        let twoSided = game.competitors.count == 2
        let art: Art
        if twoSided {
            art = .badges(game.competitors.map { Badge(name: $0.name, logo: $0.cachedLogo, monogram: $0.abbreviation) })
        } else if let logo = game.cachedCompetitionLogo {
            art = .logo(logo)
        } else {
            art = .none
        }
        let title = twoSided ? "\(game.competitors[0].name) v \(game.competitors[1].name)" : game.title
        let session = SportHomeRules.eventLines(game).subtitle
        let subtitle = [top.stage, twoSided ? nil : session].compactMap { $0 }.joined(separator: " · ")
        let when = SportHomeRules.when(game.start, calendar: context.calendar)
        let sessions = group.count > 1 ? weekendSessions(group) : slots(game, context: context)
        return Row(id: game.id, start: game.start, day: when.day, time: when.time,
                   live: SportStatus.underWay(game.status), art: art, title: title,
                   subtitle: subtitle.isEmpty ? nil : subtitle, followed: followed(group),
                   competition: top.competition, league: game.league, sport: context.sport(game.league),
                   teams: twoSided ? game.competitors.map(\.name) : [],
                   mark: strongest(group.map(mark)), sessions: sessions, game: game, event: nil)
    }

    /// Recording now beats will record; nil when none of them will.
    package static func strongest(_ marks: [PigRecordingState?]) -> PigRecordingState? {
        if marks.contains(.recording) { return .recording }
        return marks.contains(.willRecord) ? .willRecord : nil
    }

    /// An F1 weekend's sessions: one per card.
    package static func weekendSessions(_ group: [SportsGame]) -> [Session] {
        group.map { game in
            let name = game.session?.trimmingCharacters(in: .whitespaces)
            return Session(id: game.id, name: name?.isEmpty == false ? name! : game.title,
                           start: game.channels.first?.startTime ?? game.start,
                           starts: Array(Set(game.channels.map { $0.startTime ?? game.start })).sorted(), game: game,
                           channel: game.channels.first)
        }
    }

    /// One card's airings to come (a Test's days, a tennis or UFC event's broadcasts, C-R `slots`): one per start, its
    /// best channel (the first listed), soonest first. Named "Day N" when each falls on its own day, else "Part N".
    package static func slots(_ game: SportsGame, context: Context) -> [Session] {
        sessions(of: game.recordSlots, fallbackStart: game.start, id: game.id, game: game, context: context)
    }

    /// A C-I event's airings, as `slots`.
    package static func slots(_ event: SportEvent, context: Context) -> [Session] {
        sessions(of: event.channels, fallbackStart: event.startTime, id: event.id, game: nil, context: context)
    }

    /// Codex 1.15.0 R1 (high): alternate feeds of one airing may start at different times (19:00 and 19:15): airings
    /// whose guide slots overlap are one session, so its mark and its press see every feed (a press never moves or
    /// duplicates a booking on another feed). Airings that do not overlap (a Test's days) stay apart.
    private static func sessions(of channels: [SportEventChannel], fallbackStart: Double, id: String, game: SportsGame?,
                                 context: Context) -> [Session] {
        let now = context.now.timeIntervalSince1970 * 1000
        struct Slot { let rank: Int; let start: Double; let end: Double; let channel: SportEventChannel }
        let slots = channels.enumerated().compactMap { rank, channel -> Slot? in
            if let end = channel.endTime, end <= now { return nil }
            let start = channel.startTime ?? fallbackStart
            let end = max(channel.guideEndTime ?? channel.endTime ?? start + 60_000, start + 60_000)
            return Slot(rank: rank, start: start, end: end, channel: channel)
        }
        .sorted { ($0.start, $0.rank) < ($1.start, $1.rank) }
        var clusters: [[Slot]] = []
        var clusterEnd = -Double.infinity
        for slot in slots {
            if !clusters.isEmpty && slot.start < clusterEnd {
                clusters[clusters.count - 1].append(slot)
                clusterEnd = max(clusterEnd, slot.end)
            } else {
                clusters.append([slot])
                clusterEnd = slot.end
            }
        }
        let firsts = clusters.map { cluster in cluster.map(\.start).min() ?? 0 }
        let days = Set(firsts.map { context.calendar.startOfDay(for: Date(timeIntervalSince1970: $0 / 1000)) })
        let word = days.count == clusters.count ? "Day" : "Part"
        return clusters.enumerated().compactMap { index, cluster in
            // The best feed (the first listed) is the one shown and the one a press records.
            guard let best = cluster.min(by: { $0.rank < $1.rank }) else { return nil }
            return Session(id: "\(id)@\(Int64(firsts[index]))", name: "\(word) \(index + 1)", start: best.start,
                           starts: Array(Set(cluster.map(\.start))).sorted(), game: game, channel: best.channel)
        }
    }

    /// The front page's cards to come as Upcoming lists them: an F1 weekend's session cards (a single event with a
    /// session, the same league and title, starting within four days of the first) as one row; every other card alone.
    /// In start order.
    package static func groups(_ games: [SportsGame]) -> [[SportsGame]] {
        let sorted = games.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        var out: [[SportsGame]] = []
        var open: [String: Int] = [:]
        for game in sorted {
            guard let key = weekendKey(game) else { out.append([game]); continue }
            if let index = open[key], let first = out[index].first, game.start - first.start <= weekend {
                out[index].append(game)
            } else {
                open[key] = out.count
                out.append([game])
            }
        }
        return out
    }

    /// Four days (ms): a race weekend's span from its first session.
    package static let weekend: Double = 4 * 24 * 3600 * 1000

    private static func weekendKey(_ game: SportsGame) -> String? {
        guard game.competitors.count != 2, let session = game.session?.trimmingCharacters(in: .whitespaces),
              !session.isEmpty, session != game.title else { return nil }
        return "\(game.league)|\(game.title)"
    }

    // MARK: Rows from the guide's events (All events, Search)

    /// A C-I event with no card: its title, competition and airings (no badges or logo: the guide has none).
    /// `card`: the front page's card for the same game (Search draws its badges, star and mark).
    package static func row(_ event: SportEvent, card: SportsGame? = nil, context: Context, mark: PigRecordingState?) -> Row {
        let when = SportHomeRules.when(event.startTime, calendar: context.calendar)
        let live = event.isLive(at: context.now)
        if let card, let base = row([card], context: context, mark: { _ in mark }) {
            return Row(id: event.id, start: event.startTime, day: when.day, time: when.time, live: live, art: base.art,
                       title: base.title, subtitle: base.subtitle, followed: base.followed, competition: base.competition,
                       league: base.league, sport: base.sport, teams: base.teams, mark: base.mark,
                       sessions: slots(event, context: context), game: card, event: event)
        }
        return Row(id: event.id, start: event.startTime, day: when.day, time: when.time, live: live, art: .none,
                   title: event.title, subtitle: nil, followed: false,
                   competition: SportLabels.label(event.league, in: context.labels), league: event.league,
                   sport: context.sport(event.league), teams: [], mark: mark, sessions: slots(event, context: context),
                   game: nil, event: event)
    }

    /// Q3 A: Search's sub-line: the competition and the best channel ("Premier League · Stan Sport").
    package static func searchLine(_ row: Row) -> String {
        [row.competition, row.event?.best?.name ?? row.game?.channels.first?.name].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The front page's card for a guide event: the card that lists the airing, else one of the same league starting
    /// within 30 minutes on one of the same channels.
    package static func card(for event: SportEvent, in games: [SportsGame]) -> SportsGame? {
        if let found = games.first(where: { $0.events.contains { $0.id == event.id } }) { return found }
        return games.first { game in
            guard game.league == event.league, abs(game.start - event.startTime) <= 30 * 60 * 1000 else { return false }
            let keys = Set(game.channels.map(\.identityKey))
            return event.channels.contains { keys.contains($0.identityKey) }
        }
    }

    // MARK: Upcoming (Mock 6)

    /// #433 (1.19.0, FIXES item 17): the pop-up's title is the home column's name, "Coming up": one name for one list
    /// (it said "Upcoming" while the column it opens from says "Coming up").
    package static let title = SportHomeRules.Column.comingUp.title

    package enum Scope: String, CaseIterable, Sendable {
        case following, all
        package var title: String { self == .following ? "Following" : "All events" }
    }

    /// Following (pack §5.1): the front page's cards to come (`SportHomeRules.comingUp`, the household's competitions)
    /// that are a followed team's, driver's or player's (`followed`), an F1 weekend as one row, kept when any of its
    /// sessions is. All events: every card to come (followed ones starred). Soonest first.
    /// #423 (1.19.0): Following kept every card, so it listed every game in the followed competitions.
    /// #458: every row is an official fixture's card (the server matches its channels from the guide). All events also
    /// listed the guide's own events that no card covered, so replays, repeats and shows came in as games to come. A card
    /// the server made from the guide alone (`dataSource` "guide") is no fixture either (Codex, medium).
    package static func rows(_ scope: Scope, cards: [SportsGame], context: Context,
                     mark: (SportsGame) -> PigRecordingState?) -> [Row] {
        let kept = groups(cards.filter { $0.dataSource != "guide" }).filter { scope == .all || followed($0) }
        return kept.compactMap { row($0, context: context, mark: mark) }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// #423: a row's cards involve someone followed: a followed team's game, or a weekend (or event) any of whose
    /// sessions has a followed driver or player.
    package static func followed(_ group: [SportsGame]) -> Bool {
        group.contains { $0.followed == true }
    }

    // MARK: Filters (All sports, All leagues, All teams)

    package struct Filter: Equatable, Sendable {
        package var sport: String?
        package var league: String?
        package var team: String?

        package init(sport: String? = nil, league: String? = nil, team: String? = nil) {
            self.sport = sport
            self.league = league
            self.team = team
        }
    }

    /// The rows that pass: each choice narrows (a team matches either side).
    package static func filtered(_ rows: [Row], _ filter: Filter) -> [Row] {
        rows.filter { row in
            (filter.sport == nil || row.sport == filter.sport)
                && (filter.league == nil || row.competition == filter.league)
                && (filter.team == nil || row.teams.contains(filter.team!))
        }
    }

    /// #544: a followed competition the menus offer before a row of it has loaded, in the rows' own words (`competition`
    /// and `sport` as `Row` has them).
    package struct Competition: Equatable, Sendable {
        /// Canonical (C-U): the server's `league=`.
        package let league: String
        package let name: String
        package let sport: String

        package init(league: String, name: String, sport: String) {
            self.league = league
            self.name = name
            self.sport = sport
        }
    }

    /// The account's followed competitions (`GET sports/front` `sports[]`), in its order.
    package static func competitions(_ front: SportFront, labels: [String: String]) -> [Competition] {
        front.sports.map { Competition(league: $0.league, name: SportLabels.label($0.league, in: labels),
                                       sport: SportFrontLayout.sport(of: $0.league, in: front)) }
    }

    /// The sports among the rows, in the order they first appear, then those of `offered` (#544).
    package static func sports(_ rows: [Row], offered: [Competition] = []) -> [String] {
        unique(rows.map(\.sport) + offered.map(\.sport))
    }

    /// The competitions within the sport chosen, in the order they first appear, then those of `offered` (#544).
    package static func leagues(_ rows: [Row], _ filter: Filter, offered: [Competition] = []) -> [String] {
        unique(filtered(rows, Filter(sport: filter.sport)).map(\.competition)
            + offered.filter { filter.sport == nil || $0.sport == filter.sport }.map(\.name))
    }

    /// The league filter's choices (#544): `leagues`, but with no sport chosen a name that two of `offered` share
    /// ("International (men)", cricket's and football's) is one choice per sport, so each can be asked for.
    package static func leagueChoices(_ rows: [Row], _ filter: Filter, offered: [Competition]) -> [String] {
        leagues(rows, filter, offered: offered).flatMap { name -> [String] in
            let named = offered.filter { $0.name == name }
            return filter.sport == nil && named.count > 1 ? named.map(shared) : [name]
        }
    }

    /// The filter once `choice` (one of `leagueChoices`, nil: all) is chosen: a shared name chooses its sport too.
    package static func choosing(league choice: String?, in filter: Filter, offered: [Competition]) -> Filter {
        var out = filter
        out.league = choice
        if filter.sport == nil, let one = offered.first(where: { shared($0) == choice }) {
            out.sport = one.sport
            out.league = one.name
        }
        return out
    }

    private static func shared(_ one: Competition) -> String { "\(one.name) · \(one.sport)" }

    /// The teams within the sport and competition chosen, followed teams' first, then by name.
    package static func teams(_ rows: [Row], _ filter: Filter) -> [String] {
        let kept = filtered(rows, Filter(sport: filter.sport, league: filter.league))
        let followed = Set(kept.filter(\.followed).flatMap(\.teams))
        return unique(kept.flatMap(\.teams)).sorted { a, b in
            let fa = followed.contains(a), fb = followed.contains(b)
            if fa != fb { return fa }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
    }

    /// A refreshed list (or a changed choice above) drops a choice that no longer has rows: a sport that has gone, a
    /// competition outside the sport, a team outside both. One of `offered` stays without rows (#544).
    package static func normalized(_ filter: Filter, rows: [Row], offered: [Competition] = []) -> Filter {
        var out = filter
        if let sport = out.sport, !sports(rows, offered: offered).contains(sport) { out.sport = nil }
        if let league = out.league, !leagues(rows, out, offered: offered).contains(league) { out.league = nil }
        // #544: nor a name two of `offered` share, once no sport says which (All sports again, or chosen in Following).
        if out.sport == nil, let league = out.league, offered.filter({ $0.name == league }).count > 1 { out.league = nil }
        if let team = out.team, !teams(rows, out).contains(team) { out.team = nil }
        return out
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// #429 (1.19.0): where Upcoming was when a hold-menu action closed it (its scope, its filters, the held row), so it
    /// opens there again once the action's pop-up has gone.
    package struct Place: Equatable, Sendable {
        package var scope: Scope
        package var filter: Filter
        package var row: String

        package init(scope: Scope, filter: Filter, row: String) {
            self.scope = scope
            self.filter = filter
            self.row = row
        }
    }

    // MARK: The header's range and time zone

    /// The account's time zone (C-R `timezone`, an IANA name), else the device's.
    package static func timeZone(_ identifier: String?) -> TimeZone {
        identifier.flatMap { TimeZone(identifier: $0) } ?? .current
    }

    /// "Sydney time": the zone's city in words.
    package static func zoneWords(_ timeZone: TimeZone) -> String {
        let city = timeZone.identifier.split(separator: "/").last.map(String.init) ?? timeZone.identifier
        return "\(city.replacingOccurrences(of: "_", with: " ")) time"
    }

    /// The real horizon: today to the last row's day ("5 – 12 Mar", "28 Feb – 6 Mar", "5 Mar"), never a promised
    /// fortnight; nil with no rows. Taken over every row of the scope, not only those a filter keeps.
    package static func horizon(_ rows: [Row], now: Date, timeZone: TimeZone, locale: Locale = .current) -> String? {
        guard let last = rows.map(\.start).max() else { return nil }
        let end = Date(timeIntervalSince1970: last / 1000)
        return range(from: min(now, end), to: max(now, end), timeZone: timeZone, locale: locale, spaced: true)
    }

    /// Two days as a range: the month once when both share it ("5 – 12 Mar"; the panel's kicker "5–7 Mar").
    package static func range(from: Date, to: Date, timeZone: TimeZone, locale: Locale = .current, spaced: Bool) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let a = calendar.dateComponents([.year, .month, .day], from: from)
        let b = calendar.dateComponents([.year, .month, .day], from: to)
        let month = DateFormatter()
        month.locale = locale
        month.timeZone = timeZone
        month.dateFormat = "MMM"
        let dash = spaced ? " – " : "–"
        let startMonth = month.string(from: from), endMonth = month.string(from: to)
        if a == b { return "\(a.day ?? 0) \(startMonth)" }
        if a.year == b.year && a.month == b.month { return "\(a.day ?? 0)\(dash)\(b.day ?? 0) \(endMonth)" }
        return "\(a.day ?? 0) \(startMonth)\(dash)\(b.day ?? 0) \(endMonth)"
    }

    // MARK: Focus

    /// A row that has gone (finished, or filtered away by a refresh) moves focus to its next neighbour, then its previous
    /// one; nil when the focused row is still there (or nothing is left).
    package static func focusAfterRefresh(focused: String?, old: [String], new: [String]) -> String? {
        guard let focused, !new.contains(focused) else { return nil }
        let kept = Set(new)
        if let index = old.firstIndex(of: focused) {
            if let next = old[(index + 1)...].first(where: kept.contains) { return next }
            if let previous = old[..<index].last(where: kept.contains) { return previous }
        }
        return new.first
    }

    // MARK: The sessions panel (Mock 7)

    package struct PanelHeader: Equatable, Sendable {
        /// "Formula 1 · 5–7 Mar".
        package let kicker: String
        package let title: String
        /// "Albert Park · Melbourne"; nil when the feed has no venue.
        package let venue: String?
        /// "Race weekend", "Days", "Coverage".
        package let heading: String
    }

    package static func panelHeader(_ row: Row, timeZone: TimeZone, locale: Locale = .current) -> PanelHeader {
        let starts = row.sessions.map(\.start)
        let first = Date(timeIntervalSince1970: (starts.min() ?? row.start) / 1000)
        let last = Date(timeIntervalSince1970: (starts.max() ?? row.start) / 1000)
        let dates = range(from: first, to: last, timeZone: timeZone, locale: locale, spaced: false)
        var venue: String?
        if let game = row.game {
            if let circuit = game.circuit {
                venue = [circuit.name, circuit.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            } else if let name = game.venueName {
                venue = [name, game.venue?.value?.city].compactMap { $0 }.joined(separator: " · ")
            }
        }
        return PanelHeader(kicker: "\(row.competition) · \(dates)", title: row.title,
                           venue: venue?.isEmpty == false ? venue : nil, heading: sessionsHeading(row))
    }

    /// Motorsport: "Race weekend"; cricket: "Days"; anything else (tennis, UFC, a broadcast list): "Coverage".
    package static func sessionsHeading(_ row: Row) -> String {
        if let game = row.game {
            switch game.family {
            case .motorsport: return "Race weekend"
            case .cricket: return "Days"
            default: break
            }
        }
        if row.league == "F1" { return "Race weekend" }
        if row.league.localizedCaseInsensitiveContains("cricket") { return "Days" }
        return "Coverage"
    }

    /// The session row's line: "Fox Sports · FHD" (the quality as the guide labels it), else "No listing yet".
    package static func channelLine(_ session: Session, quality: String?) -> String {
        guard let channel = session.channel else { return noListing }
        return [channel.name, quality].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    package static let noListing = "No listing yet"

    /// What VoiceOver reads for a row.
    package static func speech(_ row: Row, search: Bool = false) -> String {
        // #437: a planned row whose time is to be decided (or a calendar event) has the day alone.
        var parts = [row.live ? "Live now" : [row.day, row.time].filter { !$0.isEmpty }.joined(separator: ", "), row.title]
        if let subtitle = row.subtitle { parts.append(subtitle) }
        parts.append(row.competition)
        if row.followed { parts.append("Following") }
        if let mark = row.mark { parts.append(mark.words) }
        if row.multiSession && !search { parts.append("\(row.sessions.count) sessions") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
