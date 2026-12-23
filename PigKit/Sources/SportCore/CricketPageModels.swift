import Foundation
import PigBase

// C-S (server 0383, flag `sportPageCricket`; #21): the Cricket page. `GET /api/sports/pages/cricket` answers `{ available,
// updatedAt, lead, series, others }`: the match the page leads with (the household's followed team's, else the first live
// one, else the next) with its innings per team, summary, who is at the crease, its days and the C-I channels for the
// day's airing; the lead's series with every match and its result; the other competitions' matches today and tomorrow.
// Fields the feed lacks are null and decode as nil; nothing here throws on them, and unknown fields (a channel's
// `overrun`, server 0386) are ignored.

nonisolated package enum CricketStatus: String, Sendable {
    case scheduled, live, onBreak = "break", done
}

private extension KeyedDecodingContainer {
    /// An id that may arrive as a number.
    nonisolated func cricketID(_ key: Key) -> String? {
        if let text = try? decode(String.self, forKey: key) { return text }
        if let number = try? decode(Int.self, forKey: key) { return String(number) }
        return nil
    }
    nonisolated func optional<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { (try? decodeIfPresent(type, forKey: key)) ?? nil }
    nonisolated func status(_ key: Key) -> CricketStatus { optional(String.self, key).flatMap(CricketStatus.init(rawValue:)) ?? .scheduled }
}

nonisolated package struct CricketPage: Decodable, Equatable, Sendable {
    package var available: Bool
    package var updatedAt: Double?
    package var lead: CricketLead?
    package var series: CricketSeries?
    package var others: [CricketOther]
    /// Round 50 (additive): the strip, counts, off-season and spoiler fields.
    package var skeleton = SportSkeletonFields()

    package enum CodingKeys: String, CodingKey { case available, updatedAt, lead, series, others }

    package init(available: Bool = true, updatedAt: Double? = nil, lead: CricketLead? = nil, series: CricketSeries? = nil, others: [CricketOther] = []) {
        self.available = available; self.updatedAt = updatedAt; self.lead = lead; self.series = series; self.others = others
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = c.optional(Bool.self, .available) ?? false
        updatedAt = c.optional(Double.self, .updatedAt)
        lead = c.optional(CricketLead.self, .lead)
        series = c.optional(CricketSeries.self, .series)
        others = c.optional(LossyList<CricketOther>.self, .others)?.items ?? []
        skeleton = SportSkeletonFields.read(decoder)
    }
}

nonisolated package struct CricketTeam: Decodable, Equatable, Sendable {
    package var abbr: String?
    package var name: String
    /// A logo-cache path, or nil.
    package var logo: String?
}

nonisolated package struct CricketInnings: Decodable, Equatable, Sendable {
    package var runs: Int?
    package var wickets: Int?
    /// Balls notation, as text ("71.4").
    package var overs: String?
    package var declared: Bool
    package var current: Bool

    package init(runs: Int?, wickets: Int?, overs: String? = nil, declared: Bool = false, current: Bool = false) {
        self.runs = runs; self.wickets = wickets; self.overs = overs; self.declared = declared; self.current = current
    }

    package enum CodingKeys: String, CodingKey { case runs, wickets, overs, declared, current }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runs = c.optional(Int.self, .runs)
        wickets = c.optional(Int.self, .wickets)
        overs = c.optional(String.self, .overs) ?? c.optional(Double.self, .overs).map { String($0) }
        declared = c.optional(Bool.self, .declared) ?? false
        current = c.optional(Bool.self, .current) ?? false
    }
}

nonisolated package struct CricketBatter: Decodable, Equatable, Sendable {
    package var name: String
    package var runs: Int?
    package var balls: Int?
}

nonisolated package struct CricketDay: Decodable, Equatable, Identifiable, Sendable {
    package enum State: String, Sendable { case done, live, next, later }
    package var number: Int
    /// Local midnight, in ms.
    package var date: Double?
    package var state: State
    package var id: Int { number }

    package enum CodingKeys: String, CodingKey { case number, date, state }
    package init(number: Int, date: Double?, state: State) { self.number = number; self.date = date; self.state = state }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = try c.decode(Int.self, forKey: .number)
        date = c.optional(Double.self, .date)
        state = c.optional(String.self, .state).flatMap(State.init(rawValue:)) ?? .later
    }
}

