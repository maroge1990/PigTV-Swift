import Foundation
import PigBase

// C-U (server 0391, #193, D-41; Apple #200): what an account follows, sport -> leagues -> teams, and Settings › Sport's
// pure rules, ported from the web's `SportFollowModel` (public/js/pages/SportSettings.js) so both apps behave alike.
// Everything here is nonisolated: the Swift 5 test target and the contract checks call it directly.

/// `GET/PUT /api/sports/follows`: the account's sports in its order, each with its leagues (at least one, in order) and
/// its followed teams or people (one list for the whole sport).
nonisolated package struct SportFollows: Codable, Equatable, Sendable {
    package var spoilerFree: Bool
    package var sports: [Entry]

    nonisolated package struct Entry: Codable, Equatable, Sendable {
        package var sport: String
        package var leagues: [String]
        package var teams: [String]
        /// 1.16.0 (server `sportTeamIds`): the ESPN team(s) behind followed names. A name with none is matched by name, as
        /// before. The server leaves the list out when a sport has none (and an older server always does).
        package var teamIds: [SportTeamID]

        package init(sport: String, leagues: [String], teams: [String] = [], teamIds: [SportTeamID] = []) {
            self.sport = sport
            self.leagues = leagues
            self.teams = teams
            self.teamIds = teamIds
        }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sport = try c.decode(String.self, forKey: .sport)
            leagues = (try? c.decode([String].self, forKey: .leagues)) ?? []
            teams = (try? c.decode([String].self, forKey: .teams)) ?? []
            // Absent (or not a list): none. An entry that does not decode is skipped.
            let listed: [FollowLossy<SportTeamID>]? = try? c.decodeIfPresent([FollowLossy<SportTeamID>].self, forKey: .teamIds)
            teamIds = listed?.compactMap(\.value) ?? []
        }

        private enum CodingKeys: String, CodingKey { case sport, leagues, teams, teamIds }

        /// The C-U shape: `teamIds` only when the sport has some to send (an older server, and a sport with none, get
        /// exactly the keys they always did).
        package func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(sport, forKey: .sport)
            try c.encode(leagues, forKey: .leagues)
            try c.encode(teams, forKey: .teams)
            let ids = sentTeamIds
            if !ids.isEmpty { try c.encode(ids, forKey: .teamIds) }
        }

        /// The ids a PUT may carry: only those whose name is still followed (the server refuses any other with a 400),
        /// each once.
        package var sentTeamIds: [SportTeamID] {
            var seen = Set<SportTeamID>()
            return teamIds.filter { id in teams.contains { SportFollowLogic.same($0, id.name) } && seen.insert(id).inserted }
        }

        /// One followed name's ids (any case).
        package func ids(of name: String) -> [SportTeamID] { teamIds.filter { SportFollowLogic.same($0.name, name) } }
    }

    package init(spoilerFree: Bool = false, sports: [Entry] = []) {
        self.spoilerFree = spoilerFree
        self.sports = sports
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        spoilerFree = (try? c.decode(Bool.self, forKey: .spoilerFree)) ?? false
        sports = try c.decode([Entry].self, forKey: .sports)
    }

    package func entry(_ sport: String) -> Entry? { sports.first { $0.sport == sport } }
}

