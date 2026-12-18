import Foundation
import Combine

// 1.16.0 (SPEC-sport-home.md › Settings › Sport, Mock 8; Team pop-up, Mock 9; Choose competitions, Mock 10; Add favourite,
// Mock 11; Consistency review Q1, Q2, Q4, Q5): Settings › Sport on the Apple TV and the iPad. Scores (Hide scores, Score
// delay), My competitions (one row per followed sport, its competitions, "+ Add sport") and My favourites (a 3-column grid
// of the followed teams and people across sports, the rose ring on one whose Record all games is on, "+ Add favourite" with
// the server's `sportTeamIds`). What the page and its pop-ups say and do is decided here (pure, `SettingsSportHomeTests`);
// the views are `SettingsSportHomeView.swift`. The iPhone keeps its Settings › Sport (`SportSettingsSection`).

nonisolated enum SettingsSportHome {
    // MARK: My competitions

    /// A sport row's right side: its competitions by label, in the account's order ("Premier League, Champions League").
    /// The row draws it on one line and truncates it.
    static func competitions(_ entry: SportFollows.Entry, catalog: SportCatalog) -> String {
        entry.leagues.map(catalog.label).joined(separator: ", ")
    }

    /// A sport row as VoiceOver (and the UI tests) read it: its place in the account's order, then the sport.
    static func rowLabel(_ entry: SportFollows.Entry, number: Int) -> String { "\(number), \(entry.sport)" }

    // MARK: My favourites

    /// One card of My favourites: a followed team or person, its logo (nil: the name alone, e.g. a driver), and the
    /// rose ring when its Record all games rule is on (Q1).
    struct Favourite: Equatable, Identifiable, Sendable {
        let sport: String
        let name: String
        let logo: String?
        let records: Bool
        var id: String { "\(sport)|\(name)" }
    }

    /// Every followed name across sports, in the account's sport order and each sport's own order (teams and people
    /// alike). `records`: whether the name's Record all games rule is on.
    static func favourites(_ follows: SportFollows, logos: [SportFront.Follow],
                           records: (_ sport: String, _ name: String) -> Bool) -> [Favourite] {
        follows.sports.flatMap { entry in
            SettingsSportLogos.names(entry, follows: logos).map { named in
                Favourite(sport: entry.sport, name: named.name, logo: named.logo, records: records(entry.sport, named.name))
            }
        }
    }

    /// "+ Add favourite" is the grid's last cell only where the server can search names across sports (`sportTeamIds`).
    static func showsAddFavourite(teamIds: Bool) -> Bool { teamIds }

    // MARK: Choose competitions

    /// One row of Choose competitions: a catalogue competition of the sport and whether it is followed.
    struct CompetitionRow: Equatable, Identifiable, Sendable {
        let league: String
        let label: String
        let on: Bool
        var id: String { league }
    }

    /// The sport's catalogue competitions in the catalogue's order, those matching `search` (label or name, any case
    /// or accent; empty: all).
    static func competitionRows(_ sport: String, catalog: SportCatalog, follows: SportFollows?, search: String = "") -> [CompetitionRow] {
        let followed = Set(follows?.entry(sport)?.leagues ?? [])
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (catalog.sport(sport)?.leagues ?? []).filter { league in
            q.isEmpty || [league.label, league.league].contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.map { CompetitionRow(league: $0.league, label: $0.label, on: followed.contains($0.league)) }
    }

    /// What a press on a competition's switch does: follow it, unfollow it, or (the sport's last: a sport keeps at least
    /// one, the server's rule) stop following the sport, which closes the pop-up.
    enum CompetitionPress: Equatable, Sendable { case add, remove, stopSport }

    static func press(_ league: String, entry: SportFollows.Entry?) -> CompetitionPress {
        guard let entry, entry.leagues.contains(league) else { return .add }
        return entry.leagues.count <= 1 ? .stopSport : .remove
    }

    // MARK: Undo (Q4: act, then Undo)

    /// A name unfollowed from the team pop-up, as Undo puts it back.
    struct Removed: Equatable, Sendable {
        let sport: String
        let name: String
        let ids: [SportTeamID]
    }

    /// A sport stopped from Choose competitions, as Undo puts it back (its place in the order).
    struct RemovedSport: Equatable, Sendable {
        let entry: SportFollows.Entry
        let index: Int
    }

    /// Undo of an unfollow: the name back at the end of its sport with its ids (once each). Nothing when the sport is no
    /// longer followed or the name is followed again.
    static func restoring(_ state: SportFollows, _ removed: Removed) -> SportFollows {
        guard let i = state.sports.firstIndex(where: { $0.sport == removed.sport }) else { return state }
        var next = state
        if !next.sports[i].teams.contains(where: { SportFollowLogic.same($0, removed.name) }) {
            next.sports[i].teams.append(removed.name)
        }
        for id in removed.ids where !next.sports[i].teamIds.contains(id) { next.sports[i].teamIds.append(id) }
        return next
    }

    /// Undo of a sport stopped: the sport back at its place, as it was (nothing when it is followed again).
    static func restoringSport(_ state: SportFollows, _ removed: RemovedSport) -> SportFollows {
        guard state.entry(removed.entry.sport) == nil else { return state }
        var next = state
        next.sports.insert(removed.entry, at: min(max(0, removed.index), next.sports.count))
        return next
    }

    static func unfollowed(_ name: String) -> String { "Unfollowed \(name)" }
    static func stoppedRecording(_ name: String) -> String { "Stopped recording \(name) games" }
    static func stoppedFollowing(_ sport: String) -> String { "Stopped following \(sport)" }

    // MARK: Add favourite (identity: espnId + league, or name + league without an id)

    /// Whether a search row is followed: its name followed in its sport and, when the name has ESPN ids, that row's id
    /// among them (a name with no ids is matched by name, so every row of it is on).
    static func isFavourite(_ result: SportNameSearch.Result, in follows: SportFollows?) -> Bool {
        guard let entry = follows?.entry(result.sport),
              let stored = entry.teams.first(where: { SportFollowLogic.same($0, result.name) }) else { return false }
        let ids = entry.ids(of: stored)
        guard !ids.isEmpty else { return true }
        if let espnId = result.espnId { return ids.contains { $0.espnId == espnId && $0.league == result.league } }
        return ids.contains { $0.league == result.league }
    }

    static func unknownLeague(_ name: String) -> String { "\(name) can't be followed: PigTV has no sport for its league." }

    /// A search row switched on: the name in its sport with its ESPN id; the sport followed with that competition when it
    /// is not, the competition added when the sport is followed without it. -> the state, or why not.
    static func adding(_ state: SportFollows, _ result: SportNameSearch.Result, catalog: SportCatalog)
        -> (state: SportFollows, error: String?) {
        let catalogued = catalog.sport(result.sport)?.leagues.contains { $0.league == result.league }
        var next = state
        if next.entry(result.sport) == nil {
            guard catalogued == true else { return (state, unknownLeague(result.name)) }
            next.sports.append(.init(sport: result.sport, leagues: [result.league]))
        }
        guard let i = next.sports.firstIndex(where: { $0.sport == result.sport }) else { return (state, nil) }
        // A competition the catalogue does not list for the sport is never sent (the server refuses it); an unread
        // catalogue (nil) is not taken to lack it.
        if !next.sports[i].leagues.contains(result.league), catalogued != false { next.sports[i].leagues.append(result.league) }
        var stored = next.sports[i].teams.first { SportFollowLogic.same($0, result.name) }
        if stored == nil {
            let added = SportFollowLogic.addName(next, result.sport, result.name)
            if let error = added.error { return (state, error) }
            next = added.state
            stored = next.sports[i].teams.last
        }
        if let id = result.teamID, let stored {
            let kept = SportTeamID(name: stored, espnId: id.espnId, league: id.league)
            if !next.sports[i].teamIds.contains(where: { $0.espnId == kept.espnId && $0.league == kept.league }) {
                next.sports[i].teamIds.append(kept)
            }
        }
        return (next, nil)
    }

    /// A search row switched off: that row's id goes; the name goes too once it has no id left (or never had one).
    static func removing(_ state: SportFollows, _ result: SportNameSearch.Result) -> SportFollows {
        guard let i = state.sports.firstIndex(where: { $0.sport == result.sport }),
              let stored = state.sports[i].teams.first(where: { SportFollowLogic.same($0, result.name) }) else { return state }
        let ids = state.sports[i].ids(of: stored)
        let thisRow: (SportTeamID) -> Bool = { id in
            id.league == result.league && (result.espnId.map { id.espnId == $0 } ?? true)
        }
        let left = ids.filter { !thisRow($0) }
        if left.isEmpty { return SportFollowLogic.removeNames(state, result.sport, [stored]) }
        var next = state
        next.sports[i].teamIds.removeAll { SportFollowLogic.same($0.name, stored) && thisRow($0) }
        return next
    }

    // MARK: The team pop-up's Next recording

    /// The next game the team's rule has booked: its title ("Arsenal v Liverpool"), "Premier League · Sun 7 Mar 5:00
    /// pm" (the competition, when the Sport front page has the game), and its mark (Q1: the rose ring; the dot while
    /// recording).
    struct NextRecording: Equatable, Sendable {
        let title: String
        let line: String
        let mark: PigRecordingState
        let scheduleID: Int
    }

    /// The soonest active booking made by `rule` (on) that has not ended and is not being removed; nil: none (the pop-up
    /// leaves the section out).
    static func nextRecording(rule: RecordingRule?, schedules: [ScheduledRecording], hidden: (ScheduledRecording) -> Bool,
                              games: [SportsGame], label: (String) -> String, now: Date,
                              calendar: Calendar = .current) -> NextRecording? {
        guard let rule, rule.isOn else { return nil }
        let nowMs = now.timeIntervalSince1970 * 1000
        let booked = schedules.filter { $0.rule_id == rule.id && $0.isActive && $0.guideEnd > nowMs && !hidden($0) }
            .min { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
        guard let booked else { return nil }
        let game = booked.game.flatMap { id in games.first { $0.id == id } }
        let title: String
        if let game, game.competitors.count == 2 {
            title = "\(game.competitors[0].name) v \(game.competitors[1].name)"
        } else {
            title = booked.title
        }
        let when = SportHomeRules.when(booked.program_start, calendar: calendar)
        let line = [game.map { label($0.league) }, "\(when.day) \(when.time)"].compactMap { $0 }.joined(separator: " · ")
        return NextRecording(title: title, line: line, mark: PigScheduleMark.state(status: booked.status) ?? .willRecord,
                             scheduleID: booked.id)
    }
}

/// 1.16.0 (Add favourite): the search under the field. A query is asked once it has rested `debounce` (300 ms) and has 2
/// to 60 characters; only the latest query's answer is shown (an older one arriving late is dropped), and a shorter query
/// clears the list. `fetch` is the model's `searchNames` (tests give their own).
@MainActor
final class SportNameSearchModel: ObservableObject {
    typealias Fetch = @MainActor (String) async throws -> [SportNameSearch.Result]

    @Published private(set) var results: [SportNameSearch.Result] = []
    /// The latest query's search failed (its words: `failedWords`).
    @Published private(set) var failed = false
    /// A query is waiting or being asked.
    @Published private(set) var searching = false
    /// The query whose answer `results` is ("" before any).
    @Published private(set) var answered = ""

    static let failedWords = "Search isn't working right now. Try again."
    static let noneWords = "No matches"

    var debounce: Duration = .milliseconds(300)
    private let fetch: Fetch
    private var generation = 0
    private var task: Task<Void, Never>?

    init(fetch: @escaping Fetch) { self.fetch = fetch }

    /// The field changed.
    func query(_ text: String) {
        task?.cancel()
        generation += 1
        let mine = generation
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SportNameSearch.asks(q) else {
            results = []
            failed = false
            searching = false
            answered = ""
            return
        }
        // Codex R1 (M5): the rows shown belong to the query asked last; another one hides them at once (a press on one would
        // follow or unfollow a name the field no longer asks for) until its own answer comes. The same query keeps them.
        if q == answered, !failed {
            searching = false
            return
        }
        results = []
        failed = false
        answered = ""
        searching = true
        let wait = debounce
        task = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, self.generation == mine else { return }
            let found: Result<[SportNameSearch.Result], Error>
            do { found = .success(try await self.fetch(q)) } catch { found = .failure(error) }
            // A newer query has been typed meanwhile: this answer is stale.
            guard self.generation == mine else { return }
            switch found {
            case .success(let rows):
                self.results = rows
                self.failed = false
            case .failure(let error):
                if UserMessage.isCancellation(error) { return }
                self.results = []
                self.failed = true
            }
            self.answered = q
            self.searching = false
        }
    }

    /// Tests: waits for the query in flight.
    func settled() async { await task?.value }
}