/// The match the page leads with.
nonisolated package struct CricketLead: Decodable, Equatable, Sendable {
    package var id: String
    package var seriesId: String?
    package var competition: String?
    /// C-S since 0436 (#210): the followed C-U league the match is on the page for, or nil (none, or an older server).
    package var league: String?
    /// "3rd Test".
    package var label: String?
    /// test | odi | t20 | first-class | list-a.
    package var format: String?
    package var venue: String?
    package var city: String?
    package var start: Double?
    package var end: Double?
    package var status: CricketStatus
    /// "Stumps", "Lunch" while on a break.
    package var breakLabel: String?
    /// "Day 4".
    package var day: String?
    /// 1–3, live only.
    package var session: Int?
    package var teams: [CricketTeam]
    /// One list per team (in `teams` order); an empty list: the team has not batted.
    package var innings: [[CricketInnings]]
    package var summary: String?
    package var crease: [CricketBatter]?
    package var seriesLine: String?
    package var days: [CricketDay]
    package var nextStart: Double?
    package var channels: [SportEventChannel]
    /// #347: the front page's card id for the same game (C-R; opaque), nil from an older server or without an ESPN id.
    package var card: String? = nil

    package enum CodingKeys: String, CodingKey {
        case id, seriesId, competition, league, label, format, venue, city, start, end, status, breakLabel, day, session, teams, innings,
             summary, crease, seriesLine, days, nextStart, channels, card
    }

    package init(id: String, status: CricketStatus, teams: [CricketTeam], innings: [[CricketInnings]] = [], label: String? = nil,
         start: Double? = nil, end: Double? = nil, days: [CricketDay] = [], nextStart: Double? = nil, channels: [SportEventChannel] = []) {
        self.id = id; self.status = status; self.teams = teams; self.innings = innings; self.label = label; self.start = start
        self.end = end; self.days = days; self.nextStart = nextStart; self.channels = channels
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.cricketID(.id) else { throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "no id")) }
        self.id = id
        seriesId = c.cricketID(.seriesId)
        competition = c.optional(String.self, .competition)
        league = c.optional(String.self, .league)
        label = c.optional(String.self, .label)
        format = c.optional(String.self, .format)
        venue = c.optional(String.self, .venue)
        city = c.optional(String.self, .city)
        start = c.optional(Double.self, .start)
        end = c.optional(Double.self, .end)
        status = c.status(.status)
        breakLabel = c.optional(String.self, .breakLabel)
        day = c.optional(String.self, .day)
        session = c.optional(Int.self, .session)
        teams = c.optional(LossyList<CricketTeam>.self, .teams)?.items ?? []
        innings = c.optional([[CricketInnings]].self, .innings) ?? []
        summary = c.optional(String.self, .summary)
        crease = c.optional([CricketBatter].self, .crease)
        seriesLine = c.optional(String.self, .seriesLine)
        days = c.optional(LossyList<CricketDay>.self, .days)?.items ?? []
        nextStart = c.optional(Double.self, .nextStart)
        channels = c.optional(LossyList<SportEventChannel>.self, .channels)?.items ?? []
        card = SportCardID.decode(c, .card)
    }
}

nonisolated package struct CricketSeries: Decodable, Equatable, Sendable {
    nonisolated package struct Match: Decodable, Equatable, Identifiable, Sendable {
        package var id: String
        package var label: String?
        package var start: Double?
        package var end: Double?
        package var status: CricketStatus
        package var result: String?
        package var current: Bool
        /// #347: the front page's card id for the same game (C-R; opaque), nil from an older server or without an ESPN id.
        package var card: String? = nil

        package enum CodingKeys: String, CodingKey { case id, label, start, end, status, result, current, card }
        package init(id: String, label: String?, start: Double?, end: Double?, status: CricketStatus, result: String? = nil, current: Bool = false) {
            self.id = id; self.label = label; self.start = start; self.end = end; self.status = status; self.result = result; self.current = current
        }
        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = c.cricketID(.id) else { throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "no id")) }
            self.id = id
            label = c.optional(String.self, .label)
            start = c.optional(Double.self, .start)
            end = c.optional(Double.self, .end)
            status = c.status(.status)
            result = c.optional(String.self, .result)
            current = c.optional(Bool.self, .current) ?? false
            card = SportCardID.decode(c, .card)
        }
    }
    package var id: String?
    package var name: String?
    package var season: String?
    package var matches: [Match]
    /// C-AA (M2): the server withholds the series' results (rule 12).
    package var hidden = false

    package enum CodingKeys: String, CodingKey { case id, name, season, matches, hidden }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.cricketID(.id)
        name = c.optional(String.self, .name)
        season = c.optional(String.self, .season)
        matches = c.optional(LossyList<Match>.self, .matches)?.items ?? []
        hidden = c.optional(Bool.self, .hidden) ?? false
    }
}

