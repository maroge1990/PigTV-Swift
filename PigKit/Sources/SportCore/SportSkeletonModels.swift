import Foundation
import PigBase

// Round 50 (9 Dec 2026, the sport build spec §1; consistency rules 1–12, 17, 29, 36, 47, 51): every sport page is one
// skeleton: the sport's title and league pills, a strip of up to five periods (matchweeks, Test days, F1 sessions,
// tennis rounds, golf rounds, UFC card parts), a main area of equal rows in two columns and a 570 pt side column. A list
// longer than its slots shows nine items and an "All N … ›" row that opens one shared full-list screen. The server's
// round 50 fields (`periods`, `counts`, `offSeason`, `spoiler`, per-item `rec`) are all optional: without them the
// strip, the counts and the marks are worked out from the answer the page already has. Pure (tests `SportSkeletonTests`).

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
    package static let mainWidth: CGFloat = 1126
    package static let sideWidth: CGFloat = 570
    package static let gutter: CGFloat = 64
    /// Between the two main columns.
    package static let columnGap: CGFloat = 24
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
    /// 1.12.0 (item 6, T1): the F1 strip's title column: the weekend's name leads the session row in this fixed width, so the
    /// cells start at the same x on every weekend.
    package static let stripTitleWidth: CGFloat = 300
    package static let recDisc: CGFloat = 22
    package static let recMark: CGFloat = 12
    package static let recInset: CGFloat = 10
    package static let badge: CGFloat = 30
    package static let tableBadge: CGFloat = 24
    package static let rowInset: CGFloat = 22
    package static let liveDot: CGFloat = 10
    /// Below the title and pills, to the strip heading.
    package static let belowHeader: CGFloat = 20
    /// A table's value column (P, GD, Pts).
    package static let valueWidth: CGFloat = 64
    #else
    package static let mainWidth: CGFloat = 709
    package static let sideWidth: CGFloat = 359
    package static let gutter: CGFloat = 40
    package static let columnGap: CGFloat = 15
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
    package static let stripTitleWidth: CGFloat = 180 // the iPad strip's title width (SportPadPageLayout.stripTitleWidth)
    package static let recDisc: CGFloat = 16
    package static let recMark: CGFloat = 9
    package static let recInset: CGFloat = 6
    package static let badge: CGFloat = 22
    package static let tableBadge: CGFloat = 18
    package static let rowInset: CGFloat = 14
    package static let liveDot: CGFloat = 8
    package static let belowHeader: CGFloat = 14
    package static let valueWidth: CGFloat = 40
    #endif
    /// Strip chips, at most.
    package static let chips = 5
    /// Game rows per main column (two columns: ten slots).
    package static let rowsPerColumn = 5
    /// The full-list screen's column length (TV: 6 + 6 + 4 across the main and side columns).
    package static let fullListColumn = 6
    /// 1.3.1: the full-list screen's column width on the TV (`SportThreeColumns`): three equal columns with `columnGap`
    /// between each across the main and side columns' width (tvOS 570 pt); before, 551 | 24 | 551 | 64 | 570.
    package static let fullListWidth: CGFloat = ((mainWidth + gutter + sideWidth - 2 * columnGap) / 3).rounded(.down)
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

    // MARK: Nine and "All N" (rule 47)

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

    /// A list cut to its slots.
    package struct Trimmed<T> {
        /// In kick-off order.
        package var shown: [T]
        /// The whole list's length.
        package var total: Int
        /// The list is longer than the slots: the last slot is the "All N ›" row.
        package var trimmed: Bool { shown.count < total }

        package init(shown: [T], total: Int) {
            self.shown = shown
            self.total = total
        }
    }

    /// The items that fill `slots`: all of them when they fit; else `slots - 1` of them (the last slot is the "All N ›"
    /// row), picked followed first, then live, then the next to start, then the most recently finished; shown in kick-off
    /// order (ties keep the answer's order).
    /// 1.8.0 C8 (`link`): on an iPad the "All N ›" link sits below the section, never in a slot, so every slot is an item.
    package static func pick<T>(_ items: [T], slots: Int, link: Bool = false, key: (T) -> PickKey) -> Trimmed<T> {
        let keyed = items.enumerated().map { (index: $0.offset, key: key($0.element), item: $0.element) }
        func kickOff(_ a: (index: Int, key: PickKey, item: T), _ b: (index: Int, key: PickKey, item: T)) -> Bool {
            a.key.start != b.key.start ? a.key.start < b.key.start : a.index < b.index
        }
        guard items.count > slots, slots > 0 else { return Trimmed(shown: keyed.sorted(by: kickOff).map(\.item), total: items.count) }
        func group(_ k: PickKey) -> Int {
            if k.followed { return 0 }
            switch k.phase {
            case .live: return 1
            case .upcoming: return 2
            case .finished: return 3
            }
        }
        let ranked = keyed.sorted { a, b in
            let (ga, gb) = (group(a.key), group(b.key))
            if ga != gb { return ga < gb }
            // the most recently finished first; otherwise the soonest
            if ga == 3, a.key.start != b.key.start { return a.key.start > b.key.start }
            return kickOff(a, b)
        }
        return Trimmed(shown: ranked.prefix(link ? slots : slots - 1).sorted(by: kickOff).map(\.item), total: items.count)
    }

    /// A list split into columns of `per` (the first columns full).
    /// N4 (Mark, 10 Dec; replaces rule 11): a sport page's arrival focus: the live row, else the followed team's next
    /// item (the earliest to come), else the first row. Never a strip chip. Nil when there is no row.
    package static func arrival<T>(_ items: [T], id: (T) -> String, key: (T) -> PickKey) -> String? {
        if let live = items.first(where: { key($0).phase == .live }) { return id(live) }
        let next = items.filter { key($0).followed && key($0).phase == .upcoming }.min { key($0).start < key($1).start }
        if let next { return id(next) }
        return items.first.map(id)
    }

    package static func columns<T>(_ items: [T], per: Int) -> [[T]] {
        guard per > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: per).map { Array(items[$0..<min($0 + per, items.count)]) }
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

