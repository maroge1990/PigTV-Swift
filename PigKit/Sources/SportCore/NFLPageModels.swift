import Foundation
import PigBase

// C-Q (server 0379, flag `sportPageNfl`; #21): the NFL page. `GET /api/sports/pages/nfl` answers `{ available,
// updatedAt, season, weeks, teams, standings }`: the week before the current one and the current one, each game with
// its teams, score or kick-off, status, live situation and C-I channels; the teams on a bye; every team's names,
// colour and logo; the eight divisions. Fields the feed lacks are null and decode as nil; nothing here throws on them.

nonisolated package struct NFLPage: Decodable, Equatable, Sendable {
    package var available: Bool
    package var updatedAt: Double?
    package var weeks: [NFLWeek]
    package var teams: [String: NFLTeam]
    package var standings: [NFLDivision]
    /// Round 50 (additive): the conferences by playoff seed, and the one to show (the followed team's, else NFC).
    package var conferences: [NFLConference] = []
    package var focus: String? = nil
    package var skeleton = SportSkeletonFields()
    /// "Regular season 2026", for the strip's heading.
    package var seasonLabel: String? = nil

    package enum CodingKeys: String, CodingKey { case available, updatedAt, weeks, teams, standings, season }
    private enum StandingsKeys: String, CodingKey { case divisions, conferences, focus }
    private enum SeasonKeys: String, CodingKey { case year, type }

    package init(available: Bool = true, updatedAt: Double? = nil, weeks: [NFLWeek] = [], teams: [String: NFLTeam] = [:],
         standings: [NFLDivision] = []) {
        self.available = available; self.updatedAt = updatedAt; self.weeks = weeks; self.teams = teams; self.standings = standings
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decode(Bool.self, forKey: .available)) ?? false
        updatedAt = (try? c.decodeIfPresent(Double.self, forKey: .updatedAt)) ?? nil
        weeks = (try? c.decodeIfPresent([NFLWeek].self, forKey: .weeks)) ?? []
        teams = (try? c.decodeIfPresent([String: NFLTeam].self, forKey: .teams)) ?? [:]
        let s = try? c.nestedContainer(keyedBy: StandingsKeys.self, forKey: .standings)
        standings = (try? s?.decodeIfPresent([NFLDivision].self, forKey: .divisions)) ?? []
        conferences = ((try? s?.decodeIfPresent(LossyList<NFLConference>.self, forKey: .conferences)) ?? nil)?.items ?? []
        focus = (try? s?.decodeIfPresent(String.self, forKey: .focus)) ?? nil
        skeleton = SportSkeletonFields.read(decoder)
        if let season = try? c.nestedContainer(keyedBy: SeasonKeys.self, forKey: .season) {
            let year = (try? season.decodeIfPresent(Int.self, forKey: .year)) ?? nil
            let kind: String
            switch ((try? season.decodeIfPresent(String.self, forKey: .type)) ?? nil) ?? "" {
            case "postseason": kind = "Playoffs"
            case "preseason": kind = "Preseason"
            default: kind = "Regular season"
            }
            seasonLabel = [kind, year.map(String.init)].compactMap { $0 }.joined(separator: " ")
        }
    }
}

/// Round 50: a conference's teams sorted by seed (1–16, then the rest).
nonisolated package struct NFLConference: Decodable, Equatable, Sendable {
    package struct Team: Decodable, Equatable, Sendable {
        package var abbr: String
        package var name: String?
        package var wins: Int?
        package var losses: Int?
        package var ties: Int?
        package var pct: Double?
        package var seed: Int?
        package var followed: Bool?
    }
    package var name: String
    package var teams: [Team]

    package init(name: String, teams: [Team]) { self.name = name; self.teams = teams }
    private enum CodingKeys: String, CodingKey { case name, teams }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        teams = ((try? c.decodeIfPresent(LossyList<Team>.self, forKey: .teams)) ?? nil)?.items ?? []
    }
}

nonisolated package struct NFLWeek: Decodable, Equatable, Identifiable, Sendable {
    package var number: Int
    /// Round 2 M1 (C-AA): the server's week key ("<season type>:<week>"), the strip period's key; nil from an older server.
    package var key: String? = nil
    package var label: String
    package var current: Bool
    package var byes: [String]
    package var games: [NFLGame]
    package var id: Int { number }

    package init(number: Int, label: String, current: Bool, byes: [String] = [], games: [NFLGame] = []) {
        self.number = number; self.label = label; self.current = current; self.byes = byes; self.games = games
    }

    package enum CodingKeys: String, CodingKey { case number, key, label, current, byes, games }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = try c.decode(Int.self, forKey: .number)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? nil
        label = (try? c.decode(String.self, forKey: .label)) ?? "Week \(number)"
        current = (try? c.decode(Bool.self, forKey: .current)) ?? false
        byes = (try? c.decodeIfPresent([String].self, forKey: .byes)) ?? []
        games = (try? c.decodeIfPresent([NFLGame].self, forKey: .games)) ?? []
    }
}