/// A match from another competition, today or tomorrow.
nonisolated package struct CricketOther: Decodable, Equatable, Identifiable, Sendable {
    package var id: String
    package var seriesId: String?
    package var competition: String?
    /// C-S since 0436 (#210), as the lead's.
    package var league: String?
    package var teams: [CricketTeam]
    /// As ESPN shows them, one per team ("329 & 200/5"); nil for a team that has not batted.
    package var scores: [String?]
    /// The feed's summary (the match situation).
    package var line: String?
    package var status: CricketStatus
    package var start: Double?
    package var nextStart: Double?
    package var channels: [SportEventChannel]
    /// #347: the front page's card id for the same game (C-R; opaque), nil from an older server or without an ESPN id.
    package var card: String? = nil

    package enum CodingKeys: String, CodingKey { case id, seriesId, competition, league, teams, scores, line, status, start, nextStart, channels, card }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.cricketID(.id) else { throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "no id")) }
        self.id = id
        seriesId = c.cricketID(.seriesId)
        competition = c.optional(String.self, .competition)
        league = c.optional(String.self, .league)
        teams = c.optional(LossyList<CricketTeam>.self, .teams)?.items ?? []
        scores = c.optional([String?].self, .scores) ?? []
        line = c.optional(String.self, .line)
        status = c.status(.status)
        start = c.optional(Double.self, .start)
        nextStart = c.optional(Double.self, .nextStart)
        channels = c.optional(LossyList<SportEventChannel>.self, .channels)?.items ?? []
        card = SportCardID.decode(c, .card)
    }
}

