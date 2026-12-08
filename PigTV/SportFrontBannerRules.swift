import Foundation

// The Sport front page's rules (sport-followed-redesign, 8 Dec 2026; agreed board "AgreedTV"): what a banner panel says
// for an event or a session (kicker, title, meta line, its buttons), an event tile's corner dot, result chip and the
// words it shows when it opens, where the "today" line goes, the banner built from C-R when the server has no C-Z, and
// the "Live and starting soon" row and the sport chips under the carousel. Pure and Foundation only (tests
// `SportFrontBannersTests`). Scores and results come only from the answer: a value the server nulled is never shown,
// and the page's own "scores hidden" decision hides the rest.

nonisolated enum SportFrontBannerRules {
    // MARK: Event and session state

    /// An event or session tile's corner dot: a recording not watched (full rose), partly watched (half), or a
    /// recording set for a game to come (a small ring).
    enum Dot: Equatable, Sendable { case none, unwatched, partial, scheduled }

    static func dot(watch: SportBanners.Watch, status: SportBanners.Status, recording: SportsGame.RecordingMark?) -> Dot {
        switch watch.state {
        case .unwatched: return .unwatched
        case .partial: return .partial
        case .watched: return .none
        case .none:
            guard status == .scheduled || status == .live, recording?.isValid == true else { return .none }
            return .scheduled
        }
    }

    /// What a banner button does, decided again at the press.
    enum Action: Equatable, Sendable {
        /// Live: its channel (C-R's card, `SportGamePress.watch`).
        case watchLive
        /// Finished, partly watched: the recording from where this login left it.
        case resume
        /// Finished: the recording from its start (never near its end: the coverage after a game is a spoiler).
        case fromStart
        /// To come: the record page or menu.
        case record
    }

    struct Button: Equatable, Sendable {
        let label: String
        let action: Action
    }

    /// The kicker's colour: live (danger), something of yours to watch (accent), or plain.
    enum Tone: Equatable, Sendable { case live, accent, plain }

    /// What the top of a banner panel shows.
    struct Top: Equatable, Sendable {
        let kicker: String
        let tone: Tone
        let title: String
        let meta: String
        let buttons: [Button]
    }

    /// The buttons for an event or session in `status` with `watch`: the first is the panel's one primary.
    /// `noun`: "race", "qualifying", "FP3", "day 3" ("Watch race", "Resume FP3"); nil for a team's game.
    static func buttons(status: SportBanners.Status, watch: SportBanners.Watch, recording: SportsGame.RecordingMark?,
                        noun: String?) -> [Button] {
        switch status {
        case .live:
            return [Button(label: "Watch live", action: .watchLive)]
        case .finished:
            switch watch.state {
            case .unwatched: return [Button(label: noun.map { "Watch \($0)" } ?? "Watch", action: .fromStart)]
            case .partial:
                return [Button(label: noun.map { "Resume \($0)" } ?? "Resume", action: .resume),
                        Button(label: "From start", action: .fromStart)]
            case .watched: return [Button(label: "Watch again", action: .fromStart)]
            case .none: return []
            }
        case .scheduled:
            return [Button(label: recording?.isValid == true ? "Record options" : "Record", action: .record)]
        case .unknown:
            return []
        }
    }

    /// The state words after the kicker's prefix ("recorded, not watched"), and their tone.
    static func stateWords(status: SportBanners.Status, watch: SportBanners.Watch,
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
    static func kicker(prefix: String?, words: String?) -> String {
        let parts = [prefix, words].compactMap { $0 }.filter { !$0.isEmpty }
        return capitalisedFirst(parts.joined(separator: " · "))
    }

    /// A session's or the event's word in a button: "Race" → "race", "Day 3" → "day 3"; an abbreviation stays
    /// ("FP3").
    static func noun(_ name: String) -> String {
        name == name.uppercased() ? name : name.lowercased()
    }

    /// The banner's top for `event` of `banner`, or for one of its sessions (an F1 weekend's, a Test's day).
    /// `hidden`: the page's scores-hidden decision (the score leaves the meta line).
    static func top(event: SportBanners.Event, session: SportBanners.Session? = nil, kind: SportBanners.Kind,
                    hidden: Bool, now: Date, calendar: Calendar = .current) -> Top {
        if let session {
            let state = stateWords(status: session.status, watch: session.watch, recording: nil)
            let meta = metaLine(venue: event.venue, score: nil, start: session.start, channel: event.channel,
                                duration: session.watch.durationSec, now: now, calendar: calendar)
            return Top(kicker: kicker(prefix: session.name, words: state.words), tone: state.tone, title: event.name,
                       meta: meta,
                       buttons: buttons(status: session.status, watch: session.watch, recording: nil, noun: noun(session.name)))
        }
        let state = stateWords(status: event.status, watch: event.watch, recording: event.recording)
        let prefix = event.competition ?? (kind == .driver ? "Race" : nil)
        let meta = metaLine(venue: event.venue, score: hidden ? nil : event.score, start: event.start,
                            channel: event.channel, duration: event.watch.durationSec, now: now, calendar: calendar)
        return Top(kicker: kicker(prefix: prefix, words: state.words), tone: state.tone, title: event.name, meta: meta,
                   buttons: buttons(status: event.status, watch: event.watch, recording: event.recording,
                                    noun: kind == .driver ? "race" : nil))
    }

    /// "Sakhir · Mon 2:00 am · Kayo · 1 h 38 m": venue, the score (only as the answer sent it), when, channel, length.
    static func metaLine(venue: String?, score: String?, start: Double, channel: String?, duration: Double?, now: Date,
                         calendar: Calendar = .current) -> String {
        let parts: [String?] = [venue, score, dateLine(SportFrontText.date(start), now: now, calendar: calendar), channel,
                                duration.flatMap(Self.duration)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "5:30 pm" today, "Sat 5:30 pm" within six days either side, else "Sat 6 Dec, 5:30 pm".
    static func dateLine(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 { return SportFrontText.when(date, now: now, calendar: calendar) }
        let day = date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        return "\(day), \(time)"
    }

    /// "Thu 7:00 am" within six days, else "Mon 15 Dec": a game to come on its opened tile.
    static func shortDate(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 { return SportFrontText.when(date, now: now, calendar: calendar) }
        return date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "1 h 38 m", "52 m"; nil for nothing.
    static func duration(_ seconds: Double) -> String? {
        guard seconds >= 60 else { return nil }
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) m" : "\(minutes) m"
    }

    // MARK: Event tiles

    /// The words an opened tile shows: the event's name, then its competition (a result or a live game) or, for a game
    /// to come, its date; nil second line when there is none.
    static func tileLines(_ event: SportBanners.Event, now: Date, calendar: Calendar = .current) -> (title: String, detail: String?) {
        if event.status == .scheduled || event.status == .unknown {
            return (event.name, shortDate(SportFrontText.date(event.start), now: now, calendar: calendar))
        }
        return (event.name, event.competition)
    }

    /// The chip at a tile's bottom-left: "LIVE" for a live event, the result of a finished one (only as the answer sent
    /// it, and never while scores are hidden or the scores feed is off), else nil.
    static func chip(_ event: SportBanners.Event, hidden: Bool, scoresUnavailable: Bool) -> String? {
        switch event.status {
        case .live: return "LIVE"
        case .finished: return hidden || scoresUnavailable ? nil : event.result
        default: return nil
        }
    }

    enum ChipTone: Equatable, Sendable { case win, loss, draw, plain, live }

    static func chipTone(_ chip: String) -> ChipTone {
        switch chip {
        case "LIVE": .live
        case "W": .win
        case "L": .loss
        case "D": .draw
        default: .plain
        }
    }

    /// The thin "today" line goes after this tile: the live or last finished event, when something comes after it.
    static func todayLineAfter(_ events: [SportBanners.Event]) -> Int? {
        guard let last = events.lastIndex(where: { $0.status == .finished || $0.status == .live }),
              last < events.count - 1 else { return nil }
        return last
    }

    /// The session a panel's tiles mark before one is chosen: the live one, else the last finished (the race, the
    /// day just played), else the first.
    static func defaultSession(_ sessions: [SportBanners.Session]) -> Int? {
        guard !sessions.isEmpty else { return nil }
        if let live = sessions.firstIndex(where: { $0.status == .live }) { return live }
        if let last = sessions.lastIndex(where: { $0.status == .finished }) { return last }
        return 0
    }

    /// The buttons the page can act on: Watch live and Record need C-R's card for the event (its channels); a
    /// recording is played by the event's id, card or not.
    static func usable(_ buttons: [Button], hasCard: Bool) -> [Button] {
        buttons.filter { hasCard || ($0.action != .watchLive && $0.action != .record) }
    }

    /// The event a panel opens on: the server's featured one, else the live one, else the first to come, else the last.
    static func defaultEvent(_ banner: SportBanners.Banner) -> Int? {
        if let featured = banner.featuredIndex { return featured }
        if let live = banner.events.firstIndex(where: { $0.status == .live }) { return live }
        if let next = banner.events.firstIndex(where: { $0.status == .scheduled }) { return next }
        return banner.events.indices.last
    }

    /// The ladder is drawn only when the answer has one, scores are shown, and the scores feed is on.
    static func showsLadder(_ banner: SportBanners.Banner, hidden: Bool, scoresUnavailable: Bool) -> SportBanners.Ladder? {
        guard !hidden, !scoresUnavailable, let ladder = banner.ladder, !ladder.rows.isEmpty else { return nil }
        return ladder
    }

    /// The carousel's next panel from `index` by `step` (-1 or 1); nil past either end.
    static func step(from index: Int, by step: Int, count: Int) -> Int? {
        let next = index + step
        return (0..<count).contains(next) ? next : nil
    }

    /// The recording Resume plays: the event's own (`watch.recordingId`) when the list has it, else the game's finished
    /// recording (`SportCardRules`); nil for one still recording (that plays from its start) or none.
    static func resumeRecording(gameId: String, recordingId: Int?, in recordings: [Recording]) -> Recording? {
        if let recordingId,
           let byId = recordings.first(where: { $0.id == recordingId && ($0.gameId == nil || $0.gameId == gameId) }) {
            return byId
        }
        guard let found = SportCardRules.recording(ofGameId: gameId, in: recordings), !found.live else { return nil }
        return found.recording
    }

    // MARK: Without C-Z

    /// The banners: the server's (C-Z) when it sent them, else one built from C-R's follows.
    static func banners(answer: SportBanners?, front: SportFront?) -> SportBanners? {
        if let answer { return answer }
        return front.map(fallback)
    }

    /// An older server (no `sportFrontBanners`): a panel per C-R follow, its title the follow's live or next game, with
    /// no ladder, no event tiles and no results.
    static func fallback(_ front: SportFront) -> SportBanners {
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
    static func event(from game: SportsGame) -> SportBanners.Event {
        let status: SportBanners.Status = SportFrontText.showsLive(game) ? .live : game.terminal ? .finished : .scheduled
        return SportBanners.Event(id: game.id, name: game.title, start: game.start, end: game.end, status: status,
                                  channel: game.channels.first?.name, recording: game.recordingMark)
    }

    static func kind(sport: String) -> SportBanners.Kind {
        switch sport {
        case "Motorsport": .driver
        case "Tennis", "Golf", "Combat": .player
        default: .team
        }
    }

    // MARK: Live and starting soon

    /// How far ahead a game to come is listed.
    static let soonWindow: Double = 3 * 86_400 * 1000

    /// One sport's games in the row: live first (the sports with most live first), then those starting soon.
    struct Group: Equatable, Sendable, Identifiable {
        let sport: String
        let live: Bool
        let games: [SportsGame]
        var id: String { "\(live ? "live" : "soon").\(sport)" }
    }

    /// C-R's games for the row: those live (under way or on air) grouped by sport, most live first; then the games
    /// starting within three days of the answer (a next round is left out), grouped by sport, soonest first.
    static func liveRow(_ front: SportFront) -> [Group] {
        let open = front.games.filter { !$0.terminal && !SportFrontText.isNextRound($0) }
        let live = open.filter(SportFrontText.showsLive).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        let soon = open.filter { !SportFrontText.showsLive($0) && $0.start <= front.now + soonWindow }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        let liveGroups = grouped(live, front: front, live: true).enumerated()
            .sorted { ($0.element.games.count, -$0.offset) > ($1.element.games.count, -$1.offset) }.map { $0.element }
        return liveGroups + grouped(soon, front: front, live: false)
    }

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

    /// A scoreboard's two scores, or nil: never for a followed game (status only), while scores are hidden, or without
    /// the scores feed.
    static func miniScores(_ game: SportsGame, in front: SportFront, hidden: Bool) -> [String]? {
        guard game.followed != true else { return nil }
        guard let scores = SportFrontText.drawn(game, in: front, hidden: hidden).scores, scores.count == 2 else { return nil }
        return scores
    }

    /// The short status an opened scoreboard adds: the live clock ("Q3 4:12", "2nd half 62'"), nothing more than LIVE
    /// without the scores feed, or the start ("7:15 pm", "Thu 7:00 am").
    static func miniStatus(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date, calendar: Calendar = .current) -> String {
        if SportFrontText.showsLive(game) {
            if front.scoresUnavailable { return "" }
            return SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar)
        }
        return SportFrontText.startLine(game, now: now, calendar: calendar)
    }

    /// A side's short name: its code, else its name.
    static func shortName(_ competitor: SportsGame.Competitor) -> String { competitor.abbreviation ?? competitor.name }

    // MARK: Sport chips

    struct Chip: Equatable, Sendable, Identifiable {
        let sport: String
        let live: Int
        var id: String { sport }
    }

    /// Every followed sport once (C-R's order), with how many of its games are live.
    static func chips(_ front: SportFront) -> [Chip] {
        SportFrontLayout.sports(front).map { sport in
            Chip(sport: sport, live: front.sports.filter { $0.sportName == sport }.reduce(0) { $0 + $1.live })
        }
    }

    // MARK: Words

    static let noFollowsTitle = "Follow a team, driver or player"
    static let noFollowsText = "Their latest games, what’s recorded and what’s on next will sit here."
    static let chooseTeams = "Choose teams"
    static let quietTitle = "No games live or starting in the next 3 days"
    static let quietText = "Pick a sport for its full schedule."
    static let noScoresTitle = "No scores right now"
    static let noScoresText = "Games still play and record."
    static let rowTitle = "Live and starting soon"

    static func capitalisedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