nonisolated package struct NFLGame: Decodable, Equatable, Identifiable, Sendable {
    package enum Status: String, Sendable { case scheduled, live, done }
    package struct Side: Decodable, Equatable, Sendable {
        package var abbr: String
        package var score: Int?
        package var record: String?

        package init(abbr: String, score: Int? = nil, record: String? = nil) {
            self.abbr = abbr
            self.score = score
            self.record = record
        }
    }
    package struct Situation: Decodable, Equatable, Sendable {
        package var downDistance: String?
        package var possession: String?
    }
    package var id: String
    /// Milliseconds since 1970.
    package var startTime: Double
    package var status: Status
    /// "Q1 5:54", "Halftime", "Final", "Final · OT"; nil before kick-off.
    package var detail: String?
    package var home: Side
    package var away: Side
    package var situation: Situation?
    package var broadcasts: [String]
    package var channels: [SportEventChannel]
    /// #347: the front page's card id for the same game (C-R; opaque), nil from an older server or without an ESPN id.
    package var card: String? = nil
    /// Round 50 (additive): this account's recording of the game.
    package var rec: SportRec? = nil

    package var start: Date { Date(timeIntervalSince1970: startTime / 1000) }

    package enum CodingKeys: String, CodingKey { case id, start, status, detail, home, away, situation, broadcasts, channels, card }

    package init(id: String, startTime: Double, status: Status, detail: String? = nil, home: Side, away: Side,
         situation: Situation? = nil, broadcasts: [String] = [], channels: [SportEventChannel] = []) {
        self.id = id; self.startTime = startTime; self.status = status; self.detail = detail; self.home = home
        self.away = away; self.situation = situation; self.broadcasts = broadcasts; self.channels = channels
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? c.decode(String.self, forKey: .id) { id = text } else { id = String(try c.decode(Int.self, forKey: .id)) }
        startTime = try c.decode(Double.self, forKey: .start)
        status = (try? c.decode(String.self, forKey: .status)).flatMap(Status.init(rawValue:)) ?? .scheduled
        detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? nil
        home = try c.decode(Side.self, forKey: .home)
        away = try c.decode(Side.self, forKey: .away)
        situation = (try? c.decodeIfPresent(Situation.self, forKey: .situation)) ?? nil
        broadcasts = (try? c.decodeIfPresent([String].self, forKey: .broadcasts)) ?? []
        channels = (try? c.decodeIfPresent([SportEventChannel].self, forKey: .channels)) ?? []
        card = SportCardID.decode(c, .card)
        rec = SportRec.read(decoder)
    }
}

nonisolated package struct NFLTeam: Decodable, Equatable, Sendable {
    package var abbr: String
    package var name: String?
    package var full: String?
    package var location: String?
    package var color: String?
    package var logo: String?

    package init(
        abbr: String,
        name: String? = nil,
        full: String? = nil,
        location: String? = nil,
        color: String? = nil,
        logo: String? = nil
    ) {
        self.abbr = abbr
        self.name = name
        self.full = full
        self.location = location
        self.color = color
        self.logo = logo
    }
}

nonisolated package struct NFLDivision: Decodable, Equatable, Identifiable, Sendable {
    package struct Row: Decodable, Equatable, Sendable {
        package var abbr: String
        package var wins: Int?
        package var losses: Int?
        package var ties: Int?
        package var record: String?
        package var seed: Int?
        package var streak: String?
        package var pointsFor: Int?
        package var pointsAgainst: Int?

        package init(
            abbr: String,
            wins: Int? = nil,
            losses: Int? = nil,
            ties: Int? = nil,
            record: String? = nil,
            seed: Int? = nil,
            streak: String? = nil,
            pointsFor: Int? = nil,
            pointsAgainst: Int? = nil
        ) {
            self.abbr = abbr
            self.wins = wins
            self.losses = losses
            self.ties = ties
            self.record = record
            self.seed = seed
            self.streak = streak
            self.pointsFor = pointsFor
            self.pointsAgainst = pointsAgainst
        }
    }
    package var name: String
    package var conference: String?
    package var teams: [Row]
    package var id: String { name }
}

