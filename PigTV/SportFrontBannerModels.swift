import Foundation

// C-Z (server flag `sportFrontBanners`, #21; sport-followed-redesign, 8 Dec 2026): the Sport front page's banner
// carousel. `GET /api/sports/front/banners` answers `{ now, spoilerFree, scores, banners }`: one banner per followed
// team, driver, national side or player, in C-R `follows[]` order, each with its recent and coming events, a ladder slice
// and this login's watch state. The server applies the spoiler rules (`result`, `score` and `ladder` are null when they
// would give away a game not yet watched); the client never adds one back. Decoding is tolerant: an unknown enum value
// decodes to its fallback, a missing optional key is nil, and a banner, event or row that does not decode is dropped.
// Without the flag (an older server) the banner is built from C-R's follows (`SportFrontBannerRules.fallback`). What the
// banner says is pure (`SportFrontBannerRules`; tests `SportFrontBannersTests`).

nonisolated struct SportBanners: Decodable, Equatable, Sendable {
    /// "team" | "driver" | "player" | "national"; anything else reads as a team.
    enum Kind: String, Equatable, Sendable { case team, driver, player, national }

    /// An event's state; anything else is `unknown` (drawn as a game to come, with no action).
    enum Status: String, Equatable, Sendable { case finished, live, scheduled, unknown }

    /// This login's watch state of a recording of the event; anything else is `none`.
    enum WatchState: String, Equatable, Sendable { case none, unwatched, partial, watched }

    struct Follow: Decodable, Equatable, Sendable {
        let name: String
        let league: String
        var sport: String? = nil
        var kind: Kind = .team
        var logo: String? = nil
        /// The team's (a driver's team's) ESPN colour, six hex digits (C-Z since server 0928), for the banner's tint.
        var color: String? = nil
        /// TestFlight 504 (A21): the series' logo (a logo-cache path), F1 driver follows only; absent from older servers.
        /// Drawn where an F1 tile or backdrop has no art of its own.
        var seriesLogo: String? = nil

        /// Only cached same-server logos (as `SportFront.Follow.cachedLogo`).
        var cachedLogo: String? { SportBanners.cached(logo) }
        var cachedSeriesLogo: String? { SportBanners.cached(seriesLogo) }
        var key: String { "\(league)|\(name)" }

        enum CodingKeys: String, CodingKey { case name, league, sport, kind, logo, color, seriesLogo }

        init(name: String, league: String, sport: String? = nil, kind: Kind = .team, logo: String? = nil, color: String? = nil,
             seriesLogo: String? = nil) {
            self.name = name; self.league = league; self.sport = sport; self.kind = kind; self.logo = logo; self.color = color
            self.seriesLogo = seriesLogo
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            league = ((try? c.decodeIfPresent(String.self, forKey: .league)) ?? nil) ?? ""
            sport = c.bannerText(.sport)
            kind = c.bannerText(.kind).flatMap(Kind.init(rawValue:)) ?? .team
            logo = c.bannerText(.logo)
            color = c.bannerText(.color)
            seriesLogo = c.bannerText(.seriesLogo)
        }
    }

    struct Watch: Decodable, Equatable, Sendable {
        var state: WatchState = .none
        var recordingId: Int? = nil
        var positionSec: Double? = nil
        var durationSec: Double? = nil

        static let none = Watch()

        enum CodingKeys: String, CodingKey { case state, recordingId, positionSec, durationSec }

        init(state: WatchState = .none, recordingId: Int? = nil, positionSec: Double? = nil, durationSec: Double? = nil) {
            self.state = state; self.recordingId = recordingId; self.positionSec = positionSec; self.durationSec = durationSec
        }

        /// Never throws: a field of the wrong type is left out.
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            state = c.bannerText(.state).flatMap(WatchState.init(rawValue:)) ?? .none
            recordingId = (try? c.decodeIfPresent(Int.self, forKey: .recordingId)) ?? nil
            positionSec = c.bannerSeconds(.positionSec)
            durationSec = c.bannerSeconds(.durationSec)
        }
    }

    /// An F1 weekend's session or a Test's day.
    struct Session: Decodable, Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let start: Double
        var end: Double? = nil
        var status: Status = .scheduled
        var watch: Watch = .none

        enum CodingKeys: String, CodingKey { case id, name, start, end, status, watch }

        init(id: String, name: String, start: Double, end: Double? = nil, status: Status = .scheduled, watch: Watch = .none) {
            self.id = id; self.name = name; self.start = start; self.end = end; self.status = status; self.watch = watch
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.bannerID(.id)
            name = try c.decode(String.self, forKey: .name)
            start = try c.bannerTime(.start)
            end = c.bannerOptionalTime(.end)
            status = c.bannerText(.status).flatMap(Status.init(rawValue:)) ?? .unknown
            watch = ((try? c.decodeIfPresent(Watch.self, forKey: .watch)) ?? nil) ?? .none
        }
    }

    struct Event: Decodable, Equatable, Sendable, Identifiable {
        /// The C-R card id (`espn:<path>:<id>`), what a recording's `gameId` carries.
        let id: String
        /// "Arsenal v Brentford", "Bahrain Grand Prix".
        let name: String
        /// "BRE", "Bahrain".
        var short: String? = nil
        /// The opponent's badge or the circuit map (a logo-cache path); nil: nothing is drawn.
        var logo: String? = nil
        let start: Double
        var end: Double? = nil
        var status: Status = .scheduled
        var competition: String? = nil
        var venue: String? = nil
        var channel: String? = nil
        /// "W" | "L" | "D" | "1"… | "DNF"; nil when hidden or unknown.
        var result: String? = nil
        /// "2–1"; nil when hidden or unknown.
        var score: String? = nil
        var watch: Watch = .none
        /// C-R's card `recording` (a scheduled or running recording), when there is one.
        var recording: SportsGame.RecordingMark? = nil
        var sessions: [Session] = []
        /// 1.4.0 (C-Z, D2): the other side's name ("North Melbourne"); nil from an older server or when the server does
        /// not know the follow's side.
        var opponent: String? = nil
        /// 1.4.0 (C-Z, D2): the follow's ground; nil on a neutral ground, when unknown, or from an older server.
        var homeAway: HomeAway? = nil
        /// 1.4.0 (C-Z, D3): the stage in ESPN's words ("Round 20", "Semifinals - 1st Leg", "3rd Test"); nil when unknown.
        var stage: String? = nil
        /// 1.4.2 (server 1043, #380): a game to come with no recording: whether Record can make its `game` rule (the
        /// server knows the game); nil from an older server or on any other event.
        var recordable: Bool? = nil
        /// 1.4.2 (server 1043): the `game` rule it already has (made from this banner or elsewhere).
        var gameRule: GameRule? = nil

        enum HomeAway: String, Sendable { case home, away }

        struct GameRule: Decodable, Equatable, Sendable {
            let id: Int
            /// The server's word: on, nothing scheduled yet, and the game still to come.
            var waiting: Bool = false
        }

        var cachedLogo: String? { SportBanners.cached(logo) }

        enum CodingKeys: String, CodingKey {
            case id, name, short, logo, start, end, status, competition, venue, channel, result, score, watch, recording, sessions
            case opponent, homeAway, stage, recordable, gameRule
        }

        init(id: String, name: String, short: String? = nil, logo: String? = nil, start: Double, end: Double? = nil,
             status: Status = .scheduled, competition: String? = nil, venue: String? = nil, channel: String? = nil,
             result: String? = nil, score: String? = nil, watch: Watch = .none,
             recording: SportsGame.RecordingMark? = nil, sessions: [Session] = [],
             opponent: String? = nil, homeAway: HomeAway? = nil, stage: String? = nil) {
            self.id = id; self.name = name; self.short = short; self.logo = logo; self.start = start; self.end = end
            self.status = status; self.competition = competition; self.venue = venue; self.channel = channel
            self.result = result; self.score = score; self.watch = watch; self.recording = recording; self.sessions = sessions
            self.opponent = opponent; self.homeAway = homeAway; self.stage = stage
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.bannerID(.id)
            name = try c.decode(String.self, forKey: .name)
            short = c.bannerText(.short)
            logo = c.bannerText(.logo)
            start = try c.bannerTime(.start)
            end = c.bannerOptionalTime(.end)
            status = c.bannerText(.status).flatMap(Status.init(rawValue:)) ?? .unknown
            competition = c.bannerText(.competition)
            venue = c.bannerText(.venue)
            channel = c.bannerText(.channel)
            result = c.bannerText(.result)
            score = c.bannerText(.score)
            watch = ((try? c.decodeIfPresent(Watch.self, forKey: .watch)) ?? nil) ?? .none
            recording = ((try? c.decodeIfPresent(SportsGame.RecordingMark.self, forKey: .recording)) ?? nil)
                .flatMap { $0.isValid ? $0 : nil }
            sessions = ((try? c.decodeIfPresent(LossyList<Session>.self, forKey: .sessions)) ?? nil)?.items ?? []
            // 1.4.0: absent from an older server; a value of another type or an unknown ground reads as unknown
            opponent = c.bannerText(.opponent)
            homeAway = c.bannerText(.homeAway).flatMap(HomeAway.init(rawValue:))
            stage = c.bannerText(.stage)
            recordable = (try? c.decodeIfPresent(Bool.self, forKey: .recordable)) ?? nil
            gameRule = (try? c.decodeIfPresent(GameRule.self, forKey: .gameRule)) ?? nil
        }
    }

    struct LadderRow: Decodable, Equatable, Sendable {
        /// "7" (a number or a string in the answer).
        let pos: String
        let name: String
        /// Points or a record ("200", "9–3"); nil when unknown.
        var value: String? = nil
        var followed = false

        enum CodingKeys: String, CodingKey { case pos, name, value, followed }

        init(pos: String, name: String, value: String? = nil, followed: Bool = false) {
            self.pos = pos; self.name = name; self.value = value; self.followed = followed
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            pos = c.bannerNumberText(.pos) ?? ""
            name = try c.decode(String.self, forKey: .name)
            value = c.bannerNumberText(.value)
            followed = ((try? c.decodeIfPresent(Bool.self, forKey: .followed)) ?? nil) ?? false
        }
    }

    struct Ladder: Decodable, Equatable, Sendable {
        let rows: [LadderRow]

        enum CodingKeys: String, CodingKey { case rows }

        init(rows: [LadderRow]) { self.rows = rows }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rows = ((try? c.decodeIfPresent(LossyList<LadderRow>.self, forKey: .rows)) ?? nil)?.items ?? []
        }
    }

    struct Banner: Decodable, Equatable, Sendable, Identifiable {
        let follow: Follow
        /// An index into `events`; nil (or out of range) when there is nothing to feature.
        var featured: Int? = nil
        var ladder: Ladder? = nil
        var events: [Event] = []
        /// TestFlight 504 (A2): the follow has nothing ahead this season (false when absent, as from an older server).
        var offSeason = false
        /// When the next season starts (ms), with `offSeason`; nil when not known.
        var nextSeasonStart: Double? = nil

        var id: String { follow.key }
        /// The featured index when it points at an event.
        var featuredIndex: Int? { featured.flatMap { events.indices.contains($0) ? $0 : nil } }

        enum CodingKeys: String, CodingKey { case follow, featured, ladder, events, offSeason, nextSeasonStart }

        init(follow: Follow, featured: Int? = nil, ladder: Ladder? = nil, events: [Event] = [], offSeason: Bool = false,
             nextSeasonStart: Double? = nil) {
            self.follow = follow; self.featured = featured; self.ladder = ladder; self.events = events
            self.offSeason = offSeason; self.nextSeasonStart = nextSeasonStart
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            follow = try c.decode(Follow.self, forKey: .follow)
            featured = (try? c.decodeIfPresent(Int.self, forKey: .featured)) ?? nil
            let ladder = (try? c.decodeIfPresent(Ladder.self, forKey: .ladder)) ?? nil
            self.ladder = ladder.flatMap { $0.rows.isEmpty ? nil : $0 }
            events = ((try? c.decodeIfPresent(LossyList<Event>.self, forKey: .events)) ?? nil)?.items ?? []
            offSeason = ((try? c.decodeIfPresent(Bool.self, forKey: .offSeason)) ?? nil) ?? false
            nextSeasonStart = offSeason ? c.bannerOptionalTime(.nextSeasonStart) : nil
        }
    }

    let now: Double
    let spoilerFree: Bool
    /// "fresh" | "stale" | "unavailable".
    let scores: String
    let banners: [Banner]
    /// Built on the device from C-R (an older server without C-Z): no ladder and no event tiles are drawn.
    var fallback = false

    enum CodingKeys: String, CodingKey { case now, spoilerFree, scores, banners }

    init(now: Double, spoilerFree: Bool, scores: String, banners: [Banner], fallback: Bool = false) {
        self.now = now; self.spoilerFree = spoilerFree; self.scores = scores; self.banners = banners; self.fallback = fallback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        now = c.bannerOptionalTime(.now) ?? Date().timeIntervalSince1970 * 1000
        spoilerFree = ((try? c.decodeIfPresent(Bool.self, forKey: .spoilerFree)) ?? nil) ?? false
        scores = ((try? c.decodeIfPresent(String.self, forKey: .scores)) ?? nil) ?? "unavailable"
        banners = ((try? c.decodeIfPresent(LossyList<Banner>.self, forKey: .banners)) ?? nil)?.items ?? []
        fallback = false
    }

    var scoresUnavailable: Bool { scores == "unavailable" }

    /// Codex round 1 (high): these banners with every result, score and ladder taken out. A refresh whose C-Z read failed
    /// keeps the banners it had but not what they gave away: since they came, a game may have become one this login has
    /// not watched, which the server would now null (`SportFrontModel.banners(previous:refreshed:)`).
    var withoutResults: SportBanners {
        let stripped = banners.map { banner -> Banner in
            var banner = banner
            banner.ladder = nil
            banner.events = banner.events.map { event -> Event in
                var event = event
                event.result = nil
                event.score = nil
                return event
            }
            return banner
        }
        return SportBanners(now: now, spoilerFree: spoilerFree, scores: scores, banners: stripped, fallback: fallback)
    }

    /// Codex round 1 (high): the times the answer may carry, in ms since 1970 (to the year 2286): a finite number outside
    /// this (1e20, -1e300) is not a time, and formatting or converting one can trap.
    static let times: ClosedRange<Double> = 0...10_000_000_000_000
    /// A recording's position or length in seconds (to about 115 days); anything else is left out.
    static let seconds: ClosedRange<Double> = 0...10_000_000

    /// Only cached same-server logos (a logo-cache path, as C-R's badges).
    static func cached(_ logo: String?) -> String? {
        logo.flatMap { $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil }
    }
}