/// Round 50 phase 3: the skeleton's shape on each screen (rules 29, 31, 44, 47; boards R50IPadL*, R50IPadP*, R50Phone*).
/// The Apple TV and an iPad in landscape: the main area beside the side column, two columns of five, nine and "All N ›".
/// An iPad in portrait: the side column below the main area in two columns; the full list 8 + 8. The iPhone: one
/// scrolling column (strip, main, side), every item (no trim), two-column lists as one card, the table's top ten and
/// "All N teams ›". Pure.
nonisolated package enum SportShape: Equatable, Sendable {
    case tv, padLandscape, padPortrait, phone

    /// From the screen: a regular width is an iPad (portrait when taller than wide), a compact one the iPhone.
    package static func of(regular: Bool, width: Double, height: Double) -> SportShape {
        guard regular else { return .phone }
        return height > width ? .padPortrait : .padLandscape
    }

    /// The main area's slots for a list: two columns of five, else every item (the iPhone).
    package var slots: Int { self == .phone ? Int.max : 2 * SportSkeletonMetrics.rowsPerColumn }
    /// Rows per main column: five, else one column of all of them.
    package var rowsPerColumn: Int { self == .phone ? Int.max : SportSkeletonMetrics.rowsPerColumn }
    /// Whether the page scrolls (the iPhone only; the TV and the iPad never do).
    package var scrolls: Bool { self == .phone }
    /// The side's table in two columns side by side (the iPad in portrait).
    package var splitsSide: Bool { self == .padPortrait }
    /// 1.8.0 C: an iPad's shape (the iPad page's layout applies only on an iPad, `PadIdiom.isPad`).
    package var isPad: Bool { self == .padLandscape || self == .padPortrait }
    /// 1.12.0 (item 7, T9): whether a side table draws a "Table" heading. The TV and the iPad do not (the head row is enough,
    /// 1.8.0 C4/C5); a group's name (`groups` > 1), a frozen table's label (`hasNote`) and a hidden or missing table's words
    /// (not `plain`) keep theirs, and so does the iPhone's top ten.
    package func showsTableHeading(groups: Int, hasNote: Bool, plain: Bool) -> Bool {
        self == .phone || groups > 1 || hasNote || !plain
    }
    /// The table's rows before "All N teams ›" (the iPhone), else all.
    package var tableRows: Int { self == .phone ? 10 : Int.max }

    /// The items a main list shows: nine and "All N ›" past ten, all of them on the iPhone (rule 31).
    package func trim<T>(_ items: [T], key: (T) -> SportSkeletonText.PickKey) -> SportSkeletonText.Trimmed<T> {
        SportSkeletonText.pick(items, slots: slots, key: key)
    }

    /// M7: what a full-list screen holds without scrolling (6 + 6 + 4, or 8 + 8).
    package static let fullListCapacity = 16

    /// M7: a longer full list scrolls (bounded, row by row with the remote), in even columns: three on the TV and the
    /// iPad in landscape, two in portrait. The iPhone's page scrolls anyway.
    package func fullListScrolls(_ count: Int) -> Bool { self != .phone && count > Self.fullListCapacity }

    /// The full-list screen's columns: 6 + 6 + 4 across main and side (TV, iPad landscape), 8 + 8 (iPad portrait), one
    /// column (the iPhone); past what the screen holds, even columns that scroll (M7).
    package func fullList<T>(_ items: [T]) -> [[T]] {
        if fullListScrolls(items.count) {
            let count = self == .padPortrait ? 2 : 3
            return SportSkeletonText.columns(items, per: (items.count + count - 1) / count)
        }
        switch self {
        case .tv, .padLandscape: return SportSkeletonText.columns(items, per: SportSkeletonMetrics.fullListColumn)
        case .padPortrait: return SportSkeletonText.columns(items, per: max(1, (items.count + 1) / 2))
        case .phone: return items.isEmpty ? [] : [items]
        }
    }

    /// The table's rows split for the side: halves on the iPad in portrait, else one list (the iPhone's top ten).
    package func table<T>(_ rows: [T]) -> [[T]] {
        if rows.isEmpty { return [] }
        if splitsSide { return SportSkeletonText.columns(rows, per: (rows.count + 1) / 2) }
        return [Array(rows.prefix(tableRows))]
    }
}
