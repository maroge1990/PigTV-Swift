import Foundation
import PigBase

// C-T (server 0388, flag `sportPageLeagues`, an array of the leagues it answers; #21, D-43): any team league's page.
// `GET /api/sports/pages/league/<league>` answers `{ available, updatedAt, league, sport, season, rounds, teams, following,
// standings }`: the round before the current one, the current one (and the next once it is over), each game with its
// teams (ids into `teams`), score, status, detail and C-I channels; every team's names, colour and logo by ESPN id; the
// account's followed team's id; the standings as groups of rows with the sport's columns. Fields the feed lacks are null
// and decode as nil; a game, round or row that does not decode is dropped.

private extension KeyedDecodingContainer {
    nonisolated func leagueOptional<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { (try? decodeIfPresent(type, forKey: key)) ?? nil }
    /// An id or score that may arrive as a number.
    nonisolated func leagueText(_ key: Key) -> String? {
        if let text = try? decode(String.self, forKey: key) { return text }
        if let number = try? decode(Int.self, forKey: key) { return String(number) }
        if let number = try? decode(Double.self, forKey: key) { return String(number) }
        return nil
    }
}

nonisolated package struct LeaguePage: Decodable, Equatable, Sendable {
    package var available: Bool
    package var updatedAt: Double?
    package var league: String?
    /// "australian-football" | "rugby-league" | "rugby" | "soccer" | "basketball" | "baseball" | "hockey".
    package var sport: String?
    package var rounds: [LeagueRound]
    package var teams: [String: LeagueTeam]
    /// The account's followed team's id, or nil.
    package var following: String?
    package var standings: [LeagueStandingsGroup]
    /// Round 50 (additive): the strip, counts, off-season and spoiler fields.
    package var skeleton = SportSkeletonFields()
    /// The season's own name ("2026–27", "2026"), for the strip's heading.
    package var seasonLabel: String? = nil

    package enum CodingKeys: String, CodingKey { case available, updatedAt, league, sport, rounds, teams, following, standings, season }
    private enum StandingsKeys: String, CodingKey { case groups }
    private enum SeasonKeys: String, CodingKey { case label }

    package init(available: Bool = true, league: String? = nil, rounds: [LeagueRound] = [], teams: [String: LeagueTeam] = [:],
         following: String? = nil, standings: [LeagueStandingsGroup] = []) {
        self.available = available; self.league = league; self.rounds = rounds; self.teams = teams; self.following = following
        self.standings = standings
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = c.leagueOptional(Bool.self, .available) ?? false
        updatedAt = c.leagueOptional(Double.self, .updatedAt)
        league = c.leagueOptional(String.self, .league)
        sport = c.leagueOptional(String.self, .sport)
        rounds = c.leagueOptional(LossyList<LeagueRound>.self, .rounds)?.items ?? []
        var teams: [String: LeagueTeam] = [:]
        if let raw = c.leagueOptional([String: LeagueLossy<LeagueTeam>].self, .teams) {
            for (key, value) in raw { if let team = value.value { teams[key] = team } }
        }
        self.teams = teams
        following = c.leagueText(.following)
        let s = try? c.nestedContainer(keyedBy: StandingsKeys.self, forKey: .standings)
        standings = (s?.leagueOptional(LossyList<LeagueStandingsGroup>.self, .groups))?.items ?? []
        skeleton = SportSkeletonFields.read(decoder)
        seasonLabel = (try? c.nestedContainer(keyedBy: SeasonKeys.self, forKey: .season))?.leagueOptional(String.self, .label)
    }
}

/// A value that decodes to nil instead of failing its container.
nonisolated package struct LeagueLossy<T: Decodable & Sendable>: Decodable, Sendable {
    package let value: T?
    package init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

nonisolated package struct LeagueRound: Decodable, Equatable, Identifiable, Sendable {
    package var key: String
    package var label: String
    package var current: Bool
    package var games: [LeagueGame]
    package var id: String { key }

    package enum CodingKeys: String, CodingKey { case key, label, current, games }
    package init(key: String, label: String, current: Bool, games: [LeagueGame]) {
        self.key = key; self.label = label; self.current = current; self.games = games
    }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = c.leagueText(.key) else {
            throw DecodingError.keyNotFound(CodingKeys.key, .init(codingPath: c.codingPath, debugDescription: "no key"))
        }
        self.key = key
        label = c.leagueOptional(String.self, .label) ?? key
        current = c.leagueOptional(Bool.self, .current) ?? false
        games = c.leagueOptional(LossyList<LeagueGame>.self, .games)?.items ?? []
    }
}