/// What the page says and orders, from the data, the clock and the preferences. Pure.
nonisolated package enum NFLPageText {
    package enum StandingsView: String, CaseIterable, Sendable { case division = "Division", conference = "Conference", overall = "Overall" }

    package struct StandingsGroup: Equatable, Sendable {
        package var title: String
        /// (rank shown, row): the seed in the conference view, the place otherwise.
        package var rows: [(rank: Int, row: NFLDivision.Row)]
        package static func == (a: Self, b: Self) -> Bool { a.title == b.title && a.rows.map(\.rank) == b.rows.map(\.rank) && a.rows.map(\.row) == b.rows.map(\.row) }
    }

    /// A team's short name ("Packers"), else its abbreviation.
    package static func name(_ abbr: String, in page: NFLPage) -> String { page.teams[abbr]?.name ?? abbr }

    /// #205 (D-39 point 4): the logo a team's badge draws, a same-server logo-cache path (as the front page's
    /// `cachedLogo`), else nil: the colour disc.
    package static func logo(_ abbr: String, in page: NFLPage) -> String? {
        page.teams[abbr]?.logo.flatMap { $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil }
    }

    /// The disc's colour (hex) when a team has no logo, or while it loads; black is lifted to the brand's dark plum.
    package static func discColor(_ abbr: String, in page: NFLPage) -> String? {
        page.teams[abbr]?.color.flatMap { $0 == "000000" ? "3A3242" : $0 }
    }

    /// Wins plus half the ties over games played; 0 before any.
    package static func winShare(_ r: NFLDivision.Row) -> Double {
        let w = Double(r.wins ?? 0), l = Double(r.losses ?? 0), t = Double(r.ties ?? 0)
        return w + l + t > 0 ? (w + t / 2) / (w + l + t) : 0
    }

    /// The standings as the chosen view shows them. Division: every division, the followed team's first. Conference:
    /// each conference by seed (the followed team's first). Overall: all 32 by win share, then point difference.
    package static func standings(_ page: NFLPage, view: StandingsView, following: String?) -> [StandingsGroup] {
        let divisions = page.standings
        switch view {
        case .division:
            let ordered = divisions.filter { d in d.teams.contains { $0.abbr == following } } + divisions.filter { d in !d.teams.contains { $0.abbr == following } }
            return ordered.map { d in StandingsGroup(title: d.name, rows: d.teams.enumerated().map { ($0.offset + 1, $0.element) }) }
        case .conference:
            var confs = Array(Set(divisions.compactMap(\.conference))).sorted()
            if let mine = divisions.first(where: { d in d.teams.contains { $0.abbr == following } })?.conference,
               let i = confs.firstIndex(of: mine) { confs.insert(confs.remove(at: i), at: 0) }
            return confs.map { conf in
                let rows = divisions.filter { $0.conference == conf }.flatMap(\.teams).sorted { ($0.seed ?? 99, $0.abbr) < ($1.seed ?? 99, $1.abbr) }
                return StandingsGroup(title: conf, rows: rows.enumerated().map { ($0.element.seed ?? $0.offset + 1, $0.element) })
            }
        case .overall:
            let rows = divisions.flatMap(\.teams).sorted {
                let a = winShare($0), b = winShare($1)
                if a != b { return a > b }
                let da = ($0.pointsFor ?? 0) - ($0.pointsAgainst ?? 0), db = ($1.pointsFor ?? 0) - ($1.pointsAgainst ?? 0)
                return da != db ? da > db : $0.abbr < $1.abbr
            }
            return [StandingsGroup(title: "League", rows: rows.enumerated().map { ($0.offset + 1, $0.element) })]
        }
    }

    /// The game as a C-I event, so Watch, Record, "Watch when it starts" and the channel picker are the Sport tab's own.
    package static func event(_ game: NFLGame, in page: NFLPage) -> SportEvent {
        let start = game.channels.compactMap(\.startTime).min() ?? game.startTime
        let end = game.channels.compactMap(\.endTime).max() ?? (game.startTime + 3.5 * 3600 * 1000)
        return SportEvent(id: "nfl:\(game.id)", title: "\(name(game.away.abbr, in: page)) at \(name(game.home.abbr, in: page))",
                          league: "NFL", startTime: start, endTime: end, channels: game.channels)
    }

    /// The line under a game: the status while live or after, the kick-off before; none of a result with spoilers hidden.
    package static func status(_ game: NFLGame, spoilerFree: Bool) -> String {
        switch game.status {
        case .scheduled:
            return game.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        case .live:
            return spoilerFree ? "Live" : (game.detail ?? "Live")
        case .done:
            return spoilerFree ? "Played" : (game.detail ?? "Final")
        }
    }

    /// The score to show beside a team, or nil (before kick-off, or with spoilers hidden).
    package static func score(_ side: NFLGame.Side, game: NFLGame, spoilerFree: Bool) -> String? {
        guard game.status != .scheduled, !spoilerFree, let s = side.score else { return nil }
        return String(s)
    }
}
