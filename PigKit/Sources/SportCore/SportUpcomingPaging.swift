import Foundation
import Observation
import PigBase

// #437 (1.20.0, server C-AC `sportUpcoming`): Upcoming to the end of each followed season. `GET sports/upcoming` answers a
// page at a time, in start order: the near window (`/front`'s own cards, with their channels and recording state), then
// a followed team's season schedule (`schedule` cards: no channels yet, date and time only, no action) and a followed
// driver's or player's series or tour calendar (`calendar` cards: the event's name and dates). The pop-up loads the next
// page (`nextCursor`) as the list's end comes near and stops at null; the team filter asks the server (`team=`) for every
// remaining game of a followed team. A server without the flag, or one that answers 404, keeps today's Upcoming built
// from `/front`. The Sport home's Coming up takes its near window from `/front`, then the next later games (#489, `SportHomeTopUp`).

/// One item of `GET sports/upcoming`: a C-O card and what C-AC adds (`source`, `listed`, `timeValid`).
nonisolated package struct SportUpcomingItem: Decodable, Equatable, Identifiable, Sendable {
    package enum Source: String, Equatable, Sendable {
        case scoreboard, schedule, calendar
    }

    package let game: SportsGame
    /// Absent or unknown: a near-window card (`scoreboard`).
    package let source: Source
    /// The guide lists an airing (`channels` not empty).
    package let listed: Bool
    /// False when ESPN gives only the day (time to be decided): the date alone is shown.
    package let timeValid: Bool

    package var id: String { game.id }

    /// A season-schedule or calendar card: date and time only (date only when `timeValid` is false). #540: a season game
    /// can be set to record once it is listed; nothing plays.
    package var planned: Bool { source != .scoreboard }

    package init(game: SportsGame, source: Source = .scoreboard, listed: Bool? = nil, timeValid: Bool = true) {
        self.game = game
        self.source = source
        self.listed = listed ?? !game.channels.isEmpty
        self.timeValid = timeValid
    }

    private enum CodingKeys: String, CodingKey {
        case source, listed, timeValid
        case id, league, title, start, end, session, status, freshness, competitors, venue, followed, followedSides
        case competitionLogo, channels, stage
    }

    /// A lenient competitor of a schedule card (`name`, `abbreviation`, `logo`, `homeAway`; no `id`).
    private struct Side: Decodable, Sendable {
        let id: String?
        let name: String
        let logo: String?
        let abbreviation: String?

        enum CodingKeys: String, CodingKey { case id, name, logo, abbreviation }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name).trimmingCharacters(in: .whitespacesAndNewlines)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil
            logo = (try? c.decodeIfPresent(String.self, forKey: .logo)) ?? nil
            abbreviation = ((try? c.decodeIfPresent(String.self, forKey: .abbreviation)) ?? nil)
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
    }

    /// A full C-O card decodes as one; a schedule or calendar card, which leaves out what only a scoreboard card has
    /// (progress, availability, airings, competitor ids), is built from what it has. Unknown or missing optional fields
    /// never fail the item; one without an id, a league or a start does (the page skips it).
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = ((try? c.decodeIfPresent(String.self, forKey: .source)) ?? nil).flatMap(Source.init(rawValue:)) ?? .scoreboard
        timeValid = ((try? c.decodeIfPresent(Bool.self, forKey: .timeValid)) ?? nil) ?? true
        let game: SportsGame
        if let full = try? SportsGame(from: decoder) {
            game = full
        } else {
            let id = try c.decode(String.self, forKey: .id)
            let league = try c.decode(String.self, forKey: .league)
            let start = try c.decode(Double.self, forKey: .start)
            let sides = ((try? c.decodeIfPresent(LossyList<Side>.self, forKey: .competitors)) ?? nil)?.items ?? []
            let competitors = sides.enumerated().map { index, side in
                SportsGame.Competitor(id: side.id ?? "\(id)#\(index)", name: side.name, logo: side.logo,
                                      abbreviation: side.abbreviation)
            }
            let named = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = named?.isEmpty == false ? named! : competitors.map(\.name).joined(separator: " v ")
            game = SportsGame(
                id: id, league: league, title: title, start: start,
                end: (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil,
                session: (try? c.decodeIfPresent(String.self, forKey: .session)) ?? nil,
                circuit: nil, format: nil, competitors: competitors,
                status: ((try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil) ?? "scheduled",
                freshness: ((try? c.decodeIfPresent(String.self, forKey: .freshness)) ?? nil) ?? "unavailable",
                progress: SportsGame.Progress(clock: nil, period: nil, half: nil, day: nil, overs: nil),
                scores: nil, situation: nil, breakLabel: nil, availability: "unmatched", broadcastStatus: "unavailable",
                channels: ((try? c.decodeIfPresent(LossyList<SportEventChannel>.self, forKey: .channels)) ?? nil)?.items ?? [],
                events: [], canWatch: false, dataSource: nil,
                followed: (try? c.decodeIfPresent(Bool.self, forKey: .followed)) ?? nil,
                followedSides: (try? c.decodeIfPresent([Int].self, forKey: .followedSides)) ?? nil,
                stage: (try? c.decodeIfPresent(Lenient<String>.self, forKey: .stage)) ?? nil,
                venue: (try? c.decodeIfPresent(Lenient<SportsGame.Venue>.self, forKey: .venue)) ?? nil,
                competitionLogo: (try? c.decodeIfPresent(Lenient<String>.self, forKey: .competitionLogo)) ?? nil)
        }
        self.game = game
        listed = ((try? c.decodeIfPresent(Bool.self, forKey: .listed)) ?? nil) ?? !game.channels.isEmpty
    }
}