nonisolated package struct LeagueGame: Decodable, Equatable, Identifiable, Sendable {
    package struct Side: Decodable, Equatable, Sendable {
        package var id: String?
        package var abbr: String
        package var score: String?

        package enum CodingKeys: String, CodingKey { case id, abbr, score }
        package init(id: String?, abbr: String, score: String? = nil) { self.id = id; self.abbr = abbr; self.score = score }
        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.leagueText(.id)
            abbr = c.leagueOptional(String.self, .abbr) ?? id ?? "?"
            score = c.leagueText(.score)
        }
    }
    package var id: String
    package var start: Double
    /// scheduled | live | break | done | postponed | cancelled.
    package var status: String
    package var detail: String?
    package var home: Side
    package var away: Side
    package var venue: String?
    package var competition: String?
    package var channels: [SportEventChannel]
    /// #347 (C-R card id, additive): the front page's card id for the same game, built from ESPN's ids, so the same
    /// whether or not the front page still shows it. Sent as `gameId` when recording; its recording is found by it. nil
    /// from an older server or when ESPN gives no id (then no gameId, as before).
    package var card: String? = nil
    /// Round 50 (additive): this account's recording of the game.
    package var rec: SportRec? = nil

    package enum CodingKeys: String, CodingKey { case id, start, status, detail, home, away, venue, competition, channels, card }
    package init(id: String, start: Double, status: String, detail: String? = nil, home: Side, away: Side, venue: String? = nil,
         competition: String? = nil, channels: [SportEventChannel] = []) {
        self.id = id; self.start = start; self.status = status; self.detail = detail; self.home = home; self.away = away
        self.venue = venue; self.competition = competition; self.channels = channels
    }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.leagueText(.id) else {
            throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "no id"))
        }
        self.id = id
        start = try c.decode(Double.self, forKey: .start)
        status = c.leagueOptional(String.self, .status) ?? "scheduled"
        detail = c.leagueOptional(String.self, .detail)
        home = try c.decode(Side.self, forKey: .home)
        away = try c.decode(Side.self, forKey: .away)
        venue = c.leagueOptional(String.self, .venue)
        competition = c.leagueOptional(String.self, .competition)
        channels = c.leagueOptional(LossyList<SportEventChannel>.self, .channels)?.items ?? []
        card = SportCardID.decode(c, .card)
        rec = SportRec.read(decoder)
    }
}

/// #347: a sport page item's `card` (C-P, C-Q, C-S, C-T): a non-empty string, else nil (absent, null, another type).
nonisolated package enum SportCardID {
    package static func decode<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        guard let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

nonisolated package struct LeagueTeam: Decodable, Equatable, Sendable {
    package var id: String?
    package var abbr: String
    package var name: String?
    package var full: String?
    package var location: String?
    package var color: String?
    package var logo: String?

    package enum CodingKeys: String, CodingKey { case id, abbr, name, full, location, color, logo }
    package init(id: String? = nil, abbr: String, name: String? = nil, full: String? = nil, color: String? = nil, logo: String? = nil) {
        self.id = id; self.abbr = abbr; self.name = name; self.full = full; self.color = color; self.logo = logo
    }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.leagueText(.id)
        abbr = c.leagueOptional(String.self, .abbr) ?? id ?? "?"
        name = c.leagueOptional(String.self, .name)
        full = c.leagueOptional(String.self, .full)
        location = c.leagueOptional(String.self, .location)
        color = c.leagueOptional(String.self, .color)
        logo = c.leagueOptional(String.self, .logo)
    }
}

nonisolated package struct LeagueStandingsGroup: Decodable, Equatable, Sendable {
    package struct Column: Decodable, Equatable, Sendable {
        package var key: String
        package var label: String
    }
    package struct Row: Decodable, Equatable, Sendable {
        package var id: String?
        package var abbr: String
        package var rank: Int?
        package var values: [String: String?]

        package enum CodingKeys: String, CodingKey { case id, abbr, rank, values }
        package init(id: String?, abbr: String, rank: Int?, values: [String: String?]) {
            self.id = id; self.abbr = abbr; self.rank = rank; self.values = values
        }
        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.leagueText(.id)
            abbr = c.leagueOptional(String.self, .abbr) ?? id ?? "?"
            rank = c.leagueOptional(Int.self, .rank)
            values = c.leagueOptional([String: String?].self, .values) ?? [:]
        }
    }
    /// Nil for a single table; else the conference or competition.
    package var name: String?
    package var columns: [Column]
    package var rows: [Row]

    package enum CodingKeys: String, CodingKey { case name, columns, rows }
    package init(name: String?, columns: [Column], rows: [Row]) { self.name = name; self.columns = columns; self.rows = rows }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.leagueOptional(String.self, .name)
        columns = c.leagueOptional(LossyList<Column>.self, .columns)?.items ?? []
        rows = c.leagueOptional(LossyList<Row>.self, .rows)?.items ?? []
    }
}