/// 1.16.0 (C-U `teamIds`): one followed name's ESPN team in one catalogue league. `espnId` is digits, sent as a string (a
/// number is read too).
/// #431 (1.19.0): the follows' GET may also carry the club's roster badge (`logo`, a `/api/logo/` path) and ESPN's
/// short display name (`shortName`); both optional (an older server leaves them out), read leniently, never sent back
/// (the PUT's `teamIds` take name, espnId and league only: `sent`) and no part of the id's identity (`==`, `hash`).
/// 1.19.0 Codex R1 (low): `Encodable` keeps them (the last-copy cache encodes the follows, so an offline restart still
/// has the badges and short names); only `sent` is the PUT's shape.
nonisolated package struct SportTeamID: Codable, Hashable, Sendable {
    package var name: String
    package var espnId: String
    package var league: String
    package var logo: String? = nil
    package var shortName: String? = nil

    package init(name: String, espnId: String, league: String, logo: String? = nil, shortName: String? = nil) {
        self.name = name
        self.espnId = espnId
        self.league = league
        self.logo = logo
        self.shortName = shortName
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        league = try c.decode(String.self, forKey: .league)
        if let text = try? c.decode(String.self, forKey: .espnId) {
            espnId = text
        } else {
            espnId = String(try c.decode(Int.self, forKey: .espnId))
        }
        // Absent, null, empty or of another type: none.
        let logoText: String? = try? c.decodeIfPresent(String.self, forKey: .logo)
        logo = logoText.flatMap { $0.isEmpty ? nil : $0 }
        let shortText: String? = try? c.decodeIfPresent(String.self, forKey: .shortName)
        shortName = shortText.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Every field (the cache's shape); a logo or short name only when there is one.
    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(espnId, forKey: .espnId)
        try c.encode(league, forKey: .league)
        try c.encodeIfPresent(logo, forKey: .logo)
        try c.encodeIfPresent(shortName, forKey: .shortName)
    }

    /// The C-U PUT shape of one id: name, espnId and league only.
    nonisolated package struct Sent: Encodable, Equatable, Sendable {
        package let name: String
        package let espnId: String
        package let league: String
    }

    /// This id as a PUT sends it.
    package var sent: Sent { Sent(name: name, espnId: espnId, league: league) }

    package static func == (a: SportTeamID, b: SportTeamID) -> Bool {
        a.name == b.name && a.espnId == b.espnId && a.league == b.league
    }

    package func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(espnId)
        hasher.combine(league)
    }

    private enum CodingKeys: String, CodingKey { case name, espnId, league, logo, shortName }
}

/// 1.16.0: `GET /api/sports/names/search?q=` (2-60 characters): names across every catalogue league, teams first, then
/// people (the server's order). The same name in two leagues is two rows.
nonisolated package struct SportNameSearch: Decodable, Equatable, Sendable {
    package let query: String
    package let results: [Result]

    nonisolated package struct Result: Decodable, Hashable, Sendable, Identifiable {
        package let name: String
        /// Digits, or nil (a name the score collector knows without an ESPN id).
        package let espnId: String?
        package let league: String
        package let sport: String
        /// An opaque same-origin logo handle (through the logo cache), or nil.
        package let logo: String?
        /// `team` or `person`.
        package let kind: String

        /// One row: its ESPN team in its league, else its name in its league (two Sydney FCs are two rows).
        package var id: String { "\(espnId.map { "espn:\($0)" } ?? "name:\(name)")|\(league)" }

        package init(name: String, espnId: String?, league: String, sport: String, logo: String? = nil, kind: String = "team") {
            self.name = name
            self.espnId = espnId
            self.league = league
            self.sport = sport
            self.logo = logo
            self.kind = kind
        }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            league = try c.decode(String.self, forKey: .league)
            sport = try c.decode(String.self, forKey: .sport)
            if let text = try? c.decodeIfPresent(String.self, forKey: .espnId) {
                espnId = text
            } else if let number = try? c.decodeIfPresent(Int.self, forKey: .espnId) {
                espnId = String(number)
            } else {
                espnId = nil
            }
            logo = try? c.decodeIfPresent(String.self, forKey: .logo)
            kind = (try? c.decode(String.self, forKey: .kind)) ?? "team"
        }

        private enum CodingKeys: String, CodingKey { case name, espnId, league, sport, logo, kind }

        /// The id a follow keeps for it (none without an ESPN id: that name is matched by name).
        package var teamID: SportTeamID? { espnId.map { SportTeamID(name: name, espnId: $0, league: league) } }
    }

    package init(query: String, results: [Result]) {
        self.query = query
        self.results = results
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        query = (try? c.decode(String.self, forKey: .query)) ?? ""
        results = ((try? c.decode([FollowLossy<Result>].self, forKey: .results)) ?? []).compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey { case query, results }

    /// The server's bounds on `q` (trimmed): 2 to 60 characters; anything else is not asked.
    package static func asks(_ text: String) -> Bool {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        return count >= 2 && count <= 60
    }
}

