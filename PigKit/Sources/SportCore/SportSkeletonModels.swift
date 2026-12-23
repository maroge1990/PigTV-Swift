import Foundation
import PigBase

// Round 50 (9 Dec 2026, the sport build spec §1; consistency rules 1–12, 17, 29, 36, 47, 51): every sport page on the
// iPhone is one skeleton: the sport's title and league pills, a strip of up to five periods (matchweeks, Test days, F1
// sessions, tennis rounds, golf rounds, UFC card parts), then its lists in one column. A long table shows its top ten and an
// "All N … ›" row that opens the full-list screen. The server's round 50 fields (`periods`, `counts`, `offSeason`,
// `spoiler`, per-item `rec`) are all optional: without them the strip, the counts and the marks are worked out from the
// answer the page already has. Pure (tests `SportSkeletonTests`).

/// An item's (or a period's) recording mark (rule 14, 41): ring = will record, filled = recorded and not watched,
/// half = partly watched. "watched" and anything unknown are no mark.
nonisolated package enum SportRec: String, Equatable, Sendable, CaseIterable {
    case will, partial, unwatched

    /// The period's mark is its strongest item's: unwatched over partial over will.
    package var strength: Int {
        switch self {
        case .will: return 1
        case .partial: return 2
        case .unwatched: return 3
        }
    }

    package static func strongest(_ marks: [SportRec?]) -> SportRec? { marks.compactMap { $0 }.max { $0.strength < $1.strength } }

    /// The VoiceOver words.
    package var label: String {
        switch self {
        case .will: return "Set to record"
        case .partial: return "Recorded, partly watched"
        case .unwatched: return "Recorded, not watched"
        }
    }

    private enum Key: String, CodingKey { case rec }

    /// An item's `rec`, read beside its own fields (absent, null, "watched" or another type: nil).
    package static func read(_ decoder: Decoder) -> SportRec? {
        guard let c = try? decoder.container(keyedBy: Key.self) else { return nil }
        return ((try? c.decodeIfPresent(String.self, forKey: .rec)) ?? nil).flatMap(SportRec.init(rawValue:))
    }
}

/// A strip period (round 50 `periods[]`).
nonisolated package struct SportPeriod: Decodable, Equatable, Identifiable, Sendable {
    package enum State: String, Equatable, Sendable { case finished, live, upcoming }
    package var key: String
    package var label: String
    /// The period's own subtitle when the data gives one ("Sat 19 Dec").
    package var sub: String?
    package var state: State
    /// Items live now.
    package var live: Int
    /// ms since 1970.
    package var start: Double?
    package var end: Double?
    package var selected: Bool
    package var rec: SportRec?
    package var id: String { key }

    package init(key: String, label: String, sub: String? = nil, state: State, live: Int = 0, start: Double? = nil,
         end: Double? = nil, selected: Bool = false, rec: SportRec? = nil) {
        self.key = key; self.label = label; self.sub = sub; self.state = state; self.live = live; self.start = start
        self.end = end; self.selected = selected; self.rec = rec
    }

    private enum CodingKeys: String, CodingKey { case key, label, sub, state, live, start, end, selected }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? c.decode(String.self, forKey: .key) { key = text }
        else if let number = try? c.decode(Int.self, forKey: .key) { key = String(number) }
        else { throw DecodingError.keyNotFound(CodingKeys.key, .init(codingPath: c.codingPath, debugDescription: "no key")) }
        label = ((try? c.decodeIfPresent(String.self, forKey: .label)) ?? nil) ?? key
        sub = (try? c.decodeIfPresent(String.self, forKey: .sub)) ?? nil
        state = ((try? c.decodeIfPresent(String.self, forKey: .state)) ?? nil).flatMap(State.init(rawValue:)) ?? .upcoming
        live = ((try? c.decodeIfPresent(Int.self, forKey: .live)) ?? nil) ?? 0
        start = (try? c.decodeIfPresent(Double.self, forKey: .start)) ?? nil
        end = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
        selected = ((try? c.decodeIfPresent(Bool.self, forKey: .selected)) ?? nil) ?? false
        rec = SportRec.read(decoder)
    }
}

