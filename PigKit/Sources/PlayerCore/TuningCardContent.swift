import Foundation

// 1.12.0 (item 4, T17; SPEC-1.12.0 tuning-screen TC1-TC4, decided 15 Dec 2026): the tuning card shows the game, not the
// channel. One card, two contents: a play from Sport whose game is in the cached Sport answer draws the game
// (competition, teams or event, the live state, the channel as its grey line); every other play, and a sport play whose
// game is not cached, draws the programme (channel, art and title, start, bar, end, the episode). No row says "Next".
// Pure (`PlayerTuningCardTests`); `TuningCard` (PlayerShared.swift) draws it.

/// TC2: a play from Sport, its game from the cached Sport answer.
nonisolated package struct TuningSport: Equatable, Sendable {
    package struct Side: Equatable, Sendable {
        package let name: String
        /// A same-server logo path, or nil (the sport pages' fallback disc).
        package let logo: String?

        package init(name: String, logo: String?) {
            self.name = name
            self.logo = logo
        }
    }

    /// The identity row: "A-League Men · Round 8" (the league in words, then the game's stage when it has one).
    package let competition: String
    /// The Sport home's competition badge: its words ("ALM") and colour name.
    package let badge: String
    package let badgeColor: String
    /// The game's league (the logo fallback's colour).
    package let league: String
    /// Both teams, in the server's order; nil for an event without two (a race, a golf round, a cricket day).
    package let sides: [Side]?
    /// "2 – 1": only when the household shows scores and the server sent them (what the Live games rows show); nil: "v".
    package let score: String?
    /// An event without two teams: its name and session ("Race", "Day 2").
    package let event: String
    package let session: String?
    /// The timing row (S1): "2nd half 52'", "Half", "Live"; red with the dot while `live`.
    package let timing: String
    package let live: Bool
    /// The grey line: the channel tuning (the only place the channel appears).
    package let channel: String

    package init(
        competition: String,
        badge: String,
        badgeColor: String,
        league: String,
        sides: [Side]?,
        score: String?,
        event: String,
        session: String?,
        timing: String,
        live: Bool,
        channel: String
    ) {
        self.competition = competition
        self.badge = badge
        self.badgeColor = badgeColor
        self.league = league
        self.sides = sides
        self.score = score
        self.event = event
        self.session = session
        self.timing = timing
        self.live = live
        self.channel = channel
    }
}

/// TC3: every other play (and the fallback).
nonisolated package struct TuningProgramme: Equatable, Sendable {
    package let channel: String
    /// The programme's title, or "No programme information".
    package let title: String
    package let image: String?
    /// The timing row's ends; nil with no programme information (no timing row).
    package let start: Date?
    package let end: Date?
    /// The grey line ("S10 E4 · The One Where…"); nil when the guide has neither.
    package let episode: String?

    package init(channel: String, title: String, image: String?, start: Date?, end: Date?, episode: String?) {
        self.channel = channel
        self.title = title
        self.image = image
        self.start = start
        self.end = end
        self.episode = episode
    }
}

