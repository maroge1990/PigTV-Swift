import Foundation
import PigBase

// C-P (server 0340, flag `sportPages`; #21): the Formula 1 page. `GET /api/sports/pages/f1` answers
// `{available, updatedAt, weekend, results, standings}` from ESPN's free feeds plus PigTV's own C-I channels per
// session (each with its own airing times, #20). Fields the feed does not give are null, never guessed: the results
// carry no points (0343), so the page draws no points column for them. Decoding is tolerant: a session, row or
// channel that does not decode is dropped. Spoilers are the client's: the server always sends results, `top` and
// standings, and the household's spoiler-free switch (`sports/pages/preferences`, 0346) hides them here.
// The presentation rules are pure (`F1PageText`, tests `F1PageTests`).

nonisolated package struct F1Page: Decodable, Equatable, Sendable {
    package var available: Bool
    package var weekend: F1Weekend?
    package var results: F1Results?
    package var standings: F1Standings?
    /// C-P since 0422 (#202, additive): the whole current grid, `[{ name, team, teamColor }]`; nil from an older server
    /// (the standings and results stand in, top ten only).
    package var drivers: [F1GridDriver]?
    /// Round 50 (additive): the strip, counts, off-season and spoiler fields.
    package var skeleton = SportSkeletonFields()

    package enum CodingKeys: String, CodingKey { case available, weekend, results, standings, drivers }

    package init(available: Bool, weekend: F1Weekend? = nil, results: F1Results? = nil, standings: F1Standings? = nil,
         drivers: [F1GridDriver]? = nil) {
        self.available = available; self.weekend = weekend; self.results = results; self.standings = standings
        self.drivers = drivers
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decode(Bool.self, forKey: .available)) ?? false
        weekend = (try? c.decodeIfPresent(F1Weekend.self, forKey: .weekend)) ?? nil
        results = (try? c.decodeIfPresent(F1Results.self, forKey: .results)) ?? nil
        standings = (try? c.decodeIfPresent(F1Standings.self, forKey: .standings)) ?? nil
        drivers = ((try? c.decodeIfPresent(LossyList<F1GridDriver>.self, forKey: .drivers)) ?? nil)?.items
        skeleton = SportSkeletonFields.read(decoder)
    }
}

/// One car on the current grid (C-P `drivers[]`, #202).
nonisolated package struct F1GridDriver: Decodable, Equatable, Sendable {
    package var name: String
    package var team: String? = nil
    package var teamColor: String? = nil
}

nonisolated package struct F1Weekend: Decodable, Equatable, Sendable {
    package enum Phase: String, Sendable { case before, during, after }
    package var round: Int?
    package var rounds: Int?
    package var name: String
    package var circuit: String?
    package var city: String?
    package var country: String?
    package var phase: Phase
    package var info: F1CircuitInfo?
    package var sessions: [F1Session]

    package enum CodingKeys: String, CodingKey { case round, rounds, name, circuit, city, country, phase, info, sessions }

    package init(round: Int?, rounds: Int?, name: String, circuit: String?, city: String?, country: String?, phase: Phase,
         info: F1CircuitInfo?, sessions: [F1Session]) {
        self.round = round; self.rounds = rounds; self.name = name; self.circuit = circuit; self.city = city
        self.country = country; self.phase = phase; self.info = info; self.sessions = sessions
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = (try? c.decodeIfPresent(Int.self, forKey: .round)) ?? nil
        rounds = (try? c.decodeIfPresent(Int.self, forKey: .rounds)) ?? nil
        name = try c.decode(String.self, forKey: .name)
        circuit = (try? c.decodeIfPresent(String.self, forKey: .circuit)) ?? nil
        city = (try? c.decodeIfPresent(String.self, forKey: .city)) ?? nil
        country = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? nil
        phase = ((try? c.decodeIfPresent(String.self, forKey: .phase)) ?? nil).flatMap(Phase.init(rawValue:)) ?? .before
        info = (try? c.decodeIfPresent(F1CircuitInfo.self, forKey: .info)) ?? nil
        sessions = ((try? c.decodeIfPresent(LossyList<F1Session>.self, forKey: .sessions)) ?? nil)?.items
            .sorted { $0.startTime < $1.startTime } ?? []
    }
}