/// The selected period's items: live, finished, to come (round 50 `counts`).
nonisolated package struct SportCounts: Decodable, Equatable, Sendable {
    package var live = 0
    package var finished = 0
    package var toCome = 0

    package init(live: Int = 0, finished: Int = 0, toCome: Int = 0) { self.live = live; self.finished = finished; self.toCome = toCome }

    private enum CodingKeys: String, CodingKey { case live, finished, toCome }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        live = ((try? c.decodeIfPresent(Int.self, forKey: .live)) ?? nil) ?? 0
        finished = ((try? c.decodeIfPresent(Int.self, forKey: .finished)) ?? nil) ?? 0
        toCome = ((try? c.decodeIfPresent(Int.self, forKey: .toCome)) ?? nil) ?? 0
    }

    package var total: Int { live + finished + toCome }
}

/// The fields every round 50 page answer gains, read beside the page's own (all optional).
nonisolated package struct SportSkeletonFields: Decodable, Equatable, Sendable {
    package struct OffSeason: Decodable, Equatable, Sendable {
        package var startsAt: Double?
        package var label: String?
    }
    package struct Spoiler: Decodable, Equatable, Sendable {
        package var hidden: Bool
        package var reason: String?
        private enum CodingKeys: String, CodingKey { case hidden, reason }
        package init(hidden: Bool, reason: String? = nil) { self.hidden = hidden; self.reason = reason }
        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hidden = ((try? c.decodeIfPresent(Bool.self, forKey: .hidden)) ?? nil) ?? false
            reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? nil
        }
    }

    /// C-AA standings freeze (rule 12): the table as it stood before the earliest unwatched recording, with its label
    /// ("after week 13"; null: show `asOf`'s date). Sent with `standings.hidden: false` under a page-level spoiler.
    package struct Frozen: Decodable, Equatable, Sendable {
        package var asOf: Double?
        package var label: String?
    }
    /// The answer's `standings.hidden` and `standings.frozen` (C-T, C-Q, C-P).
    package struct Standings: Decodable, Equatable, Sendable {
        package var hidden: Bool?
        package var frozen: Frozen?
        private enum CodingKeys: String, CodingKey { case hidden, frozen }
        package init(hidden: Bool? = nil, frozen: Frozen? = nil) { self.hidden = hidden; self.frozen = frozen }
        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hidden = (try? c.decodeIfPresent(Bool.self, forKey: .hidden)) ?? nil
            frozen = (try? c.decodeIfPresent(Frozen.self, forKey: .frozen)) ?? nil
        }
    }

    /// The strip (at most five); nil from an older server.
    package var periods: [SportPeriod]? = nil
    package var counts: SportCounts? = nil
    package var offSeason: OffSeason? = nil
    package var spoiler: Spoiler? = nil
    package var standings: Standings? = nil

    package init(periods: [SportPeriod]? = nil, counts: SportCounts? = nil, offSeason: OffSeason? = nil, spoiler: Spoiler? = nil) {
        self.periods = periods; self.counts = counts; self.offSeason = offSeason; self.spoiler = spoiler
    }

    private enum CodingKeys: String, CodingKey { case periods, counts, offSeason, spoiler, standings }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        periods = ((try? c.decodeIfPresent(LossyList<SportPeriod>.self, forKey: .periods)) ?? nil)?.items
        counts = (try? c.decodeIfPresent(SportCounts.self, forKey: .counts)) ?? nil
        offSeason = (try? c.decodeIfPresent(OffSeason.self, forKey: .offSeason)) ?? nil
        spoiler = (try? c.decodeIfPresent(Spoiler.self, forKey: .spoiler)) ?? nil
        standings = (try? c.decodeIfPresent(Standings.self, forKey: .standings)) ?? nil
    }

    /// M2: the words for something withheld: "Hidden until you've watched" for this login's unwatched recordings, else
    /// "Scores hidden" (the account's switch, or recordings that cannot be read).
    package static func hiddenText(_ reason: String?) -> String { reason == "unwatched" ? "Hidden until you’ve watched" : "Scores hidden" }

    /// The side table's state: the account's hiding wins; a frozen table (not hidden) shows with its label; else the
    /// page's spoiler (or the standings' own `hidden`) hides it.
    package enum TableState: Equatable, Sendable { case shown, hidden, frozen(String) }

    package func tableState(accountHidden: Bool, now: Date = Date(), calendar: Calendar = .current) -> TableState {
        if accountHidden { return .hidden }
        if let frozen = standings?.frozen, standings?.hidden != true {
            if let label = frozen.label, !label.isEmpty { return .frozen(label) }
            return .frozen(frozen.asOf.map { "as of \(SportSkeletonText.day($0, now: now, calendar: calendar))" } ?? "as of earlier")
        }
        if spoiler?.hidden == true || standings?.hidden == true { return .hidden }
        return .shown
    }

    /// Read from a page answer's decoder; never fails the page.
    package static func read(_ decoder: Decoder) -> SportSkeletonFields { (try? SportSkeletonFields(from: decoder)) ?? SportSkeletonFields() }
}

