import Foundation
import PigBase

// The Sport front page's rules (sport-followed-redesign, 8 Dec 2026; agreed board "AgreedTV"): what a banner panel says
// for an event or a session (kicker, title, meta line, its buttons), an event tile's corner dot, result chip and the
// words it shows when it opens, where the "today" line goes, the banner built from C-R when the server has no C-Z, and
// the "Live and starting soon" row and the sport chips under the carousel. Pure and Foundation only (tests
// `SportFrontBannersTests`). Scores and results come only from the answer: a value the server nulled is never shown,
// and the page's own "scores hidden" decision hides the rest.

nonisolated package enum SportFrontBannerRules {
    // MARK: Event and session state

    /// An event or session tile's corner dot: a recording not watched (full rose), partly watched (half), or a
    /// recording set for a game to come (a small ring).
    package enum Dot: Equatable, Sendable { case none, unwatched, partial, scheduled }

    /// 1.11.1 (Codex round 1): whether an event's game rule is waiting, this device's own answer first. The basis is the
    /// rule the Record action saw (`recordGame`: the card's, else the event's waiting one), as `SportFutureRecord.waiting`.
    package static func waiting(_ event: SportBanners.Event, cardRule: Int?, answered: SportFutureRecord.Answer?) -> Bool {
        let basis = cardRule ?? (event.gameRule?.waiting == true ? event.gameRule?.id : nil)
        if let answered, answered.basis == basis { return answered.rule != nil }
        return basis != nil
    }

    /// 1.11.1 (item 5): `waitingRule` is the event's `game` rule waiting for the guide to list the game (its provider and
    /// channel are not known yet, so the server sends no `recording`): a game to come with one is set to record too, so it
    /// shows the same ring, not nothing.
    package static func dot(watch: SportBanners.Watch, status: SportBanners.Status, recording: SportsGame.RecordingMark?,
                    waitingRule: Bool = false) -> Dot {
        switch watch.state {
        case .unwatched: return .unwatched
        case .partial: return .partial
        case .watched: return .none
        case .none:
            if status == .scheduled, waitingRule { return .scheduled }
            guard status == .scheduled || status == .live, recording?.isValid == true else { return .none }
            return .scheduled
        }
    }

    /// What a banner button does, decided again at the press.
    package enum Action: Equatable, Sendable {
        /// Live: its channel (C-R's card, `SportGamePress.watch`).
        case watchLive
        /// 1.5.0 (R3): Finished and recorded: the recording, decided at the press from a fresh list: partly watched asks
        /// first (the R4 card: Resume or Start again), else from its start (never near its end: the coverage after a game
        /// is a spoiler).
        case watch
        /// 1.5.0 (R3): Watched / Unwatched: marks this login's recording watched (its position kept), or not (back at
        /// the start, 1.6.2 item 27).
        case toggleWatched
        /// 1.5.0 (R3): Delete, at once with the 10 s Undo, as on Recordings.
        case delete
        /// To come: the record page or menu.
        case record
        /// 1.4.2 (Codex round 1, high): a game to come the server cannot make a rule for yet (not in its sports
        /// catalogue: further ahead than it reads): says Record opens closer to the day, never a Record that fails.
        case notYet
        /// iPhone and iPad (1.5.0 is Apple TV first, PARITY): finished, partly watched: the recording from where this
        /// login left it (the player asks).
        case resume
        /// iPhone and iPad: finished: the recording from its start.
        case fromStart
    }

    /// 1.4.2: what `.notYet` says.
    package static let notYetWords = "You can record this game closer to the day, once it's on the Sport page."
    /// 1.4.2 (server 1043): the kicker's words for a game whose rule waits for its listing.
    package static let waitingWords = "waiting for a channel"

    package struct Button: Equatable, Sendable {
        package let label: String
        package let action: Action

        package init(label: String, action: Action) {
            self.label = label
            self.action = action
        }
    }

    /// The kicker's colour: live (danger), something of yours to watch (accent), or plain.
    package enum Tone: Equatable, Sendable { case live, accent, plain }

    /// What the top of a banner panel shows.
    package struct Top: Equatable, Sendable {
        package let kicker: String
        package let tone: Tone
        package let title: String
        package let meta: String
        package let buttons: [Button]
    }

    /// 1.5.0 (R3) is Apple TV first: the touch apps keep Resume / From start until their design follows (PARITY).
    #if os(tvOS)
    package static let recordingActions = true
    #else
    package static let recordingActions = false
    #endif

    /// The buttons for an event or session in `status` with `watch`: the first is the panel's one primary.
    /// `noun`: "race", "qualifying", "FP3", "day 3" ("Watch race", "Resume FP3"); nil for a team's game.
    /// `actions`: 1.5.0's recorded-game set (Watch · Watched · Delete), else the touch apps' (Resume, From start).
    package static func buttons(status: SportBanners.Status, watch: SportBanners.Watch, recording: SportsGame.RecordingMark?,
                        noun: String?, actions: Bool = recordingActions) -> [Button] {
        switch status {
        case .live:
            return [Button(label: "Watch live", action: .watchLive)]
        case .finished where !actions:
            switch watch.state {
            case .unwatched: return [Button(label: noun.map { "Watch \($0)" } ?? "Watch", action: .fromStart)]
            case .partial:
                return [Button(label: noun.map { "Resume \($0)" } ?? "Resume", action: .resume),
                        Button(label: RecordingActions.startAgain, action: .fromStart)]
            case .watched: return [Button(label: "Watch again", action: .fromStart)]
            case .none: return []
            }
        case .finished:
            // 1.5.0 (R3): Watch (keeping the noun: Watch race, Watch day 3) · Watched · Delete; the last two only when
            // the game has a recording (any watch state but none). One width, words only, on the team colour all white.
            guard watch.state != .none else { return [] }
            return [Button(label: noun.map { "Watch \($0)" } ?? "Watch", action: .watch),
                    Button(label: RecordingActions.watchedTitle(watched: watch.state == .watched), action: .toggleWatched),
                    Button(label: "Delete", action: .delete)]
        case .scheduled:
            return [Button(label: recording?.isValid == true ? "Record options" : "Record", action: .record)]
        case .unknown:
            return []
        }
    }

    /// What VoiceOver says for a banner button: the words, but the Watched toggle says what it does (1.5.0).
    /// Codex round 2 (medium): what a Watched / Unwatched press sets, as its words say ("Watched": watched), never the
    /// opposite of another list's row. Nil for any other button.
    package static func watchedTarget(_ button: Button) -> Bool? {
        guard button.action == .toggleWatched else { return nil }
        return button.label != RecordingActions.watchedTitle(watched: true)
    }

    package static func spoken(_ button: Button) -> String {
        guard button.action == .toggleWatched else { return button.label }
        return RecordingActions.watchedLabel(watched: button.label == RecordingActions.watchedTitle(watched: true))
    }

    /// The state words after the kicker's prefix ("recorded, not watched"), and their tone.
    package static func stateWords(status: SportBanners.Status, watch: SportBanners.Watch,
                           recording: SportsGame.RecordingMark?) -> (words: String?, tone: Tone) {
        switch status {
        case .live: return ("live now", .live)
        case .finished:
            switch watch.state {
            case .unwatched: return ("recorded, not watched", .accent)
            case .partial: return ("partly watched", .accent)
            case .watched: return ("watched", .plain)
            case .none: return ("not recorded", .plain)
            }
        case .scheduled: return (recording?.isValid == true ? "will record" : "next", .plain)
        case .unknown: return (nil, .plain)
        }
    }

    /// "Race · recorded, not watched", "Premier League · live now", "Will record": the prefix, then the words; sentence
    /// case.
    package static func kicker(prefix: String?, words: String?) -> String {
        let parts = [prefix, words].compactMap { $0 }.filter { !$0.isEmpty }
        return capitalisedFirst(parts.joined(separator: " · "))
    }

    /// A session's or the event's word in a button: "Race" → "race", "Day 3" → "day 3"; an abbreviation stays
    /// ("FP3").
    package static func noun(_ name: String) -> String {
        name == name.uppercased() ? name : name.lowercased()
    }

    /// The banner's top for `event` of `banner`, or for one of its sessions (an F1 weekend's, a Test's day).
    /// `hidden`: the page's scores-hidden decision (the score leaves the meta line).
    /// `progress` (the iPhone's and iPad portrait's follow card): a partly watched recording says how far in it is
    /// ("34 of 112 min") in place of "partly watched".
    package static func top(event: SportBanners.Event, session: SportBanners.Session? = nil, kind: SportBanners.Kind,
                    hidden: Bool, now: Date, calendar: Calendar = .current, progress: Bool = false,
                    actions: Bool = recordingActions) -> Top {
        if let session {
            let state = stateWords(status: session.status, watch: session.watch, recording: nil)
            let words = progress && session.status == .finished ? progressWords(session.watch) ?? state.words : state.words
            let meta = metaLine(stage: event.stage, venue: event.venue, score: nil, start: session.start, channel: event.channel,
                                duration: session.watch.durationSec, now: now, calendar: calendar)
            return Top(kicker: kicker(prefix: session.name, words: words), tone: state.tone, title: event.name,
                       meta: meta,
                       buttons: buttons(status: session.status, watch: session.watch, recording: nil, noun: noun(session.name),
                                        actions: actions))
        }
        var state = stateWords(status: event.status, watch: event.watch, recording: event.recording)
        var shown = buttons(status: event.status, watch: event.watch, recording: event.recording, noun: kind == .driver ? "race" : nil,
                            actions: actions)
        // 1.4.2 (server 1043, Codex round 1): a game with a rule made for it (from this banner or elsewhere) says so once
        // the page reloads: "waiting for a channel" while it waits, and Record options; "will record" needs a schedule.
        if event.status == .scheduled, event.recording == nil, event.gameRule?.waiting == true {
            state = (waitingWords, .plain)
            shown = [Button(label: "Record options", action: .record)]
        }
        let words = progress && event.status == .finished ? progressWords(event.watch) ?? state.words : state.words
        // TestFlight 504 (A2): a driver's race already run reads as past ("Last race").
        let prefix = event.competition ?? (kind == .driver ? (event.status == .finished ? "Last race" : "Race") : nil)
        let meta = metaLine(stage: event.stage, venue: event.venue, score: hidden ? nil : event.score, start: event.start,
                            channel: event.channel, duration: event.watch.durationSec, now: now, calendar: calendar)
        return Top(kicker: kicker(prefix: prefix, words: words), tone: state.tone, title: event.name, meta: meta,
                   buttons: shown)
    }

    /// "Round 20 · Marvel Stadium · Sat 7:40 pm · Kayo · 1 h 38 m": the stage (1.4.0, D3: always named when known), venue,
    /// the score (only as the answer sent it), when, channel, length. A start outside `SportBanners.times` (an event made
    /// on the device) leaves the date out.
    package static func metaLine(stage: String? = nil, venue: String?, score: String?, start: Double, channel: String?,
                         duration: Double?, now: Date, calendar: Calendar = .current) -> String {
        let when = SportBanners.times.contains(start) ? dateLine(SportFrontText.date(start), now: now, calendar: calendar) : nil
        let parts: [String?] = [stage, venue, score, when, channel,
                                duration.flatMap(Self.duration)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "5:30 pm" today, "Sat 5:30 pm" within the next six days, "Sat 6 Dec" for a day already past, else
    /// "Sat 6 Dec, 5:30 pm".
    package static func dateLine(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if let past = pastDay(date, now: now, calendar: calendar) { return past }
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 { return SportFrontText.when(date, now: now, calendar: calendar) }
        let day = dayDate(date, calendar: calendar)
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        return "\(day), \(time)"
    }

    /// "Thu 7:00 am" within the next six days, "Mon 15 Dec" for a day already past or further ahead: a game to come on
    /// its opened tile, a session's tile.
    package static func shortDate(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if let past = pastDay(date, now: now, calendar: calendar) { return past }
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 { return SportFrontText.when(date, now: now, calendar: calendar) }
        return dayDate(date, calendar: calendar)
    }

    /// TestFlight 504 (A2): a day before today reads as past, its date without a time ("Sun 6 Dec"): "Mon 12:00 am" for
    /// last Monday read as the Monday to come. Nil for today or later.
    package static func pastDay(_ date: Date, now: Date, calendar: Calendar = .current) -> String? {
        guard date < now, !calendar.isDate(date, inSameDayAs: now) else { return nil }
        return dayDate(date, calendar: calendar)
    }

    /// "Sun 6 Dec": no comma, whatever the region writes (Australia's own form is "Sun, 6 Dec"; 1.4.1).
    package static func dayDate(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
            .replacingOccurrences(of: ",", with: "")
    }

    /// TestFlight 504 (A2): the kicker of a follow with nothing ahead this season (C-Z `offSeason`): "Off season", then
    /// "· next season 8 Mar" when the server knows when it starts; nil for a follow in season.
    package static func offSeasonKicker(_ banner: SportBanners.Banner, calendar: Calendar = .current) -> String? {
        guard banner.offSeason else { return nil }
        guard let start = banner.nextSeasonStart, SportBanners.times.contains(start) else { return offSeasonWords }
        let day = SportFrontText.date(start).formatted(Date.FormatStyle(timeZone: calendar.timeZone).day().month(.abbreviated))
        return "\(offSeasonWords) · next season \(day)"
    }

    package static let offSeasonWords = "Off season"

    /// How far into a partly watched recording this login is: "34 of 112 min"; nil for any other state, or without a
    /// position and a length (the kicker then says "partly watched").
    /// Codex round 1 (high): a position or length outside `SportBanners.seconds` says nothing (never a trapping
    /// conversion).
    package static func progressWords(_ watch: SportBanners.Watch) -> String? {
        guard watch.state == .partial, let position = watch.positionSec, let duration = watch.durationSec,
              position > 0, duration >= 60, let total = minutes(duration, .toNearestOrAwayFromZero),
              let played = minutes(position, .down) else { return nil }
        return "\(min(played, total)) of \(total) min"
    }

    /// "1 h 38 m", "52 m"; nil for nothing, or for a length outside `SportBanners.seconds`.
    package static func duration(_ seconds: Double) -> String? {
        guard seconds >= 60, let minutes = minutes(seconds, .toNearestOrAwayFromZero) else { return nil }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) m" : "\(minutes) m"
    }

    /// Whole minutes in `seconds`, by a checked conversion; nil outside `SportBanners.seconds`.
    package static func minutes(_ seconds: Double, _ rule: FloatingPointRoundingRule) -> Int? {
        guard SportBanners.seconds.contains(seconds) else { return nil }
        return Int(exactly: (seconds / 60).rounded(rule))
    }

    // MARK: Event tiles

    /// 1.4.0 (D2, T2 option C; D3): what an event tile says, on Apple TV, iPad and iPhone alike.
    /// `title`: "v North Melbourne" at home, "at North Melbourne" away, "v …" on a neutral or unknown ground, never the
    /// followed team's own name; a driver's or player's event: its name ("Abu Dhabi Grand Prix").
    /// `details`: line 2, longest first: "Sat 7:40 pm · Marvel Stadium" (to come), "Q3 12:04 · Marvel Stadium" (live, the
    /// dot drawn before it: `live`), "Sat 6 Dec · Marvel Stadium" (finished, beside its result chip); a competition that
    /// is not the follow's usual league leads ("FA Cup Round 3 · …"), with the stage only for cups and finals (league
    /// rounds stay off tiles). Too long: the venue goes first, then the competition; never the time or the clock.
    package struct TileWords: Equatable, Sendable {
        package let title: String
        package let details: [String]
        package let live: Bool
        /// Line by line, for a box too narrow for one: a cup's short words, then the time ("UCL semi-final", "Wed 7 am");
        /// with no cup the time alone.
        package var stacked: [String] = []
        package var detail: String? { details.first }
        /// The details a phone box tries on one line before `stacked`: all but the time alone, which `stacked` ends with.
        package var oneLine: [String] { stacked.isEmpty ? details : details.filter { $0 != stacked.last } }
        /// `stacked` for one of four or five boxes in a row: broken at spaces and hyphens only, so no word is split.
        package var narrow: [String] { stacked.flatMap { SportFrontBannerRules.narrowLines($0) } }
    }

    package static func tileWords(_ event: SportBanners.Event, follow: SportBanners.Follow, labels: [String: String] = [:],
                          clock: String? = nil, now: Date, calendar: Calendar = .current) -> TileWords {
        let title: String
        switch follow.kind {
        case .driver, .player: title = event.name
        default:
            if let opponent = opponentName(event, follow: follow) {
                title = (event.homeAway == .away ? "at " : "v ") + opponent
            } else {
                // Codex 1.4.0 round 1: an event name that does not spell the follow's name may still hold it
                // ("Tottenham Hotspur v Arsenal" on a Spurs banner), so it is never shown in place of the opponent.
                title = event.status == .finished ? "Last game" : event.status == .live ? "Live game" : "Next game"
            }
        }
        let live = event.status == .live
        let date = SportFrontText.date(event.start)
        let timed = SportBanners.times.contains(event.start)
        let when: String?
        switch event.status {
        case .live: when = clock.flatMap { $0.isEmpty ? nil : $0 } ?? "Live"
        case .finished: when = timed ? dayDate(date, calendar: calendar) : nil
        default: when = timed ? dateLine(date, now: now, calendar: calendar) : nil
        }
        let cup = cupWords(event, follow: follow, labels: labels)
        var details: [String] = []
        // the cup in short ("UCL semi-final") before it goes: a tile names the cup stage wherever that fits
        let short = cupWords(event, follow: follow, labels: labels, short: true)
        for parts in [[cup, when, event.venue], [cup, when], [short, when], [when]] {
            let line = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty && !details.contains(line) { details.append(line) }
        }
        return TileWords(title: title, details: details, live: live, stacked: [short, when].compactMap { $0 })
    }

    /// The other side's name: the server's `opponent` (1.4.0), else (an older server) the side of "Home v Away" that is
    /// not the follow, else the event's `short` code; nil when nothing names the other side. Never the follow.
    package static func opponentName(_ event: SportBanners.Event, follow: SportBanners.Follow) -> String? {
        if let opponent = event.opponent, !same(opponent, follow.name) { return opponent }
        let sides = event.name.components(separatedBy: " v ")
        if sides.count == 2 {
            let mine = sides.map { same($0, follow.name) }
            if mine[0] != mine[1] { return mine[0] ? sides[1] : sides[0] }
        }
        // C-Z's `short` is the opponent's code (or the event's for a driver); it stands in whenever the sides cannot be
        // told, whether or not the event name spells the follow's name.
        if let short = event.short?.trimmingCharacters(in: .whitespaces), !short.isEmpty, !same(short, follow.name) {
            return short
        }
        return nil
    }

    /// The competition when it is not the follow's usual league (never "AFL" on a Collingwood banner), then the stage
    /// for a cup (any round) or a final, semi or knockout stage of any competition; nil otherwise.
    package static func cupWords(_ event: SportBanners.Event, follow: SportBanners.Follow, labels: [String: String] = [:],
                         short: Bool = false) -> String? {
        // Codex 1.4.0 round 2: a competition is named only when it is a cup (by its own name) or the game is at a
        // knockout stage, so a label not yet loaded ("International (men)" on a Cricket follow) is never taken for one
        let usual = [follow.league, SportLabels.label(follow.league, in: labels)]
        let stage = event.stage.flatMap { $0.isEmpty ? nil : $0 }
        let other = event.competition.flatMap { name in usual.contains { same(name, $0) } || named(name, after: follow.league)
            ? nil : name }
        let cup = other.flatMap { name in isCup(name) || stage.map(knockout) == true ? name : nil }
        let shownStage = stage.flatMap { stageShown($0, competition: cup ?? event.competition ?? "") ? $0 : nil }
        let words = [short ? cup.map(shortCup) : cup, short ? shownStage.map { shortStage($0, named: cup != nil) } : shownStage]
            .compactMap { $0 }.joined(separator: " ")
        return words.isEmpty ? nil : words
    }

    /// "FA Cup quarter-final" -> "FA Cup", "quarter-", "final": whole words, together up to `limit` characters a line.
    package static func narrowLines(_ text: String, limit: Int = 8) -> [String] {
        var lines: [String] = []
        for word in text.split(separator: " ") {
            let parts = word.split(separator: "-", omittingEmptySubsequences: false)
            for (index, part) in parts.enumerated() {
                let piece = String(part) + (index < parts.count - 1 ? "-" : "")
                guard !piece.isEmpty else { continue }
                let joined = (lines.last ?? "") + (index == 0 ? " " : "") + piece
                if !lines.isEmpty, joined.count <= limit { lines[lines.count - 1] = joined } else { lines.append(piece) }
            }
        }
        return lines
    }

    /// "Champions League" -> "UCL"; a cup without a short name keeps its own.
    package static func shortCup(_ name: String) -> String {
        for (long, short) in [("Champions League", "UCL"), ("Europa League", "UEL"), ("Conference League", "UECL")]
        where same(name, long) || same(name, "UEFA \(long)") { return short }
        return name
    }

    /// "Semifinals - 1st Leg" -> "semi-final" ("Semi-final" with no cup named before it); any other stage as it is.
    package static func shortStage(_ stage: String, named: Bool) -> String {
        for (pattern, word) in [(#"^semi[- ]?finals?\b"#, "semi-final"), (#"^quarter[- ]?finals?\b"#, "quarter-final"),
                                (#"^finals?$"#, "final")]
        where stage.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return named ? word : word.prefix(1).uppercased() + word.dropFirst()
        }
        return stage
    }

    /// D3: a stage is shown for a final or knockout stage of any competition, or any stage of a cup ("FA Cup Fourth
    /// Round"); never a league round, week or an ordinary series match ("Round 20", "Week 5", "3rd Test").
    package static func stageShown(_ stage: String, competition: String) -> Bool {
        knockout(stage) || isCup(competition)
    }

    /// A cup competition by its name ("FA Cup", "Champions League", "Copa Libertadores", "League Cup"); never a league
    /// that is called one ("NASCAR Cup Series", "Sheffield Shield": Codex 1.4.0 fix check).
    package static func isCup(_ competition: String) -> Bool {
        competition.range(of: #"\b(cup(?!\s+series)|copa|coupe|pokal|coppa|champions league|europa|conference league|libertadores|sudamericana)\b"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The follow's own league as its cup series ("NASCAR Cup" for "NASCAR", before the labels load); never another
    /// league that starts with its name ("A-League Women" on an A-League follow: Codex 1.4.0 fix check).
    private static func named(_ name: String, after league: String) -> Bool {
        let league = league.trimmingCharacters(in: .whitespaces)
        guard !league.isEmpty else { return false }
        return ["\(league) Cup", "\(league) Cup Series"].contains { same(name, $0) }
    }

    /// A stage that is a cup tie or a final series' ("Semifinals - 1st Leg", "Grand Final", "Wild Card"), never a league
    /// round ("Round 20", "Week 5").
    package static func knockout(_ stage: String) -> Bool {
        stage.range(of: #"\b(final|semi|quarter|round of \d+|play-?off|knockout|elimination|qualif|leg\b|wild card|divisional|conference|super bowl)"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(b.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    /// The chip at a tile's bottom-left: "Live" for a live event, the result of a finished one (only as the answer sent
    /// it, and never while scores are hidden or the scores feed is off), else nil.
    package static func chip(_ event: SportBanners.Event, hidden: Bool, scoresUnavailable: Bool) -> String? {
        switch event.status {
        case .live: return "Live"
        case .finished: return hidden || scoresUnavailable ? nil : event.result
        default: return nil
        }
    }

    package enum ChipTone: Equatable, Sendable { case win, loss, draw, plain, live }

    package static func chipTone(_ chip: String) -> ChipTone {
        switch chip {
        case "Live": .live
        case "W": .win
        case "L": .loss
        case "D": .draw
        default: .plain
        }
    }

    /// The thin "today" line goes after this tile: the live or last finished event, when something comes after it.
    package static func todayLineAfter(_ events: [SportBanners.Event]) -> Int? {
        guard let last = events.lastIndex(where: { $0.status == .finished || $0.status == .live }),
              last < events.count - 1 else { return nil }
        return last
    }

    /// The session a panel's tiles mark before one is chosen: the live one, else the last finished (the race, the
    /// day just played), else the first.
    package static func defaultSession(_ sessions: [SportBanners.Session]) -> Int? {
        guard !sessions.isEmpty else { return nil }
        if let live = sessions.firstIndex(where: { $0.status == .live }) { return live }
        if let last = sessions.lastIndex(where: { $0.status == .finished }) { return last }
        return 0
    }

    /// The buttons the page can act on: Watch live needs C-R's card for the event (its channels); Record needs the
    /// card or a game to come it can record when listed (`listingGame`, 1.4.2); a recording is played by the event's
    /// id, card or not (1.5.0: Watch, Watched and Delete act on the recording too).
    package static func usable(_ buttons: [Button], hasCard: Bool, recordsWhenListed: Bool = false) -> [Button] {
        buttons.filter { hasCard || $0.action == .fromStart || $0.action == .resume || $0.action == .notYet
            || $0.action == .watch || $0.action == .toggleWatched || $0.action == .delete
            || ($0.action == .record && recordsWhenListed) }
    }

    /// 1.4.2 (TestFlight 1.4.1 item 13, Chicago v Utah Jazz): a banner's game to come that C-R's answer has no card for
    /// (C-R lists games starting within its window; a banner reaches further) was a tile with no action: Select did
    /// nothing. Record works from the banner event alone: this game, built from the event (its C-R card id, the follow's
    /// league, its two sides, no channel), opens Record as "Record when it's listed" (C-M `game` rule, which the server
    /// schedules at once when a listing already joins it). Nil for anything else: a session, an F1 weekend without a
    /// card id, a game begun or past, one already set to record, or a name that is not two sides; and (Codex round 1,
    /// high) a game the server does not say is `recordable` (server 1043), whose rule it would refuse: that one is
    /// `notYet`.
    package static func listingGame(_ event: SportBanners.Event, league: String, now: Date) -> SportsGame? {
        guard event.recordable == true else { return nil }
        return twoSidedGameToCome(event, league: league, now: now)
    }

    /// 1.4.2 (Codex round 1, high): a banner game to come, with no card, that the server cannot make a rule for yet:
    /// Record says when it can (`notYet`) rather than nothing or a save that fails.
    package static func recordsLater(_ event: SportBanners.Event, league: String, now: Date) -> Bool {
        event.recordable != true && twoSidedGameToCome(event, league: league, now: now) != nil
    }

    private static func twoSidedGameToCome(_ event: SportBanners.Event, league: String, now: Date) -> SportsGame? {
        guard event.sessions.isEmpty, event.status == .scheduled, event.recording == nil,
              event.start > now.timeIntervalSince1970 * 1000,
              event.id.range(of: #"^espn:[a-z-]+/[a-z0-9._-]+:\d{1,15}$"#, options: .regularExpression) != nil else { return nil }
        let sides = event.name.components(separatedBy: " v ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2, !sides.contains(where: \.isEmpty) else { return nil }
        var card: [String: Any] = [
            "id": event.id, "league": league, "title": event.name, "start": event.start, "status": "scheduled",
            "freshness": "fresh", "progress": [String: Any](), "availability": "unmatched", "broadcastStatus": "not-on-tv",
            "channels": [Any](), "events": [Any](), "canWatch": false,
            "competitors": sides.enumerated().map { ["id": "side\($0.offset)", "name": $0.element] },
        ]
        if let end = event.end { card["end"] = end }
        // Codex round 2 (high): the rule it waits on (server 1043), so Record options offers to cancel that rule, as on
        // a card (C-R's `recordWhenListed`), never a second Record that changes nothing
        if let rule = event.gameRule, rule.waiting { card["recordWhenListed"] = ["ruleId": rule.id] }
        guard let data = try? JSONSerialization.data(withJSONObject: card) else { return nil }
        return try? JSONDecoder().decode(SportsGame.self, from: data)
    }

    /// The game a banner's Record acts on: C-R's card for `id`, else the banner event's `listingGame`.
    /// Codex fix check (medium): the banner's rule wins over an older card that does not have it (the two answers load
    /// apart), so Record options always acts on the rule the banner shows.
    package static func recordGame(_ id: String, front: SportFront, banners: SportBanners?, now: Date) -> SportsGame? {
        let found = (banners?.banners ?? []).lazy.compactMap { banner in
            banner.events.first(where: { $0.id == id }).map { (event: $0, league: banner.follow.league) }
        }.first
        if var card = front.game(id) {
            if card.recordWhenListed?.ruleId == nil, card.recording == nil, let rule = found?.event.gameRule, rule.waiting {
                card.recordWhenListed = .init(ruleId: rule.id)
            }
            return card
        }
        guard let found else { return nil }
        return listingGame(found.event, league: found.league, now: now)
    }

    /// The event a panel opens on: the server's featured one, else the live one, else the first to come, else the last.
    package static func defaultEvent(_ banner: SportBanners.Banner) -> Int? {
        if let featured = banner.featuredIndex { return featured }
        if let live = banner.events.firstIndex(where: { $0.status == .live }) { return live }
        if let next = banner.events.firstIndex(where: { $0.status == .scheduled }) { return next }
        return banner.events.indices.last
    }

    /// What a banner (an Apple TV panel, an iPhone card) shows: the chosen event (else its default), the chosen session
    /// on it (else none: the event's own words), the top's words and the buttons the page can act on.
    package struct Shown: Equatable, Sendable {
        package let event: SportBanners.Event?
        package let eventIndex: Int?
        package let session: SportBanners.Session?
        /// The session tile marked: the chosen one, else `defaultSession`.
        package let markedSession: Int?
        package let top: Top?
        package let buttons: [Button]
        /// The id the buttons act on: the chosen (or live) session's, a C-R card id where the server has one; else the
        /// event's.
        package let actsOn: String?
        package let recordingId: Int?

        package static let nothing = Shown(event: nil, eventIndex: nil, session: nil, markedSession: nil, top: nil, buttons: [],
                                   actsOn: nil, recordingId: nil)

        package init(
            event: SportBanners.Event?,
            eventIndex: Int?,
            session: SportBanners.Session?,
            markedSession: Int?,
            top: Top?,
            buttons: [Button],
            actsOn: String?,
            recordingId: Int?
        ) {
            self.event = event
            self.eventIndex = eventIndex
            self.session = session
            self.markedSession = markedSession
            self.top = top
            self.buttons = buttons
            self.actsOn = actsOn
            self.recordingId = recordingId
        }
    }

    /// The key a chosen session is kept under: the follow and the event.
    package static func sessionKey(_ banner: SportBanners.Banner, _ event: SportBanners.Event) -> String { "\(banner.id)|\(event.id)" }

    /// `chosenEvent`: the event picked on this banner (nil or out of range: its default); `chosenSessions`: the sessions
    /// picked, by `sessionKey` (none picked: a live session, else the event's own words). `hidden`: scores hidden or the scores feed off. `progress`: as `top`.
    /// `removing` (1.5.0, R3): the removals whose Undo is open (`PendingRemoval.key`): a recording being deleted offers
    /// none of its actions meanwhile, as Recordings hides it at once.
    package static func shown(_ banner: SportBanners.Banner, chosenEvent: Int?, chosenSessions: [String: Int], front: SportFront,
                      hidden: Bool, now: Date, calendar: Calendar = .current, progress: Bool = false,
                      removing: Set<String> = [], actions: Bool = recordingActions) -> Shown {
        guard let index = chosenEvent.flatMap({ banner.events.indices.contains($0) ? $0 : nil }) ?? defaultEvent(banner)
        else { return .nothing }
        let event = banner.events[index]
        // Codex round 1 (medium): a live session (qualifying on Saturday, the race on Sunday) is the one shown and acted on
        // until another is chosen: the event's own words would offer Watch live on the race card, a game still to come.
        let chosen = chosenSessions[sessionKey(banner, event)].flatMap { event.sessions.indices.contains($0) ? $0 : nil }
            ?? event.sessions.firstIndex { $0.status == .live }
        let session = chosen.map { event.sessions[$0] }
        var words = Self.top(event: event, session: session, kind: banner.follow.kind, hidden: hidden, now: now,
                             calendar: calendar, progress: progress, actions: actions)
        if let offSeason = offSeasonKicker(banner, calendar: calendar) {
            words = Top(kicker: offSeason, tone: .plain, title: words.title, meta: words.meta, buttons: words.buttons)
        }
        let id = session?.id ?? event.id
        let listing = session == nil && listingGame(event, league: banner.follow.league, now: now) != nil
        var acts = usable(words.buttons, hasCard: front.game(id) != nil, recordsWhenListed: listing)
        if acts.isEmpty, session == nil, front.game(id) == nil, recordsLater(event, league: banner.follow.league, now: now) {
            acts = [Button(label: "Record", action: .notYet)]
        }
        let recordingId = (session?.watch ?? event.watch).recordingId
        // A recording being deleted (its Undo open, or deleted and not yet gone from the answer) offers nothing of its
        // own; Watched and Delete need the recording's own id (Codex round 1, high: never another copy of the game).
        let deleting = recordingId.map { removing.contains(PendingRemoval.key(.recording, $0)) } ?? false
        acts = acts.filter { button in
            if deleting && [Action.watch, .resume, .fromStart, .toggleWatched, .delete].contains(button.action) { return false }
            return recordingId != nil || ![Action.toggleWatched, .delete].contains(button.action)
        }
        return Shown(event: event, eventIndex: index, session: session,
                     markedSession: chosen ?? defaultSession(event.sessions), top: words,
                     buttons: acts, actsOn: id, recordingId: recordingId)
    }

    /// What an event tile does when pressed: the action, id and recording that event's panel primary would act on.
    package struct TileAction: Equatable, Sendable {
        package let action: Action
        package let id: String
        package let recordingId: Int?
    }

    /// The event tile at `index` acts as its panel's primary button would (Codex sign-off, medium): during a live session
    /// (qualifying on the F1 weekend) on that session's card, not the race's; a session chosen on it wins as on the
    /// panel. Nil when the panel would have no button (or `index` is out of range).
    package static func tileAction(_ banner: SportBanners.Banner, event index: Int, chosenSessions: [String: Int], front: SportFront,
                           hidden: Bool, now: Date, removing: Set<String> = [], actions: Bool = recordingActions) -> TileAction? {
        guard banner.events.indices.contains(index) else { return nil }
        let state = shown(banner, chosenEvent: index, chosenSessions: chosenSessions, front: front, hidden: hidden, now: now,
                          removing: removing, actions: actions)
        guard let id = state.actsOn, let first = state.buttons.first else { return nil }
        return TileAction(action: first.action, id: id, recordingId: state.recordingId)
    }

    /// The ladder is drawn only when the answer has one, scores are shown, and the scores feed is on.
    package static func showsLadder(_ banner: SportBanners.Banner, hidden: Bool, scoresUnavailable: Bool) -> SportBanners.Ladder? {
        guard !hidden, !scoresUnavailable, let ladder = banner.ladder, !ladder.rows.isEmpty else { return nil }
        return ladder
    }

    /// How many ladder rows the bar shows.
    package static let ladderRows = 3

    /// What the bar's ladder column draws (once the scores feed is on: without it the column says so).
    package enum LadderShown: Equatable, Sendable {
        /// The answer's rows, at most `ladderRows`.
        case rows([SportBanners.LadderRow])
        /// TestFlight 504 (A20): a team's ladder the server held back (the spoiler guard) or scores hidden: the same
        /// rows, blank (no name or points invented), so the bar never has a hole.
        case placeholder
        /// Nothing (a driver's, a player's or a national side's held-back table).
        case nothing
    }

    package static func ladderShown(_ banner: SportBanners.Banner, hidden: Bool, scoresUnavailable: Bool) -> LadderShown {
        if let ladder = showsLadder(banner, hidden: hidden, scoresUnavailable: scoresUnavailable) {
            return .rows(Array(ladder.rows.prefix(ladderRows)))
        }
        // 1.4.3 (item 24): an international cricket side never has a ladder, so a blank one would be invented: nothing.
        let neverHasLadder = internationalCricket.contains(banner.follow.league)
        return banner.follow.kind == .team && !neverHasLadder ? .placeholder : .nothing
    }

    /// 1.4.3 (item 24): the bar draws its ladder column and the divider after it only when the column holds something
    /// (the rows, their blank placeholder, or the scores-unavailable note). With nothing (a driver, a player, a
    /// national side) the tiles start at the bar's inset; before, the divider and both its gaps stayed and pushed them in.
    package static func barShowsLadder(_ shown: LadderShown, scoresUnavailable: Bool) -> Bool {
        scoresUnavailable || shown != .nothing
    }

    /// The bar's 1 pt divider between the ladder column and the tiles.
    package static let barDivider: CGFloat = 1

    /// The first tile's x in the bar: its inset, then (with the ladder column) the column, a gap, the divider and a gap.
    package static func barFirstTileX(showsLadder: Bool, inset: CGFloat, ladderWidth: CGFloat, gap: CGFloat) -> CGFloat {
        showsLadder ? inset + ladderWidth + gap + barDivider + gap : inset
    }

    // MARK: Art

    /// TestFlight 504 (A21): an event tile's art: its own logo (a badge, a circuit map; C-Z sends F1's series logo for
    /// a weekend with no map), else the follow's series logo (F1 drivers); nil draws nothing.
    package static func tileArt(_ event: SportBanners.Event?, follow: SportBanners.Follow) -> String? {
        event?.cachedLogo ?? follow.cachedSeriesLogo
    }

    /// The banner's faded backdrop on Apple TV: the follow's logo, else its series logo (A21: a driver has no logo).
    package static func backdropArt(_ follow: SportBanners.Follow) -> String? {
        follow.cachedLogo ?? follow.cachedSeriesLogo
    }

    /// TestFlight 504 (A16): Record on a banner's game the guide does not list yet (C-R's card with no channel, a
    /// next round among them): the record page's "record when it's listed", never nothing.
    package static func recordsWhenListed(_ game: SportsGame, now: Date) -> Bool {
        SportFrontText.event(game) == nil && SportFutureRecord.offer(game, now: now) != nil
    }

    /// Codex round 1 (high), Apple TV: a panel with no button, no session and no event tile (a follow with nothing to
    /// act on, or one built from C-R with no game) has nothing to focus, and Left and Right live on those controls: the
    /// carousel could not be left. With a neighbour to move to, the panel's title area takes focus and moves instead.
    /// `fallback`: the banners were built from C-R (no tiles are drawn); `count`: how many panels there are.
    package static func titleTakesFocus(_ banner: SportBanners.Banner, _ shown: Shown, fallback: Bool, count: Int) -> Bool {
        let sessions = shown.event?.sessions.count ?? 0
        let tiles = fallback ? 0 : banner.events.count
        return count > 1 && shown.buttons.isEmpty && sessions == 0 && tiles == 0
    }

    /// The carousel's next panel from `index` by `step` (-1 or 1); nil past either end.
    package static func step(from index: Int, by step: Int, count: Int) -> Int? {
        let next = index + step
        return (0..<count).contains(next) ? next : nil
    }

    /// How a banner's Watch plays its recording.
    package enum Play: Equatable, Sendable {
        /// A finished recording, in the ordinary player, from its start (never asked).
        case finished(Recording, fromBeginning: Bool)
        /// 1.5.0 (R4): a finished recording partly watched: the card asks Resume (at `position`) or Start again.
        case ask(Recording, position: Double)
        /// One still recording (finishing late), in the recording player from its start, never near its live edge (the
        /// coverage after the game is a spoiler).
        case recording(Recording)
    }

    /// The recording a banner's Resume and From start both play (Codex round 1, medium: they could open different ones):
    /// the event's own (`watch.recordingId`) when the list has it, else the game's (`SportCardRules`); nil for none.
    package static func bannerRecording(gameId: String, recordingId: Int?, in recordings: [Recording]) -> Recording? {
        if let recordingId,
           let byId = recordings.first(where: { $0.id == recordingId && ($0.gameId == nil || $0.gameId == gameId) }) {
            return byId
        }
        return SportCardRules.recording(ofGameId: gameId, in: recordings)?.recording
    }

    /// Watch, decided from a fresh recordings list: that one recording, in the player its status calls for (finished:
    /// the R4 card when partly watched, else the ordinary player from its start; still recording: the recording player
    /// from its start); nil for any other action, no recording, or one that cannot play yet.
    package static func play(_ action: Action, gameId: String, recordingId: Int?, in recordings: [Recording]) -> Play? {
        guard [Action.watch, .resume, .fromStart].contains(action),
              let recording = bannerRecording(gameId: gameId, recordingId: recordingId, in: recordings) else { return nil }
        if recording.playLabel != nil {
            switch action {
            case .resume: return .finished(recording, fromBeginning: false)
            case .fromStart: return .finished(recording, fromBeginning: true)
            default: break
            }
            if case .ask(let position) = RecordingActions.start(recording, progress: recording.progress()) {
                return .ask(recording, position: position)
            }
            return .finished(recording, fromBeginning: true)
        }
        if recording.canWatchFromStart { return .recording(recording) }
        return nil
    }

    // MARK: A game asked for from outside the page

    /// Where the page shows a game asked for from outside it (a Top Shelf game link, #232; Codex round 1, medium).
    package enum Reveal: Equatable, Sendable {
        /// A banner's event, by the banner's id and the event's index, and the session with that id when it is one: the
        /// carousel moves to that banner and selects it.
        case banner(String, event: Int, session: Int?)
        /// A game in "Live and starting soon": focus goes to its tile.
        case row(SportsGame.ID)
    }

    /// The banner with an event (or a session) of that id, else the row's game with that id, else nil. Codex sign-off
    /// (medium): within an event a session of that id wins over the event's own (C-Z gives an F1 weekend and its race
    /// session the same card id), so a race link selects the race.
    package static func reveal(_ id: String, banners: SportBanners?, front: SportFront) -> Reveal? {
        for banner in banners?.banners ?? [] {
            for (index, event) in banner.events.enumerated() {
                if let session = event.sessions.firstIndex(where: { $0.id == id }) {
                    return .banner(banner.id, event: index, session: session)
                }
                if event.id == id { return .banner(banner.id, event: index, session: nil) }
            }
        }
        if liveRow(front).contains(where: { group in group.games.contains { $0.id == id } }) { return .row(id) }
        return nil
    }

    /// The sessions chosen once `reveal` is shown on `banner`'s `event` (Codex sign-off, medium): the revealed session
    /// replaces any chosen before on that event; a link to the event itself clears that choice, so the event's own
    /// state (or its live session) shows, not a session picked earlier.
    package static func revealedSessions(_ chosen: [String: Int], banner: SportBanners.Banner, event: SportBanners.Event,
                                 session: Int?) -> [String: Int] {
        var next = chosen
        let key = sessionKey(banner, event)
        if let session, event.sessions.indices.contains(session) {
            next[key] = session
        } else {
            next[key] = nil
        }
        return next
    }

    // MARK: Without C-Z

    /// The banners: the server's (C-Z) when it sent them, else one built from C-R's follows.
    package static func banners(answer: SportBanners?, front: SportFront?) -> SportBanners? {
        if let answer { return answer }
        return front.map(fallback)
    }

    /// An older server (no `sportFrontBanners`): a panel per C-R follow, its title the follow's live or next game, with
    /// no ladder, no event tiles and no results.
    package static func fallback(_ front: SportFront) -> SportBanners {
        let banners = front.follows.map { follow -> SportBanners.Banner in
            let event = front.game(follow.gameId).map(event(from:))
            return SportBanners.Banner(
                follow: SportBanners.Follow(name: follow.name, league: follow.league, sport: follow.sport,
                                            kind: kind(sport: follow.sportName), logo: follow.logo),
                featured: event == nil ? nil : 0, ladder: nil, events: event.map { [$0] } ?? [])
        }
        // The answer's own switch, carried over (the page decides with it through SportSpoilers, #278).
        let hidden = SportSpoilers.hidden(preference: false, answer: front.spoilerFree, page: false)
        return SportBanners(now: front.now, spoilerFree: hidden, scores: front.scores, banners: banners, fallback: true)
    }

    /// A C-R card as a banner event: no result, score or watch state (C-R has none).
    package static func event(from game: SportsGame) -> SportBanners.Event {
        let status: SportBanners.Status = SportFrontText.showsLive(game) ? .live : game.terminal ? .finished : .scheduled
        return SportBanners.Event(id: game.id, name: game.title, start: game.start, end: game.end, status: status,
                                  channel: game.channels.first?.name, recording: game.recordingMark)
    }

    package static func kind(sport: String) -> SportBanners.Kind {
        switch sport {
        case "Motorsport": .driver
        case "Tennis", "Golf", "Combat": .player
        default: .team
        }
    }

    // MARK: Live and starting soon

    /// How far ahead a game to come is listed. Mark (9 Dec, on 423): three days listed too many games; the next 12 hours.
    package static let soonWindow: Double = 12 * 3_600 * 1000

    /// One sport's games in the row: live first (the sports with most live first), then those starting soon.
    package struct Group: Equatable, Sendable, Identifiable {
        package let sport: String
        package let live: Bool
        package let games: [SportsGame]
        package var id: String { "\(live ? "live" : "soon").\(sport)" }

        package init(sport: String, live: Bool, games: [SportsGame]) {
            self.sport = sport
            self.live = live
            self.games = games
        }
    }

    /// C-R's games for the row: those live (under way or on air) grouped by sport, most live first; then the games
    /// starting within 12 hours of the answer (a next round is left out), grouped by sport, soonest first.
    package static func liveRow(_ front: SportFront) -> [Group] {
        let open = front.games.filter { !$0.terminal && !SportFrontText.isNextRound($0) && inRow($0) }
        let live = open.filter(SportFrontText.showsLive).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        let soon = open.filter { !SportFrontText.showsLive($0) && $0.start <= front.now + soonWindow }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        // M11 (rule 48): with the server's sections, its priority order within live and within to come (the same order
        // as the chips); an older server's answer: the sports with most live first. D1: an empty list is still the
        // server's answer.
        if usesServerLists(front) {
            let rank = Dictionary(priorityOrder(front).enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
            func ordered(_ groups: [Group]) -> [Group] {
                groups.enumerated().sorted { (rank[$0.element.sport] ?? Int.max, $0.offset) < (rank[$1.element.sport] ?? Int.max, $1.offset) }
                    .map(\.element)
            }
            return ordered(grouped(live, front: front, live: true)) + ordered(grouped(soon, front: front, live: false))
        }
        let liveGroups = grouped(live, front: front, live: true).enumerated()
            .sorted { ($0.element.games.count, -$0.offset) > ($1.element.games.count, -$1.offset) }.map { $0.element }
        return liveGroups + grouped(soon, front: front, live: false)
    }

    /// Build 2 (D6, Q3 option B): the Apple TV's one game row: every live game, any sport, the most recent start first;
    /// then the games starting within 12 hours, by start. The same games as `liveRow`, not grouped by sport.
    package struct TVRow: Equatable, Sendable {
        package let live: [SportsGame]
        package let soon: [SportsGame]
        package var isEmpty: Bool { live.isEmpty && soon.isEmpty }
    }

    package static func tvRow(_ front: SportFront) -> TVRow {
        let open = front.games.filter { !$0.terminal && !SportFrontText.isNextRound($0) && inRow($0) }
        let live = open.filter(SportFrontText.showsLive)
            .sorted { $0.start != $1.start ? $0.start > $1.start : $0.id < $1.id }
        let soon = open.filter { !SportFrontText.showsLive($0) && $0.start <= front.now + soonWindow }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        return TVRow(live: live, soon: soon)
    }

    /// The row's label: "● 9 live" (the dot drawn beside `live`) whenever anything is live, "Starting soon" with nothing
    /// live. 1.4.2 (item 10): no "· then starting soon" after the live count.
    package struct RowLabel: Equatable, Sendable {
        package let live: String?
        package let rest: String?
    }

    package static func rowLabel(live: Int, soon: Bool, day: String? = nil) -> RowLabel {
        guard live > 0 else {
            // the first game to come is on another day: "Starting soon · Sun"
            return RowLabel(live: nil, rest: "Starting soon" + (day.map { " · \($0)" } ?? ""))
        }
        return RowLabel(live: "\(live) live", rest: nil)
    }

    /// The row's international cricket rule (`CricketNations`, a file of its own so the cricket page's models, and the
    /// contract checks that compile them, need nothing else of this file).
    package static func inRow(_ game: SportsGame) -> Bool { CricketNations.inRow(game) }

    package static var internationalCricket: Set<String> { CricketNations.internationalCricket }

    package static func fullMember(_ name: String) -> Bool { CricketNations.fullMember(name) }

    private static func grouped(_ games: [SportsGame], front: SportFront, live: Bool) -> [Group] {
        var order: [String] = []
        var bySport: [String: [SportsGame]] = [:]
        for game in games {
            let sport = SportFrontLayout.sport(of: game.league, in: front)
            if bySport[sport] == nil { order.append(sport) }
            bySport[sport, default: []].append(game)
        }
        return order.map { Group(sport: $0, live: live, games: bySport[$0] ?? []) }
    }

    /// A scoreboard's two scores, or nil while scores are hidden or without the scores feed. Mark, 12 Dec 2026 (1.3.1):
    /// a followed game shows its score too (before, status only).
    package static func miniScores(_ game: SportsGame, in front: SportFront, hidden: Bool) -> [String]? {
        guard let scores = SportFrontText.drawn(game, in: front, hidden: hidden).scores, scores.count == 2 else { return nil }
        return scores
    }

    /// Mark, 12 Dec 2026 (1.3.1): the scores a row tile draws. At rest a cricket side's current innings only
    /// (`restScore`), so the 236 pt tile never cuts it short; opened, every innings without the overs (`openScore`;
    /// Mark, 12 Dec: "326/4 & 120/2" fits the opened tile, the overs stay on the game page).
    package static func tileScores(_ scores: [String]?, open: Bool) -> [String]? {
        scores?.map { open ? openScore($0) : restScore($0) }
    }

    /// A score's innings without their overs ("326/4 & 120/2 (35.2 ov)" -> ["326/4", "120/2"]), empty ones dropped.
    private static func innings(_ score: String) -> [String] {
        score.split(separator: "&").map {
            $0.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
    }

    /// A cricket score's current innings: its last innings, without the overs ("326/4 & 120/2 (35.2 ov)" -> "120/2",
    /// "245/6 (48.2)" -> "245/6"). Other sports' scores are bare numbers (C-O), left as they are.
    package static func restScore(_ score: String) -> String {
        innings(score).last ?? score.trimmingCharacters(in: .whitespaces)
    }

    /// An opened tile's score: every innings, without the overs ("326/4 & 120/2 (35.2 ov)" -> "326/4 & 120/2").
    package static func openScore(_ score: String) -> String {
        let all = innings(score)
        return all.isEmpty ? score.trimmingCharacters(in: .whitespaces) : all.joined(separator: " & ")
    }

    /// The short status an opened scoreboard adds: the live clock ("Q3 4:12", "2nd half 62'"), nothing more than LIVE
    /// without the scores feed, or the start ("7:15 pm", "Thu 7:00 am").
    package static func miniStatus(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date, calendar: Calendar = .current) -> String {
        if SportFrontText.showsLive(game) {
            if front.scoresUnavailable { return "" }
            return SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar)
        }
        return compactStart(game, now: now, calendar: calendar)
    }

    /// Mark (8 Dec, AgreedTV): short times on the row's tiles: "7:15 pm", "Thu 7 am", "Wed 12:30 am" (no ":00").
    package static func compactStart(_ game: SportsGame, now: Date, calendar: Calendar = .current) -> String {
        guard !SportFrontText.isNextRound(game) else { return SportFrontText.startLine(game, now: now, calendar: calendar) }
        return compactWhen(SportFrontText.date(game.start), now: now, calendar: calendar)
    }

    package static func compactWhen(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let minute = calendar.component(.minute, from: date)
        var style = Date.FormatStyle(date: .omitted, time: .omitted, timeZone: calendar.timeZone)
            .hour(.defaultDigits(amPM: .abbreviated))
        if minute != 0 { style = style.minute(.twoDigits) }
        let time = date.formatted(style)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return "\(formatter.string(from: date)) \(time)"
    }

    /// A side's short name: its code, else its name.
    package static func shortName(_ competitor: SportsGame.Competitor) -> String { competitor.abbreviation ?? competitor.name }

    // MARK: Sport chips

    package struct Chip: Equatable, Sendable, Identifiable {
        package let sport: String
        package let live: Int
        /// The sport's first league (its colour, AgreedTV's chips): nil when C-R lists none.
        package var league: String? = nil
        /// Round 50: the chip's words (`SportFrontLayout.sportTitle`: one league, its name).
        package var title: String = ""
        /// D1 (build 2): the sport's earliest next start (epoch ms, `nextStart`), nil when the server sends none.
        package var next: Double? = nil
        package var id: String { sport }
    }

    /// Every followed sport once (C-R's order), with how many of its games are live.
    /// Rule 48: with the server's `sections` and `more`, the chips follow them (sections, then more); else C-R's order.
    package static func chips(_ front: SportFront, labels: [String: String] = [:]) -> [Chip] {
        priorityOrder(front).map { chip($0, in: front, labels: labels) }
    }

    /// The sports in rule 48's order: the server's sections then more (each once), else every followed sport. D1: the
    /// server's lists count when present, even with no sections; only both empty (nothing to order by) falls back.
    package static func priorityOrder(_ front: SportFront) -> [String] {
        guard let sections = front.sections, let more = front.more, usesServerLists(front), !(sections.isEmpty && more.isEmpty) else {
            return SportFrontLayout.sports(front)
        }
        var seen = Set<String>()
        return (sections.map(\.sport) + more.map(\.sport)).filter { seen.insert($0).inserted }
    }

    /// A sport's chip or tile: its live count (rule 40: on every sport button; `more[].live` when the server sends it),
    /// its first league's colour, its title.
    package static func chip(_ sport: String, in front: SportFront, labels: [String: String] = [:]) -> Chip {
        let entries = front.sports.filter { $0.sportName == sport }
        let counted = entries.reduce(0) { $0 + $1.live }
        let live = front.more?.first { $0.sport == sport }.map { max($0.live, counted) } ?? counted
        let league = entries.first?.league ?? front.sections?.first { $0.sport == sport }?.leagues.first
            ?? front.more?.first { $0.sport == sport }?.leagues.first
        return Chip(sport: sport, live: live, league: league, title: SportFrontLayout.sportTitle(sport, in: front, labels: labels),
                    next: nextStart(sport, in: front))
    }

    /// A sport's next start (epoch ms). 1.3.1: a sport in `sections` (Football starting soon) has no `more` entry, so
    /// its leagues' `sports[].next` fill in. `more[].next` (the server's own answer for the sport, D1) wins when sent, so
    /// a More sports tile is as before; of the leagues' starts, the earliest still to come (a stale past one would hide
    /// a later league's, as `nextWords` says nothing for a past date).
    package static func nextStart(_ sport: String, in front: SportFront) -> Double? {
        if let next = front.more?.first(where: { $0.sport == sport })?.next { return next }
        return front.sports.filter { $0.sportName == sport }.compactMap { $0.next?.start }.filter { $0 > front.now }.min()
    }

    /// D1 (build 2): a More sports tile's (and an Apple TV sport button's) next date while nothing of the sport is live:
    /// "Next 7:15 pm" today, "Next Sat 7 pm" within six days, else "Next Sun 20 Dec". Nil without a date from the
    /// server, or for one already past (a stale answer).
    package static func nextWords(_ next: Double?, now: Date, calendar: Calendar = .current) -> String? {
        guard let next else { return nil }
        let date = SportFrontText.date(next)
        guard date > now else { return nil }
        if date.timeIntervalSince(now) < 6 * 86_400 { return "Next \(compactWhen(date, now: now, calendar: calendar))" }
        return "Next \(dayDate(date, calendar: calendar))"
    }

    /// The tile's second line: the live count while live, else the next date (nil: the name alone).
    package static func chipLine(_ chip: Chip, now: Date, calendar: Calendar = .current) -> String? {
        chip.live > 0 ? "\(chip.live) live" : nextWords(chip.next, now: now, calendar: calendar)
    }

    /// N8 (Mark, 10 Dec): a section's heading opens its sport's page only when no chip or tile on the page already
    /// does; otherwise it is a plain label.
    package static func headingOpens(_ sport: String, besides chips: [Chip]) -> Bool {
        !chips.contains { $0.sport == sport }
    }

    // MARK: The iPhone and iPad portrait page

    /// How the Sport front page is laid out: the iPhone's (compact width), the iPhone's widened (an iPad taller than it
    /// is wide, AgreedIPadP), or the Apple TV's (an iPad in landscape, AgreedIPadL; the Apple TV itself).
    package enum Layout: Equatable, Sendable { case phone, padPortrait, tv }

    package static func layout(regular: Bool, width: Double, height: Double) -> Layout {
        guard regular else { return .phone }
        return height > width ? .padPortrait : .tv
    }

    /// How many event boxes a follow card shows.
    package static let phoneBoxes = 5

    /// The events a follow card shows as boxes (indices, oldest first): the latest `phoneBoxes`, ending with the first
    /// game to come after the live or last finished one, more games played when fewer are to come, and always the
    /// `chosen` one (the window moves to hold it).
    package static func phoneWindow(_ events: [SportBanners.Event], chosen: Int?, count: Int = phoneBoxes) -> [Int] {
        guard !events.isEmpty, count > 0 else { return [] }
        let played = events.lastIndex { $0.status == .finished || $0.status == .live }
        let end = played.map { min($0 + 1, events.count - 1) } ?? 0
        var lower = max(0, end - count + 1)
        var upper = min(events.count - 1, lower + count - 1)
        if let chosen, events.indices.contains(chosen) {
            if chosen < lower { lower = chosen; upper = min(events.count - 1, lower + count - 1) }
            if chosen > upper { upper = chosen; lower = max(0, upper - count + 1) }
        }
        return Array(lower...upper)
    }

    /// One sport's part of the page: its games (live first, then soonest; at most `phoneRows`) and how many are live.
    package struct Section: Equatable, Sendable, Identifiable {
        package let sport: String
        package let live: Int
        package let games: [SportsGame]
        package var id: String { sport }

        package init(sport: String, live: Int, games: [SportsGame]) {
            self.sport = sport
            self.live = live
            self.games = games
        }
    }

    /// How many games a sport's part shows.
    package static let phoneRows = 3

    /// The sports with a game live or starting in the next three days (the row's games, `liveRow`), each once: the
    /// sports with most live first, then the soonest; in each, its live games, then its games to come, at most `rows`.
    package static func sections(_ front: SportFront, rows: Int = phoneRows) -> [Section] {
        var order: [String] = []
        var games: [String: [SportsGame]] = [:]
        var live: [String: Int] = [:]
        for group in liveRow(front) {
            if games[group.sport] == nil { order.append(group.sport) }
            games[group.sport, default: []] += group.games
            if group.live { live[group.sport, default: 0] += group.games.count }
        }
        // Rule 48: the server's sections, in its (priority) order; a "fill" sport (an older server) shows its rails'
        // games. D1: an empty list means nothing qualifies: no sections, never the client's own.
        if let server = front.sections, usesServerLists(front) {
            return server.map { entry in
                var list = games[entry.sport] ?? []
                if list.isEmpty {
                    list = front.rails.filter { SportFrontLayout.sport(of: $0.league, railSport: $0.sport, in: front) == entry.sport }
                        .flatMap { front.games(in: $0) }
                }
                let count = live[entry.sport] ?? list.filter(SportFrontText.showsLive).count
                return Section(sport: entry.sport, live: count, games: Array(list.prefix(max(0, rows))))
            }
        }
        return order.map { Section(sport: $0, live: live[$0] ?? 0, games: Array((games[$0] ?? []).prefix(max(0, rows)))) }
    }

    /// Whether the page takes the server's `sections` and `more`: when they decide (`SportFrontLayout.serverDecides`,
    /// an empty list included), or an older server's non-empty (filled) list, as before build 2.
    package static func usesServerLists(_ front: SportFront) -> Bool {
        SportFrontLayout.serverDecides(front) || front.sections?.isEmpty == false
    }

    /// "More sports": the followed sports (C-R's order) with nothing live or in the next three days.
    package static func moreSports(_ front: SportFront, sections: [Section]) -> [String] {
        let shown = Set(sections.map(\.sport))
        if let more = front.more, usesServerLists(front) {
            return more.map(\.sport).filter { !shown.contains($0) }
        }
        return SportFrontLayout.sports(front).filter { !shown.contains($0) }
    }

    /// Rule 48: "More sports" as tiles with their live counts, live first (the server's `more` already is).
    package static func moreTiles(_ front: SportFront, sections: [Section], labels: [String: String] = [:]) -> [Chip] {
        let tiles = moreSports(front, sections: sections).map { chip($0, in: front, labels: labels) }
        if front.more != nil && usesServerLists(front) { return tiles }
        return tiles.filter { $0.live > 0 } + tiles.filter { $0.live == 0 }
    }

    /// A game row's right-hand words: the short status ("62'", "Day 3 · S2", "7:35 pm"), else LIVE for a live game the
    /// scores feed says nothing about; then the competition's code ("EPL").
    package static func rowStatus(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date,
                          calendar: Calendar = .current) -> (status: String, code: String) {
        let status = miniStatus(game, in: front, hidden: hidden, now: now, calendar: calendar)
        return (status.isEmpty && SportFrontText.showsLive(game) ? "Live" : status, game.league)
    }

    // MARK: Words

    package static let noFollowsTitle = "Follow a team, driver or player"
    package static let noFollowsText = "Their latest games, what’s recorded and what’s on next will sit here."
    package static let chooseTeams = "Choose teams"
    package static let quietTitle = "No games live or starting in the next 12 hours"
    package static let quietText = "Pick a sport for its full schedule."
    package static let noScoresTitle = "No scores right now"
    package static let noScoresText = "Games still play and record."
    package static let rowTitle = "Live and starting soon"
    package static let moreSportsTitle = "More sports"

    package static func capitalisedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    // MARK: Colour (Mark, 9 Dec on 423: "no colour on any of the banners")

    /// The banner's tint from the follow's team colour (C-Z `follow.color`): the colour darkened until white text reads on
    /// it (relative luminance at most `tintLuminance`, about 4.5:1 for white), or nil for a colour with too little hue to
    /// tint by (black, white, grey kits): the caller then uses the league's colour. Six upper-case hex digits.
    package static func tintHex(_ hex: String?) -> String? {
        guard let raw = hex?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), raw.count == 6,
              let value = UInt32(raw, radix: 16) else { return nil }
        var rgb = [Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255]
        let high = rgb.max() ?? 0, low = rgb.min() ?? 0
        let saturation = high == 0 ? 0 : (high - low) / high
        guard saturation >= 0.15, luminance(rgb) >= 0.02 else { return nil }
        var steps = 0
        while luminance(rgb) > tintLuminance && steps < 40 {
            rgb = rgb.map { $0 * 0.94 }
            steps += 1
        }
        return rgb.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    /// The most a tint's relative luminance may be (white text at least 4.5:1).
    package static let tintLuminance = 0.18

    /// WCAG relative luminance of an sRGB colour (0...1 channels).
    package static func luminance(_ rgb: [Double]) -> Double {
        let lin = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    }
}