nonisolated package struct F1CircuitInfo: Decodable, Equatable, Sendable {
    package var length: String?
    package var laps: Int?
    package var turns: Int?
    package var lapRecord: String?
    package var lapRecordYear: Int?
    package var map: String?
    /// C-P since 0424 (#201, additive): ESPN's dark-theme map, drawn the same way, or nil (D-43's banner in dark mode).
    package var mapDark: String? = nil

    package enum CodingKeys: String, CodingKey { case length, laps, turns, lapRecord, lapRecordYear, map, mapDark }

    package init(length: String? = nil, laps: Int? = nil, turns: Int? = nil, lapRecord: String? = nil, lapRecordYear: Int? = nil,
         map: String? = nil) {
        self.length = length; self.laps = laps; self.turns = turns; self.lapRecord = lapRecord
        self.lapRecordYear = lapRecordYear; self.map = map
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        length = (try? c.decodeIfPresent(String.self, forKey: .length)) ?? nil
        laps = (try? c.decodeIfPresent(Int.self, forKey: .laps)) ?? nil
        turns = (try? c.decodeIfPresent(Int.self, forKey: .turns)) ?? nil
        lapRecord = (try? c.decodeIfPresent(String.self, forKey: .lapRecord)) ?? nil
        lapRecordYear = (try? c.decodeIfPresent(Int.self, forKey: .lapRecordYear)) ?? nil
        map = ((try? c.decodeIfPresent(String.self, forKey: .map)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        mapDark = ((try? c.decodeIfPresent(String.self, forKey: .mapDark)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }
}

nonisolated package struct F1Session: Decodable, Equatable, Identifiable, Sendable {
    package enum Status: String, Sendable { case scheduled, live, done }
    package struct Top: Decodable, Equatable, Sendable {
        /// "fastest" | "pole" | "winner".
        package var kind: String
        package var driver: String
    }
    /// C-I's session id: "practice 1" … "race".
    package var id: String
    package var name: String
    /// Milliseconds since 1970.
    package var startTime: Double
    package var endTime: Double
    package var status: Status
    package var top: Top?
    package var channels: [SportEventChannel]
    /// C-P since 0423 (#203, D-42 point 5, additive): a scheduled session starting within 30 min whose coverage is on
    /// air. Absent (an older server) or of another type: false.
    package var onAir: Bool = false
    /// #347 (C-R card id, additive): the front page's card id for the same game, built from ESPN's ids, so the same
    /// whether or not the front page still shows it. Sent as `gameId` when recording; its recording is found by it. nil
    /// from an older server or when ESPN gives no id (then no gameId, as before).
    package var card: String? = nil
    /// Round 50 (additive): this account's recording of the session.
    package var rec: SportRec? = nil

    package var start: Date { Date(timeIntervalSince1970: startTime / 1000) }
    package var end: Date { Date(timeIntervalSince1970: endTime / 1000) }

    package enum CodingKeys: String, CodingKey { case id, name, start, end, status, top, channels, onAir, card }

    package init(id: String, name: String, startTime: Double, endTime: Double, status: Status, top: Top? = nil,
         channels: [SportEventChannel] = [], onAir: Bool = false) {
        self.id = id; self.name = name; self.startTime = startTime; self.endTime = endTime; self.status = status
        self.top = top; self.channels = channels; self.onAir = onAir
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = ((try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil) ?? id.capitalized
        let start = try c.decode(Double.self, forKey: .start)
        startTime = start
        let end = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
        endTime = end.flatMap { $0 > start ? $0 : nil } ?? start + 3_600_000
        status = ((try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil).flatMap(Status.init(rawValue:)) ?? .scheduled
        top = (try? c.decodeIfPresent(Top.self, forKey: .top)) ?? nil
        channels = ((try? c.decodeIfPresent(LossyList<SportEventChannel>.self, forKey: .channels)) ?? nil)?.items ?? []
        onAir = ((try? c.decodeIfPresent(Bool.self, forKey: .onAir)) ?? nil) ?? false
        card = SportCardID.decode(c, .card)
        rec = SportRec.read(decoder)
    }
}

nonisolated package struct F1Results: Decodable, Equatable, Sendable {
    /// "race" (the last finished race) | "grid" (qualifying's order during a weekend).
    package var kind: String
    package var title: String
    package var rows: [F1ResultRow]
    /// C-AA (M2): the server withholds the result (rule 12); nothing to draw but the hidden state.
    package var hidden = false

    package enum CodingKeys: String, CodingKey { case kind, title, rows, hidden }

    package init(kind: String, title: String, rows: [F1ResultRow]) { self.kind = kind; self.title = title; self.rows = rows }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "race"
        title = (try? c.decode(String.self, forKey: .title)) ?? (kind == "grid" ? "Starting grid" : "Last race")
        rows = ((try? c.decodeIfPresent(LossyList<F1ResultRow>.self, forKey: .rows)) ?? nil)?.items ?? []
        hidden = ((try? c.decodeIfPresent(Bool.self, forKey: .hidden)) ?? nil) ?? false
    }
}

nonisolated package struct F1ResultRow: Decodable, Equatable, Sendable {
    package var pos: Int
    package var driver: String
    package var team: String?
    package var teamColor: String?

    package enum CodingKeys: String, CodingKey { case pos, driver, team, teamColor }

    package init(pos: Int, driver: String, team: String? = nil, teamColor: String? = nil) {
        self.pos = pos; self.driver = driver; self.team = team; self.teamColor = teamColor
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pos = try c.decode(Int.self, forKey: .pos)
        driver = try c.decode(String.self, forKey: .driver)
        team = (try? c.decodeIfPresent(String.self, forKey: .team)) ?? nil
        teamColor = (try? c.decodeIfPresent(String.self, forKey: .teamColor)) ?? nil
    }
}

nonisolated package struct F1Standings: Decodable, Equatable, Sendable {
    package var afterRound: Int?
    package var drivers: [F1StandingRow]
    package var constructors: [F1StandingRow]

    package enum CodingKeys: String, CodingKey { case afterRound, drivers, constructors }

    package init(afterRound: Int?, drivers: [F1StandingRow], constructors: [F1StandingRow]) {
        self.afterRound = afterRound; self.drivers = drivers; self.constructors = constructors
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        afterRound = (try? c.decodeIfPresent(Int.self, forKey: .afterRound)) ?? nil
        drivers = ((try? c.decodeIfPresent(LossyList<F1StandingRow>.self, forKey: .drivers)) ?? nil)?.items ?? []
        constructors = ((try? c.decodeIfPresent(LossyList<F1StandingRow>.self, forKey: .constructors)) ?? nil)?.items ?? []
    }
}

nonisolated package struct F1StandingRow: Decodable, Equatable, Sendable {
    package var pos: Int
    package var name: String
    package var team: String?
    package var teamColor: String?
    package var points: Double?

    package enum CodingKeys: String, CodingKey { case pos, name, team, teamColor, points }

    package init(pos: Int, name: String, team: String? = nil, teamColor: String? = nil, points: Double? = nil) {
        self.pos = pos; self.name = name; self.team = team; self.teamColor = teamColor; self.points = points
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pos = try c.decode(Int.self, forKey: .pos)
        name = try c.decode(String.self, forKey: .name)
        team = (try? c.decodeIfPresent(String.self, forKey: .team)) ?? nil
        teamColor = (try? c.decodeIfPresent(String.self, forKey: .teamColor)) ?? nil
        points = (try? c.decodeIfPresent(Double.self, forKey: .points)) ?? nil
    }
}

/// The household's sport page preferences (server 0346): one for every device and account.
nonisolated package struct SportPagePreferences: Codable, Equatable, Sendable {
    package var spoilerFree = false
    /// The followed driver on the F1 page (nil: nobody).
    package var f1Following: String?
    /// The followed team on the NFL page, by abbreviation ("GB"; server 0379, C-Q).
    package var nflFollowing: String?
    /// C-R (server 0381, D-39): the followed sports in the household's order (canonical league names); empty from an
    /// older server.
    package var sports: [String] = []
    /// C-R: the followed teams or drivers inside each followed sport, by league.
    package var teams: [String: [String]] = [:]

    package enum CodingKeys: String, CodingKey { case spoilerFree, following, sports, teams }
    private enum Pages: String, CodingKey { case f1 = "F1", nfl = "NFL" }

    package init(spoilerFree: Bool = false, f1Following: String? = nil, nflFollowing: String? = nil,
         sports: [String] = [], teams: [String: [String]] = [:]) {
        self.spoilerFree = spoilerFree; self.f1Following = f1Following; self.nflFollowing = nflFollowing
        self.sports = sports; self.teams = teams
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        spoilerFree = (try? c.decode(Bool.self, forKey: .spoilerFree)) ?? false
        let pages = try? c.nestedContainer(keyedBy: Pages.self, forKey: .following)
        f1Following = ((try? pages?.decodeIfPresent(String.self, forKey: .f1)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        nflFollowing = ((try? pages?.decodeIfPresent(String.self, forKey: .nfl)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        sports = ((try? c.decodeIfPresent([String].self, forKey: .sports)) ?? nil) ?? []
        teams = ((try? c.decodeIfPresent([String: [String]].self, forKey: .teams)) ?? nil) ?? [:]
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(spoilerFree, forKey: .spoilerFree)
        var pages = c.nestedContainer(keyedBy: Pages.self, forKey: .following)
        try pages.encode(f1Following, forKey: .f1)
        try pages.encode(nflFollowing, forKey: .nfl)
        // Only on this device's own copy (an older server); every PUT sends one field of its own.
        if !sports.isEmpty { try c.encode(sports, forKey: .sports) }
        if !teams.isEmpty { try c.encode(teams, forKey: .teams) }
    }
}

/// What the page says, from the data, the clock and the preferences. Pure.
nonisolated package enum F1PageText {
    /// "Mexico City Grand Prix" → "Mexico City GP" (event titles, as C-I writes them).
    package static func shortName(_ name: String) -> String {
        name.replacingOccurrences(of: "Grand Prix", with: "GP").trimmingCharacters(in: .whitespaces)
    }

    /// The four circuit stats, values never wrapping (DESIGN.md › Sport pages); a missing one says "—".
    package static func stats(_ info: F1CircuitInfo?) -> [(label: String, value: String)] {
        [("Length", info?.length ?? "—"), ("Laps", info?.laps.map(String.init) ?? "—"),
         ("Turns", info?.turns.map(String.init) ?? "—"), ("Lap record", info?.lapRecord ?? "—")]
    }

    /// The session the hero speaks about: the live one, else the next to start, else nil (the weekend is over).
    package static func focusSession(_ weekend: F1Weekend, now: Date) -> F1Session? {
        weekend.sessions.first { live($0, now: now) } ?? weekend.sessions.first { $0.status != .done && $0.start > now }
    }

    /// Live: the feed says so, or the clock is inside its time (the feed lags a few minutes).
    /// #345 (Codex sign-off): the one session-state rule for a tile's label, Select and hold: the server's `live` wins
    /// (an overrun past its estimated end keeps Watch), its `done` is finished, and only a scheduled session falls back
    /// to the clock (past its end).
    package static func finished(_ session: F1Session, now: Date) -> Bool {
        switch session.status {
        case .live: return false
        case .done: return true
        case .scheduled: return session.end <= now
        }
    }

    package static func live(_ session: F1Session, now: Date) -> Bool {
        session.status == .live || (session.status != .done && session.start <= now && now < session.end)
    }

    /// #203 (D-42 point 5): the coverage is on air before the session starts (the server's `onAir`, while the
    /// session has not started by the clock either).
    package static func onAir(_ session: F1Session, now: Date) -> Bool {
        session.onAir && session.status == .scheduled && now < session.start
    }

    /// "On air · starts 3:10 pm" (the session starts within 30 minutes: the time alone).
    package static func onAirLine(_ session: F1Session, calendar: Calendar = .current) -> String {
        "On air · starts \(SportFrontText.when(session.start, now: session.start, calendar: calendar))"
    }

    /// A session's pill: "Live", "On air" (#203), "Next", the top driver ("Pole · Antonelli") once done, "Finished" with spoilers
    /// hidden, or nothing for a later session.
    package enum Pill: Equatable { case live, onAir, next, done(String), none }
    package static func pill(_ session: F1Session, in weekend: F1Weekend, now: Date, spoilerFree: Bool) -> Pill {
        if live(session, now: now) { return .live }
        if onAir(session, now: now) { return .onAir }
        if finished(session, now: now) {
            guard !spoilerFree, let top = session.top else { return .done("Finished") }
            let word = ["pole": "Pole", "winner": "Winner", "fastest": "Fastest"][top.kind] ?? "Top"
            return .done("\(word) · \(surname(top.driver))")
        }
        return focusSession(weekend, now: now)?.id == session.id ? .next : .none
    }

    package static func surname(_ name: String) -> String {
        name.split(separator: " ").last.map(String.init) ?? name
    }

    /// "Sat 31 Oct · 5:30 am" in the device's zone.
    package static func when(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        // The template's own comma ("Sat, 31 Oct") goes: the mock-ups read "Sat 31 Oct".
        let day = formatter.string(from: date).replacingOccurrences(of: ",", with: "")
        return "\(day) · \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// "in 14 h", "in 35 min", "in 2 days".
    package static func countdown(to date: Date, now: Date) -> String {
        let minutes = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "in \(minutes) min" }
        let hours = minutes / 60
        if hours < 48 { return "in \(hours) h" }
        return "in \(hours / 24) days"
    }

    /// The hero's headline: "Race is live", "Practice 1 in 14 h · Sat 5:30 am", or the weekend being over.
    package static func headline(_ weekend: F1Weekend, now: Date) -> String {
        guard let session = focusSession(weekend, now: now) else { return "Weekend finished" }
        if live(session, now: now) { return "\(session.name) is live" }
        if onAir(session, now: now) { return "\(session.name) · \(onAirLine(session))" }
        let time = session.start.formatted(date: .omitted, time: .shortened)
        let day = session.start.formatted(.dateTime.weekday(.abbreviated))
        return "\(session.name) \(countdown(to: session.start, now: now)) · \(day) \(time)"
    }

    /// The session as a C-I event (title "Mexico City GP · Practice 1", league F1), so Watch, Record, "Watch when it
    /// starts" and the channel picker work exactly as on the Sport tab, on each channel's own times (#20).
    package static func event(_ session: F1Session, in weekend: F1Weekend) -> SportEvent {
        SportEvent(id: "f1:\(weekend.round.map(String.init) ?? weekend.name):\(session.id)",
                   title: "\(shortName(weekend.name)) · \(session.name)", league: "F1",
                   startTime: session.startTime, endTime: session.endTime, channels: session.channels)
    }

    /// The session's event at `now`, for watching only (its tile's Select; recording uses `event(_:in:)`), #345 Codex
    /// sign-off: while the server says it is live past its estimated
    /// end (an overrun), a channel with no airing times of its own still airs it (the event's window runs on, to 30 min
    /// past now); a channel's own window (delayed, or ended) is kept.
    package static func event(_ session: F1Session, in weekend: F1Weekend, now: Date) -> SportEvent {
        let event = event(session, in: weekend)
        let open = now.timeIntervalSince1970 * 1000 + 30 * 60_000
        guard session.status == .live, open > event.endTime else { return event }
        return SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime,
                          endTime: open, channels: event.channels, kind: event.kind)
    }

    /// "Last race · United States GP · Mon 26 Oct"-style title stays the server's; the note under the standings.

    /// Standings points as the feed gives them ("365", "12.5").
    package static func points(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    /// Everyone the page can offer to follow: the whole grid (#202, C-P `drivers`), else (an older server) the standings
    /// and the results; unique and alphabetical by surname: never in the standings' order, which would give them away
    /// with spoiler-free on (#164).
    package static func drivers(_ page: F1Page) -> [String] {
        let grid = page.drivers?.map(\.name) ?? []
        let names = Set(grid.isEmpty
                        ? (page.standings?.drivers.map(\.name) ?? []) + (page.results?.rows.map(\.driver) ?? [])
                        : grid)
        return names.sorted { (surname($0), $0) < (surname($1), $1) }
    }

    /// #165: whether Watch plays at once: the chosen (best) channel's own airing (build 74), never the session's
    /// status, so a live race on a channel that shows it later offers "Watch when it starts".
    package static func watchesNow(_ event: SportEvent, now: Date) -> Bool {
        SportRows.playsChannelNow(event, now: now)
    }
}