/// The skeleton's sizes, per platform (the generator's `P` profiles, rules/xp.py: TV in points = px; iPad pt = px × 0.63).
nonisolated package enum SportSkeletonMetrics {
    #if os(tvOS)
    package static let gameRow: CGFloat = 116
    package static let listRow: CGFloat = 52
    package static let tableRow: CGFloat = 36
    package static let sideRow: CGFloat = 64
    package static let chipHeight: CGFloat = 96
    package static let chipGap: CGFloat = 16
    package static let headingHeight: CGFloat = 36
    /// Heading to its content.
    package static let headingGap: CGFloat = 12
    /// Above a heading (the strip to the main heading).
    package static let gapAbove: CGFloat = 28
    /// Strip heading to the chips.
    package static let stripGap: CGFloat = 8
    package static let statusWidth: CGFloat = 196
    package static let recDisc: CGFloat = 22
    package static let recMark: CGFloat = 12
    package static let recInset: CGFloat = 10
    package static let badge: CGFloat = 30
    package static let tableBadge: CGFloat = 24
    package static let rowInset: CGFloat = 22
    package static let liveDot: CGFloat = 10
    /// A table's value column (P, GD, Pts).
    package static let valueWidth: CGFloat = 64
    #else
    /// Choice 1B (Mark, 9 Dec): 92 pt game rows on iPad and web.
    package static let gameRow: CGFloat = 92
    package static let listRow: CGFloat = 44
    package static let tableRow: CGFloat = 28
    package static let sideRow: CGFloat = 44
    package static let chipHeight: CGFloat = 60
    package static let chipGap: CGFloat = 10
    package static let headingHeight: CGFloat = 24
    package static let headingGap: CGFloat = 8
    package static let gapAbove: CGFloat = 18
    package static let stripGap: CGFloat = 6
    package static let statusWidth: CGFloat = 124
    package static let recDisc: CGFloat = 16
    package static let recMark: CGFloat = 9
    package static let recInset: CGFloat = 6
    package static let badge: CGFloat = 22
    package static let tableBadge: CGFloat = 18
    package static let rowInset: CGFloat = 14
    package static let liveDot: CGFloat = 8
    package static let valueWidth: CGFloat = 40
    #endif
    /// Strip chips, at most.
    package static let chips = 5
    /// Rows of a table (or an event's field) on the page itself, before "See the full table".
    package static let topRows = 10
    /// The light tint on a followed row (rule 9).
    package static let followTint: Double = 0.12
}