/// `GET /api/sports/catalog`: what can be followed, in the order Settings offers it. 0391–0398 sent plain league names;
/// those are read as a league labelled with its own name.
nonisolated package struct SportCatalog: Codable, Equatable, Sendable {
    package var sports: [Sport]

    nonisolated package struct Sport: Codable, Equatable, Sendable {
        package let sport: String
        package let leagues: [League]

        package init(sport: String, leagues: [League]) { self.sport = sport; self.leagues = leagues }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sport = try c.decode(String.self, forKey: .sport)
            leagues = try c.decode([FollowLossy<League>].self, forKey: .leagues).compactMap(\.value)
        }
    }

    nonisolated package struct League: Codable, Equatable, Sendable {
        package let league: String
        package let label: String
        package let heading: String?

        package init(league: String, label: String? = nil, heading: String? = nil) {
            self.league = league
            self.label = label ?? league
            self.heading = heading
        }

        package init(from decoder: Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.init(league: name)
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let league = try c.decode(String.self, forKey: .league)
            self.init(league: league, label: try? c.decode(String.self, forKey: .label),
                      heading: try? c.decodeIfPresent(String.self, forKey: .heading))
        }
    }

    package init(sports: [Sport] = []) { self.sports = sports }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sports = try c.decode([FollowLossy<Sport>].self, forKey: .sports).compactMap(\.value)
    }

    package func sport(_ name: String) -> Sport? { sports.first { $0.sport == name } }

    /// What Settings shows for a league ("International (men)" for cricket's `Cricket`); the name when unknown.
    package func label(_ league: String) -> String {
        for s in sports { if let l = s.leagues.first(where: { $0.league == league }) { return l.label } }
        return league
    }
}

/// `GET /api/sports/names?league=`: what can be followed in one league, in name order.
nonisolated package struct SportNames: Decodable, Equatable, Sendable {
    package let league: String
    /// `team`, or `person` for Tennis, Golf, Combat and Motorsport.
    package let kind: String
    package let names: [String]

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        league = (try? c.decode(String.self, forKey: .league)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "team"
        names = ((try? c.decode([FollowLossy<String>].self, forKey: .names)) ?? []).compactMap(\.value)
    }
    private enum CodingKeys: String, CodingKey { case league, kind, names }
}

/// `GET /api/sports/suggestions`: competitions a followed team plays in that the account does not follow.
nonisolated package struct SportSuggestions: Decodable, Equatable, Sendable {
    package let suggestions: [Suggestion]

    nonisolated package struct Suggestion: Decodable, Equatable, Sendable, Identifiable {
        package let sport: String
        package let team: String
        package let league: String
        package let label: String
        /// The team's first fixture there, ms.
        package let start: Double
        package var id: String { "\(sport)|\(team)|\(league)" }
    }

    package init(suggestions: [Suggestion]) { self.suggestions = suggestions }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        suggestions = ((try? c.decode([FollowLossy<Suggestion>].self, forKey: .suggestions)) ?? []).compactMap(\.value)
    }
    private enum CodingKeys: String, CodingKey { case suggestions }
}

/// What finding a team's "Record every game" rule needs of a C-M rule row (#278: the app's rows are `RecordingRule`, from
/// the one store Scheduled also lists).
nonisolated package protocol SportTeamRuleFields {
    var kind: String { get }
    var match: String { get }
    var sport: String? { get }
}