/// One page of `GET sports/upcoming`: `{ now, timezone, spoilerFree, horizon, complete, items, nextCursor }`.
nonisolated package struct SportUpcomingPage: Decodable, Equatable, Sendable {
    package var now: Double? = nil
    package var timezone: String? = nil
    /// The end of the near window (ms).
    package var horizon: Double? = nil
    /// False when a season schedule or calendar could not be read: some games may be missing.
    package var complete: Bool = true
    package var items: [SportUpcomingItem] = []
    /// The next page's cursor (opaque), nil on the last page.
    package var nextCursor: String? = nil

    package init(items: [SportUpcomingItem], nextCursor: String? = nil, complete: Bool = true) {
        self.items = items
        self.nextCursor = nextCursor
        self.complete = complete
    }

    private enum CodingKeys: String, CodingKey { case now, timezone, horizon, complete, items, nextCursor }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        now = (try? c.decodeIfPresent(Double.self, forKey: .now)) ?? nil
        timezone = (try? c.decodeIfPresent(String.self, forKey: .timezone)) ?? nil
        horizon = (try? c.decodeIfPresent(Double.self, forKey: .horizon)) ?? nil
        complete = ((try? c.decodeIfPresent(Bool.self, forKey: .complete)) ?? nil) ?? true
        items = ((try? c.decodeIfPresent(LossyList<SportUpcomingItem>.self, forKey: .items)) ?? nil)?.items ?? []
        nextCursor = ((try? c.decodeIfPresent(String.self, forKey: .nextCursor)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// What a page is asked for: Following or All events, and a followed team's name (`team=`, as the account's follows
/// give it) when the team filter names one.
nonisolated package struct SportUpcomingQuery: Equatable, Hashable, Sendable {
    package var scope: SportScheduleRules.Scope
    package var team: String? = nil
    /// #437 (Codex R1, high): `limit=` (1–100); nil asks for the server's default (40). The Sport home asks for `SportHomeTopUp.query`.
    package var limit: Int? = nil
    /// #437 (Codex R1, medium): `league=`, the canonical league (C-U) of the team's follow, when the league filter names
    /// one (`SportUpcomingPaging.teamQuery`).
    package var league: String? = nil

    /// The route's query: `scope`, `league` and `team` when set, `limit` when set, `cursor` for a page after the first.
    package func items(cursor: String?) -> [URLQueryItem] {
        var out = [URLQueryItem(name: "scope", value: scope.rawValue)]
        if let league { out.append(URLQueryItem(name: "league", value: league)) }
        if let team { out.append(URLQueryItem(name: "team", value: team)) }
        if let limit { out.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let cursor { out.append(URLQueryItem(name: "cursor", value: cursor)) }
        return out
    }

    package init(scope: SportScheduleRules.Scope, team: String? = nil, limit: Int? = nil, league: String? = nil) {
        self.scope = scope
        self.team = team
        self.limit = limit
        self.league = league
    }
}

/// The paging's pure rules (`SportUpcomingPagingTests`).
nonisolated package enum SportUpcomingPaging {
    /// The route (C-AC), under `/api`.
    package static let path = "sports/upcoming"

    /// The quiet line under the list when `complete` is false.
    package static let incompleteWords = "Some games could not be loaded"

    /// #437 (Codex R2, high): what the Sport home heard when it asked for later games (`SportHomeTopUp`).
    package enum ProbeAnswer: Equatable, Sendable {
        /// A page came (its items and `complete` decide).
        case page(SportUpcomingPage)
        /// 404: the route is not there (an older server).
        case missing
        /// Any other failure (a timeout, a 503): nothing is known.
        case failed
    }

    /// A later page's items after the earlier ones, each id once (the first seen stays: a card that moved between pages
    /// is never listed twice).
    package static func merged(_ earlier: [SportUpcomingItem], _ page: [SportUpcomingItem]) -> [SportUpcomingItem] {
        var seen = Set(earlier.map(\.id))
        var out = earlier
        for item in page where seen.insert(item.id).inserted { out.append(item) }
        return out
    }

    /// The follow name the server's `team=` takes for a team the filter names (a competitor's name, "Packers"): the
    /// account's follow in the same league with that name, else with the same logo, else the one follow there whose name
    /// holds it ("Green Bay Packers"). Nil when the team is not followed (the filter then works on the loaded pages).
    package static func followName(team: String, games: [SportsGame], follows: [SportFront.Follow]) -> String? {
        follow(team: team, games: games, follows: follows)?.name
    }

    /// The account's follow behind `followName`, with its league. Codex R1 (medium): nil too when the name is a side in
    /// more than one league among `games` (two leagues' "Panthers"): which follow is meant cannot be told, so the filter
    /// works on the loaded pages (`teamQuery` narrows `games` to the chosen sport and league first).
    package static func follow(team: String, games: [SportsGame], follows: [SportFront.Follow]) -> SportFront.Follow? {
        let playing = games.filter { game in game.competitors.contains { $0.name == team } }
        guard Set(playing.map(\.league)).count == 1 else { return nil }
        for game in playing {
            guard let side = game.competitors.first(where: { $0.name == team }) else { continue }
            let here = follows.filter { $0.league == game.league }
            if let exact = here.first(where: { $0.name.caseInsensitiveCompare(team) == .orderedSame }) { return exact }
            if let logo = side.cachedLogo, let same = here.first(where: { $0.cachedLogo == logo }) { return same }
            let holding = here.filter { $0.name.localizedCaseInsensitiveContains(team) }
            if holding.count == 1 { return holding[0] }
        }
        return nil
    }

    /// #437 (Codex R1, medium): the team filter's query when it names a followed team: the team resolved among the rows
    /// of the chosen sport and league only (never another league's side of the same name), the follow's own name as
    /// `team=`, and its league as `league=` when the league filter names one. Nil when no team is chosen or it is not
    /// (or not unambiguously) followed: the filter then works on the scope's pages.
    package static func teamQuery(scope: SportScheduleRules.Scope, filter: SportScheduleRules.Filter, rows: [SportScheduleRules.Row],
                          follows: [SportFront.Follow]) -> SportUpcomingQuery? {
        guard let team = filter.team else { return nil }
        let within = SportScheduleRules.filtered(rows, SportScheduleRules.Filter(sport: filter.sport, league: filter.league))
        guard let followed = follow(team: team, games: within.compactMap(\.game), follows: follows) else { return nil }
        return SportUpcomingQuery(scope: scope, team: followed.name, league: filter.league == nil ? nil : followed.league)
    }

    /// #544: All events' query when the league filter names a followed competition: the server lists its whole season
    /// then, and 14 days without `league=`. Nil in Following (its rows reach the season's end already), with no league
    /// chosen, or when the words fit two competitions with no sport chosen (the menu never offers that, `leagueChoices`; the
    /// filter then works on the loaded pages).
    package static func leagueQuery(scope: SportScheduleRules.Scope, filter: SportScheduleRules.Filter,
                                    offered: [SportScheduleRules.Competition]) -> SportUpcomingQuery? {
        guard scope == .all, let name = filter.league else { return nil }
        let named = offered.filter { $0.name == name && (filter.sport == nil || $0.sport == filter.sport) }
        guard named.count == 1 else { return nil }
        return SportUpcomingQuery(scope: scope, league: named[0].league)
    }
}

extension SportUpcomingPaging {
    /// An older server: the route is not there.
    @MainActor package static func isMissing(_ error: Error) -> Bool {
        if case .http(404)? = error as? PigTVError { return true }
        return false
    }

    /// A cursor the server no longer takes (400 `badCursor`; a GET's 400 reaches here as `http(400)`).
    @MainActor package static func isBadCursor(_ error: Error) -> Bool {
        if case .http(400)? = error as? PigTVError { return true }
        if case .serverMessage(_, status: 400)? = error as? PigTVError { return true }
        return false
    }

    /// #437 (Codex R2, high): asks one page and says what was heard; nil when the ask was cancelled (a newer one has
    /// the answer).
    @MainActor package static func probeAnswer(_ query: SportUpcomingQuery, fetch: SportUpcomingLoader.Fetch) async -> ProbeAnswer? {
        do {
            return .page(try await fetch(query, nil))
        } catch {
            if UserMessage.isCancellation(error) { return nil }
            return isMissing(error) ? .missing : .failed
        }
    }
}

/// #437 (Codex R1, medium): what the list's load-more trigger is keyed by: the query and the cursor it asks for next, so
/// a page that adds nothing new (only cards already listed) but moves the cursor on still asks for the next one.
nonisolated package struct SportUpcomingMoreKey: Hashable, Sendable {
    package let query: SportUpcomingQuery
    package let cursor: String
    /// Codex fix check (medium): which first page this cursor came from, so a restarted list whose new first page gives
    /// the same opaque cursor back still asks for it (the trigger's identity changes with every first page that lands).
    package var revision: Int = 0
}

/// Upcoming's pages for one query (`SportUpcomingCard` keeps one for its scope and one for a followed team): the first
/// page on `start`, the next on `loadMore` until `nextCursor` is null. A 404 (or no `sportUpcoming` flag, `fetch` nil)
/// is `fallback`: the pop-up keeps `/front`'s near window. A cursor the server refuses restarts from the first page,
/// once per query. Codex R1 (medium): a cursor already asked for ends the paging (never a loop); a later page that fails
/// is `moreFailed` (the list's Try again, `retryMore`); a later page's 404 is `fallback` too.
@MainActor @Observable
final package class SportUpcomingLoader {
    package enum Phase: Equatable, Sendable {
        case idle, loading, loaded, fallback, failed
    }

    package typealias Fetch = @MainActor (SportUpcomingQuery, String?) async throws -> SportUpcomingPage

    private(set) package var phase: Phase
    private(set) package var items: [SportUpcomingItem] = []
    private(set) package var complete = true
    private(set) package var nextCursor: String? = nil
    private(set) package var loadingMore = false
    /// #437 (Codex R1, medium): a later page failed: no more is asked until `retryMore` (the list shows Try again).
    private(set) package var moreFailed = false
    private(set) package var query: SportUpcomingQuery?
    private let fetch: Fetch?
    /// Bumped by every first page: an answer for an earlier one is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var restartedForCursor = false
    /// #437 (Codex R2, medium): the refused cursor's restart, owned by the loader (`restartFromFirstPage`), while it runs.
    @ObservationIgnored private(set) package var restart: Task<Void, Never>?
    /// The first page's request, owned by the loader (`firstPage`); a newer one cancels it.
    @ObservationIgnored private var first: Task<Void, Never>?
    /// The restart failed: Try again restarts again.
    @ObservationIgnored private var restartFailed = false
    /// The cursors this query's pages have asked for: one given again ends the paging.
    @ObservationIgnored private var asked: Set<String> = []
    /// Codex fix check (medium): bumped by every first page that lands (a restart's included): part of `moreKey`.
    private(set) package var revision = 0

    package init(fetch: Fetch?) {
        self.fetch = fetch
        phase = fetch == nil ? .fallback : .idle
    }

    /// #544: `query`'s first page is still to come (not asked for yet, or on its way).
    package func awaits(_ query: SportUpcomingQuery) -> Bool {
        guard phase != .fallback else { return false }
        return self.query != query || phase == .idle || phase == .loading
    }

    /// The server's pages are what Upcoming shows.
    package var paged: Bool { phase == .loaded }
    /// A later page is there to load.
    package var hasMore: Bool { phase == .loaded && nextCursor != nil }
    /// #437 (Codex R1, medium): the load-more trigger's identity (nil when there is nothing more): the query and the
    /// cursor to ask for, never the count of items (which a page of cards already listed leaves as it was).
    package var moreKey: SportUpcomingMoreKey? {
        guard hasMore, let query, let nextCursor else { return nil }
        return SportUpcomingMoreKey(query: query, cursor: nextCursor, revision: revision)
    }

    /// The fetch for this server: the route when it has `sportUpcoming` (or, in a Debug build, the UI tests' pages),
    /// else nil (today's Upcoming).
    package static func fetch(for client: APIClient) -> Fetch? {
        #if DEBUG
        if SportUpcomingFixture.pages != nil {
            return { query, cursor in try await SportUpcomingFixture.answer(query, cursor: cursor) }
        }
        #endif
        guard client.info?.features.sportUpcoming == true else { return nil }
        return { query, cursor in
            try await client.decodedOffMain(SportUpcomingPaging.path, query: query.items(cursor: cursor))
        }
    }

    /// Loads `query`'s first page (a changed scope or team starts again from it); the same query, loaded or loading,
    /// is left as it is.
    package func start(_ query: SportUpcomingQuery) async {
        guard fetch != nil, phase != .fallback else { return }
        if query == self.query, phase == .loaded || phase == .loading { return }
        self.query = query
        restartedForCursor = false
        await firstPage()
    }

    /// The next page, when there is one, none is on its way and the last one did not fail (`retryMore`).
    package func loadMore() async {
        guard let fetch, let query, phase == .loaded, !loadingMore, !moreFailed, let cursor = nextCursor else { return }
        let mine = generation
        loadingMore = true
        asked.insert(cursor)
        // #544 (Codex round 2, high): the loader owns this request too. It ran in the footer's task: a competition cleared
        // and chosen again cancelled it, and the new footer, which had found it on its way, was never asked again.
        await Task { await self.runMore(query, cursor: cursor, fetch: fetch, generation: mine) }.value
    }

    private func runMore(_ query: SportUpcomingQuery, cursor: String, fetch: Fetch, generation mine: Int) async {
        do {
            let page = try await fetch(query, cursor)
            guard mine == generation else { return }
            items = SportUpcomingPaging.merged(items, page.items)
            // Codex R1 (medium): a cursor already asked for would ask the same pages for ever: the paging ends there.
            nextCursor = page.nextCursor.flatMap { asked.contains($0) ? nil : $0 }
            complete = complete && page.complete
            loadingMore = false
        } catch {
            guard mine == generation else { return }
            loadingMore = false
            if SportUpcomingPaging.isMissing(error) {
                // Codex R1 (medium): the route has gone (an older server answering now): `/front`'s Upcoming, as a
                // first page's 404.
                phase = .fallback
                items = []
                nextCursor = nil
                complete = true
                return
            }
            if SportUpcomingPaging.isBadCursor(error) {
                if restartedForCursor {
                    nextCursor = nil
                } else {
                    restartedForCursor = true
                    await restartFromFirstPage()
                }
                return
            }
            // Codex R1 (medium): any other failure keeps the cursor and shows Try again (`retryMore`).
            moreFailed = true
        }
    }

    /// #437 (Codex R1, medium): the list's Try again after a later page failed: asks for that page again.
    package func retryMore() async {
        guard moreFailed else { return }
        moreFailed = false
        // Codex R2 (medium): a restart that failed restarts again (its refused cursor is not asked again).
        if restartFailed {
            await restartFromFirstPage()
            return
        }
        await loadMore()
    }

    /// #437 (Codex R2, medium): a refused cursor's restart from the first page, in a task the loader owns: the list's
    /// footer task that asked for the page may be cancelled by SwiftUI (its view goes), but the restart goes on. The
    /// pages on screen stay, the footer's spinner turning (`loadingMore`), until the replacement first page has come;
    /// a failure keeps them with Try again (`moreFailed`, which restarts again); a 404 is `fallback`.
    private func restartFromFirstPage() async {
        guard fetch != nil, let query else { return }
        generation += 1
        let mine = generation
        loadingMore = true
        moreFailed = false
        restartFailed = false
        let task = Task { await self.runRestart(query, generation: mine) }
        restart = task
        // Waiting on the task's value is never cut short by the caller's cancellation (and never cancels it).
        await task.value
        if mine == generation { restart = nil }
    }

    private func runRestart(_ query: SportUpcomingQuery, generation mine: Int) async {
        guard let fetch else { return }
        do {
            let page = try await fetch(query, nil)
            guard mine == generation else { return }
            items = SportUpcomingPaging.merged([], page.items)
            nextCursor = page.nextCursor
            complete = page.complete
            asked = []
            revision += 1
            loadingMore = false
            phase = .loaded
        } catch {
            guard mine == generation else { return }
            loadingMore = false
            if SportUpcomingPaging.isMissing(error) {
                phase = .fallback
                items = []
                nextCursor = nil
                complete = true
                return
            }
            // Any other failure (a cancellation of the loader's own task included): the pages stay, with Try again.
            restartFailed = true
            moreFailed = true
        }
    }

    /// #437 (Codex R2, high): the first page failed (not a 404): the pop-up, with no rows to show, offers Try again.
    package var firstPageFailed: Bool { phase == .failed && query != nil }

    /// #437 (Codex R2, high): the pop-up's Try again after the first page failed: asks for it again.
    package func retryFirstPage() async {
        guard firstPageFailed else { return }
        restartedForCursor = false
        await firstPage()
    }

    private func firstPage() async {
        guard let fetch, let query else { return }
        generation += 1
        let mine = generation
        // Codex R2 (medium): a new first page supersedes a refused cursor's restart.
        restart?.cancel()
        restart = nil
        restartFailed = false
        phase = .loading
        items = []
        nextCursor = nil
        complete = true
        loadingMore = false
        moreFailed = false
        asked = []
        // #544 (Codex, high): the loader owns the request, as it owns a restart. It ran in the view's task: a filter cleared
        // and chosen again before the cancelled one had unwound found it still loading, then it reset to `.idle` with
        // nothing left to ask again (the spinner stayed).
        first?.cancel()
        let task = Task { await self.runFirstPage(query, fetch: fetch, generation: mine) }
        first = task
        await task.value
    }

    private func runFirstPage(_ query: SportUpcomingQuery, fetch: Fetch, generation mine: Int) async {
        do {
            let page = try await fetch(query, nil)
            guard mine == generation else { return }
            items = SportUpcomingPaging.merged([], page.items)
            nextCursor = page.nextCursor
            complete = page.complete
            revision += 1
            phase = .loaded
        } catch {
            guard mine == generation else { return }
            // #544: a cancellation too: the loader owns this request and a newer one has been ruled out above, so it came
            // from below (a session closed) and nothing would ask again: Try again, never a spinner for good.
            phase = SportUpcomingPaging.isMissing(error) ? .fallback : .failed
        }
    }
}

// MARK: Rows

nonisolated extension SportScheduleRules {
    /// Upcoming from the server's pages: the near window's cards as `rows(_:cards:…)` lists them (the front page's own
    /// copy when it has the card, which is kept fresh, never one now live or over; an F1 weekend one row),
    /// then each season-schedule and calendar card as a planned row. Soonest first.
    /// `asOf`: the front answer's own time, so the list and Live now divide the games alike; nil: the context's.
    package static func rows(_ scope: Scope, upcoming items: [SportUpcomingItem], frontGames: [SportsGame],
                     asOf now: Double? = nil, context: Context, mark: (SportsGame) -> PigRecordingState?,
                     plannedMark: (SportsGame) -> PigRecordingState? = { _ in nil }) -> [Row] {
        let byID = Dictionary(frontGames.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Codex R2 (medium): every item is resolved against the front page's cards first (ids match by contract:
        // `espn:<path>:<eventId>`): a season-schedule card that has since come into the near window, with its channels,
        // is the front page's card (recordable), never a planned row, while the pop-up stays open.
        // A weekly league's next round (no press or hold action on the home either) is listed as a planned row.
        let resolved = items.map { original -> SportUpcomingItem in
            var item = original
            if item.planned, let card = byID[item.id] {
                item = SportUpcomingItem(game: card, source: .scoreboard)
            }
            guard !item.planned, item.game.nextRound == true else { return item }
            // Codex fix check (low): a planned item matched to a next-round placeholder keeps its own time validity (a
            // day-only fixture stays day-only).
            return SportUpcomingItem(game: item.game, source: .schedule, listed: item.listed,
                                     timeValid: item.timeValid && original.timeValid)
        }
        let now = now ?? context.now.timeIntervalSince1970 * 1000
        let near = resolved.filter { !$0.planned }.map { byID[$0.id] ?? $0.game }
            .filter { !$0.terminal && !SportFrontText.inLiveNow($0, at: now) && SportFrontBannerRules.inRow($0) }
        // PigTV#621: the server's pages begin at now, so a started fixture that is not in Live now comes from the front page.
        let paged = Set(items.map(\.id))
        let started = frontGames.filter {
            $0.start <= now && !paged.contains($0.id) && !$0.terminal && $0.nextRound != true
                && !SportFrontText.inLiveNow($0, at: now) && SportFrontBannerRules.inRow($0)
        }
        var out = rows(scope, cards: started + near, context: context, mark: mark)
        let shown = Set(out.map(\.id) + out.flatMap { $0.sessions.compactMap { $0.game?.id } })
        out += resolved.filter { $0.planned && !shown.contains($0.id) }.compactMap { plannedRow($0, context: context, mark: plannedMark) }
        return out.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// A season-schedule card (the day and its time, the day alone when the time is to be decided) or a calendar card
    /// (the event's name, its first day, its dates under the title). No sessions. `mark` (#540): a game already set to
    /// record once it is listed.
    package static func plannedRow(_ item: SportUpcomingItem, context: Context,
                                   mark: (SportsGame) -> PigRecordingState? = { _ in nil }) -> Row? {
        guard item.planned, let base = row([item.game], context: context, mark: { _ in nil }) else { return nil }
        let game = item.game
        let when = SportHomeRules.when(game.start, calendar: context.calendar)
        let kind: Planned = item.source == .calendar ? .calendar : .schedule
        var time = item.timeValid ? when.time : ""
        var subtitle = base.subtitle
        if kind == .calendar {
            time = ""
            let first = Date(timeIntervalSince1970: game.start / 1000)
            let last = Date(timeIntervalSince1970: max(game.start, game.end ?? game.start) / 1000)
            let dates = range(from: first, to: last, timeZone: context.timeZone, spaced: false)
            subtitle = [dates, base.subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return Row(id: game.id, start: game.start, day: when.day, time: time, live: false, art: base.art,
                   title: base.title, subtitle: subtitle?.isEmpty == false ? subtitle : nil, followed: base.followed,
                   competition: base.competition, league: base.league, sport: base.sport, teams: base.teams,
                   mark: kind == .schedule ? mark(game) : nil, sessions: [], game: game, event: nil, planned: kind)
    }
}

#if DEBUG
/// #437 (T3): Upcoming's pages for the UI tests, offline: PIGTV_UI_TEST_UPCOMING_JSON (base64) is
/// `{ "<scope>": [page, …], "<scope>|team:<follow name>": [page, …] }`, each page's `nextCursor` the next page's index
/// ("1", "2") or null. A query with no key answers 404 (an older server: today's Upcoming).
package enum SportUpcomingFixture {
    package static let pages: [String: [SportUpcomingPage]]? = {
        guard let base64 = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_UPCOMING_JSON"],
              let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONDecoder().decode([String: [SportUpcomingPage]].self, from: data)
    }()

    /// PIGTV_UI_TEST_UPCOMING_TEAM: Upcoming opens with this team chosen in its team filter.
    package static let team: String? = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_UPCOMING_TEAM"].flatMap { $0.isEmpty ? nil : $0 }

    /// `<scope>`, `<scope>|team:<name>`, or with a league `<scope>|league:<league>|team:<name>` (the probe's `limit`
    /// answers the same pages).
    package static func key(_ query: SportUpcomingQuery) -> String {
        let league = query.league.map { "|league:\($0)" } ?? ""
        return query.team.map { "\(query.scope.rawValue)\(league)|team:\($0)" } ?? query.scope.rawValue + league
    }

    package static func page(_ query: SportUpcomingQuery, cursor: String?) throws -> SportUpcomingPage {
        guard let list = pages?[key(query)] else { throw PigTVError.http(404) }
        let index = cursor.flatMap { Int($0) } ?? 0
        guard list.indices.contains(index) else { throw PigTVError.http(400) }
        return list[index]
    }

    /// PIGTV_UI_TEST_UPCOMING_LEAGUE_WAIT (seconds): a competition's first page (`league=`, no cursor) takes this long, and
    /// the first one asked for fails (PigTV#544: the spinner, then Try again).
    private static let leagueWait = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_UPCOMING_LEAGUE_WAIT"].flatMap(Double.init)
    private static var leagueFailed = false

    package static func answer(_ query: SportUpcomingQuery, cursor: String?) async throws -> SportUpcomingPage {
        if let leagueWait, query.league != nil, query.team == nil, cursor == nil {
            let fails = !leagueFailed
            leagueFailed = true
            try await Task.sleep(for: .seconds(leagueWait))
            if fails { throw PigTVError.http(500) }
        }
        return try page(query, cursor: cursor)
    }
}
#endif
