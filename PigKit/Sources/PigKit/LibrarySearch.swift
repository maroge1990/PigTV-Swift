import Foundation
import Combine

// #57: the search answer's models are in LibrarySearchModels.swift (compiled into the contract checks too).

// MARK: Sections

/// Search's groups, in the order they are drawn (D-66): Team, Games, Programmes, Channels, Recordings.
nonisolated package enum LibrarySearchSection: String, CaseIterable, Identifiable, Sendable {
    case teams, games, programmes, channels, recordings
    package var id: String { rawValue }

    /// Before typing, with no recent searches: what the server's search finds; the guide's words only for an older server
    /// (404), whose search looks through the loaded guide.
    package static func hint(guideOnly: Bool) -> String {
        guideOnly ? "Type two letters or more: channels by name, and programmes in the next 24 hours."
                  : "Search programmes, channels, teams, games and recordings"
    }

    /// The group's heading. The guide's search (an older server) keeps its words for programmes: it looks a day ahead.
    package func title(count: Int, source: LibrarySearchResults.Source = .server) -> String {
        if self == .programmes && source == .guide { return "Programmes · next 24 hours" }
        return switch self {
        case .teams: count == 1 ? "Team" : "Teams"
        case .games: count == 1 ? "Game" : "Games"
        case .programmes: count == 1 ? "Programme" : "Programmes"
        case .channels: count == 1 ? "Channel" : "Channels"
        case .recordings: count == 1 ? "Recording" : "Recordings"
        }
    }
}

/// What Search shows for one query. Pure; tested (LibrarySearchTests).
nonisolated package struct LibrarySearchResults: Sendable {
    /// Where the results came from: the server's index, or the loaded guide (an older server, or the server failed).
    nonisolated package enum Source: Equatable, Sendable { case server, guide }

    package var query: String
    package var source: Source
    package var teams: [LibrarySearchTeam] = []
    package var games: [SportEvent] = []
    package var programmes: [GuideSearchHit] = []
    package var channels: [GuideChannel] = []
    package var recordings: [Recording] = []
    /// The server was asked and failed (not a 404): these are the guide's results instead.
    package var serverFailed = false

    package init(query: String, source: Source, teams: [LibrarySearchTeam] = [], games: [SportEvent] = [],
         programmes: [GuideSearchHit] = [], channels: [GuideChannel] = [], recordings: [Recording] = [],
         serverFailed: Bool = false) {
        self.query = query; self.source = source; self.teams = teams; self.games = games; self.programmes = programmes
        self.channels = channels; self.recordings = recordings; self.serverFailed = serverFailed
    }

    package init(_ response: LibrarySearchResponse, query: String) {
        var seen = Set<String>()
        self.init(query: query, source: .server, teams: response.teams, games: response.events,
                  programmes: response.programmes,
                  // A cross-listed channel once (as the guide's search).
                  channels: response.channels.filter { seen.insert($0.identityKey).inserted },
                  recordings: response.recordings)
    }

    /// The loaded guide's search (`GuideSearch`): channels and programmes only.
    package init(guide: GuideSearch.Results, query: String, serverFailed: Bool = false) {
        self.init(query: query, source: .guide, programmes: guide.programmes, channels: guide.channels,
                  serverFailed: serverFailed)
    }

    package func count(_ section: LibrarySearchSection) -> Int {
        switch section {
        case .teams: teams.count
        case .games: games.count
        case .programmes: programmes.count
        case .channels: channels.count
        case .recordings: recordings.count
        }
    }

    /// The sections drawn: only those with results, in D-66's order.
    package var sections: [LibrarySearchSection] { LibrarySearchSection.allCases.filter { count($0) > 0 } }
    package var isEmpty: Bool { sections.isEmpty }
}

/// Four rows a section, then "Show all" in place.
nonisolated package enum LibrarySearchLayout {
    package static let collapsedRows = 4

    /// How many rows the section draws.
    package static func visible(_ count: Int, expanded: Bool) -> Int { expanded ? count : min(count, collapsedRows) }
    /// "Show all" is offered: there are more rows than the collapsed section draws.
    package static func offersShowAll(_ count: Int, expanded: Bool) -> Bool { !expanded && count > collapsedRows }
}

/// 1.3.1 (Codex): the lines Search shows of its follow presses, one a team row: a press answers for its own row only, so
/// another row's success never takes away "still being recorded". Pure; tested.
nonisolated package struct SearchFollowNotes: Equatable, Sendable {
    private var notes: [(key: String, line: String)] = []
    package var lines: [String] { notes.map(\.line) }

    mutating package func set(_ line: String?, for key: String) {
        notes.removeAll { $0.key == key }
        if let line { notes.append((key: key, line: line)) }
    }

    package static func == (a: Self, b: Self) -> Bool { a.notes.elementsEqual(b.notes) { $0 == $1 } }

    package init() {}
}