private extension KeyedDecodingContainer {
    /// A non-empty string, else nil (absent, null, empty or of another type).
    nonisolated func bannerText(_ key: Key) -> String? {
        ((try? decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A string that may arrive as a number ("7", 7, 200.5); nil when absent, of another type, or a whole number outside
    /// Int's range (Codex round 1, high: `Int(1e20)` traps; the checked conversion drops it).
    nonisolated func bannerNumberText(_ key: Key) -> String? {
        if let text = bannerText(key) { return text }
        if let number = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil { return String(number) }
        if let number = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil, number.isFinite {
            if let whole = Int(exactly: number) { return String(whole) }
            return number.rounded() == number ? nil : String(number)
        }
        return nil
    }

    /// A time in ms within `SportBanners.times`; throws otherwise (the item is dropped).
    nonisolated func bannerTime(_ key: Key) throws -> Double {
        let value = try decode(Double.self, forKey: key)
        guard SportBanners.times.contains(value) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "not a time")
        }
        return value
    }

    /// A time in ms within `SportBanners.times`, else nil.
    nonisolated func bannerOptionalTime(_ key: Key) -> Double? {
        ((try? decodeIfPresent(Double.self, forKey: key)) ?? nil).flatMap { SportBanners.times.contains($0) ? $0 : nil }
    }

    /// Seconds within `SportBanners.seconds`, else nil.
    nonisolated func bannerSeconds(_ key: Key) -> Double? {
        ((try? decodeIfPresent(Double.self, forKey: key)) ?? nil).flatMap { SportBanners.seconds.contains($0) ? $0 : nil }
    }

    /// An id: a string, or a number as a string; throws when absent (the item is dropped).
    nonisolated func bannerID(_ key: Key) throws -> String {
        if let text = bannerNumberText(key) { return text }
        throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "no id"))
    }
}