nonisolated package enum TuningCardContent: Equatable, Sendable {
    case sport(TuningSport)
    case programme(TuningProgramme)

    package static let noProgramme = "No programme information"
    /// Between the two teams when no score is shown.
    package static let versus = "v"

    /// TC4: Apple TV has no Close player under the card (Menu/Back closes the player); touch keeps it (no Menu button).
    package static func showsClose(tv: Bool) -> Bool { !tv }

    package static var showsClose: Bool {
        #if os(tvOS)
        return showsClose(tv: true)
        #else
        return showsClose(tv: false)
        #endif
    }

    /// TC2/TC3: the sport content when the play came from Sport (`sportEventID`, `AppModel.sportPlay`) and its game is in
    /// `front` (the cached answer: no network wait); otherwise the programme content. `hidesScores`: the screen's decision
    /// (`SportSpoilers.hidden`, as the Live games rows take it).
    package static func make(sportEventID: String?, front: SportFront?, hidesScores: Bool, labels: [String: String] = [:],
                     channel: String, programme: GuideProgramme?, calendar: Calendar = .current) -> TuningCardContent {
        if let sport = sport(eventID: sportEventID, front: front, hidesScores: hidesScores, labels: labels, channel: channel,
                             calendar: calendar) {
            return .sport(sport)
        }
        return .programme(Self.programme(channel: channel, programme: programme))
    }

    /// The cached game of a play from Sport, drawn as the Live games rows draw it (`PlayerGames.row`): the event the play
    /// began with (its id, or the id of the C-I event built from it), never a guess from the channel.
    package static func sport(eventID: String?, front: SportFront?, hidesScores: Bool, labels: [String: String] = [:],
                      channel: String, calendar: Calendar = .current) -> TuningSport? {
        guard let eventID, let front,
              let game = front.games.first(where: { $0.id == eventID || SportFrontText.event($0)?.id == eventID })
        else { return nil }
        // D-66, as the Live games rows: no score while the household hides them or the game is being recorded.
        let withheld = hidesScores || game.recording != nil
        let scores = SportFrontText.drawn(game, in: front, hidden: withheld).scores
        let twoSides = game.competitors.count == 2 && game.family != .motorsport
        var score: String?
        if twoSides, let scores, scores.count == 2, !scores[0].isEmpty, !scores[1].isEmpty {
            score = "\(scores[0]) – \(scores[1])"
        }
        // L2 (the Live games rows' clock, `PlayerGames.clock`): at a break its served words ("Half"), else the card clock.
        let clock = game.status == "break" ? game.statusLabel
            : SportFrontText.cardClock(game, in: front, hidden: withheld, calendar: calendar)
        let timing = clock.caseInsensitiveCompare("live") == .orderedSame ? "Live" : clock
        var competition = SportLabels.label(game.league, in: labels)
        if let stage = game.stage?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !stage.isEmpty {
            competition += " \u{00B7} \(stage)"
        }
        let session = game.session?.trimmingCharacters(in: .whitespacesAndNewlines)
        return TuningSport(competition: competition, badge: SportRowTile.badge(game),
                           badgeColor: SportRowTile.badgeColorName(game, in: front), league: game.league,
                           sides: twoSides ? game.competitors.map { TuningSport.Side(name: $0.name, logo: $0.cachedLogo) } : nil,
                           score: score, event: game.title, session: session?.isEmpty == false ? session : nil,
                           timing: timing, live: isLive(status: game.status, onAirBeforePlay: game.isOnAir),
                           channel: channel)
    }

    /// Codex R1 #12: the timing row's red dot, from the game's explicit state: in play ("live"), at a break, or on air
    /// before play (#203, `isOnAir`). A scheduled game not yet on air, and a finished, cancelled or postponed one, have
    /// none. (`!isOnAir` drew it on cached scheduled and finished games, and not on a pre-game broadcast.)
    package static func isLive(status: String, onAirBeforePlay: Bool) -> Bool {
        status == "live" || status == "break" || onAirBeforePlay
    }

    /// TC3: the channel, the programme's art, title, times and episode; with no programme, its title alone.
    package static func programme(channel: String, programme: GuideProgramme?) -> TuningProgramme {
        guard let programme else {
            return TuningProgramme(channel: channel, title: noProgramme, image: nil, start: nil, end: nil, episode: nil)
        }
        let subtitle = programme.subtitle == programme.title ? nil : programme.subtitle
        let parts = [programme.episode, subtitle].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return TuningProgramme(channel: channel, title: programme.title, image: programme.image, start: programme.start,
                               end: programme.end, episode: parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} "))
    }

    /// Every line of words the card draws above "Tuning…" (for VoiceOver order and the tests: never a "Next" row).
    package var lines: [String] {
        switch self {
        case .sport(let sport):
            let middle = sport.sides.map { sides in
                [sides.first?.name, sport.score ?? Self.versus, sides.last?.name].compactMap { $0 }
            } ?? [sport.event, sport.session].compactMap { $0 }
            return [sport.competition] + middle + [sport.timing, sport.channel]
        case .programme(let programme):
            var lines = [programme.channel, programme.title]
            if let start = programme.start, let end = programme.end {
                lines += [Self.time(start), Self.time(end)]
            }
            if let episode = programme.episode { lines.append(episode) }
            return lines
        }
    }

    /// "7:30 pm": the timing row's start and end.
    package static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
