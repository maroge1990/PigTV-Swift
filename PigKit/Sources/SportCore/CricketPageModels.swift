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

    /// The note beside the batting team: "batting · 71.4 ov" while in play, "90 ov" at a break; nil otherwise.
    package static func battingNote(_ list: [CricketInnings], status: CricketStatus) -> String? {
        guard let open = list.last(where: \.current), let overs = open.overs, status == .live || status == .onBreak else { return nil }
        return status == .live ? "batting · \(overs) ov" : "\(overs) ov"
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

    /// "3RD TEST · DAY 4 · SESSION 1" while live; "3RD TEST · STUMPS, DAY 4" on a break.
    package static func kicker(_ lead: CricketLead) -> String {
        var parts = [lead.label ?? lead.competition ?? "Cricket"]
        switch lead.status {
        case .live:
            if let day = lead.day { parts.append(day) }
            if let s = lead.session { parts.append("Session \(s)") }
        case .onBreak:
            parts.append([lead.breakLabel ?? "Break", lead.day].compactMap { $0 }.joined(separator: ", "))
        case .scheduled:
            if lead.days.count > 1, let n = nextDay(lead) { parts.append("Day \(n)") }
        case .done:
            break
        }
        return parts.joined(separator: " · ")
    }

    /// The pill beside the kicker: "Live"; "DAY 5 IN 21 H" before the next day; "LUNCH" on a break with no next start;
    /// "STARTS IN 3 H" before the match; "Finished".
    package static func pill(_ lead: CricketLead, now: Date) -> String {
        switch lead.status {
        case .live: return "Live"
        case .done: return "Finished"
        case .onBreak, .scheduled:
            guard let next = lead.nextStart ?? (lead.status == .scheduled ? lead.start : nil) else { return (lead.breakLabel ?? "Break") }
            let seconds = Date(timeIntervalSince1970: next / 1000).timeIntervalSince(now)
            let label: String
            if lead.status == .onBreak { label = nextDay(lead).map { "Day \($0)" } ?? "Play" }
            else if lead.days.count > 1, let n = nextDay(lead), n > 1 { label = "Day \(n)" }
            else { label = "Starts" }
            return seconds > 0 ? "\(label) in \(shortSpan(seconds))" : (lead.breakLabel ?? "Soon")
        }
    }

    /// "21 h", "40 min", "3 days".
    package static func shortSpan(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        return hours < 48 ? "\(hours) h" : "\(hours / 24) days"
    }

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

    /// "Newlands, Cape Town · 5-day match, 27–31 Oct · Series level 1–1 · third of three Tests" (the series line only
    /// when the page may show it).
    package static func venueLine(_ lead: CricketLead, calendar: Calendar = .current) -> String {
        let length: String? = {
            // By the days' local midnights when there are several (a Test that ends after midnight here still reads 27–31 Oct).
            let dates = lead.days.count > 1 ? span(start: lead.days.first?.date, end: lead.days.last?.date.map { $0 + 1 }, calendar: calendar)
                : span(start: lead.start, end: lead.end, calendar: calendar)
            let kind: String? = lead.days.count > 1 ? "\(lead.days.count)-day match" : formatName(lead.format)
            let joined = [kind, dates].compactMap { $0 }.joined(separator: ", ")
            return joined.isEmpty ? nil : joined
        }()
        return [lead.venue, length, lead.seriesLine].compactMap { $0 }.joined(separator: " · ")
    }

    package static func formatName(_ format: String?) -> String? {
        switch format {
        case "test": return "Test"
        case "odi": return "One-day match"
        case "t20": return "T20"
        case "first-class": return "First-class match"
        case "list-a": return "One-day match"
        default: return nil
        }
    }

    /// A day chip's second line: "Live now", the break ("Stumps") on the current day, the next day's start, else its date.
    package static func daySub(_ day: CricketDay, lead: CricketLead, now: Date, calendar: Calendar = .current) -> String {
        switch day.state {
        case .live: return "Live now"
        case .next:
            if let next = lead.nextStart { return when(next, now: now, calendar: calendar) }
        case .done:
            if lead.status == .onBreak, day.number == dayNumber(lead), let label = lead.breakLabel { return label }
        case .later: break
        }
        return day.date.map { dayDate($0, calendar: calendar) } ?? ""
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

    /// An other match's status: "Live", "Resumes Sat 10:30 am", the start, "Finished".
    package static func otherStatus(_ other: CricketOther, now: Date, calendar: Calendar = .current) -> String {
        switch other.status {
        case .live: return "Live"
        case .onBreak: return other.nextStart.map { "Resumes \(when($0, now: now, calendar: calendar))" } ?? "Break"
        case .scheduled: return (other.nextStart ?? other.start).map { when($0, now: now, calendar: calendar) } ?? "Upcoming"
        case .done: return "Finished"
        }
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

/// D-43 (1 Nov): the Cricket page under a sport page's banner shows the selected league: its lead match and tour, then
/// the other followed leagues' matches. Since 0436 (#210) C-S names the followed league a match is on the page for
/// (`league`), and that decides; an older server's (or a match of none) is worked out: the C-R card of the same ESPN match (its id ends in the match's id) names its league; else the match's
/// competition is a followed league's name or label ("WBBL", "Sheffield Shield"); else, with one International group
/// followed, it is that group's (a tour's competition is the tour's name). Pure (tests `CricketLeagueTests`).
nonisolated package struct CricketLeagueScope: Equatable, Sendable {
    /// The league shown.
    package let league: String
    /// The sport page's cricket leagues, in order.
    package let leagues: [String]
    /// The catalogue's labels.
    package let labels: [String: String]
    /// The C-R cricket cards' ESPN match ids (the id's last part) by league.
    package let cardLeagues: [String: String]
    /// 1.11.1 (item 7): the iPad's International pages show the same games as the Sport home's row: the top international
    /// game (`CricketNations.inRow`), not an unfollowed associate nations' match. False: every match (Apple TV,
    /// iPhone).
    package let topFlightOnly: Bool
    /// 1.11.1 (item 7): `inRow` for each international C-R card, by ESPN match id (the server's answer, else its rule).
    package let cardInRow: [String: Bool]
    /// 1.11.1 (item 7): the followed names, lower-cased, for a match with no C-R card.
    package let followedNames: Set<String>

    package init(league: String, leagues: [String], labels: [String: String] = [:], cardLeagues: [String: String] = [:],
         topFlightOnly: Bool = false, cardInRow: [String: Bool] = [:], followedNames: Set<String> = []) {
        self.league = league; self.leagues = leagues; self.labels = labels; self.cardLeagues = cardLeagues
        self.topFlightOnly = topFlightOnly; self.cardInRow = cardInRow; self.followedNames = followedNames
    }

    /// From the front page's answer: the cards of every cricket league on the page.
    package init(league: String, leagues: [String], labels: [String: String], games: [SportsGame], follows: [String] = [],
         topFlightOnly: Bool = false) {
        var cards: [String: String] = [:]
        var inRow: [String: Bool] = [:]
        for game in games where leagues.contains(game.league) {
            guard let last = game.id.split(separator: ":").last else { continue }
            cards[String(last)] = game.league
            if CricketLeagueFilter.internationalGroups.contains(game.league) { inRow[String(last)] = CricketNations.inRow(game) }
        }
        self.init(league: league, leagues: leagues, labels: labels, cardLeagues: cards, topFlightOnly: topFlightOnly,
                  cardInRow: inRow, followedNames: Set(follows.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }))
    }

    /// 1.11.1 (Codex round 2): a tour's match (it has no sides: judged by its card, else kept).
    package func keepsSeriesMatch(_ match: CricketSeries.Match) -> Bool {
        let cardID = match.card?.split(separator: ":").last.map(String.init)
        return keeps(id: match.id, teams: []) && (cardID.map { keeps(id: $0, teams: []) } ?? true)
    }

    /// 1.11.1 (item 7): whether a match belongs on this page. Always, unless `topFlightOnly` on an International page: then
    /// its C-R card's `inRow` when it has one (by ESPN id), else a followed side or two ICC full members (as `inRow`
    /// judges a game with no server answer); a match without two sides has nothing to judge by and stays.
    package func keeps(id: String, teams: [CricketTeam]) -> Bool {
        guard topFlightOnly, CricketLeagueFilter.internationalGroups.contains(league) else { return true }
        if let known = cardInRow[id] { return known }
        guard teams.count == 2 else { return true }
        if teams.contains(where: { followedNames.contains($0.name.trimmingCharacters(in: .whitespaces).lowercased()) }) { return true }
        return teams.allSatisfy { CricketNations.fullMember($0.name) }
    }
}

nonisolated package enum CricketLeagueFilter {
    package static let internationalGroups: Set<String> = ["Cricket", "Women's Cricket"]

    /// 1.11.1 (Codex round 1): the top-flight filter applies on an iPad, to the International and Women's pages only (a
    /// domestic league keeps every game), on every route (the C-S page and the C-R games).
    package static func topFlightOnly(league: String, pad: Bool) -> Bool { pad && internationalGroups.contains(league) }

    /// 1.11.1 (Codex fix check 1): the strip once the tour's matches are filtered. A Test's day strip (`dayN`) is left
    /// whole. A match strip is windowed again as the server does (`sportPeriods.js` `strip`: five around the selected
    /// match, shifted at the ends): from the filtered matches, keeping the server's chip (sub, recording mark) for each
    /// match it sent; a match it did not send has only what the series carries (label, dates, status). The server's
    /// selection stays when it is kept, else the series' current match when none is live (as `cricketStrip`), else the
    /// first live, the first not finished, the last (`defaultKey`).
    package static func rebuiltStrip(_ server: [SportPeriod], series: CricketSeries) -> [SportPeriod] {
        guard server.contains(where: { !($0.key.hasPrefix("day") && Int($0.key.dropFirst(3)) != nil) }) else { return server }
        let known = Dictionary(server.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let all: [SportPeriod] = series.matches.map { match in
            var period = known[match.id] ?? SportPeriod(
                key: match.id, label: match.label ?? match.id,
                state: match.status == .done ? .finished : (match.status == .live || match.status == .onBreak) ? .live : .upcoming,
                live: match.status == .live || match.status == .onBreak ? 1 : 0, start: match.start, end: match.end)
            period.selected = false
            return period
        }
        guard !all.isEmpty else { return [] }
        let chosen = server.first(where: \.selected)?.key
        let key: String
        if let chosen, all.contains(where: { $0.key == chosen }) {
            key = chosen
        } else if let current = series.matches.first(where: \.current), !all.contains(where: { $0.state == .live }) {
            key = current.id
        } else {
            key = (all.first { $0.state == .live } ?? all.first { $0.state != .finished } ?? all[all.count - 1]).key
        }
        let index = all.firstIndex { $0.key == key } ?? 0
        let from = max(0, min(index - 2, all.count - 5))
        return all[from..<min(all.count, from + 5)].enumerated().map { offset, period in
            var shown = period
            shown.selected = from + offset == index
            return shown
        }
    }

    /// What the page shows for one league.
    package struct Scoped: Equatable, Sendable {
        /// The league's lead match (with its tour), when the C-S lead is the league's.
        package var lead: CricketLead?
        package var series: CricketSeries?
        /// M5: the contract's strip (C-AA periods with their marks).
        package var periods: [SportPeriod]? = nil
        /// M2: the page's spoiler (C-AA), for the hidden state's words.
        package var spoiler: SportSkeletonFields.Spoiler? = nil
        /// The league's other matches today and tomorrow.
        package var mine: [CricketOther]
        /// C-S has nothing for the league: its C-R games instead.
        package var isEmpty: Bool { lead == nil && mine.isEmpty }
    }

    /// The followed league a C-S match belongs to, or nil when it cannot be told.
    package static func league(ofMatch id: String, league named: String? = nil, competition: String?,
                       scope: CricketLeagueScope) -> String? {
        if let named = named?.trimmingCharacters(in: .whitespaces), !named.isEmpty { return named }
        if let league = scope.cardLeagues[id] { return league }
        if let competition = competition?.trimmingCharacters(in: .whitespaces).lowercased(), !competition.isEmpty {
            if let league = scope.leagues.first(where: {
                $0.lowercased() == competition || SportLabels.label($0, in: scope.labels).lowercased() == competition
            }) { return league }
            // Another catalogue league (not followed here): it is that league's, never an International group's.
            if let other = scope.labels.first(where: { $0.key.lowercased() == competition || $0.value.lowercased() == competition }) {
                return other.key
            }
        }
        let groups = scope.leagues.filter(internationalGroups.contains)
        return groups.count == 1 ? groups[0] : nil
    }

    /// The page for `scope.league`, from a page already made spoiler-safe (`CricketPageText.visible`): only that league's
    /// matches (#212, Mark 4 Nov 2026: with only International (men) chosen, that is all you see). Another league's match,
    /// or one whose league cannot be told, is on no league's page; the other followed leagues' matches are on their own
    /// pages and the Sport front page.
    package static func apply(_ page: CricketPage, scope: CricketLeagueScope) -> Scoped {
        func isMine(_ id: String, _ named: String?, _ competition: String?) -> Bool {
            league(ofMatch: id, league: named, competition: competition, scope: scope) == scope.league
        }
        var out = Scoped(lead: nil, series: nil, mine: [])
        out.spoiler = page.skeleton.spoiler
        out.periods = page.skeleton.periods
        if let lead = page.lead, isMine(lead.id, lead.league, lead.competition), scope.keeps(id: lead.id, teams: lead.teams) {
            out.lead = lead
            out.series = page.series
            // 1.11.1 (Codex round 2): the tour's matches and the strip's match chips follow the same filter (the server builds
            // the series from every match in the competition); a Test's day chips (`dayN`) stay with the kept lead.
            if scope.topFlightOnly, var series = page.series {
                let dropped = Set(series.matches.filter { !scope.keepsSeriesMatch($0) }.map(\.id))
                if !dropped.isEmpty {
                    series.matches.removeAll { dropped.contains($0.id) }
                    out.series = series
                    out.periods = page.skeleton.periods.map { rebuiltStrip($0, series: series) }
                }
            }
        }
        out.mine = page.others.filter { isMine($0.id, $0.league, $0.competition) && scope.keeps(id: $0.id, teams: $0.teams) }
        return out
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

/// Round 50: the cricket strip. A Test's days ("Day 1"–"Day 5": finished, live, to come); without days, the tour's
/// matches ("1st T20"), the current one selected. Pure (tests `SportSkeletonTests`).
nonisolated package enum CricketSkeletonRules {
    /// Round 50: an other match's status for a skeleton row, each line short enough for the status column: live, red
    /// "Live" and its line (else the channel); on a break, "Resumes" and when; before, its start and channel; over,
    /// "Finished" and its day.
    package static func otherStatus(_ other: CricketOther, channel: String?, now: Date, calendar: Calendar = .current) -> SportSkeletonStatus {
        switch other.status {
        case .live:
            return SportSkeletonStatus(text: "Live", tone: .live, detail: channel)
        case .onBreak:
            return SportSkeletonStatus(text: other.nextStart == nil ? "Break" : "Resumes", tone: .upcoming,
                                       detail: other.nextStart.map { SportSkeletonText.when($0, now: now, calendar: calendar) } ?? channel)
        case .scheduled:
            return SportSkeletonStatus(text: (other.nextStart ?? other.start).map { SportSkeletonText.when($0, now: now, calendar: calendar) } ?? "Upcoming",
                                       tone: .upcoming, detail: channel)
        case .done:
            return SportSkeletonStatus(text: "Finished", tone: .finished,
                                       detail: other.start.map { SportSkeletonText.day($0, now: now, calendar: calendar) })
        }
    }

    /// M5: the contract's periods (C-AA: `dayN` or the series' match ids, with their recording marks) where the answer
    /// has them, the chosen one selected; else the lead's own days or its series' matches.
    package static func periods(_ lead: CricketLead, series: CricketSeries?, server: [SportPeriod]?, chosen: String?) -> [SportPeriod] {
        let base = server.flatMap { $0.isEmpty ? nil : Array($0.prefix(SportSkeletonMetrics.chips)) } ?? periods(lead, series: series)
        guard let chosen, base.contains(where: { $0.key == chosen }) else { return base }
        return base.map { var p = $0; p.selected = p.key == chosen; return p }
    }

    /// Round 2 M2: the strip's chips act only when they are the tour's matches: a Test's days (`dayN`) are status, since
    /// the scoreboard and actions are the lead's day (before, a day chip moved the tint and nothing else).
    package static func chipsAct(_ periods: [SportPeriod]) -> Bool {
        !periods.contains { $0.key.hasPrefix("day") && Int($0.key.dropFirst(3)) != nil }
    }

    /// Round 2 M2: a series match's chip, resolved to its front card (C-R, by the match's `card`) so a live or scheduled
    /// match has Watch or Record (before, it was pressed with neither a card nor an event, and did nothing).
    package struct SeriesPress: Equatable, Sendable {
        package let card: SportsGame?
        package let cardID: String
        package let finished: Bool
    }

    /// Validation: whether the match's chip acts, worked out before it is drawn. Live or to come: its front card, when
    /// the card's rule has Watch or Record (else status text). Finished: always a button, never decided from a
    /// recordings snapshot; its press looks the recording up fresh and plays it, or says why not (`chipNotice`).
    package static func seriesPress(_ period: SportPeriod, series: CricketSeries?, front: SportFront?, now: Date) -> SeriesPress? {
        guard let match = series?.matches.first(where: { $0.id == period.key }), let id = match.card else { return nil }
        let card = front?.game(id)
        if match.status == .done || card?.terminal == true { return SeriesPress(card: card, cardID: id, finished: true) }
        guard let card, SportCardRules.select(card, now: now, recordings: []) != .none else { return nil }
        return SeriesPress(card: card, cardID: id, finished: false)
    }

    /// The strip's chips that do something (the others are status text).
    package static func actingChips(_ periods: [SportPeriod], series: CricketSeries?, front: SportFront?, now: Date) -> Set<String> {
        guard chipsAct(periods) else { return [] }
        return Set(periods.filter { seriesPress($0, series: series, front: front, now: now) != nil }.map(\.key))
    }

    /// Validation: what a finished match's chip says when its press plays nothing (never silent): no recording of it in
    /// the fresh list, or the lookup failed (with Try again). Nil once it played.
    package struct ChipNotice: Equatable, Sendable {
        package let key: String
        package let text: String
        package let retry: Bool
    }

    package static func chipNotice(_ result: SportCardRules.FinishedResult, key: String) -> ChipNotice? {
        switch result {
        case .played: nil
        case .noRecording: ChipNotice(key: key, text: "No recording of this match.", retry: false)
        case .failed: ChipNotice(key: key, text: "Recordings didn’t load.", retry: true)
        }
    }

    /// M5: "Also today" on a fixed layout keeps four (two columns of two) and "All N matches ›"; the iPhone every one.
    package static func others(_ mine: [CricketOther], phone: Bool) -> (shown: [CricketOther], more: Int?) {
        let slots = 4
        if phone || mine.count <= slots { return (mine, nil) }
        return (Array(mine.prefix(slots)), mine.count)
    }

    package static func periods(_ lead: CricketLead, series: CricketSeries?) -> [SportPeriod] {
        if !lead.days.isEmpty {
            let pick = lead.days.firstIndex { $0.state == .live } ?? lead.days.firstIndex { $0.state == .next }
                ?? lead.days.lastIndex { $0.state == .done } ?? 0
            return lead.days.enumerated().map { index, day in
                let state: SportPeriod.State = day.state == .done ? .finished : day.state == .live ? .live : .upcoming
                return SportPeriod(key: "day\(day.number)", label: "Day \(day.number)", state: state, start: day.date,
                                   selected: index == pick)
            }
        }
        let matches = series?.matches ?? []
        let sources = matches.map { match -> SportSkeletonText.PeriodSource in
            let phase: SportSkeletonText.Phase = match.status == .live ? .live : match.status == .done ? .finished : .upcoming
            return SportSkeletonText.PeriodSource(key: match.id, label: match.label ?? "Match", phases: [phase],
                                                  starts: match.start.map { [$0] } ?? [], current: match.current)
        }
        return SportSkeletonText.periods(from: sources, selected: nil)
    }
}