/// Follow on a team row: the sport whose followed leagues include the team's league. Pure; tested.
nonisolated package enum LibrarySearchFollow {
    /// nil: the league is not followed (Follow is not offered: Settings › Sport adds a league first).
    package static func sport(forLeague league: String, in follows: SportFollows?) -> String? {
        let wanted = league.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        return follows?.sports.first { entry in
            entry.leagues.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        }?.sport
    }

    /// 1.3.1: the sport a team's league belongs to, and the league as it is to be stored: a followed league's sport (its
    /// spelling there), else the catalogue's (its canonical name). nil: neither knows the league.
    package static func home(ofLeague league: String, in follows: SportFollows?,
                     catalog: SportCatalog) -> (sport: String, league: String)? {
        let wanted = league.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        func same(_ a: String) -> Bool { a.caseInsensitiveCompare(wanted) == .orderedSame }
        for entry in follows?.sports ?? [] {
            if let found = entry.leagues.first(where: same) { return (entry.sport, found) }
        }
        for sport in catalog.sports {
            if let found = sport.leagues.first(where: { same($0.league) }) { return (sport.sport, found.league) }
        }
        return nil
    }

    /// The followed name that is this team, as the follows store it: matched as the server matches Search's `followed`
    /// (`SportFollowLogic.personKey`: accents, case and punctuation aside), so "Atlético Madrid" from a roster is the
    /// stored "Atletico Madrid". nil: not followed in `sport`.
    package static func followedName(_ name: String, sport: String, in follows: SportFollows) -> String? {
        followedNames(name, sport: sport, in: follows).first
    }

    /// Every stored spelling of this team (the server keeps "Atletico Madrid" and "Atlético Madrid" as two names).
    package static func followedNames(_ name: String, sport: String, in follows: SportFollows) -> [String] {
        let key = SportFollowLogic.personKey(name)
        guard !key.isEmpty else { return [] }
        return follows.entry(sport)?.teams.filter { SportFollowLogic.personKey($0) == key } ?? []
    }

    /// Whether the account follows the team: its name is among its league's sport's followed names (C-U: one list for
    /// the whole sport). nil when that cannot be told (no follows, or the league is unknown): the search's own `followed`
    /// then stands. The search's `followed` is from before the search, so it is not used once the follows are known.
    package static func isFollowed(name: String, league: String, in follows: SportFollows?, catalog: SportCatalog) -> Bool? {
        guard let follows, let home = home(ofLeague: league, in: follows, catalog: catalog) else { return nil }
        return followedName(name, sport: home.sport, in: follows) != nil
    }

    /// What Select on a team row does.
    nonisolated package enum FollowChange: Equatable, Sendable {
        /// Follow the name in `sport`, adding the sport and `league` first when the account does not follow them.
        case follow(sport: String, league: String)
        /// Stop following `name` (the spelling the follows store) in `sport`; its leagues and the sport stay followed.
        case unfollow(sport: String, name: String)
    }

    /// 1.3.1: Select on a team row toggles it. `followed`: what the row shows. nil: nothing can be done (the follows are
    /// not known, or neither they nor the catalogue know the team's league).
    package static func toggle(name: String, league: String, followed: Bool, follows: SportFollows?,
                       catalog: SportCatalog) -> FollowChange? {
        guard let follows, let home = home(ofLeague: league, in: follows, catalog: catalog) else { return nil }
        guard followed else { return .follow(sport: home.sport, league: home.league) }
        return .unfollow(sport: home.sport, name: followedName(name, sport: home.sport, in: follows) ?? name)
    }

    /// The follows after following `name` in `sport` from a search: the sport is added at the end when not followed, the
    /// league after the sport's own when not among them, then the name (`SportFollowLogic.addName`'s limits). An error
    /// (followed already, in any spelling the server takes for the same name; too many names) leaves the state as it was.
    package static func following(_ state: SportFollows, name: String, sport: String,
                          league: String) -> (state: SportFollows, error: String?) {
        if let stored = followedName(name, sport: sport, in: state) { return (state, "\(stored) is followed already.") }
        var next = state
        if let i = next.sports.firstIndex(where: { $0.sport == sport }) {
            if !next.sports[i].leagues.contains(where: { $0.caseInsensitiveCompare(league) == .orderedSame }) {
                next.sports[i].leagues.append(league)
            }
        } else {
            next.sports.append(.init(sport: sport, leagues: [league]))
        }
        let added = SportFollowLogic.addName(next, sport, name)
        if let error = added.error { return (state, error) }
        if added.state == next { return (state, nil) } // an empty name: nothing to follow, nothing added
        return (added.state, nil)
    }
}

// MARK: Recent searches