nonisolated extension RecordingRule: SportTeamRuleFields {}

/// A row of `GET /api/recordings/rules` (C-M), only the fields "Record every game" needs (kind `team`, 0414). #278: the
/// app reads `RecordingRule` from the recordings store; this type remains for the contract checks' decoding.
nonisolated package struct SportTeamRule: Decodable, Equatable, Sendable, SportTeamRuleFields {
    package let id: Int
    package let kind: String
    package let match: String
    package let sport: String?
    package let enabled: Bool
    package let createdByName: String?

    package init(id: Int, kind: String = "team", match: String, sport: String?, enabled: Bool = true, createdByName: String? = nil) {
        self.id = id; self.kind = kind; self.match = match; self.sport = sport; self.enabled = enabled; self.createdByName = createdByName
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        match = (try? c.decode(String.self, forKey: .match)) ?? ""
        sport = try? c.decodeIfPresent(String.self, forKey: .sport)
        // SQLite booleans may arrive as 0/1.
        if let flag = try? c.decode(Bool.self, forKey: .enabled) { enabled = flag }
        else { enabled = ((try? c.decode(Int.self, forKey: .enabled)) ?? 1) != 0 }
        createdByName = try? c.decodeIfPresent(String.self, forKey: .createdByName)
    }
    private enum CodingKeys: String, CodingKey { case id, kind, match, sport, enabled, createdByName }

    /// The rows of a rules answer; one that does not decode is skipped.
    package static func list(_ data: Data) throws -> [SportTeamRule] {
        try JSONDecoder().decode([FollowLossy<SportTeamRule>].self, from: data).compactMap(\.value)
    }
}

