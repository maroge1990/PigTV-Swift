import Foundation
import PigBase

// 1.14.0 (SPEC-sport-home.md, Mock 4; Mark 18 Dec 2026): the Apple TV and iPad Sport home's three columns, Catch up,
// Live now and Coming up, three cards each, as pure functions (SportHomeRulesTests). The page draws what these decide:
// which games and recordings each column holds and in what order, the three-card cut, each card's words and mark, and
// what a live card's scoreboard shows (never a score the front page withholds: `SportFrontBannerRules.miniScores`).

nonisolated package enum SportHomeRules {
    /// Cards in a column on the home (fewer when there are fewer): three, or four on a 13-inch iPad in landscape (`rows`).
    package static let perColumn = 3

    /// #432 (Board B, B2; Mark 19 Dec 2026): the shortest card a four-row lane may have. A 13-inch iPad in landscape
    /// leaves 185 (four rows, Live now badges 50 / names 26 / scores 40); an 11-inch only 135, and small type was the
    /// complaint, so it keeps three (B2-iPad11-3rows).
    package static let fourRowMinimum: Double = 160

    /// #432: cards per lane, decided from the room (the height a four-row card would get), never from a device model:
    /// four where the screen allows it and the card would be at least `fourRowMinimum` high, else three. The Apple TV
    /// keeps three (A2: `allowsFour` false).
    package static func rows(fourRowCardHeight: Double, allowsFour: Bool) -> Int {
        allowsFour && fourRowCardHeight >= fourRowMinimum ? 4 : perColumn
    }

    package enum Column: String, CaseIterable, Sendable {
        case catchUp, liveNow, comingUp

        package var title: String {
            switch self {
            case .catchUp: "Catch up"
            case .liveNow: "Live now"
            case .comingUp: "Coming up"
            }
        }

        /// #432 (Board A, A2; Mark 19 Dec 2026): the full-width button under the lane that opens its full list (the
        /// heading is title and count only). Live now's has no count: the heading has it.
        package var buttonTitle: String {
            switch self {
            case .catchUp: "All recordings"
            case .liveNow: "All live games"
            case .comingUp: "All coming up"
            }
        }

        /// What an empty list says (words only); on the home only while a column that has just emptied still holds (#489).
        package var emptyWords: String {
            switch self {
            case .catchUp: "Nothing to catch up on"
            case .liveNow: "Nothing live right now"
            case .comingUp: "Nothing coming up"
            }
        }
    }

    // MARK: Which items, in what order

    /// Live now: every game under way or on air (`SportFrontText.inLiveNow`) in the front page's row (any sport), followed teams' games first, then
    /// the most recent start first (the row's order, `SportFrontBannerRules.tvRow`).
    package static func live(_ front: SportFront) -> [SportsGame] {
        let row = SportFrontBannerRules.tvRow(front).live
        return row.filter { $0.followed == true } + row.filter { $0.followed != true }
    }

    /// Coming up: every game to come in the answer (the feed's own horizon, never a promised fortnight), soonest first;
    /// nothing live, finished, or left out of the row (an unfollowed associate nations' international).
    package static func comingUp(_ front: SportFront) -> [SportsGame] {
        front.games
            // Codex 1.14.0 R1 (medium): a quiet league's next-round fixture has no press or hold action, so it is left out.
            // PigTV#621: a fixture past its listed start stays here until it is in Live now or over (a card made from the
            // guide alone leaves at its start, as before).
            .filter { !$0.terminal && !SportFrontText.inLiveNow($0, at: front.now) && SportFrontBannerRules.inRow($0)
                && ($0.start >= front.now || $0.dataSource != "guide") && $0.nextRound != true }
            .sorted { (overdue($0, at: front.now) ? 1 : 0, $0.start, $0.id) < (overdue($1, at: front.now) ? 1 : 0, $1.start, $1.id) }
    }

    /// PigTV#652: an hour past its start and still not in Live now (ESPN out for a while, a long delay): it goes after the
    /// games to come, so it never fills the home's few cards. One that has just started keeps its place (#621).
    package static func overdue(_ game: SportsGame, at now: Double) -> Bool { game.start < now - 3_600_000 }

    /// Catch up: this login's sport recordings (those linked to a game) that are unwatched or partly watched and can be
    /// played (finished, or still recording and playable from the start), newest first. `removing`: one whose Delete is
    /// waiting on its Undo is left out.
    package static func catchUp(_ recordings: [Recording], removing: (Recording) -> Bool = { _ in false }) -> [Recording] {
        recordings
            .filter { recording in
                guard let game = recording.gameId, !game.isEmpty, recording.watched != true, !removing(recording) else { return false }
                return recording.playLabel != nil || recording.canWatchFromStart
            }
            .sorted { ($0.started_at ?? 0, $0.id) > ($1.started_at ?? 0, $1.id) }
    }

    /// The home's cut: the first three (or the lane's `limit`).
    package static func shown<Item>(_ items: [Item], limit: Int = perColumn) -> [Item] { Array(items.prefix(limit)) }

    // MARK: Lanes (#426 item 7, #489: no empty columns)

    /// One lane of the home: its column, how many card widths it takes (1 to 3) and how many cards it shows.
    package struct Lane: Equatable, Hashable, Sendable {
        package let column: Column
        package let span: Int
        package let limit: Int
    }

    /// #489 (Mark, 22 Dec 2026: "there should be no empty columns"): the home's lanes, three card widths in all, always
    /// in the order Catch up, Live now, Coming up. A lane with nothing in it is not drawn. All three: one width each.
    /// One: the whole page, every slot (Mark, 19 Dec 2026). Two: one width each and the spare one to the first of these
    /// with cards for it: Live now when more games are live than one lane holds (`rows`), Coming up, Catch up, Live now.
    /// Nothing at all: no lanes (the page's one message). Before, any recording at all kept all three lanes, so "nothing
    /// live" was an empty column.
    ///
    /// `stacked` (an iPad upright): the shares are rows of three cards, so a second share needs a fourth card; side by
    /// side it needs a second. `unknown`: Coming up is empty but whether later games exist could not be read: its lane
    /// stays, one width, with its words and its button into Upcoming (#437 Codex R1/R2).
    package static func lanes(catchUp: Int, live: Int, comingUp: Int, rows: Int, stacked: Bool = false,
                              unknown: Bool = false) -> [Lane] {
        let counts: [Column: Int] = [.catchUp: catchUp, .liveNow: live, .comingUp: comingUp]
        let drawn = Column.allCases.filter { counts[$0, default: 0] > 0 || ($0 == .comingUp && unknown) }
        var spans = Dictionary(uniqueKeysWithValues: drawn.map { ($0, 1) })
        if drawn.count == 1, let only = drawn.first { spans[only] = 3 }
        if drawn.count == 2 {
            let order: [Column] = (live > rows ? [.liveNow] : []) + [.comingUp, .catchUp, .liveNow]
            let least = stacked ? perColumn + 1 : 2
            if let wide = order.first(where: { spans[$0] != nil && counts[$0, default: 0] >= least }) { spans[wide] = 2 }
        }
        return drawn.map { Lane(column: $0, span: spans[$0] ?? 1, limit: (spans[$0] ?? 1) * rows) }
    }

    /// PigTV#677: Coming up's cards on the iPhone when it is the only section, just enough to fill the screen.
    package static let phoneAlone = 5

    /// The iPhone's sections: Live now, Coming up, Catch up, three cards each (Mark, 22 Dec 2026); one with nothing in it
    /// is not drawn. Coming up alone has `phoneAlone` (Mark, 25 Dec 2026). `unknown` as in `lanes`.
    package static func phoneLanes(catchUp: Int, live: Int, comingUp: Int, unknown: Bool = false) -> [Lane] {
        let counts: [(Column, Int)] = [(.liveNow, live), (.comingUp, comingUp), (.catchUp, catchUp)]
        return counts.filter { $0.1 > 0 || ($0.0 == .comingUp && unknown) }
            .map { Lane(column: $0.0, span: 1, limit: $0.0 == .comingUp && live == 0 && catchUp == 0 ? phoneAlone : perColumn) }
    }

    /// Where a lane's card goes: rows of `across`, left to right, then down (a two-lane column two across, an iPad in
    /// portrait three).
    package static func cell(_ index: Int, across: Int) -> (row: Int, column: Int) {
        (index / max(1, across), index % max(1, across))
    }

    /// A lane's button (#432) opens its full list only when it has something in it.
    package static func opens(count: Int) -> Bool { count > 0 }

    /// Coming up's button also opens Upcoming when whether later games exist could not be read (`unknown`): the way in
    /// is never lost to a failed ask (#437 Codex R2).
    package static func opens(_ column: Column, count: Int, unknown: Bool) -> Bool {
        opens(count: count) || (column == .comingUp && unknown)
    }

    /// A lane button's focus and accessibility key (#432).
    package static func buttonID(_ column: Column) -> String { "sport.home.button.\(column.rawValue)" }

    /// Where focus first lands on the Apple TV: the first live game, else the first catch-up card, else the first to come.
    package static func firstFocus(catchUp: [Recording], live: [SportsGame], comingUp: [SportsGame]) -> String? {
        if let game = live.first { return cardID(.liveNow, game.id) }
        if let recording = catchUp.first { return cardID(.catchUp, String(recording.id)) }
        if let game = comingUp.first { return cardID(.comingUp, game.id) }
        return nil
    }

    /// A card's focus and accessibility key.
    package static func cardID(_ column: Column, _ id: String) -> String { "sport.home.\(column.rawValue).\(id)" }

    // MARK: Line art (#424 item 5)

    /// The sport whose line art a home card draws (`SportLineArt`, lower right, faded, under the text, clipped by the
    /// card's shape): every one of the 14 catalogue sports, found from the card's sport or else its league. None on a
    /// compact tile, none for a sport with no drawing or a card with no league. 1.20.0 (L2b): the All live games pop-up
    /// draws the Live now card (`SportLiveGridTile`), so it draws the line art too.
    package static func lineArt(league: String?, sport: String? = nil, compact: Bool) -> String? {
        guard !compact else { return nil }
        return SportLineArtRules.sport(sport: sport, league: league)
    }

    /// #448 item 3 (1.20.1): a league's competition logo (C-R `competitionLogo`, a logo-cache path) from the front page's
    /// cards of that league: the badge's stand-in for a side, driver or follow with no logo of its own. nil when no
    /// card of the league carries one (never another league's).
    package static func competitionLogo(league: String?, in games: [SportsGame]) -> String? {
        guard let league = league?.trimmingCharacters(in: .whitespaces), !league.isEmpty else { return nil }
        return games.lazy.filter { $0.league.caseInsensitiveCompare(league) == .orderedSame }
            .compactMap(\.cachedCompetitionLogo).first
    }

    /// #463: a favourite's competition logo: its own follow's (C-R `follows[].competitionLogo`, which the server fills
    /// with no game in range: F1 between races), else another follow's of the same league, else the front page's cards'
    /// (`competitionLogo(league:in:)`). nil: the line art.
    package static func competitionLogo(league: String?, name: String, follows: [SportFront.Follow], games: [SportsGame]) -> String? {
        guard let league = league?.trimmingCharacters(in: .whitespaces), !league.isEmpty else { return nil }
        let ofLeague = follows.filter { $0.league.caseInsensitiveCompare(league) == .orderedSame }
        return ofLeague.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.cachedCompetitionLogo
            ?? ofLeague.lazy.compactMap(\.cachedCompetitionLogo).first
            ?? competitionLogo(league: league, in: games)
    }

    // MARK: Marks

    /// Q1 (A): "will record" is the rose ring (`PigRecordingMark`), recording now the rose dot; never red, never words.
    /// A game rule waiting for its listing also will record. Nothing for a game with no recording.
    package static func mark(_ game: SportsGame, waiting: Bool) -> PigRecordingState? {
        if let mark = game.recordingMark { return mark.isRecording ? .recording : .willRecord }
        return waiting ? .willRecord : nil
    }

    // MARK: Live now's scoreboard

    package struct Score: Equatable, Sendable {
        /// "2", "287/5"; "–" for a side with nothing yet.
        package let value: String
        /// Cricket: the batting side's overs ("84.2 ov"), drawn beside its score.
        package let overs: String?
    }

    package static let noScore = "–"

    /// The two sides' scores as the live card draws them, or nil (scores hidden, or no scores feed: then no score at all).
    /// A cricket score's current innings only, its overs apart ("326/4 & 120/2 (35.2 ov)" -> "120/2", "35.2 ov").
    package static func scores(_ game: SportsGame, in front: SportFront, hidden: Bool) -> [Score]? {
        guard let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden) else { return nil }
        return scores.map(score)
    }

    package static func score(_ raw: String) -> Score {
        let innings = raw.split(separator: "&").last.map(String.init) ?? raw
        let parts = innings.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false)
        let value = parts[0].trimmingCharacters(in: .whitespaces)
        var overs: String?
        if parts.count > 1 {
            let inside = parts[1].replacingOccurrences(of: ")", with: "").trimmingCharacters(in: .whitespaces)
            if inside.hasSuffix("ov") { overs = inside }
        }
        return Score(value: value.isEmpty ? noScore : value, overs: overs)
    }

    /// The live card's top-right words: the clock ("62'", "Q3 4:12"), else "Live" (no scores feed or no fresh clock).
    package static func liveStatus(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date,
                           calendar: Calendar = .current) -> String {
        let clock = SportFrontBannerRules.miniStatus(game, in: front, hidden: hidden, now: now, calendar: calendar)
        return clock.isEmpty ? "Live" : clock
    }

    // MARK: A game card's top line

    /// Left: the competition in words ("Premier League"); right (cards to come): the stage when it says more than the
    /// competition ("Quarter-finals", "2nd Test"), never a league's numbered round.
    package struct TopLine: Equatable, Sendable {
        package let competition: String
        package let stage: String?
    }

    package static func topLine(_ game: SportsGame, labels: [String: String]) -> TopLine {
        let competition = SportLabels.label(game.league, in: labels)
        var stage: String?
        if let value = game.stage?.value?.trimmingCharacters(in: .whitespaces), !value.isEmpty,
           !leagueRound(value),
           SportFrontBannerRules.stageShown(value, competition: competition)
            || SportFrontBannerRules.stageShown(value, competition: game.league) {
            stage = value
        }
        return TopLine(competition: competition, stage: stage)
    }

    /// A league's numbered round or week ("Round 20", "Week 5"): never on a card (as the row's tiles, D3).
    package static func leagueRound(_ stage: String) -> Bool {
        // By hand (PigTV#622): asked for every row of a season, where a regular expression costs more than the row.
        guard let space = stage.firstIndex(of: " ") else { return false }
        let number = stage[stage.index(after: space)...].unicodeScalars
        return !number.isEmpty && number.allSatisfy { $0.properties.generalCategory == .decimalNumber }
            && ["round", "week"].contains(stage[..<space].lowercased())
    }

    /// A single event (F1, UFC, a tennis session): its title and, when it has one, the session ("Practice 1").
    package static func eventLines(_ game: SportsGame) -> (title: String, subtitle: String?) {
        let session = game.session?.trimmingCharacters(in: .whitespaces)
        if let session, !session.isEmpty, session != game.title { return (game.title, session) }
        return (game.title, nil)
    }

    /// The short weekdays and months of `when`'s day, as Australian English writes them, without full stops.
    private static let dayNames: (weekdays: [String], months: [String]) = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_AU")
        func plain(_ names: [String]) -> [String] { names.map { $0.replacingOccurrences(of: ".", with: "") } }
        return (plain(formatter.shortWeekdaySymbols), plain(formatter.shortMonthSymbols))
    }()

    /// Coming up's bottom line: the day ("Fri 5 Mar") and, bold beside it, the time ("12:30 pm").
    /// `timed` false (ESPN gives only the day): no time.
    package static func when(_ start: Double, timed: Bool = true, calendar: Calendar = .current) -> (day: String, time: String) {
        let date = SportFrontText.date(start)
        // Mock 4: "Fri 5 Mar" whatever the region's order or punctuation (en_US would give "Fri, Mar 5").
        // PigTV#622: from names made once, never a formatter for every row.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.weekday, .day, .month], from: date)
        let day = "\(dayNames.weekdays[(parts.weekday ?? 1) - 1]) \(parts.day ?? 0) \(dayNames.months[(parts.month ?? 1) - 1])"
        guard timed else { return (day, "") }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        return (day, time.lowercased())
    }

    // MARK: Catch up's card

    package struct CatchUpCard: Equatable, Sendable {
        package enum Bottom: Equatable, Sendable {
            /// The pink word "Unwatched" (Q1: a word, not a dot).
            case unwatched
            /// Partly watched: "4 h 20 min left", "6 h 30 min total" and the bar's fraction.
            case progress(left: String, total: String, fraction: Double)
        }
        /// The competition as the Live now card words it ("Premier League", "NFL"): the game's while the front page has
        /// it, else the recording's own `league` (its catalogue label) or `sport` (server 3.15.0). #448 item 11 (1.20.1):
        /// never the recording's title (the match-up); nil when none is known (an older server, a game long gone).
        package let competition: String?
        /// The stage ("2nd Test"), only from the game (VoiceOver; the card's top right is the length).
        package let stage: String?
        /// The two sides (badges, names), when the server knows them.
        package let sides: [RecordingSides.Side]
        /// A single event's heading and subtitle (no sides).
        package let title: String
        package let subtitle: String?
        /// The game's league, else the recording's (#448 item 10: the line art and the league tint need it).
        package let league: String?
        package let bottom: Bottom
        /// #448 (1.20.1): the recording's catalogue sport (server 3.15.0), nil when not sent.
        package var sport: String? = nil
        /// #448 items 8/18 (Board E2): the top right, the recording's total length ("2 h 40 min"); nil when unknown.
        package var length: String? = nil
        /// #448 item 6 (Board E2): the surface, the two sides' team tints (T4 `.sides`) when their colours are known,
        /// else the league gradient.
        package var fill: SportCardTint.Fill = .league
        /// Item 11 (1.21.0, Mark): still being recorded: the corner says "Recording" with the rose dot (as the
        /// Recordings page's card, #460) and a press asks Watch from start or Watch from live.
        package var recordingNow = false
    }

    /// Item 11: a Catch up card's top right: "Recording" with the rose dot while it records (the Recordings page's
    /// corner, `RecordedRules.hubCard`), else its length.
    package static func catchUpCorner(_ card: CatchUpCard) -> SportHomeCorner {
        card.recordingNow ? .live(status: RecordingsHome.recordingWord, mark: .recording) : .length(card.length)
    }

    /// Item 11: what a Catch up card's press does with a recording still being recorded: the Recordings page's choice,
    /// Watch from start or Watch from live (`RecordedRules.choices(live: true)`), on the Apple TV and the iPad; the
    /// iPhone plays it from the start, as before. nil: not recording (Watch as before).
    package static func catchUpLiveChoice(_ recording: Recording, asks: Bool) -> [RecordedRules.Choice]? {
        guard asks, recording.canWatchFromStart else { return nil }
        return RecordedRules.choices(live: true)
    }

    /// Item 11, Codex R1 (medium): what a Watch from start / Watch from live choice plays, from the recording's fresh copy:
    /// still recording, the recording player there; finished meanwhile, Watch as for a finished one (never "from live"
    /// landing at its beginning); gone (deleted, or no fresh list), nothing.
    package enum LiveChoicePlay: Equatable, Sendable {
        case recordingPlayer(fromLive: Bool)
        case finished
        case gone
    }

    /// Fix check (medium): how old the recordings list a Watch from start / live choice is checked against may be: one
    /// asked for the choice (the app's 55 s list could be from before it finished).
    package static let choiceMaxAge: TimeInterval = 1

    package static func liveChoicePlay(fromLive: Bool, fresh: Recording?) -> LiveChoicePlay {
        guard let fresh else { return .gone }
        if fresh.canWatchFromStart { return .recordingPlayer(fromLive: fromLive) }
        return fresh.playLabel != nil ? .finished : .gone
    }

    /// The card for a recording: the game's competition and stage while the front page still has the game; else the
    /// recording's own league or sport (#448, server 3.15.0), never its title. Two sides from the recording, else the
    /// game's; each side's colours from the recording, else from the game's side.
    package static func catchUpCard(_ recording: Recording, front: SportFront?, labels: [String: String]) -> CatchUpCard {
        let game = recording.gameId.flatMap { front?.game($0) }
        var sides = recording.teams?.sides ?? []
        if sides.count != 2, let game, game.competitors.count == 2 {
            sides = game.competitors.map {
                RecordingSides.Side(name: $0.name, logo: $0.logo, color: $0.color, alternateColor: $0.alternateColor)
            }
        }
        if sides.count != 2 { sides = [] }
        let top = game.map { topLine($0, labels: labels) }
        let event = game.map(eventLines)
        let ownLeague = recording.league.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let ownSport = recording.sport.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let league = game?.league ?? ownLeague
        let competition: String? = top?.competition ?? ownLeague.map { SportLabels.label($0, in: labels) } ?? ownSport
        let title: String
        let subtitle: String?
        if game != nil {
            title = event?.title ?? recording.title
            subtitle = event?.subtitle
        } else if !sides.isEmpty {
            title = recording.title
            subtitle = nil
        } else {
            title = recording.title
            subtitle = recording.channel_name
        }
        let length = recording.duration_sec.flatMap { $0 > 0 ? duration($0) : nil }
        return CatchUpCard(competition: competition, stage: top?.stage, sides: sides, title: title, subtitle: subtitle,
                           league: league, bottom: bottom(recording), sport: ownSport, length: length,
                           fill: catchUpFill(sides, game: game, league: league),
                           recordingNow: recording.status == "recording")
    }

    /// #448 item 6: a recording's surface. Each side's colour is the recording's (server 3.15.0), else the front game's
    /// side at the same place; two sides with a colour tint the card as a Live now card (`SportCardTint.fill`).
    package static func catchUpFill(_ sides: [RecordingSides.Side], game: SportsGame?, league: String?) -> SportCardTint.Fill {
        guard sides.count == 2 else { return .league }
        let gameSides = game.map { $0.competitors.count == 2 ? $0.competitors : [] } ?? []
        let tints = sides.indices.map { index in
            SportCardTint.Side(color: sides[index].color ?? (gameSides.isEmpty ? nil : gameSides[index].color),
                               alternateColor: sides[index].alternateColor
                                   ?? (gameSides.isEmpty ? nil : gameSides[index].alternateColor))
        }
        return SportCardTint.fill(sides: tints, league: league)
    }

    /// #448 (Board E2): the bar on a recording's foot, no words: the share watched; unwatched is an empty track (the
    /// word "Unwatched" went, VoiceOver still says it).
    package static func barFraction(_ bottom: CatchUpCard.Bottom) -> Double {
        switch bottom {
        case .unwatched: 0
        case .progress(_, _, let fraction): min(1, max(0, fraction))
        }
    }

    package static func bottom(_ recording: Recording) -> CatchUpCard.Bottom {
        guard let fraction = recording.progress().fraction, let total = recording.duration_sec, total > 0 else {
            return .unwatched
        }
        let position = recording.position_sec ?? 0
        return .progress(left: "\(duration(max(60, total - position))) left", total: "\(duration(total)) total",
                         fraction: fraction)
    }

    /// "4 h 20 min", "1 h", "26 min" (whole minutes, at least one).
    package static func duration(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    // MARK: All live games (Mock 5 B)

    /// "15 games", "1 game".
    package static func gamesCount(_ count: Int) -> String { count == 1 ? "1 game" : "\(count) games" }

    package enum Order: String, CaseIterable, Sendable {
        case followingFirst, startTime
        package var title: String { self == .followingFirst ? "Following first" : "Start time" }
    }

    /// The pop-up's games: one sport's or all ("All sports"), followed first or by start (most recent first for live
    /// games, soonest first for games to come, as the home orders them).
    package static func filtered(_ games: [SportsGame], sport: String?, order: Order, in front: SportFront) -> [SportsGame] {
        let kept = sport.map { name in games.filter { SportFrontLayout.sport(of: $0.league, in: front) == name } } ?? games
        guard order == .followingFirst else { return kept }
        return kept.filter { $0.followed == true } + kept.filter { $0.followed != true }
    }

    /// The recordings a press may play: every one (a banner plays any copy of its game), or with `exact` only the one
    /// pressed (a Catch up card is one recording; Codex 1.14.0 R2).
    package static func playable(_ recordings: [Recording], recordingId: Int?, exact: Bool) -> [Recording] {
        guard exact else { return recordings }
        return recordings.filter { $0.id == recordingId }
    }

    /// The first arrival of focus on the page (`old` nil: it came from the tab bar): where to move it, or nil to leave
    /// it (already there, nothing to go to, or focus moved within the page).
    package static func arrivalFocus(from old: String?, to new: String?, first: String?) -> String? {
        guard old == nil, let new, let first, new != first else { return nil }
        return first
    }

    /// Where a Top Shelf link to `id` lands: its card when the home shows it, else the column's full list, else nowhere.
    package enum RevealTarget: Equatable, Sendable { case card(Column), list(Column) }

    package static func revealTarget(_ id: String, live: [SportsGame], comingUp: [SportsGame], liveLimit: Int = perColumn,
                             comingUpLimit: Int = perColumn) -> RevealTarget? {
        if shown(live, limit: liveLimit).contains(where: { $0.id == id }) { return .card(.liveNow) }
        if shown(comingUp, limit: comingUpLimit).contains(where: { $0.id == id }) { return .card(.comingUp) }
        if live.contains(where: { $0.id == id }) { return .list(.liveNow) }
        if comingUp.contains(where: { $0.id == id }) { return .list(.comingUp) }
        return nil
    }

    /// What an open full list does when a new answer comes (Codex 1.14.0 R1): closes when it has no games left, drops a
    /// sport filter whose sport has gone, else stays as it is.
    package enum ListRefresh: Equatable, Sendable { case keep, allSports, close }

    package static func listAfterRefresh(sport: String?, available: [String], count: Int) -> ListRefresh {
        if count == 0 { return .close }
        if let sport, !available.contains(sport) { return .allSports }
        return .keep
    }

    /// The sports among the games, in the order they first appear (the pill's choices after "All sports").
    package static func sports(_ games: [SportsGame], in front: SportFront) -> [String] {
        var seen: [String] = []
        for game in games {
            let sport = SportFrontLayout.sport(of: game.league, in: front)
            if !seen.contains(sport) { seen.append(sport) }
        }
        return seen
    }
}