/// The last eight searches on this device (not synced: D-66), newest first, each once (case aside).
@MainActor
package struct RecentSearches {
    package static let key = "pigtv.search.recent"
    package static let limit = 8
    package let defaults: UserDefaults

    package init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    package var all: [String] { Array((defaults.stringArray(forKey: Self.key) ?? []).prefix(Self.limit)) }

    /// Keeps a search that was run (two letters or more). -> the list now.
    @discardableResult
    package func add(_ query: String) -> [String] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= LibrarySearchRunner.minimumLength else { return all }
        let list = Array(([text] + all.filter { $0.caseInsensitiveCompare(text) != .orderedSame }).prefix(Self.limit))
        defaults.set(list, forKey: Self.key)
        return list
    }

    @discardableResult
    package func remove(_ query: String) -> [String] {
        let list = all.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        defaults.set(list, forKey: Self.key)
        return list
    }

    package func clear() { defaults.removeObject(forKey: Self.key) }
}

// MARK: Running a search

extension APIClient {
    /// #57: `GET library/search`, decoded off the main actor. 400 for fewer than two letters; 404 on an older server.
    package func librarySearch(_ query: String, limit: Int = LibrarySearchRunner.serverLimit) async throws -> LibrarySearchResponse {
        try await decodedOffMain("library/search", query: [URLQueryItem(name: "q", value: query),
                                                           URLQueryItem(name: "limit", value: String(limit))])
    }
}

/// Runs Search as the viewer types: 300 ms after the last change, one request at a time (a newer query cancels the one
/// before, and an answer for an older query is never shown). A 404 (an older server) switches to the loaded guide's
/// search for the rest of the page's life; any other failure shows the guide's results for that query, marked.
@MainActor
final package class LibrarySearchRunner: ObservableObject {
    package static let minimumLength = 2
    package static let serverLimit = 20

    package typealias Fetch = @MainActor (String) async throws -> LibrarySearchResponse
    typealias Fallback = @MainActor (String, _ serverFailed: Bool) async -> LibrarySearchResults

    /// The results shown (for `searched`); nil before the first search, and after the query is cleared.
    @Published private(set) var results: LibrarySearchResults?
    /// The query the results are for (trimmed).
    @Published private(set) var searched: String?
    /// A search is waiting or running for the current query.
    @Published private(set) var busy = false
    /// The server answered 404: it has no search endpoint, so the guide is searched instead.
    private(set) var serverMissing = false
    /// Searches go through the loaded guide (no server search, or an older server).
    var usesGuide: Bool { fetch == nil || serverMissing }

    private let fetch: Fetch?
    private let fallback: Fallback
    private let debounce: Duration
    private var task: Task<Void, Never>?
    private var generation = 0

    /// `fetch` nil: no server search at all (the offline fixtures).
    init(fetch: Fetch?, fallback: @escaping Fallback, debounce: Duration = .milliseconds(300)) {
        self.fetch = fetch
        self.fallback = fallback
        self.debounce = debounce
    }

    /// The query changed: searches it once it has stayed for the debounce, cancelling whatever was running.
    func update(_ query: String) {
        task?.cancel()
        generation += 1
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= Self.minimumLength else {
            task = nil
            busy = false
            results = nil
            searched = nil
            return
        }
        let mine = generation
        busy = true
        let debounce = self.debounce
        task = Task { [weak self] in
            do { try await Task.sleep(for: debounce) } catch { return }
            guard let self, !Task.isCancelled, self.generation == mine else { return }
            let found = await self.search(text)
            // A newer query (or a cleared one) owns the page now: this answer is dropped.
            guard let found, !Task.isCancelled, self.generation == mine else { return }
            self.results = found
            self.searched = text
            self.busy = false
        }
    }

    /// Searches again now (the guide finished loading, or a retry).
    func refresh(_ query: String) { update(query) }

    /// The results for `query` as it is on screen, or nil: an answer for an earlier query is never shown (or acted on)
    /// under a newer one; the page shows that it is searching instead.
    func results(for query: String) -> LibrarySearchResults? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let results, searched == text, text.count >= Self.minimumLength else { return nil }
        return results
    }

    /// The page is back on screen (a result's page was popped): a query whose search was interrupted (`cancel` on
    /// leaving) and has no results of its own is searched again.
    func resume(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= Self.minimumLength, results(for: text) == nil, !busy else { return }
        update(query)
    }

    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        busy = false
    }

    /// nil: cancelled.
    private func search(_ text: String) async -> LibrarySearchResults? {
        guard let fetch, !serverMissing else { return await fallback(text, false) }
        do {
            let response = try await fetch(text)
            return LibrarySearchResults(response, query: text)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return nil }
            if Self.isOlderServer(error) {
                serverMissing = true
                return await fallback(text, false)
            }
            return await fallback(text, true)
        }
    }

    /// The server has no search endpoint (it is older than #57's index).
    static func isOlderServer(_ error: Error) -> Bool {
        if case PigTVError.http(404) = error { return true }
        return false
    }
}