/// What the page says, from the data, the clock and the household's spoiler-free switch. Pure.
nonisolated package enum CricketPageText {
    /// A day's play when the guide has nothing better (as the server's DAY_HOURS: a Test day 6.5 h).
    package static let typicalDay: Double = 6.5 * 3600 * 1000

    /// The page as it may be drawn: with spoiler-free on, the lead's innings (each team's list emptied), summary, crease
    /// and series line, every series result, and each other match's scores and line are removed; the day, status, break,
    /// days, next start and teams stay. The view draws only this.
    package static func visible(_ page: CricketPage, spoilerFree: Bool) -> CricketPage {
        guard spoilerFree else { return page }
        var out = page
        if var lead = out.lead {
            lead.innings = lead.innings.map { _ in [] }
            lead.summary = nil
            lead.crease = nil
            lead.seriesLine = nil
            out.lead = lead
        }
        if var series = out.series {
            series.matches = series.matches.map { var m = $0; m.result = nil; return m }
            out.series = series
        }
        out.others = out.others.map { var o = $0; o.scores = o.scores.map { _ in nil }; o.line = nil; return o }
        return out
    }

    /// One team's innings as the scores card shows them: "329 & 200/5", "406/5d"; nil when it has not batted (never 0).
    /// All out (10 wickets) shows the runs alone.
    package static func innings(_ list: [CricketInnings]) -> String? {
        let parts = list.compactMap { i -> String? in
            guard let runs = i.runs else { return nil }
            var text = String(runs)
            if let w = i.wickets, w < 10 { text += "/\(w)" }
            if i.declared { text += "d" }
            return text
        }
        return parts.isEmpty ? nil : parts.joined(separator: " & ")
    }

    /// "Rickelton 31* · Mulder 4*" (surnames); nil without a crease.
    package static func crease(_ batters: [CricketBatter]?) -> String? {
        guard let batters, !batters.isEmpty else { return nil }
        return batters.map { b in
            let surname = b.name.split(separator: " ").last.map(String.init) ?? b.name
            return b.runs.map { "\(surname) \($0)*" } ?? surname
        }.joined(separator: " · ")
    }

    package static func title(_ teams: [CricketTeam]) -> String { teams.map(\.name).joined(separator: " v ") }

    /// The current day's number ("Day 4" → 4), else the live day's.
    package static func dayNumber(_ lead: CricketLead) -> Int? {
        if let text = lead.day, let n = Int(text.filter(\.isNumber)) { return n }
        return lead.days.first { $0.state == .live }?.number
    }

    /// The day play resumes or starts on: the `next` chip's number.
    package static func nextDay(_ lead: CricketLead) -> Int? { lead.days.first { $0.state == .next }?.number }

    private static func formatter(_ template: String, calendar: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = calendar.locale ?? .current
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    /// "Tue 27 Oct".
    package static func dayDate(_ ms: Double, calendar: Calendar = .current) -> String {
        formatter("EEEdMMM", calendar: calendar).string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    /// "Sat 7:30 pm" (the time alone today).
    package static func when(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let time = formatter("jmm", calendar: calendar).string(from: date)
        return calendar.isDate(date, inSameDayAs: now) ? time : "\(formatter("EEE", calendar: calendar).string(from: date)) \(time)"
    }

    /// "9–13 Oct", "29 Oct–2 Nov", or one day "Thu 24 Sep".
    package static func span(start: Double?, end: Double?, calendar: Calendar = .current) -> String? {
        guard let start else { return nil }
        let a = Date(timeIntervalSince1970: start / 1000)
        guard let end else { return dayDate(start, calendar: calendar) }
        let b = Date(timeIntervalSince1970: (end - 1) / 1000)
        guard b > a, !calendar.isDate(a, inSameDayAs: b) else { return dayDate(start, calendar: calendar) }
        let sameMonth = calendar.component(.month, from: a) == calendar.component(.month, from: b)
        let first = formatter(sameMonth ? "d" : "dMMM", calendar: calendar).string(from: a)
        return "\(first)–\(formatter("dMMM", calendar: calendar).string(from: b))"
    }

    /// A series match's right-hand text: the lead's state on the current match ("Live · day 4", "Stumps · day 4"), the
    /// result (or "Finished" with spoiler-free on, or none given), else its start.
    package static func seriesResult(_ match: CricketSeries.Match, lead: CricketLead?, spoilerFree: Bool, now: Date, calendar: Calendar = .current) -> String {
        if let lead, match.current || match.id == lead.id {
            let day = lead.day.map { $0.lowercased() }
            switch lead.status {
            case .live: return ["Live", day].compactMap { $0 }.joined(separator: " · ")
            case .onBreak: return [lead.breakLabel ?? "Break", day].compactMap { $0 }.joined(separator: " · ")
            case .scheduled, .done: break
            }
        }
        switch match.status {
        case .done: return spoilerFree ? "Finished" : (match.result ?? "Finished")
        case .live: return "Live"
        case .onBreak: return "Break"
        case .scheduled: return match.start.map { when($0, now: now, calendar: calendar) } ?? ""
        }
    }

    /// The lead as a C-I event on its channels' own airing (#20), so Watch, Remind me, Record and the channel picker are
    /// the Sport tab's own.
    package static func event(_ lead: CricketLead) -> SportEvent {
        let start = lead.channels.compactMap(\.startTime).min() ?? lead.nextStart ?? lead.start ?? 0
        let end = lead.channels.compactMap(\.endTime).max() ?? (start + typicalDay)
        return SportEvent(id: "cricket:\(lead.id)", title: title(lead.teams), league: "Cricket", startTime: start,
                          endTime: max(end, start + 60_000), channels: lead.channels)
    }

    package static func event(_ other: CricketOther) -> SportEvent {
        let start = other.channels.compactMap(\.startTime).min() ?? other.nextStart ?? other.start ?? 0
        let end = other.channels.compactMap(\.endTime).max() ?? (start + typicalDay)
        return SportEvent(id: "cricket:\(other.id)", title: title(other.teams), league: "Cricket", startTime: start,
                          endTime: max(end, start + 60_000), channels: other.channels)
    }

    package enum Action: Equatable, Sendable { case watchLive, otherChannels, cancelRemind, record(day: Int?) }

    /// What the lead offers: every action needs a channel the guide carries the day on. "Watch live" while the best
    /// channel's own airing is on (its own end: an airing that has ended offers none, one the server rolled on for an
    /// overrun does), "Other channels" beside it with more than one; before the airing "Remind me" (or its cancel when
    /// already asked); Record until the airing has ended.
    /// 1.12.0 Codex R2 #5: "Watch live" follows the rule of the feed Watch plays (`SportFeeds.pick`: a channel airing the
    /// day now, no five minutes early), so it is never offered when Watch would tune nothing; within the five minutes
    /// before the airing the lead offers what it offers before it.
    package static func actions(_ lead: CricketLead, now: Date, pendingEventID: String?) -> [Action] {
        let event = event(lead)
        guard let best = event.best, lead.status != .done else { return [] }
        var out: [Action] = []
        if SportFeeds.pick(event, kept: nil, now: now) != nil {
            out.append(.watchLive)
            if event.channels.count > 1 { out.append(.otherChannels) }
            out.append(.record(day: nil))
            return out
        }
        switch SportRows.channelAction(event, on: best, now: now) {
        case .play, .wait:
            let day = lead.days.count > 1 ? (nextDay(lead) ?? dayNumber(lead)) : nil
            // #345: Remind me is in the cards' hold menus only; a reminder already set can still be cancelled here.
            if pendingEventID == event.id { out.append(.cancelRemind) }
            out.append(.record(day: day))
        case .ended:
            break
        }
        return out
    }

    /// #347: a finished match's button and its rows' hint.
    package static let playRecording = "Play recording"

    /// #347: a finished match (the lead or a series row) plays its recording, found by its `card` as a finished front card
    /// is by its id (C-R): only when it has a card and there is such a recording.
    package static func playsRecording(card: String?, finished: Bool, recordings: [Recording]) -> Bool {
        guard finished, card != nil else { return false }
        return SportCardRules.finished(gameId: card, recordings: recordings) != .none
    }

    package static func label(_ action: Action) -> String {
        switch action {
        case .watchLive: return "Watch live"
        case .otherChannels: return "Other channels"
        case .cancelRemind: return "Don't remind me"
        case .record(let day): return day.map { "Record day \($0)" } ?? "Record"
        }
    }

    /// The line under the actions: the channel, and before the airing when it starts ("Day 5 · Sat 7:30 pm on Fox Cricket").
    package static func channelLine(_ lead: CricketLead, now: Date, calendar: Calendar = .current) -> String {
        let event = event(lead)
        guard let best = event.best else { return lead.status == .done ? "" : "Not in guide yet" }
        if SportRows.channelAction(event, on: best, now: now) == .wait {
            let at = when(event.start(on: best).timeIntervalSince1970 * 1000, now: now, calendar: calendar)
            let day = lead.days.count > 1 ? nextDay(lead).map { "Day \($0) · " } ?? "" : ""
            return "\(day)\(at) on \(best.name)"
        }
        return "on \(best.name)"
    }

    /// Whether selecting an other match plays it now: its best channel airs it at `now` (its own times).
    package static func othersPlaysNow(_ other: CricketOther, now: Date) -> Bool {
        let event = event(other)
        guard event.best != nil, other.status != .done else { return false }
        return SportRows.playsChannelNow(event, now: now)
    }
}

nonisolated extension CricketOther {
    /// The lead as one of the "other leagues" cards, when it belongs to another league than the one shown (D-43).
    package init(lead: CricketLead) {
        id = lead.id
        seriesId = lead.seriesId
        competition = [lead.competition, lead.label].compactMap { $0 }.joined(separator: " · ")
        league = lead.league
        teams = lead.teams
        scores = lead.teams.indices.map { $0 < lead.innings.count ? CricketPageText.innings(lead.innings[$0]) : nil }
        line = lead.summary
        status = lead.status
        start = lead.start
        nextStart = lead.nextStart
        channels = lead.channels
    }
}

nonisolated extension CricketPageText {
    /// D-43's scoreboard, innings by column: "1ST INNS", "2ND INNS" (as many as a team has batted), then "OVERS"; each
    /// team's innings ("329", "200/5", "406/5d") and the overs of its open innings. Nothing for a team not yet in.
    package struct Scoreboard: Equatable, Sendable {
        package var headers: [String]
        /// Per team: one text per innings column (nil: not batted), then the open innings' overs (or nil).
        package var rows: [[String?]]
    }

    package static func scoreboard(_ lead: CricketLead) -> Scoreboard {
        let columns = max(1, lead.innings.map(\.count).max() ?? 0)
        let names = ["1st inns", "2nd inns", "3rd inns", "4th inns"]
        var headers = (0..<columns).map { $0 < names.count ? names[$0] : "INNS \($0 + 1)" }
        headers.append("Overs")
        let rows: [[String?]] = lead.teams.indices.map { team in
            let list = team < lead.innings.count ? lead.innings[team] : []
            var row: [String?] = (0..<columns).map { $0 < list.count ? innings([list[$0]]) : nil }
            row.append(list.last(where: \.current).flatMap(\.overs))
            return row
        }
        return Scoreboard(headers: headers, rows: rows)
    }
}