/// One element that may fail to decode without failing its list.
nonisolated package struct FollowLossy<Value: Decodable & Sendable>: Decodable, Sendable {
    package let value: Value?
    package init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

/// A question Settings › Sport asks before a change (an alert): `confirm` answers true, `cancel` false, and dismissing
/// it (Menu) answers `dismissAnswer`.
nonisolated package struct SportQuestion: Equatable, Sendable {
    package let title: String
    package let message: String?
    package let confirm: String
    package let cancel: String
    /// Whether `confirm` is the destructive choice (else `cancel` is).
    package let confirmIsDestructive: Bool
    package let dismissAnswer: Bool

    package init(
        title: String,
        message: String?,
        confirm: String,
        cancel: String,
        confirmIsDestructive: Bool,
        dismissAnswer: Bool
    ) {
        self.title = title
        self.message = message
        self.confirm = confirm
        self.cancel = cancel
        self.confirmIsDestructive = confirmIsDestructive
        self.dismissAnswer = dismissAnswer
    }
}

/// The web's `SportFollowModel`, rule for rule.
nonisolated package enum SportFollowLogic {
    package static let maxNames = 20
    package static let maxNameLength = 80
    /// The sports whose followed names are people (the server's `followsOf`), for before a names answer says.
    package static let personSports: Set<String> = ["Tennis", "Golf", "Combat", "Motorsport"]

    package static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The server's `personKey` (server/services/textFold.js): a name as follows compare it, lower case, accents and
    /// punctuation gone, the letters without a combining mark folded by hand ("Atlético Madrid" ~ "atletico madrid",
    /// "Bodø/Glimt" ~ "bodo glimt"). Search's `followed` is computed with it.
    package static func personKey(_ name: String) -> String {
        let fold: [Unicode.Scalar: String] = ["ø": "o", "æ": "ae", "œ": "oe", "ß": "ss", "ł": "l", "đ": "d", "ð": "d",
                                              "þ": "th", "ı": "i"]
        var out = ""
        var gap = false
        for scalar in name.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark:
                continue // an accent: dropped
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber:
                if gap && !out.isEmpty { out += " " }
                gap = false
                if let folded = fold[scalar] { out += folded } else { out.unicodeScalars.append(scalar) }
            default:
                gap = true // punctuation and spaces: one space between words, none at the ends
            }
        }
        return out
    }

    /// Spaces collapsed and trimmed, as the server stores a name.
    package static func clean(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// #256: a drag in the list. `order` is the sports as the list shows them after the drop; the state its save finds
    /// is put in that order (a sport the list did not have keeps its place after them), so a change made meanwhile on
    /// another device is not lost.
    package static func orderSports(_ state: SportFollows, _ order: [String]) -> SportFollows {
        var next = state
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        next.sports = state.sports.enumerated().sorted { a, b in
            (rank[a.element.sport] ?? order.count + a.offset, a.offset) < (rank[b.element.sport] ?? order.count + b.offset, b.offset)
        }.map(\.element)
        return next
    }

    /// A list after a drag: the rows at `source` moved to before `destination` (as SwiftUI's `onMove` reports them).
    package static func moved<T>(_ list: [T], from source: IndexSet, to destination: Int) -> [T] {
        let moving = source.filter { list.indices.contains($0) }.map { list[$0] }
        var rest = list.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let at = min(rest.count, max(0, destination - source.filter { $0 < destination }.count))
        rest.insert(contentsOf: moving, at: at)
        return rest
    }

    /// A league drag on its sport's page: like `orderSports`, applied to the state its save finds (a league the page did
    /// not show keeps its place after them).
    package static func orderLeagues(_ state: SportFollows, _ sport: String, _ order: [String]) -> SportFollows {
        var next = state
        guard let s = next.sports.firstIndex(where: { $0.sport == sport }) else { return state }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        next.sports[s].leagues = state.sports[s].leagues.enumerated().sorted { a, b in
            (rank[a.element] ?? order.count + a.offset, a.offset) < (rank[b.element] ?? order.count + b.offset, b.offset)
        }.map(\.element)
        return next
    }

    /// A followed sport added at the end with its first league (a sport needs one; a one-league sport has only that).
    package static func addSport(_ state: SportFollows, _ sport: String, catalog: SportCatalog) -> SportFollows {
        guard let entry = catalog.sport(sport), let first = entry.leagues.first, state.entry(sport) == nil else { return state }
        var next = state
        next.sports.append(.init(sport: sport, leagues: [first.league]))
        return next
    }

    package static func removeSport(_ state: SportFollows, _ sport: String) -> SportFollows {
        var next = state
        next.sports.removeAll { $0.sport == sport }
        return next
    }

    package static func addLeague(_ state: SportFollows, _ sport: String, _ league: String) -> SportFollows {
        var next = state
        if let s = next.sports.firstIndex(where: { $0.sport == sport }), !next.sports[s].leagues.contains(league) {
            next.sports[s].leagues.append(league)
        }
        return next
    }

    package static let lastLeagueError = "A sport needs at least one league: remove the sport instead."

    /// Remove a league -> the state, the followed names only that league offers (`orphans`: unfollowed with it, after a
    /// warning), or an error (a sport keeps at least one). A league whose names are not known yet (`namesOf` nil) is never
    /// taken to lack a team.
    package static func removeLeague(_ state: SportFollows, _ sport: String, _ league: String,
                             namesOf: (String) -> [String]? = { _ in nil }) -> (state: SportFollows, orphans: [String], error: String?) {
        guard let s = state.entry(sport), s.leagues.contains(league) else { return (state, [], nil) }
        if s.leagues.count == 1 { return (state, [], lastLeagueError) }
        let rest = s.leagues.filter { $0 != league }
        func has(_ l: String, _ name: String) -> Bool? { namesOf(l).map { names in names.contains { same($0, name) } } }
        let orphans = s.teams.filter { t in has(league, t) == true && rest.allSatisfy { has($0, t) == false } }
        var next = state
        if let i = next.sports.firstIndex(where: { $0.sport == sport }) { next.sports[i].leagues = rest }
        return (next, orphans, nil)
    }

    /// Follow `name` in `sport`: once (any case), at most `maxNames`, at most `maxNameLength` characters.
    package static func addName(_ state: SportFollows, _ sport: String, _ name: String) -> (state: SportFollows, error: String?) {
        let value = clean(name)
        guard let i = state.sports.firstIndex(where: { $0.sport == sport }), !value.isEmpty else { return (state, nil) }
        if state.sports[i].teams.contains(where: { same($0, value) }) { return (state, "\(value) is followed already.") }
        if state.sports[i].teams.count >= maxNames { return (state, "At most \(maxNames) in one sport.") }
        if value.count > maxNameLength { return (state, "A followed name is too long") }
        var next = state
        next.sports[i].teams.append(value)
        return (next, nil)
    }

    /// The web's `addName` (its panel half): once a sport's leagues offer names, only one of them can be followed, in the
    /// list's own spelling. -> the name to follow, or the error to show.
    package static func choose(_ value: String, sport: String, offered: [String]) -> (name: String?, error: String?) {
        let known = offered.first { same($0, value) }
        if !offered.isEmpty, known == nil {
            let shown = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return (nil, "\(shown.isEmpty ? "That" : shown) is not in the leagues you follow in \(sport).")
        }
        return (known ?? clean(value), nil)
    }

    /// 1.16.0: a name's ESPN ids go with it (a PUT that carries `teamIds` replaces the sport's ids, and refuses an id whose
    /// name is not followed); the names left keep theirs.
    package static func removeNames(_ state: SportFollows, _ sport: String, _ names: [String]) -> SportFollows {
        var next = state
        if let i = next.sports.firstIndex(where: { $0.sport == sport }) {
            next.sports[i].teams.removeAll { t in names.contains { same($0, t) } }
            next.sports[i].teamIds.removeAll { id in names.contains { same($0, id.name) } }
        }
        return next
    }

    /// The names a sport's chosen leagues offer, each once (any case), in name order.
    package static func offered(_ entry: SportFollows.Entry, namesOf: (String) -> [String]?) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for l in entry.leagues {
            for n in namesOf(l) ?? [] where seen.insert(n.lowercased()).inserted { out.append(n) }
        }
        return out.sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    /// The search: the offered names not followed already, containing `query` (any case), at most `limit`.
    package static func matches(_ query: String, offered: [String], following: [String], limit: Int = 30) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let open = offered.filter { n in !following.contains { same($0, n) } }
        let hits = q.isEmpty ? open : open.filter { $0.lowercased().contains(q) }
        return Array(hits.prefix(limit))
    }

    /// The "Record every game" rule on a followed name, if any.
    package static func ruleFor<Rule: SportTeamRuleFields>(_ rules: [Rule], sport: String, name: String) -> Rule? {
        rules.first { $0.kind == "team" && $0.sport == sport && same($0.match, name) }
    }

    /// 1.3.1: every team rule for this team in the sport, in any spelling the server takes for the same name (`personKey`).
    package static func rulesFor<Rule: SportTeamRuleFields>(_ rules: [Rule], sport: String, name: String) -> [Rule] {
        let key = personKey(name)
        guard !key.isEmpty else { return [] }
        return rules.filter { $0.kind == "team" && $0.sport == sport && personKey($0.match) == key }
    }

    /// Whether a sport follows people: what its leagues' names answers say (`kinds`: league -> kind), else the server's
    /// fixed list.
    package static func followsPeople(_ entry: SportFollows.Entry, kinds: [String: String]) -> Bool {
        if let kind = entry.leagues.lazy.compactMap({ kinds[$0] }).first { return kind == "person" }
        return personSports.contains(entry.sport)
    }

    /// The heading over a sport's followed names: "Teams", "Players", "Fighters" or "Drivers".
    package static func namesHeading(_ sport: String, people: Bool) -> String {
        guard people else { return "Teams" }
        switch sport {
        case "Combat": return "Fighters"
        case "Motorsport": return "Drivers"
        default: return "Players"
        }
    }

    /// "Follow a team…", "Follow a player…".
    package static func followTitle(_ sport: String, people: Bool) -> String {
        let one: String
        switch namesHeading(sport, people: people) {
        case "Fighters": one = "fighter"
        case "Drivers": one = "driver"
        case "Players": one = "player"
        default: one = "team"
        }
        return "Follow a \(one)…"
    }

    /// A followed sport's row: its leagues by label, then its followed names.
    package static func summary(_ entry: SportFollows.Entry, catalog: SportCatalog) -> String {
        let leagues = entry.leagues.map(catalog.label).joined(separator: ", ")
        return entry.teams.isEmpty ? leagues : "\(leagues) · \(entry.teams.joined(separator: ", "))"
    }

    /// "Tue 4 Nov", in `calendar`'s time zone.
    package static func day(_ ms: Double, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let c = calendar.dateComponents([.weekday, .day, .month], from: date)
        let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(days[((c.weekday ?? 1) - 1) % 7]) \(c.day ?? 1) \(months[((c.month ?? 1) - 1) % 12])"
    }

    /// "NRL has Brisbane Broncos games too (the first Tue 4 Nov)."
    package static func suggestionText(_ s: SportSuggestions.Suggestion, calendar: Calendar = .current) -> String {
        "\(s.label) has \(s.team) games too (the first \(day(s.start, calendar: calendar)))."
    }

    /// What `forgetRules` left behind: rules that could not be stopped, or the rules could not be read at all.
    nonisolated package struct Leftover: Equatable, Sendable {
        package var failed: [String] = []
        package var unknown = false
    }

    /// A save's message, with any "Record every game" that could not be stopped.
    package static func after(_ done: String, _ left: Leftover) -> String {
        if left.unknown {
            return "\(done) The recording rules could not be read, so any \"Record every game\" on it is still on: check Recordings › Recording rules."
        }
        return left.failed.isEmpty ? done
            : "\(done) But every \(left.failed.joined(separator: ", ")) game is still being recorded: stop it in Recordings › Recording rules."
    }

    // MARK: Questions (the web's confirm texts)

    package static func stopFollowingQuestion(_ entry: SportFollows.Entry) -> SportQuestion {
        SportQuestion(title: "Stop following \(entry.sport)\(entry.teams.isEmpty ? "" : " and \(entry.teams.joined(separator: ", "))")?",
                      message: nil, confirm: "Stop following", cancel: "Cancel", confirmIsDestructive: true, dismissAnswer: false)
    }

    package static func removeLeagueQuestion(orphans: [String], sport: String, label: String) -> SportQuestion {
        let one = orphans.count == 1
        return SportQuestion(title: "Remove \(label)?",
                             message: "\(orphans.joined(separator: ", ")) \(one ? "plays" : "play") in no other league you follow in \(sport), so \(one ? "it" : "they") will be unfollowed too.",
                             confirm: "Remove", cancel: "Cancel", confirmIsDestructive: true, dismissAnswer: false)
    }

    /// Unfollowing a name with "Record every game" on: kept unless "Stop recording" is chosen (Menu keeps it).
    package static func keepRecordingQuestion(_ name: String) -> SportQuestion {
        SportQuestion(title: "Keep recording every \(name) game?", message: "Recordings already made stay.",
                      confirm: "Keep recording", cancel: "Stop recording", confirmIsDestructive: false, dismissAnswer: true)
    }

    package static func stopRecordingQuestion(_ name: String) -> SportQuestion {
        SportQuestion(title: "Stop recording every \(name) game?", message: "Recordings already made stay.",
                      confirm: "Stop recording", cancel: "Cancel", confirmIsDestructive: true, dismissAnswer: false)
    }
}