/// The skeleton's words and choices. Pure.
nonisolated package enum SportSkeletonText {
    /// A start as rule 17 writes it: "7:15 pm" today, "Sat 11:30 pm" within the week, "Sat 19 Dec" beyond.
    package static func when(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 99
        if days > 0 && days < 7 { return "\(format("EEE", date, calendar)) \(time)" }
        return format("EEEdMMM", date, calendar)
    }

    /// A finished item's day: "Today", "Sun" within the last week, else "Sat 5 Dec".
    package static func day(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 99
        if days > 0 && days < 7 { return format("EEE", date, calendar) }
        return format("EEEdMMM", date, calendar)
    }

    private static func format(_ template: String, _ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date).replacingOccurrences(of: ",", with: "")
    }

    /// A chip's second line (rule 2): "Finished"; live, "N live" (or "Live" for a one-item period); else its own
    /// subtitle, else its start; "To come" when nothing is known.
    package struct ChipStatus: Equatable, Sendable {
        package var text: String
        package var live: Bool
    }

    package static func chipStatus(_ period: SportPeriod, now: Date, calendar: Calendar = .current) -> ChipStatus {
        switch period.state {
        case .finished: return ChipStatus(text: "Finished", live: false)
        case .live: return ChipStatus(text: period.live > 0 ? "\(period.live) live" : "Live", live: true)
        case .upcoming:
            if let sub = period.sub, !sub.isEmpty { return ChipStatus(text: sub, live: false) }
            if let start = period.start { return ChipStatus(text: when(start, now: now, calendar: calendar), live: false) }
            return ChipStatus(text: "To come", live: false)
        }
    }

    /// An "All N … ›" row's words (rule 8): "All 16 games".
    package static func moreLabel(_ total: Int, noun: String) -> String { "All \(total) \(noun)" }

    // MARK: The strip without the server's periods

    /// An item's phase, for the strip, the counts and the pick order.
    package enum Phase: Equatable, Sendable { case live, upcoming, finished }

    /// What the page already has for one period: its items' phases and starts.
    package struct PeriodSource: Equatable, Sendable {
        package var key: String
        package var label: String
        package var phases: [Phase]
        package var starts: [Double]
        package var current: Bool
        package var recs: [SportRec?] = []

        package init(
            key: String,
            label: String,
            phases: [Phase],
            starts: [Double],
            current: Bool,
            recs: [SportRec?] = []
        ) {
            self.key = key
            self.label = label
            self.phases = phases
            self.starts = starts
            self.current = current
            self.recs = recs
        }
    }

    /// Periods from the answer's own rounds: each one's state from its items (any live: live; all finished: finished;
    /// else to come), its start the earliest item's; the selected one is `selected` when given, else the current one,
    /// else the last; at most five, around the selected one (two before, two after, shifted at the ends).
    package static func periods(from sources: [PeriodSource], selected: String?) -> [SportPeriod] {
        guard !sources.isEmpty else { return [] }
        let pick = sources.firstIndex { $0.key == selected } ?? sources.firstIndex(where: \.current) ?? sources.count - 1
        let all = sources.enumerated().map { index, source -> SportPeriod in
            let live = source.phases.filter { $0 == .live }.count
            let state: SportPeriod.State = live > 0 ? .live
                : (!source.phases.isEmpty && source.phases.allSatisfy { $0 == .finished }) ? .finished : .upcoming
            return SportPeriod(key: source.key, label: source.label, state: state, live: live, start: source.starts.min(),
                               selected: index == pick, rec: SportRec.strongest(source.recs))
        }
        return window(all, around: pick)
    }

    /// At most `size` periods around index `pick`.
    package static func window(_ periods: [SportPeriod], around pick: Int, size: Int = SportSkeletonMetrics.chips) -> [SportPeriod] {
        guard periods.count > size else { return periods }
        let start = min(max(0, pick - size / 2), periods.count - size)
        return Array(periods[start..<(start + size)])
    }

    /// The period shown: the server's selected one, else the first live, else the first.
    package static func selected(_ periods: [SportPeriod]) -> SportPeriod? {
        periods.first(where: \.selected) ?? periods.first { $0.state == .live } ?? periods.first
    }

    /// Counts from the items' phases.
    package static func counts(_ phases: [Phase]) -> SportCounts {
        SportCounts(live: phases.filter { $0 == .live }.count, finished: phases.filter { $0 == .finished }.count,
                    toCome: phases.filter { $0 == .upcoming }.count)
    }

    // MARK: Order

    /// What the pick order needs to know of an item.
    package struct PickKey: Equatable, Sendable {
        package var start: Double
        package var followed: Bool
        package var phase: Phase

        package init(start: Double, followed: Bool, phase: Phase) {
            self.start = start
            self.followed = followed
            self.phase = phase
        }
    }

    /// The items by start (ties keep the answer's order).
    package static func inOrder<T>(_ items: [T], start: (T) -> Double) -> [T] {
        items.enumerated().sorted { a, b in
            let (sa, sb) = (start(a.element), start(b.element))
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }

    /// N4 (Mark, 10 Dec; replaces rule 11): a sport page's arrival focus: the live row, else the followed team's next
    /// item (the earliest to come), else the first row. Never a strip chip. Nil when there is no row.
    package static func arrival<T>(_ items: [T], id: (T) -> String, key: (T) -> PickKey) -> String? {
        if let live = items.first(where: { key($0).phase == .live }) { return id(live) }
        let next = items.filter { key($0).followed && key($0).phase == .upcoming }.min { key($0).start < key($1).start }
        if let next { return id(next) }
        return items.first.map(id)
    }

    // MARK: Tables

    /// The table's value columns that fit the side column: played, the difference (goal difference, percentage) and
    /// points when the league has them (as the mock's P · GD · Pts), else its last three.
    package static func tableColumns(_ keys: [String], labels: [String]) -> [Int] {
        func find(_ test: (String, String) -> Bool) -> Int? { keys.indices.first { test(keys[$0].lowercased(), labels[$0].lowercased()) } }
        let played = find { k, l in k == "played" || k == "gamesplayed" || l == "p" || l == "gp" }
        let diff = find { k, l in k.contains("differential") || k.contains("diff") || l == "gd" || l == "+/-" || k == "percentage" || l == "%" }
        let points = find { k, l in k == "points" || l == "pts" }
        let chosen = [played, diff, points].compactMap { $0 }
        if chosen.count >= 2 { return chosen }
        return Array(keys.indices.suffix(3))
    }

    /// A difference (goal difference, +/-) as rule 10 writes it: "+21", "0", "−6".
    package static func difference(_ value: String?) -> String? {
        guard let value, let number = Double(value.replacingOccurrences(of: "\u{2212}", with: "-")) else { return signed(value) }
        if number > 0 { return value.hasPrefix("+") ? value : "+" + value }
        return signed(value)
    }

    /// Whether a table column is a difference ("GD", "+/-", "differential"), not a percentage.
    package static func isDifference(key: String, label: String) -> Bool {
        let k = key.lowercased(), l = label.lowercased()
        return k.contains("diff") || l == "gd" || l == "+/-" || l == "diff"
    }

    /// A signed value with a true minus sign (rule 10): "-12" → "−12".
    package static func signed(_ value: String?) -> String? {
        guard let value else { return nil }
        return value.hasPrefix("-") ? "\u{2212}" + value.dropFirst() : value
    }
}

/// A row's status column: the status (white; red with the dot live; grey "Finished") and a grey detail.
nonisolated package struct SportSkeletonStatus: Equatable, Sendable {
    package enum Tone: Equatable, Sendable { case live, finished, upcoming }
    package var text: String
    package var tone: Tone
    package var detail: String? = nil

    package init(text: String, tone: Tone, detail: String? = nil) {
        self.text = text
        self.tone = tone
        self.detail = detail
    }
}
