import Foundation
import PigBase

// 1.17.0 (BRIEF-1.17.0, SPEC-sport-home.md, Mocks 12-18): Recordings › Recorded on the Apple TV and the iPad, as pure
// functions (RecordedRulesTests). The page draws what these decide: the section strip's words, Continue watching, the
// library's tiles (one recording, an event's parts, a series' episodes) and their order, the counts line, the filter and
// what it keeps, what a press does (play from the start, or the play choice), the play choice's and the hold menu's rows,
// Select several, and where focus goes after a removal. The iPhone keeps its own page (RecordingsView's stack).

nonisolated package enum RecordedRules {
    /// The review question's message lists each part on its own line. A dialog's message may run to several lines; its
    /// buttons never do (WatchOnTests: no button label is newline-joined).
    package static let messageLineBreak = "\n"

    // MARK: The section strip

    /// Recorded / Scheduled N / Recurring N. 1.17.0: Scheduled and Recurring open today's Scheduled page and rules list.
    package enum Section: String, CaseIterable, Identifiable, Sendable {
        case recorded, scheduled, recurring
        package var id: String { rawValue }
    }

    package static let pageTitle = "Recordings"

    package static func sectionTitle(_ section: Section, scheduled: Int, recurring: Int) -> String {
        switch section {
        case .recorded: "Recorded"
        case .scheduled: "Scheduled \(max(0, scheduled))"
        case .recurring: "Recurring \(max(0, recurring))"
        }
    }

    // MARK: Words

    /// "1 h 30 min", "1 h", "38 min" (whole minutes, at least one).
    package static func duration(_ seconds: Double) -> String {
        let minutes = max(1, Int((max(0, seconds) / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// Continue watching's and a part's progress: "38 min of 1 h 30 min".
    package static func progressWords(position: Double, duration total: Double) -> String {
        "\(duration(min(max(0, position), max(0, total)))) of \(duration(total))"
    }

    /// The header pill's words: what is chosen, then "Filter" ("All · Filter").
    package static func filterPill(_ filter: Filter) -> String { "\(pillTitle(filter)) · Filter" }

    /// 1.17.0 (Q4): the iPad card's and hold menu's button once a recording is downloaded; it acts at once, with Undo.
    package static let removeDownload = "Remove download"

    /// The empty library (item 9): the Apple TV and the iPad keep "No recordings yet" and Open the TV Guide, without
    /// the hint line; the iPhone keeps its page as it is.
    package static func emptyText(phone: Bool) -> String { phone ? PageWords.noRecordingsText : "" }

    /// The pink word on a tile or part not started (Q1: a word, not a dot).
    package static let unwatchedWord = "Unwatched"

    /// The red word beside the dot while it records (red is live only, and a recording being made is live).
    package static let recordingWord = RecordingsHome.recordingWord

    // MARK: Facts the page reads from the Sport data it has loaded

    /// What the library knows of a recording beyond its row: whether it is sport, its sport and competition (the loaded
    /// game's), the two sides' names, and whether a side is a followed team. Built by the page (`RecordedFacts`).
    package struct Facts: Equatable, Sendable {
        package var isSport = false
        package var sport: String? = nil
        package var league: String? = nil
        package var teams: [String] = []
        package var followed = false
        package static let none = Facts()

        package init(
            isSport: Bool = false,
            sport: String? = nil,
            league: String? = nil,
            teams: [String] = [],
            followed: Bool = false
        ) {
            self.isSport = isSport
            self.sport = sport
            self.league = league
            self.teams = teams
            self.followed = followed
        }
    }

    // MARK: Continue watching

    /// Partly watched recordings, newest first (each its own card: a part of an event is still one recording).
    package static func continueWatching(_ shelf: [Recording], progress: (Recording) -> RecordingProgress) -> [Recording] {
        RecordingsRows.continueWatching(shelf, progress: progress)
    }

    /// The row shows three whole cards and the start of a fourth (Mock 12: the peeking 4th card).
    package static let continueWhole = 3

    // MARK: The library's tiles

    package enum Kind: String, Equatable, Sendable { case single, event, series }

    /// One library card: a single recording, or a group of parts (an event) or episodes (a series). Parts are in their
    /// recorded order, oldest first.
    package struct Tile: Identifiable, Equatable, Sendable {
        package let id: String
        package let kind: Kind
        package let parts: [Recording]

        /// The recording the card stands for: the single one, or a group's newest part.
        package var lead: Recording { parts.max { ($0.started_at ?? 0, $0.id) < ($1.started_at ?? 0, $1.id) } ?? parts[0] }
        package var newest: Double { parts.map { $0.started_at ?? 0 }.max() ?? 0 }
        package var oldest: Double { parts.map { $0.started_at ?? 0 }.min() ?? 0 }
        package var ids: [Int] { parts.map(\.id) }
        package var isGroup: Bool { kind != .single }
        package var isRecording: Bool { parts.contains { $0.status == "recording" } }

        package init(id: String, kind: Kind, parts: [Recording]) {
            self.id = id
            self.kind = kind
            self.parts = parts
        }
    }

    /// A tile's id: "r:<recording id>" for one, "e:<key>" / "s:<key>" for a group.
    package static func tileID(_ kind: Kind, key: String) -> String {
        switch kind {
        case .single: "r:\(key)"
        case .event: "e:\(key)"
        case .series: "s:\(key)"
        }
    }

    /// The library: every recording on the shelf as tiles. A game or event's parts are one tile: the recordings of one
    /// game (`gameId`), else the sport recordings with the same title (less its session words) on a run of consecutive
    /// days (a Test's days, a Grand Prix weekend); a programme's episodes are one tile (the same title on the same
    /// channel: there is no series id). One part or one episode is a single tile (RULE: never a panel of one).
    package static func tiles(_ recordings: [Recording], facts: (Recording) -> Facts, calendar: Calendar = .current) -> [Tile] {
        var tiles: [Tile] = []
        var rest: [Recording] = [] // the recordings with no game link
        // 1. One game's recordings.
        let linked = Dictionary(grouping: recordings.filter { ($0.gameId ?? "").isEmpty == false }) { $0.gameId ?? "" }
        for (game, parts) in linked {
            if parts.count > 1 { tiles.append(Tile(id: tileID(.event, key: "g:\(game)"), kind: .event, parts: ordered(parts))) }
            // Codex R1 (high): a recording the server links to a game is never put with another by its title (two
            // games of the same name on consecutive days are two games, and a group's Delete takes every part).
            else { tiles.append(Tile(id: tileID(.single, key: String(parts[0].id)), kind: .single, parts: parts)) }
        }
        rest += recordings.filter { ($0.gameId ?? "").isEmpty }
        // 2. Sport by its event title, in runs of consecutive days.
        let sport = rest.filter { facts($0).isSport }
        let shows = rest.filter { !facts($0).isSport }
        for (base, items) in Dictionary(grouping: sport, by: { fold(eventBase($0.title)) }) {
            for run in dayRuns(ordered(items), calendar: calendar) {
                if run.count > 1 {
                    tiles.append(Tile(id: tileID(.event, key: "t:\(base)|\(run[0].id)"), kind: .event, parts: run))
                } else {
                    tiles.append(Tile(id: tileID(.single, key: String(run[0].id)), kind: .single, parts: run))
                }
            }
        }
        // 3. A programme's episodes: title and channel.
        for (key, items) in Dictionary(grouping: shows, by: { fold($0.title) + "|" + fold($0.channel_name ?? "") }) {
            if items.count > 1 {
                tiles.append(Tile(id: tileID(.series, key: key), kind: .series, parts: ordered(items)))
            } else {
                tiles.append(Tile(id: tileID(.single, key: String(items[0].id)), kind: .single, parts: items))
            }
        }
        return sorted(tiles, by: .newest)
    }

    /// Oldest first, then by id.
    private static func ordered(_ items: [Recording]) -> [Recording] {
        items.sorted { ($0.started_at ?? 0, $0.id) < ($1.started_at ?? 0, $1.id) }
    }

    /// Runs of recordings each on the same day as the one before it or the day after (items oldest first). A recording
    /// with no start is its own run.
    package static func dayRuns(_ items: [Recording], calendar: Calendar = .current) -> [[Recording]] {
        var runs: [[Recording]] = []
        for item in items {
            if let last = runs.last?.last, let a = last.started, let b = item.started,
               let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day,
               days <= 1 {
                runs[runs.count - 1].append(item)
            } else {
                runs.append([item])
            }
        }
        return runs
    }

    /// Words that name one session or day of an event, at the end of its title ("Qualifying", "Day 2", "Main card").
    private static let sessionPattern =
        #"(?i)\s*(?:[·:\-–—|,]\s*)?\(?\b(?:(?:free\s+)?practice\s*\d?|fp\s*\d|sprint(?:\s+(?:qualifying|shootout|race))?|qualifying|race|grand\s+prix\s+race|day\s*\d+|session\s*\d+|(?:early\s+)?prelims|preliminary\s+card|main\s+card|main\s+event|warm[\s-]?up|highlights)\)?\s*$"#

    /// An event's title without its session words ("F1: Singapore Grand Prix" for "F1: Singapore Grand Prix ·
    /// Qualifying"); the title itself when it has none.
    package static func eventBase(_ title: String) -> String {
        guard let range = title.range(of: sessionPattern, options: .regularExpression), range.lowerBound > title.startIndex else {
            return title.trimmingCharacters(in: .whitespaces)
        }
        let base = String(title[..<range.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " ·:-–—|,"))
        return base.isEmpty ? title.trimmingCharacters(in: .whitespaces) : base
    }

    /// The session words a title ends on ("Qualifying"), nil when it has none.
    package static func sessionName(_ title: String) -> String? {
        guard let range = title.range(of: sessionPattern, options: .regularExpression), range.lowerBound > title.startIndex else {
            return nil
        }
        let words = String(title[range]).trimmingCharacters(in: CharacterSet(charactersIn: " ·:-–—|,()"))
        guard let first = words.first else { return nil }
        return first.uppercased() + words.dropFirst()
    }

    package static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { $0.isWhitespace }.joined(separator: " ")
    }

    // MARK: A tile's title and its parts' names

    /// The card's title: a single recording's own, an event's title less its session words, a series' programme name.
    package static func title(_ tile: Tile) -> String {
        switch tile.kind {
        case .single, .series: tile.lead.title
        case .event: eventBase(tile.lead.title)
        }
    }

    /// Each part's name in the event panel: its session words ("Qualifying"), else "Day N" when the parts are on different
    /// days, else its channel when that tells them apart, else "Part N". A series' episodes are "Episode N" (the guide
    /// gives a recording no episode title).
    package static func partNames(_ tile: Tile, calendar: Calendar = .current) -> [String] {
        let parts = tile.parts
        if tile.kind == .series { return parts.indices.map { "Episode \($0 + 1)" } }
        if tile.kind == .single { return [tile.lead.title] }
        let sessions = parts.map { sessionName($0.title) }
        if sessions.allSatisfy({ $0 != nil }), Set(sessions.compactMap { $0.map(fold) }).count == parts.count {
            return sessions.compactMap { $0 }
        }
        let days = parts.map { $0.started.map { calendar.startOfDay(for: $0) } }
        if days.allSatisfy({ $0 != nil }), let first = days.first ?? nil, Set(days.compactMap { $0 }).count == parts.count {
            return days.map { day in
                let n = (calendar.dateComponents([.day], from: first, to: day ?? first).day ?? 0) + 1
                return "Day \(n)"
            }
        }
        let channels = parts.map { $0.channel_name ?? "" }
        if !channels.contains(""), Set(channels.map(fold)).count == parts.count { return channels }
        return parts.indices.map { "Part \($0 + 1)" }
    }

    /// "3 parts", "8 episodes" (a group card's count, the panel's meta).
    package static func partsWords(_ tile: Tile) -> String {
        let n = tile.parts.count
        switch tile.kind {
        case .series: return n == 1 ? "1 episode" : "\(n) episodes"
        default: return n == 1 ? "1 part" : "\(n) parts"
        }
    }

    // MARK: Watch state

    package enum WatchState: Equatable, Sendable {
        case recording
        /// Nothing of it watched yet.
        case unwatched
        /// Started: a part partly watched, or some parts watched and others not.
        case inProgress
        case watched
    }

    /// One recording: recording now, watched, partly watched, else not started.
    package static func state(_ item: Recording, progress: RecordingProgress) -> WatchState {
        if item.status == "recording" { return .recording }
        if progress.watched { return .watched }
        return progress.fraction == nil ? .unwatched : .inProgress
    }

    /// A tile: recording now when a part records; watched when every part is; not started when no part is started or
    /// watched; else in progress.
    package static func state(_ tile: Tile, progress: (Recording) -> RecordingProgress) -> WatchState {
        let states = tile.parts.map { state($0, progress: progress($0)) }
        if states.contains(.recording) { return .recording }
        if states.allSatisfy({ $0 == .watched }) { return .watched }
        if states.allSatisfy({ $0 == .unwatched }) { return .unwatched }
        return .inProgress
    }

    /// "2 of 5 watched": a group's progress on its card.
    package static func watchedWords(_ tile: Tile, progress: (Recording) -> RecordingProgress) -> String {
        let watched = tile.parts.filter { progress($0).watched }.count
        return "\(watched) of \(tile.parts.count) watched"
    }

    // MARK: #460 (Board H, H1): the Sport hub's card

    /// What a library or Continue watching card draws: the Sport hub's card (`SportHomeCard`, through
    /// `SportHomeRules.catchUpCard`), from the recording's own league, sport and team colours (server 3.15.0) when the
    /// front page no longer has its game.
    package struct HubCard: Equatable, Sendable {
        package let left: String?
        package let corner: SportHomeCorner
        /// Two sides (badges, names, colours), else none (a single event or a programme).
        package let sides: [RecordingSides.Side]
        package let followedSides: Set<Int>
        package let title: String
        package let subtitle: String?
        /// A followed single event's star.
        package let followed: Bool
        package let isSport: Bool
        package let league: String?
        package let fill: SportCardTint.Fill
        /// `SportHomeRules.lineArt`: nil draws none.
        package let art: String?
        /// The competition's logo (sport), else the programme's or channel's art (never a frame grab).
        package let logo: String?
        /// The pink bar on the foot: the share watched, full once watched (never dimmed), an empty track unwatched.
        package let progress: Double
    }

    /// #460: a recording's own league and sport (server 3.15.0), blank as nil.
    package static func ownLeague(_ item: Recording) -> (league: String?, sport: String?) {
        func kept(_ value: String?) -> String? {
            value.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        }
        return (kept(item.league), kept(item.sport))
    }

    /// #460 (Codex R1, medium): a recording's sport for the filter: the front page's for its league when it names one,
    /// else the recording's stored sport (an old recording of a league no longer followed stays under its sport), else
    /// the league itself as before (`SportFrontLayout.sport`), nil with no front page.
    package static func sport(league: String?, own: String?, front: SportFront?) -> String? {
        if let league, let named = front?.sports.first(where: { $0.league == league })?.sport { return named }
        if let own { return own }
        return front == nil ? nil : league
    }

    /// #460: a tile as the hub's card. A sport recording is the hub's Catch up card; one recording now shows the red
    /// "Recording" with the rose dot (as a Live now card that records); a group's corner says its parts. A programme has
    /// no teams: the hub's plain fallback (no competition, its title and channel, the plain surface), its art in the
    /// logo's slot.
    package static func hubCard(_ tile: Tile, state: WatchState, isSport: Bool, followed: Bool, front: SportFront?,
                        labels: [String: String], progress: (Recording) -> RecordingProgress) -> HubCard {
        let lead = tile.lead
        let card = SportHomeRules.catchUpCard(lead, front: front, labels: labels)
        let sport = isSport || !card.sides.isEmpty || card.league != nil || card.sport != nil
        let corner: SportHomeCorner = tile.isRecording ? .live(status: recordingWord, mark: nil) // one dot, the red one
            : tile.isGroup ? .length(partsWords(tile)) : .length(card.length)
        let fraction = barFraction(tile, state: state, progress: progress)
        guard sport else {
            return HubCard(left: card.competition, corner: corner, sides: [], followedSides: [], title: lead.title,
                           subtitle: card.subtitle ?? lead.channel_name, followed: false, isSport: false, league: nil,
                           fill: .league, art: nil, logo: lead.image ?? lead.channel_logo, progress: fraction)
        }
        let follows = front?.follows.map(\.name) ?? []
        let followedSides = Set(card.sides.indices.filter { index in
            follows.contains { RecordingTeams.same(card.sides[index].name, $0) || RecordingTeams.same($0, card.sides[index].name) }
        })
        let game = lead.gameId.flatMap { front?.game($0) }
        let logo = game?.cachedCompetitionLogo ?? SportHomeRules.competitionLogo(league: card.league, in: front?.games ?? [])
        let frontSport = card.league.flatMap { league in front.map { SportFrontLayout.sport(of: league, in: $0) } }
        let art = SportHomeRules.lineArt(league: card.league, sport: card.sport ?? frontSport, compact: false)
        let heading = tile.kind == .event && card.sides.count != 2 ? Self.title(tile) : card.title
        return HubCard(left: card.competition, corner: corner, sides: card.sides, followedSides: followedSides, title: heading,
                       subtitle: tile.isGroup ? nil : card.subtitle, followed: followed && card.sides.count != 2,
                       isSport: true, league: card.league, fill: card.fill, art: art, logo: logo, progress: fraction)
    }

    /// #460 (H1): the bar's share. Watched is a full bar (the card keeps its full colour); a group's is its parts' shares
    /// (a watched part whole, a started one its fraction).
    package static func barFraction(_ tile: Tile, state: WatchState, progress: (Recording) -> RecordingProgress) -> Double {
        switch state {
        case .watched: return 1
        case .unwatched: return 0
        case .recording, .inProgress:
            guard !tile.parts.isEmpty else { return 0 }
            let total = tile.parts.reduce(0.0) { $0 + progress($1).barFraction }
            return min(1, max(0, total / Double(tile.parts.count)))
        }
    }

    // MARK: Sort and filter

    package enum Sort: String, CaseIterable, Identifiable, Sendable {
        case newest, oldest, title
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .newest: "Newest first"
            case .oldest: "Oldest first"
            case .title: "A to Z"
            }
        }
    }

    package static func sorted(_ tiles: [Tile], by sort: Sort) -> [Tile] {
        switch sort {
        case .newest:
            // Recording now first, then newest first (the shelf's order).
            return tiles.sorted { a, b in
                if a.isRecording != b.isRecording { return a.isRecording }
                return (a.newest, a.id) > (b.newest, b.id)
            }
        case .oldest:
            return tiles.sorted { ($0.oldest, $0.id) < ($1.oldest, $1.id) }
        case .title:
            return tiles.sorted { (fold(title($0)), $0.id) < (fold(title($1)), $1.id) }
        }
    }

    /// #416: where in the library (sorted by `sort`) a missed or failed recording goes: the index of the tile it is drawn
    /// before, `library.count` for the end. One recording now stays first.
    package static func place(date: Date, title: String, in library: [Tile], by sort: Sort) -> Int {
        let time = date.timeIntervalSince1970 * 1000
        return library.firstIndex { tile in
            switch sort {
            case .newest: !tile.isRecording && tile.newest < time
            case .oldest: tile.oldest > time
            case .title: fold(Self.title(tile)) > fold(title)
            }
        } ?? library.count
    }

    package enum ContentType: String, CaseIterable, Identifiable, Sendable {
        case all, sport, shows
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .all: "All"
            case .sport: "Sport"
            case .shows: "Shows"
            }
        }
    }

    package enum WatchFilter: String, CaseIterable, Identifiable, Sendable {
        case all, unwatched, inProgress, watched
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .all: "All"
            case .unwatched: "Unwatched"
            case .inProgress: "In progress"
            case .watched: "Watched"
            }
        }
    }

    /// The library's filter (Mock 16). It lasts for the app's session (`RecordingsNavigation`), back to All on relaunch.
    package struct Filter: Equatable, Sendable {
        package var content: ContentType = .all
        package var watch: WatchFilter = .all
        package var sport: String? = nil
        package var league: String? = nil
        package var team: String? = nil
        package var sort: Sort = .newest

        /// Anything that leaves tiles out (the sort alone leaves the pill at All).
        package var isActive: Bool { content != .all || watch != .all || sport != nil || league != nil || team != nil }
        package static let none = Filter()

        package init(
            content: ContentType = .all,
            watch: WatchFilter = .all,
            sport: String? = nil,
            league: String? = nil,
            team: String? = nil,
            sort: Sort = .newest
        ) {
            self.content = content
            self.watch = watch
            self.sport = sport
            self.league = league
            self.team = team
            self.sort = sort
        }
    }

    /// The filter rows (Mock 16): Content type and Watch status always; Sport, League and Team only when the library has
    /// a choice for them (`rows`); Sort last; then Reset filters.
    package enum Row: String, CaseIterable, Identifiable, Sendable {
        case content, watch, sport, league, team, sort
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .content: "Content type"
            case .watch: "Watch status"
            case .sport: "Sport"
            case .league: "League"
            case .team: "Team"
            case .sort: "Sort"
            }
        }
    }

    package static let filterTitle = "Filter recordings"
    package static let resetFilters = "Reset filters"

    /// What a row says on its right ("All", "Sport", "Premier League", "Newest first").
    package static func value(_ row: Row, _ filter: Filter) -> String {
        switch row {
        case .content: filter.content.title
        case .watch: filter.watch.title
        case .sport: filter.sport ?? "All sports"
        case .league: filter.league ?? "All leagues"
        case .team: filter.team ?? "All teams"
        case .sort: filter.sort.title
        }
    }

    /// Does the tile pass one part of the filter.
    private static func passes(_ tile: Tile, _ filter: Filter, facts: (Recording) -> Facts,
                               progress: (Recording) -> RecordingProgress, skip: Row? = nil) -> Bool {
        let all = tile.parts.map(facts)
        if skip != .content {
            switch filter.content {
            case .all: break
            case .sport: if !all.contains(where: \.isSport) { return false }
            case .shows: if all.contains(where: \.isSport) { return false }
            }
        }
        if skip != .watch, filter.watch != .all {
            let state = state(tile, progress: progress)
            switch filter.watch {
            case .all: break
            case .unwatched: if state != .unwatched { return false }
            // A recording being made is being watched or still to watch: "In progress" holds it (it has started).
            case .inProgress: if state != .inProgress && state != .recording { return false }
            case .watched: if state != .watched { return false }
            }
        }
        if skip != .sport, let sport = filter.sport, !all.contains(where: { $0.sport == sport }) { return false }
        if skip != .league, let league = filter.league, !all.contains(where: { $0.league == league }) { return false }
        if skip != .team, let team = filter.team, !all.contains(where: { $0.teams.contains(team) }) { return false }
        return true
    }

    /// The tiles the filter keeps, in its sort.
    package static func filtered(_ tiles: [Tile], _ filter: Filter, facts: (Recording) -> Facts,
                         progress: (Recording) -> RecordingProgress) -> [Tile] {
        sorted(tiles.filter { passes($0, filter, facts: facts, progress: progress) }, by: filter.sort)
    }

    /// A row's choices from the tiles the rest of the filter keeps (a league of the sport chosen, a team of the league).
    package static func choices(_ row: Row, tiles: [Tile], _ filter: Filter, facts: (Recording) -> Facts,
                        progress: (Recording) -> RecordingProgress) -> [String] {
        let kept = tiles.filter { passes($0, filter, facts: facts, progress: progress, skip: row) }
        let all = kept.flatMap { $0.parts.map(facts) }
        let values: [String]
        switch row {
        case .sport: values = all.compactMap(\.sport)
        case .league: values = all.compactMap(\.league)
        case .team: values = all.flatMap(\.teams)
        case .content: return ContentType.allCases.map(\.title)
        case .watch: return WatchFilter.allCases.map(\.title)
        case .sort: return Sort.allCases.map(\.title)
        }
        return Array(Set(values.filter { !$0.isEmpty })).sorted { fold($0) < fold($1) }
    }

    /// The rows shown: Sport, League and Team only when there is something to choose (or a value already chosen), and
    /// never with Shows.
    package static func rows(tiles: [Tile], _ filter: Filter, facts: (Recording) -> Facts,
                     progress: (Recording) -> RecordingProgress) -> [Row] {
        var rows: [Row] = [.content, .watch]
        if filter.content != .shows {
            for row in [Row.sport, .league, .team] {
                let chosen: String? = row == .sport ? filter.sport : row == .league ? filter.league : filter.team
                if chosen != nil || !choices(row, tiles: tiles, filter, facts: facts, progress: progress).isEmpty { rows.append(row) }
            }
        }
        rows.append(.sort)
        return rows
    }

    /// The filter once a choice has gone from the library (a deleted recording, a sport left): what is no longer there is
    /// dropped; Shows drops sport, league and team.
    package static func normalized(_ filter: Filter, tiles: [Tile], facts: (Recording) -> Facts,
                           progress: (Recording) -> RecordingProgress) -> Filter {
        var out = filter
        if out.content == .shows { out.sport = nil; out.league = nil; out.team = nil }
        if let sport = out.sport, !choices(.sport, tiles: tiles, out, facts: facts, progress: progress).contains(sport) { out.sport = nil }
        if let league = out.league, !choices(.league, tiles: tiles, out, facts: facts, progress: progress).contains(league) { out.league = nil }
        if let team = out.team, !choices(.team, tiles: tiles, out, facts: facts, progress: progress).contains(team) { out.team = nil }
        return out
    }

    /// The next value of a row when it is pressed: the next choice round (All first, then each choice, back to All).
    package static func next(_ row: Row, _ filter: Filter, tiles: [Tile], facts: (Recording) -> Facts,
                     progress: (Recording) -> RecordingProgress) -> Filter {
        var out = filter
        func step(_ value: String?, _ choices: [String]) -> String? {
            guard !choices.isEmpty else { return nil }
            guard let value, let index = choices.firstIndex(of: value) else { return choices[0] }
            return index + 1 < choices.count ? choices[index + 1] : nil
        }
        switch row {
        case .content:
            let all = ContentType.allCases
            out.content = all[((all.firstIndex(of: filter.content) ?? 0) + 1) % all.count]
        case .watch:
            let all = WatchFilter.allCases
            out.watch = all[((all.firstIndex(of: filter.watch) ?? 0) + 1) % all.count]
        case .sort:
            let all = Sort.allCases
            out.sort = all[((all.firstIndex(of: filter.sort) ?? 0) + 1) % all.count]
        case .sport:
            out.sport = step(filter.sport, choices(.sport, tiles: tiles, filter, facts: facts, progress: progress))
            out.league = nil
            out.team = nil
        case .league:
            out.league = step(filter.league, choices(.league, tiles: tiles, filter, facts: facts, progress: progress))
            out.team = nil
        case .team:
            out.team = step(filter.team, choices(.team, tiles: tiles, filter, facts: facts, progress: progress))
        }
        return normalized(out, tiles: tiles, facts: facts, progress: progress)
    }

    /// A row's choice list in the filter panel, the row's own "All" first (nil): Content type, Watch status and Sort
    /// list their values; Sport, League and Team list what the rest of the filter keeps.
    package static func options(_ row: Row, tiles: [Tile], _ filter: Filter, facts: (Recording) -> Facts,
                        progress: (Recording) -> RecordingProgress) -> [String?] {
        switch row {
        case .content, .watch, .sort: return choices(row, tiles: tiles, filter, facts: facts, progress: progress)
        case .sport, .league, .team: return [nil] + choices(row, tiles: tiles, filter, facts: facts, progress: progress)
        }
    }

    /// The option's words in the list ("All sports" for a nil Sport).
    package static func optionTitle(_ row: Row, _ value: String?) -> String {
        switch row {
        case .sport: value ?? "All sports"
        case .league: value ?? "All leagues"
        case .team: value ?? "All teams"
        case .content, .watch, .sort: value ?? ""
        }
    }

    /// The filter once an option is chosen (by its words): a new Sport clears League and Team, a new League clears Team;
    /// then what is no longer there is dropped (`normalized`).
    package static func choosing(_ row: Row, _ value: String?, _ filter: Filter, tiles: [Tile], facts: (Recording) -> Facts,
                         progress: (Recording) -> RecordingProgress) -> Filter {
        var out = filter
        switch row {
        case .content: out.content = ContentType.allCases.first { $0.title == value } ?? .all
        case .watch: out.watch = WatchFilter.allCases.first { $0.title == value } ?? .all
        case .sort: out.sort = Sort.allCases.first { $0.title == value } ?? .newest
        case .sport:
            if out.sport != value { out.league = nil; out.team = nil }
            out.sport = value
        case .league:
            if out.league != value { out.team = nil }
            out.league = value
        case .team: out.team = value
        }
        return normalized(out, tiles: tiles, facts: facts, progress: progress)
    }

    /// Whether the option is the one chosen now.
    package static func isChosen(_ row: Row, _ value: String?, _ filter: Filter) -> Bool {
        switch row {
        case .sport: filter.sport == value
        case .league: filter.league == value
        case .team: filter.team == value
        case .content, .watch, .sort: self.value(row, filter) == value
        }
    }

    /// The header's pill: "All" with nothing filtered, else what is chosen ("Sport · Unwatched", "Arsenal").
    package static func pillTitle(_ filter: Filter) -> String {
        guard filter.isActive else { return "All" }
        var parts: [String] = []
        if let team = filter.team { parts.append(team) }
        else if let league = filter.league { parts.append(league) }
        else if let sport = filter.sport { parts.append(sport) }
        else if filter.content != .all { parts.append(filter.content.title) }
        if filter.watch != .all { parts.append(filter.watch.title) }
        return parts.joined(separator: " · ")
    }

    /// The counts line (Mock 12): "Newest first · 40 titles · 100 recordings"; filtered (Mock 16): "Newest first · 7
    /// matches".
    package static func countsLine(_ shown: [Tile], filter: Filter) -> String {
        if filter.isActive {
            return "\(filter.sort.title) · \(shown.count == 1 ? "1 match" : "\(shown.count) matches")"
        }
        let recordings = shown.reduce(0) { $0 + $1.parts.count }
        return "\(filter.sort.title) · \(shown.count == 1 ? "1 title" : "\(shown.count) titles") · "
            + (recordings == 1 ? "1 recording" : "\(recordings) recordings")
    }

    /// The filter panel's line: "Library · 12 matches".
    package static func matchesLine(_ count: Int) -> String { "Library · " + (count == 1 ? "1 match" : "\(count) matches") }

    // MARK: Press: play by its context

    package enum Press: Equatable, Sendable {
        /// Finished: where this login is now decides (`BrowseModel.watchStart`, `RecordingActions.start`): not started
        /// or watched plays from the start with no choice; partly watched opens the play choice (Resume / Start again).
        case watch
        /// Still recording (and playable from its start): the play choice Watch from start / Watch from live.
        case live
        /// A group: its panel.
        case panel
        /// Nothing to play yet (preparing, or recording without a start to play from): its page.
        case details
    }

    package static func press(_ item: Recording, progress: RecordingProgress) -> Press {
        if item.canWatchFromStart { return .live }
        return item.playLabel != nil ? .watch : .details
    }

    package static func press(_ tile: Tile, progress: (Recording) -> RecordingProgress) -> Press {
        tile.isGroup ? .panel : press(tile.lead, progress: progress(tile.lead))
    }

    /// The play choice pop-up's rows (Mock 14), the first focused: Resume (its position at the right) and Start again; or
    /// while it records, Watch from start and Watch from live. No Cancel: Back or a tap outside closes it.
    package enum Choice: String, Equatable, Sendable {
        case resume, startAgain, watchFromStart, watchFromLive
        package var title: String {
            switch self {
            case .resume: RecordingActions.resume
            case .startAgain: RecordingActions.startAgain
            case .watchFromStart: RecordingActions.watchFromStart
            case .watchFromLive: RecordingLiveEdge.title
            }
        }
    }

    package static func choices(live: Bool) -> [Choice] { live ? [.watchFromStart, .watchFromLive] : [.resume, .startAgain] }

    /// The pop-up's meta line: "Premier League · 2 of 5" (an event's part), the competition, else the channel and day.
    package static func choiceMeta(competition: String?, channel: String?, day: String?, part: (index: Int, count: Int)?) -> String {
        var parts: [String] = []
        if let competition, !competition.isEmpty { parts.append(competition) }
        else {
            if let channel, !channel.isEmpty { parts.append(channel) }
            if let day { parts.append(day) }
        }
        if let part, part.count > 1 { parts.append("\(part.index + 1) of \(part.count)") }
        return parts.joined(separator: " · ")
    }

    // MARK: Hold menu (Mock 17)

    package enum Hold: String, Equatable, Sendable, Identifiable {
        case startAgain, watched, unwatched, delete, selectSeveral
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .startAgain: RecordingActions.startAgain
            case .watched: RecordingActions.watchedLabel(watched: false)
            case .unwatched: RecordingActions.watchedLabel(watched: true)
            case .delete: "Delete"
            case .selectSeveral: "Select several"
            }
        }
    }

    /// One recording: Start again (when it can play from the start), Watched (Unwatched once watched, a finished one
    /// only), Delete, Select several. A group: Watched / Unwatched for every part, Delete (every part), Select several.
    package static func holdRows(_ tile: Tile, progress: (Recording) -> RecordingProgress) -> [Hold] {
        var rows: [Hold] = []
        if !tile.isGroup {
            let item = tile.lead
            if item.playLabel != nil || item.canWatchFromStart { rows.append(.startAgain) }
            if item.status == "completed" { rows.append(progress(item).watched ? .unwatched : .watched) }
        } else if tile.parts.contains(where: { $0.status == "completed" }) {
            rows.append(state(tile, progress: progress) == .watched ? .unwatched : .watched)
        }
        rows += [.delete, .selectSeveral]
        return rows
    }

    /// Codex R1 (high): Delete of something still recording stops the capture and erases it, which cannot be put back
    /// (DESIGN: stopping a recording in progress asks first). It asks, naming the capture; a finished one does not.
    /// Codex R2 (high): a group put together from titles alone (an event without one game id, a series) can hold
    /// recordings that are not one thing; its Delete shows each part (name, channel, day) and asks first.
    package static func deleteAsks(_ tile: Tile) -> Bool { tile.isRecording || isInferred(tile) }
    /// Whether Delete asks now: `shown` is what the menu was opened on, `now` the same tile as the library has it. A part that
    /// has started recording since the question (or since the menu opened) is asked about, whatever was answered before.
    package static func deleteAsks(_ now: Tile, shown: Tile, confirming: Bool) -> Bool {
        confirming ? !liveIDs(now).isSubset(of: liveIDs(shown)) : deleteAsks(now)
    }
    /// The recordings of `tile` being made: what a Stop and delete question names, and so what its answer covers.
    package static func liveIDs(_ tile: Tile) -> Set<Int> { Set(tile.parts.filter { $0.status == "recording" }.map(\.id)) }
    /// `tile` with its recordings as they are now (a menu can stay open over a refresh).
    package static func current(_ tile: Tile, in recordings: [Recording]) -> Tile {
        Tile(id: tile.id, kind: tile.kind, parts: tile.parts.map { part in recordings.first { $0.id == part.id } ?? part })
    }
    package static func isInferred(_ tile: Tile) -> Bool {
        switch tile.kind {
        case .single: false
        case .series: true
        case .event: !tile.id.hasPrefix(tileID(.event, key: "g:"))
        }
    }
    package static func confirmTitle(_ tile: Tile) -> String {
        tile.isRecording ? stopAndDeleteTitle(tile) : "Delete these \(partsWords(tile))?"
    }
    package static func confirmMessage(_ tile: Tile) -> String {
        tile.isRecording ? stopAndDeleteMessage(tile) : "Each one is deleted with its file."
    }
    /// Codex fix check 2 (high): Delete N goes ahead only when what was listed is exactly what is chosen and on screen.
    package static func reviewHolds(reviewed: [Int], now: [Int]) -> Bool { !reviewed.isEmpty && Set(reviewed) == Set(now) }
    package static func reviewTitle(_ count: Int) -> String { count == 1 ? "Delete this recording?" : "Delete these \(count) recordings?" }
    package static func confirmButton(_ tile: Tile) -> String { tile.isRecording ? stopAndDelete : deleteTitle(tile.parts.count) }
    /// The parts the question lists: "Day 2 · Fox Cricket · Fri 4 Dec".
    package static func partLine(name: String, channel: String?, day: String?) -> String {
        [name, channel, day].compactMap { $0 }.joined(separator: " · ")
    }
    package static func stopAndDeleteTitle(_ tile: Tile) -> String {
        let live = tile.parts.filter { $0.status == "recording" }
        return live.count == 1 && tile.parts.count == 1 ? "Stop and delete \(tile.lead.title)?" : "Stop the recording and delete?"
    }
    package static func stopAndDeleteMessage(_ tile: Tile) -> String {
        tile.parts.count == 1 ? "The recording in progress stops and its file is deleted."
            : "The recording in progress stops, and all \(tile.parts.count) parts and their files are deleted."
    }
    package static let stopAndDelete = "Stop and delete"

    /// The words when a delete of several ends with some not deleted (each failure restores its recording): "1 of 3
    /// recordings not deleted: Day 2. They are back in the library." An answer that never came: "not confirmed".
    package static func batchFailureWords(total: Int, failed: [String], unconfirmed: [String], restarted: [String] = []) -> String? {
        var lines: [String] = []
        if !failed.isEmpty {
            lines.append("\(failed.count) of \(total) recordings not deleted: \(failed.joined(separator: ", ")). They are back in the library.")
        }
        if !unconfirmed.isEmpty {
            lines.append("\(unconfirmed.count) of \(total) not confirmed yet: \(unconfirmed.joined(separator: ", ")).")
        }
        if !restarted.isEmpty {
            lines.append("\(restarted.count) of \(total) kept, recording again: \(restarted.joined(separator: ", ")).")
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// The library tile a recording is in (Continue watching's card stands for one part: Select several takes its tile).
    package static func tile(containing id: Int, in tiles: [Tile]) -> Tile? { tiles.first { $0.ids.contains(id) } }

    /// The Undo toast's words for a delete of several (Mock 18): "3 recordings deleted".
    package static func deletedWords(_ count: Int) -> String { count == 1 ? "1 recording deleted" : "\(count) recordings deleted" }

    // MARK: Select several (Mock 18)

    /// The recordings chosen. Pressing a tile chooses all its recordings, or, when all are chosen, none of them.
    package struct Selection: Equatable, Sendable {
        private(set) package var ids: Set<Int> = []
        package var count: Int { ids.count }
        package var isEmpty: Bool { ids.isEmpty }

        package func contains(_ tile: Tile) -> Bool { !tile.ids.isEmpty && tile.ids.allSatisfy(ids.contains) }

        /// Codex R1 (high): a tile still recording is never chosen (its Delete asks first, on its own).
        package static func selectable(_ tile: Tile) -> Bool { !tile.isRecording }

        mutating package func toggle(_ tile: Tile) {
            guard Self.selectable(tile) else { return }
            if contains(tile) { ids.subtract(tile.ids) } else { ids.formUnion(tile.ids) }
        }

        /// Only what is still in the library on screen (a recording gone meanwhile, or one a refresh took out of the
        /// filter's view, is never deleted unseen).
        mutating package func keep(_ tiles: [Tile]) { ids.formIntersection(tiles.flatMap(\.ids)) }

        /// Codex fix check (high): Delete N that takes a group made from titles lists each recording first.
        package func needsReview(in visible: [Tile]) -> Bool {
            visible.contains { RecordedRules.isInferred($0) && $0.ids.contains(where: ids.contains) }
        }

        /// Delete N's recordings: the chosen ones on screen now, none still recording (Codex R2 high).
        package func deletable(in visible: [Tile]) -> [Int] {
            visible.filter(Self.selectable).flatMap(\.ids).filter(ids.contains)
        }

        package init(ids: Set<Int> = []) {
            self.ids = ids
        }
    }

    package static func selectedHeading(_ count: Int) -> String { "\(count) selected" }
    package static func deleteTitle(_ count: Int) -> String { "Delete \(count)" }

    // MARK: Focus after a removal

    /// The card focus goes to once `removed` has gone: the next one after the focused card, else the one before it.
    package static func focusAfterRemoval(order: [String], removed: Set<String>, focused: String?) -> String? {
        guard let focused, let index = order.firstIndex(of: focused) else { return order.first { !removed.contains($0) } }
        if !removed.contains(focused) { return focused }
        if let next = order[(index + 1)...].first(where: { !removed.contains($0) }) { return next }
        return order[..<index].last { !removed.contains($0) }
    }

    // MARK: Hold and press on the remote

    /// A hold opens the menu when it is recognised; the system may still deliver the button's press when Select (or the
    /// finger) comes up. A press within `window` of a hold is that release and is swallowed; any later press acts (so a
    /// release the system never delivered cannot swallow the next real press).
    package struct HoldGate: Equatable, Sendable {
        package static let window: TimeInterval = 1.5
        private(set) package var heldAt: Date?
        mutating package func held(at now: Date) { heldAt = now }
        /// True when the press should act.
        mutating package func pressed(at now: Date) -> Bool {
            guard let heldAt else { return true }
            self.heldAt = nil
            return now.timeIntervalSince(heldAt) > Self.window
        }

        package init(heldAt: Date? = nil) {
            self.heldAt = heldAt
        }
    }
}
