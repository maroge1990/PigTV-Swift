import Foundation
import PigBase

// C-R (server 0381, flag `sportFront`; #21, D-39): the Sport front page, "Blend 1". `GET /api/sports/front` answers
// `{ now, timezone, spoilerFree, scores, sports, follows, hero, rails, games }`: the household's followed sports (the
// tiles), its followed teams and drivers (the flip list), the server's hero choice, one rail per followed sport (ids into
// `games`) and the C-O cards themselves (`SportsGame`, with `followed` and per-channel airing times). Decoding is
// tolerant: a sport, follow, rail or game that does not decode is dropped. What the page says and which game is the hero
// are pure (`SportFrontText`, `SportFrontHero`; tests `SportFrontTests`).

nonisolated package struct SportFront: Decodable, Equatable, Sendable {
    package struct Sport: Decodable, Equatable, Sendable {
        package let league: String
        package let live: Int
        package let next: Next?
        /// "live" | "next" | "quiet" (the client words it).
        package let line: String
        /// C-U since 0391: the league's sport ("Football"); nil from an older server.
        package var sport: String? = nil
        /// The sport the league belongs to: the server's, else the league itself (an older server).
        package var sportName: String { sport ?? league }

        package struct Next: Decodable, Equatable, Sendable {
            package let gameId: String
            package let start: Double

            package init(gameId: String, start: Double) {
                self.gameId = gameId
                self.start = start
            }
        }

        package enum CodingKeys: String, CodingKey { case league, live, next, line, sport }

        package init(league: String, live: Int, next: Next?, line: String, sport: String? = nil) {
            self.league = league; self.live = live; self.next = next; self.line = line; self.sport = sport
        }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            league = try c.decode(String.self, forKey: .league)
            live = ((try? c.decodeIfPresent(Int.self, forKey: .live)) ?? nil) ?? 0
            next = (try? c.decodeIfPresent(Next.self, forKey: .next)) ?? nil
            line = ((try? c.decodeIfPresent(String.self, forKey: .line)) ?? nil) ?? "quiet"
            sport = ((try? c.decodeIfPresent(String.self, forKey: .sport)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    /// A followed team or driver.
    package struct Follow: Decodable, Equatable, Sendable {
        package let league: String
        package let name: String
        package let logo: String?
        /// "live" | "next" | "none".
        package let state: String
        package let gameId: String?
        package let start: Double?
        /// C-U since 0391: the follow's sport; nil from an older server.
        package var sport: String? = nil
        package var sportName: String { sport ?? league }

        package var key: String { "\(league)|\(name)" }
        /// Only cached same-server logos (as `SportsGame.Competitor.cachedLogo`).
        package var cachedLogo: String? {
            logo.flatMap { $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil }
        }
        /// #463 (C-R since server 1131): the follow's competition's logo (F1's series logo for a driver), a logo-cache
        /// path; nil from an older server or when none is known.
        package var competitionLogo: String? = nil
        package var cachedCompetitionLogo: String? {
            competitionLogo.flatMap { $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil }
        }

        package enum CodingKeys: String, CodingKey { case league, name, logo, state, gameId, start, sport, competitionLogo }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            league = try c.decode(String.self, forKey: .league)
            name = try c.decode(String.self, forKey: .name)
            logo = ((try? c.decodeIfPresent(String.self, forKey: .logo)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
            state = ((try? c.decodeIfPresent(String.self, forKey: .state)) ?? nil) ?? "none"
            gameId = (try? c.decodeIfPresent(String.self, forKey: .gameId)) ?? nil
            start = (try? c.decodeIfPresent(Double.self, forKey: .start)) ?? nil
            sport = ((try? c.decodeIfPresent(String.self, forKey: .sport)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
            competitionLogo = ((try? c.decodeIfPresent(String.self, forKey: .competitionLogo)) ?? nil)
                .flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    package struct Hero: Decodable, Equatable, Sendable {
        /// "follow-live" | "league-live" | "follow-next" | "guide" | "none".
        package let reason: String
        package let followIndex: Int?
        package let gameId: String?

        package static let empty = Hero(reason: "none", followIndex: nil, gameId: nil)

        package init(reason: String, followIndex: Int?, gameId: String?) {
            self.reason = reason; self.followIndex = followIndex; self.gameId = gameId
        }

        package enum CodingKeys: String, CodingKey { case reason, followIndex, gameId }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            reason = ((try? c.decodeIfPresent(String.self, forKey: .reason)) ?? nil) ?? "none"
            followIndex = (try? c.decodeIfPresent(Int.self, forKey: .followIndex)) ?? nil
            gameId = (try? c.decodeIfPresent(String.self, forKey: .gameId)) ?? nil
        }
    }

    package struct Rail: Decodable, Equatable, Sendable {
        package let league: String
        package let gameIds: [String]
        /// C-U since 0391: the league's sport; nil from an older server.
        package var sport: String? = nil
        package var sportName: String { sport ?? league }

        package enum CodingKeys: String, CodingKey { case league, gameIds, sport }

        package init(league: String, gameIds: [String], sport: String? = nil) {
            self.league = league; self.gameIds = gameIds; self.sport = sport
        }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            league = try c.decode(String.self, forKey: .league)
            gameIds = ((try? c.decodeIfPresent([String].self, forKey: .gameIds)) ?? nil) ?? []
            sport = ((try? c.decodeIfPresent(String.self, forKey: .sport)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    package let now: Double
    package let timezone: String?
    package let spoilerFree: Bool
    /// "fresh" | "stale" | "unavailable".
    package let scores: String
    package let sports: [Sport]
    package let follows: [Follow]
    package let hero: Hero
    package let rails: [Rail]
    package let games: [SportsGame]
    /// Round 50 (rule 48, C-AA): the server's four sections by priority and every other followed sport ("More sports",
    /// live first); nil from an older server (the client's own order then). D1 (build 2, server 1017): `sections` holds
    /// only the qualifying sports (live, then starting within 12 h; at most 4, never filled) and may be empty: a present
    /// list, even an empty one, is the server's answer and is never replaced by the client's own.
    package var sections: [Priority]? = nil
    package var more: [Priority]? = nil
    /// Round 50 (rule 48, C-AA): the account's sport priority order (sport names: followed sports first, then the
    /// others); nil from an older server (the feed's order then). The player's live list and Top Shelf follow it.
    package var sportOrder: [String]? = nil

    /// A `sections` or `more` entry.
    nonisolated package struct Priority: Decodable, Equatable, Sendable {
        package let sport: String
        /// "live" | "soon" | "fill" (sections only).
        package var reason: String? = nil
        /// Live games (more only).
        package var live: Int = 0
        package var leagues: [String] = []
        /// D1 (build 2, server 1017): the sport's earliest next start, epoch ms (more only); nil when the server knows
        /// none or is older.
        package var next: Double? = nil

        package enum CodingKeys: String, CodingKey { case sport, reason, live, leagues, next }

        package init(sport: String, reason: String? = nil, live: Int = 0, leagues: [String] = [], next: Double? = nil) {
            self.sport = sport; self.reason = reason; self.live = live; self.leagues = leagues; self.next = next
        }

        package init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sport = try c.decode(String.self, forKey: .sport)
            reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? nil
            live = ((try? c.decodeIfPresent(Int.self, forKey: .live)) ?? nil) ?? 0
            leagues = ((try? c.decodeIfPresent([String].self, forKey: .leagues)) ?? nil) ?? []
            next = (try? c.decodeIfPresent(Double.self, forKey: .next)) ?? nil
        }
    }

    package enum CodingKeys: String, CodingKey { case now, timezone, spoilerFree, scores, sports, follows, hero, rails, games, sections, more, sportOrder }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        now = ((try? c.decodeIfPresent(Double.self, forKey: .now)) ?? nil) ?? Date().timeIntervalSince1970 * 1000
        timezone = (try? c.decodeIfPresent(String.self, forKey: .timezone)) ?? nil
        spoilerFree = ((try? c.decodeIfPresent(Bool.self, forKey: .spoilerFree)) ?? nil) ?? false
        scores = ((try? c.decodeIfPresent(String.self, forKey: .scores)) ?? nil) ?? "unavailable"
        sports = ((try? c.decodeIfPresent(LossyList<Sport>.self, forKey: .sports)) ?? nil)?.items ?? []
        follows = ((try? c.decodeIfPresent(LossyList<Follow>.self, forKey: .follows)) ?? nil)?.items ?? []
        hero = ((try? c.decodeIfPresent(Hero.self, forKey: .hero)) ?? nil) ?? .empty
        rails = ((try? c.decodeIfPresent(LossyList<Rail>.self, forKey: .rails)) ?? nil)?.items ?? []
        games = ((try? c.decodeIfPresent(LossyList<SportsGame>.self, forKey: .games)) ?? nil)?.items ?? []
        sections = ((try? c.decodeIfPresent(LossyList<Priority>.self, forKey: .sections)) ?? nil)?.items
        more = ((try? c.decodeIfPresent(LossyList<Priority>.self, forKey: .more)) ?? nil)?.items
        sportOrder = (try? c.decodeIfPresent([String].self, forKey: .sportOrder)) ?? nil
    }

    package func game(_ id: String?) -> SportsGame? {
        guard let id else { return nil }
        return games.first { $0.id == id }
    }

    /// A rail's games in the server's order (live first, results, then upcoming); ids without a card are skipped.
    package func games(in rail: Rail) -> [SportsGame] { rail.gameIds.compactMap { game($0) } }

    /// No score data at all: the page says so once and shows the guide's channels and times.
    package var scoresUnavailable: Bool { scores == "unavailable" }
    /// Nothing followed: the page offers to follow a sport.
    package var isEmpty: Bool { sports.isEmpty }
    /// A game is under way (live, at a break or suspended) or on air before play (#313): the page polls faster.
    package var hasLiveGame: Bool { games.contains(where: SportFrontHero.holds) }
    /// #261 (187): a game under way, or not over and within an hour of its start: the page re-asks every 20 s, so a game
    /// going live shows within seconds of the server having it (not after a 60 s wait for the first live answer).
    package func wantsFastRefresh(at now: Date) -> Bool {
        let ms = now.timeIntervalSince1970 * 1000
        return games.contains { SportFrontHero.ongoing.contains($0.status) || (!$0.terminal && abs($0.start - ms) <= 3_600_000) }
    }
}

/// Which game the hero band shows. The server proposes one (`hero`); the client keeps the hero it shows until its game
/// is no longer under way, unless a follow goes live (then that follow takes it); a viewer's own choice (a flip in the
/// follows list, or a long press "Make this the hero") wins over both while its game is on the page (C-R, D-39).
nonisolated package enum SportFrontHero {
    /// Statuses during which a hero stays put.
    package static let ongoing: Set<String> = SportStatus.underWayStatuses

    /// #313 item 2: a hero stays put while its game is under way, or on air before play (#203: worded and drawn as live).
    /// Server 1085 (Codex 1.12.1 R1): a Test or first-class match at stumps is not playing now (the server ranks it as next,
    /// at the next day's first ball), so it no longer holds the hero against the server's pick; its LIVE badge is unchanged.
    package static func holds(_ game: SportsGame) -> Bool {
        !atStumps(game) && (ongoing.contains(game.status) || game.isOnAir)
    }

    package static func atStumps(_ game: SportsGame) -> Bool {
        game.status == "break" && game.breakLabel == "Stumps" && ["test", "first-class"].contains(game.format ?? "")
    }

    /// Follows (by index in `front`) that are live now and were not in `previous`. None on a first answer: the server's
    /// own hero already puts a live follow first.
    package static func followsGoneLive(previous: SportFront?, front: SportFront) -> [Int] {
        guard let previous else { return [] }
        let before = Dictionary(previous.follows.map { ($0.key, $0.state) }, uniquingKeysWith: { first, _ in first })
        return front.follows.indices.filter { front.follows[$0].state == "live" && before[front.follows[$0].key] != "live" }
    }

    package static func resolve(current: String?, front: SportFront, wentLive: [Int], selectedFollow: Int?,
                        pinned: String?) -> String? {
        if let pinned, front.game(pinned) != nil { return pinned }
        if let index = selectedFollow, front.follows.indices.contains(index),
           let id = front.follows[index].gameId, front.game(id) != nil {
            return id
        }
        if !wentLive.isEmpty {
            // The server's pick when it is one of them (closest to finishing), else the first in the household's order.
            if let index = front.hero.followIndex, wentLive.contains(index), let id = front.follows[index].gameId,
               front.game(id) != nil {
                return id
            }
            if let id = wentLive.lazy.compactMap({ front.follows[$0].gameId }).first(where: { front.game($0) != nil }) {
                return id
            }
        }
        if let current, let game = front.game(current), holds(game) { return current }
        return front.game(front.hero.gameId)?.id
    }
}

/// #278 (audit D5): the one answer to "are scores hidden on this screen?". Every sport screen asks it here, with what it
/// knows: `preference`, the account's preference as the sport pages hold it (`F1PageModel.hidesSpoilers`: unknown counts
/// as hidden); `answer`, the front answer's own `spoilerFree` (nil before there is an answer, which adds nothing by
/// itself: the preference is already hidden while unknown); `page`, the decision a parent page passed down (the
/// `sportHidesSpoilers` environment value, or a `hidden:` parameter). Any one saying hidden hides: a mistake here shows a
/// score the household asked not to see. `PigTVTests/SportSpoilersTests` checks no screen combines these inputs itself.
nonisolated package enum SportSpoilers {
    package static func hidden(preference: Bool, answer: Bool?, page: Bool) -> Bool {
        if preference { return true }
        if answer == true { return true }
        return page
    }
}

nonisolated extension SportFrontText {
    package static let scoresUnavailable = "The scores feed isn’t available right now. The guide’s channels and times are shown."

    /// "5:30 pm" today, else "Sat 5:30 pm" (the device's zone, as the sport pages).
    package static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return "\(formatter.string(from: date)) \(time)"
    }

    /// #203 (D-42 point 5): a game whose coverage is on air before play: "On air · starts 3:10 pm". On air means play
    /// starts within 30 minutes, so the time alone (the start-time formatter's same-day form).
    package static func onAirLine(_ game: SportsGame, calendar: Calendar = .current) -> String {
        let start = date(game.start)
        return "On air · starts \(when(start, now: start, calendar: calendar))"
    }

    /// The live dot (and Watch, and a place among live): a game under way, or on air before play (#203).
    package static func showsLive(_ game: SportsGame) -> Bool { SportStatus.underWay(game.status) || game.isOnAir }

    /// PigTV#621: past its listed start with the scores feed yet to say play has begun (still `scheduled`, or `unknown`
    /// while ESPN goes unread), and on one of its channels now. It is listed with the live games, worded "On air": never
    /// as live, and with no score. `now`: ms, the front answer's own time (`SportFront.now`). Never a card the server made
    /// from the guide alone (`dataSource` "guide"): a programme's title is no fixture.
    package static func startedOnAir(_ game: SportsGame, at now: Double) -> Bool {
        !SportStatus.underWay(game.status) && game.dataSource != "guide" && game.start <= now && playable(game, at: date(now)) != nil
    }

    /// A game Live now lists: under way, on air before play, or started and on air (`startedOnAir`, which also decides
    /// for one flagged on air before play once its start has passed). Every other fixture not over is in Coming up, so a
    /// game is always in one of the two.
    package static func inLiveNow(_ game: SportsGame, at now: Double) -> Bool {
        SportStatus.underWay(game.status) || (game.isOnAir && game.start > now) || startedOnAir(game, at: now)
    }

    /// TestFlight 504: a front page game row's status (its clock, "Live") is drawn in S1's live style, the red dot and
    /// red words, while the game shows live; a row with no status words has nothing to mark.
    package static func rowStatusIsLive(_ game: SportsGame, status: String) -> Bool { !status.isEmpty && showsLive(game) }

    /// #218: a game of a weekly league's next round (C-R `nextRound`, past the 72 hours).
    package static func isNextRound(_ game: SportsGame) -> Bool { game.nextRound == true && game.status == "scheduled" }

    /// When a game starts: "5:30 pm", "Sat 5:30 pm", or for a next-round game "Next round · Sat 15 Nov" (#218).
    package static func startLine(_ game: SportsGame, now: Date, calendar: Calendar = .current) -> String {
        let date = date(game.start)
        guard isNextRound(game) else { return when(date, now: now, calendar: calendar) }
        return "Next round · \(date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated)))"
    }

    /// The channel words beside a game: its best channel, "No TV listing found" for a game to come without one, nothing
    /// for a result or a next-round game (#218: the guide does not reach that far; no channel is drawn).
    package static func channelLine(_ game: SportsGame) -> String {
        if isNextRound(game) { return "" }
        return game.channels.first?.name ?? (game.terminal ? "" : "No TV listing found")
    }

    /// `channelLine` for a card too narrow for it (cosmetic pass, 8 Dec: "No TV listin…"): "No listing" for a game to
    /// come without a channel; a channel's name as it is.
    package static func shortChannelLine(_ game: SportsGame) -> String {
        let line = channelLine(game)
        return line == "No TV listing found" ? "No listing" : line
    }

    /// The hero's kicker word.
    package static func kicker(_ game: SportsGame) -> String {
        switch game.status {
        case "live", "break", "suspended": return "Live"
        case "scheduled": return game.isOnAir ? "On air" : "Next"
        case "finished": return "Final"
        default: return game.broadcastStatus == "on-tv" ? "On TV" : "Next"
        }
    }

    /// What a card or the hero draws of a game's state. `hidden`: the household is spoiler-free (the answer's own
    /// switch, or the preference as this device last read it).
    package struct Drawn: Equatable {
        /// One per competitor, or nil.
        package let scores: [String]?
        /// Neutral progress, then the situation unless hidden.
        package let situation: String?
        /// The hero's kicker ("Live", "On air", "Next", "Final", "On TV").
        package let kicker: String
        /// A card's status pill.
        package let status: String
    }

    package static func drawn(_ game: SportsGame, in front: SportFront, hidden: Bool) -> Drawn {
        // Without the scores feed nothing is shown of a score or a clock (C-R): the guide's channel and times only.
        // `hidden` is the caller's decision (it already holds the preference); the answer's own switch still hides here.
        let hide = SportSpoilers.hidden(preference: false, answer: front.spoilerFree, page: hidden)
        let feed = !front.scoresUnavailable
        return Drawn(scores: feed ? scores(game, spoilerFree: hide) : nil,
                     situation: feed ? situation(game, spoilerFree: hide) : nil,
                     kicker: kicker(game), status: game.statusLabel)
    }

    /// #211: a live card's short clock: "Q4 0:17", "OT1 10:00", "2nd half 67'", "Top 5"; never the situation (the
    /// banner's line has it). The status ("Live", "HT") without the scores feed or a fresh clock.
    /// #203: on air, "On air · starts 3:10 pm"; just "On air" where the card already shows the start (`startShown`: a
    /// session card's time line), so the words are never cut short beside its action on the Apple TV.
    package static func cardClock(_ game: SportsGame, in front: SportFront, hidden: Bool, startShown: Bool = false,
                          calendar: Calendar = .current) -> String {
        // 1.12.0 (fix 5): at a break the served words ("Half", "End Q1"), never the clock it stopped on ("Q2 0:00").
        if game.status == "break" { return game.statusLabel }
        // PigTV#621: once the listed start has passed, just "On air" ("starts 3:10 pm" would be wrong).
        if startedOnAir(game, at: front.now) { return "On air" }
        if game.isOnAir { return startShown ? "On air" : onAirLine(game, calendar: calendar) }
        guard !front.scoresUnavailable, game.freshness == "fresh", game.family != .motorsport else { return cardWord(game) }
        var parts: [String] = []
        if let period = game.progress.period, period > 0 {
            switch game.family {
            case .americanFootball, .basketball: parts.append(period <= 4 ? "Q\(period)" : "OT\(period - 4)")
            case .australianFootball: parts.append(period <= 4 ? "Q\(period)" : "ET\(period - 4)")
            case .football: parts.append([1: "1st half", 2: "2nd half", 3: "ET 1st", 4: "ET 2nd", 5: "Pens"][period] ?? "P\(period)")
            case .baseball: parts.append("\(game.progress.half?.capitalized ?? "Inn") \(period)")
            default: break
            }
        }
        if game.family == .cricket { return situation(game, spoilerFree: hidden) ?? cardWord(game) }
        if let clock = game.progress.clock { parts.append(clock) }
        return parts.isEmpty ? cardWord(game) : parts.joined(separator: " ")
    }

    /// The card clock with no clock to show: the game's status word, a live one as "Live" (rule 17 / N2: no capitals).
    package static func cardWord(_ game: SportsGame) -> String {
        let word = game.statusLabel
        return word == "Live" ? "Live" : word
    }

    /// Scores to draw, one per competitor, or nil (spoiler-free, stale or not a two-sided game; PigTV#621: or no word yet
    /// that play has begun, when a "0–0" would claim it has).
    package static func scores(_ game: SportsGame, spoilerFree: Bool) -> [String]? {
        game.status == "scheduled" ? nil : game.visibleScores(hidden: spoilerFree)
    }

    /// Neutral progress ("Quarter 2 · 5:00"), then the situation unless spoiler-free.
    package static func situation(_ game: SportsGame, spoilerFree: Bool) -> String? {
        let parts = [game.progressLabel(), game.situationLabel(hidden: spoilerFree) ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The game as a C-I event on its channels (Watch, Record, Remind me), each channel on its own airing (#20); nil
    /// without a channel.
    package static func event(_ game: SportsGame) -> SportEvent? {
        guard let best = game.channels.first else { return nil }
        let airing = game.events.first
        let start = best.startTime ?? airing?.start ?? game.start
        let end = best.endTime ?? airing?.end ?? game.end ?? (start + 3 * 3600 * 1000)
        return SportEvent(id: airing?.id ?? game.id, title: game.title, league: game.league, startTime: start,
                          endTime: max(end, start + 60_000), channels: game.channels, serverEventID: airing?.id)
    }

    /// #204: the channels Record offers for a game: every channel carrying it, best first (the server's order), each
    /// on its own airing (C-I #20); one whose airing has ended is left out.
    package static func recordChoices(_ event: SportEvent, now: Date) -> [SportEventChannel] {
        event.channels.filter { SportRows.channelAction(event, on: $0, now: now) != .ended }
    }

    package enum Action: Equatable { case watch, remind, details, none }
    /// A game's watchability (the hero's and the iPhone card's Watch, the player's live games): Watch while any of its
    /// channels airs it now (each channel's own `start`/`end`, C-R; a cached `canWatch` never outlasts them, as an answer
    /// may be minutes old or kept after a failed refresh; #345 review: any channel, as the cards' `SportCardRules`),
    /// before the best channel's airing `.remind`, otherwise `.details`. Called again at the press (`playable`).
    package static func action(_ game: SportsGame, now: Date) -> Action {
        // #218: a next round is days away and drawn without a channel: nothing to watch or be reminded of yet.
        guard !game.terminal, !isNextRound(game), let event = event(game), let best = event.best else { return .none }
        if SportCardRules.playable(event, now: now) != nil { return .watch }
        return event.start(on: best) > now ? .remind : .details
    }

    /// The event to play, with only its channels on air at `now` (best first), else nil. Checked when Watch is
    /// pressed, never from what was drawn.
    package static func playable(_ game: SportsGame, at now: Date) -> SportEvent? {
        guard action(game, now: now) == .watch, let event = event(game) else { return nil }
        return SportCardRules.playable(event, now: now)
    }

    /// A session card's action word: what pressing it does (#345, `SportCardRules`): "Watch" live, "Record" before it
    /// (also with no listing yet), nothing otherwise (never Remind me, which is in the hold menu, or Details).
    package static func actionLabel(_ game: SportsGame, now: Date) -> String {
        switch SportCardRules.select(game, now: now, recordings: []) {
        case .watch: return "Watch"
        case .record, .recordWhenListed: return "Record"
        case .playRecording, .playRecordingFromStart, .none: return ""
        }
    }

    /// A badge draws its logo only once the logo has loaded; without one, while loading, or after a failed load it
    /// draws the monogram disc.
    package static func badgeShowsLogo(logo: String?, decoded: Bool) -> Bool { logo != nil && decoded }

    /// "Green Bay Packers" → "GP", "Bears" → "B".
    package static func monogram(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        guard let first = words.first?.first else { return "?" }
        guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }

    /// The monogram disc's colour by league, when a badge has no logo: a named colour in the catalogue (#280; they were
    /// typed in here as hex). Each keeps its white letters at 4.5:1 or more in light and dark (BrandRulesTests); NRL's
    /// green is darkened from 00A651 (3.2:1) to 00843F (4.8:1).
    package static func leagueColorName(_ league: String) -> String {
        ["NFL": "LeagueNFL", "F1": "LeagueF1", "NBA": "LeagueNBA", "AFL": "LeagueAFL", "AFLW": "LeagueAFL",
         "Cricket": "LeagueCricket", "EPL": "LeagueEPL", "MLB": "LeagueMLB", "NRL": "LeagueNRL"][league] ?? "LeagueOther"
    }

    package static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
}

/// #345 (Mark, 18 Nov): what selecting a game card does and what holding it offers, by the game's state; one rule for
/// every card (the front page, the league, fixture and event pages, the iPhone's carousel and rows). Pure; decided again
/// at the press, never from what was drawn.
nonisolated package enum SportCardRules {
    package enum Select: Equatable {
        /// On a channel now: its preferred channel.
        case watch
        /// Not started (or on air only later): the record page.
        case record
        /// To come with no listing yet (#234): the record page's "Record when it's listed".
        case recordWhenListed
        /// Finished, with a recording of it that plays.
        case playRecording(Int)
        /// Finished, its recording still going (finishing late) and watchable while it records: from its start, never
        /// near its live edge (the coverage after the game: a spoiler).
        case playRecordingFromStart(Int)
        case none
    }

    /// The hold menu's sections ("Make this the hero" is the page's own, beside these).
    package struct Hold: Equatable {
        /// "Watch another channel" (the channel picker): live on more than one channel name now (a name's other
        /// qualities are not another channel, D-65).
        package var watchAnother = false
        /// The RECORD section.
        package var record = false
        /// "Remind me": before the preferred channel's airing.
        package var remind = false
        /// Anything of its own to show (a finished game's has nothing).
        package var offersAnything: Bool { watchAnother || record || remind }
    }

    package static func select(_ game: SportsGame, now: Date, recordings: [Recording]) -> Select {
        if game.terminal { return finished(gameId: game.id, recordings: recordings) }
        if SportFrontText.isNextRound(game) { return .none }
        guard let event = SportFrontText.event(game) else {
            return SportFutureRecord.offer(game, now: now) != nil ? .recordWhenListed : .none
        }
        return select(event, now: now)
    }

    /// PigTV#652: a game past its start that no channel lists, or whose broadcast has ended: nothing to watch, and Record
    /// needs a start still to come.
    package static func startedUnlisted(_ game: SportsGame, now: Date) -> Bool {
        !game.terminal && !SportFrontText.isNextRound(game) && game.start <= now.timeIntervalSince1970 * 1000
            && (SportFrontText.event(game).map { select($0, now: now) == .none } ?? true)
    }
    package static let startedUnlistedWords = "There is no channel to watch this game on right now."

    /// Validation (cricket tour chips): what a finished game's press from a fresh lookup did: played, no recording of it
    /// in the fresh list, or the lookup failed.
    package enum FinishedResult: Equatable, Sendable { case played, noRecording, failed }

    /// The result of a fresh lookup's choice (nil: the lookup failed).
    package static func finishedResult(_ choice: Select?) -> FinishedResult {
        switch choice {
        case nil: .failed
        case .playRecording?, .playRecordingFromStart?: .played
        default: .noRecording
        }
    }

    /// A finished game (by its C-R card id): its recording, else nothing; never its channels, which may still air the
    /// coverage after it (a spoiler).
    package static func finished(gameId: String?, recordings: [Recording]) -> Select {
        guard let gameId, let found = recording(ofGameId: gameId, in: recordings) else { return .none }
        return found.live ? .playRecordingFromStart(found.recording.id) : .playRecording(found.recording.id)
    }

    /// A game known by its event that may already be over (an F1 session, #345 review): finished, its recording by
    /// `gameId` or nothing, with no hold menu; else the event's rule.
    package static func select(_ event: SportEvent, finished done: Bool, gameId: String?, now: Date, recordings: [Recording]) -> Select {
        done ? finished(gameId: gameId, recordings: recordings) : select(event, now: now)
    }

    package static func hold(_ event: SportEvent, finished done: Bool, now: Date) -> Hold {
        done ? Hold() : hold(event, now: now)
    }

    /// maroge1990/PigTV#384 (Codex sign-off of Apple 319, medium): a game watched on one event and recorded on another (an
    /// F1 session in a live overrun: `F1PageText.event(_:in:now:)` stretches the window of a channel with no airing times,
    /// while recording keeps the session's own airing). Whether it is live, and Watch another channel, come from
    /// `watching`; the RECORD section (and Remind me, before it airs) from `recording`.
    package static func hold(watching: SportEvent, recording: SportEvent, finished done: Bool, now: Date) -> Hold {
        guard !done else { return Hold() }
        let airing = hold(recording, now: now)
        guard let live = playable(watching, now: now) else { return airing }
        return Hold(watchAnother: ChannelGrouping.group(live).count > 1, record: airing.record)
    }

    /// `SportCardMenu`'s sections: with a `watchEvent` (#384), watched on it and recorded on the menu's event; else
    /// `hold(game:event:now:)`.
    package static func menuHold(game: SportsGame?, event: SportEvent?, watchEvent: SportEvent?, now: Date) -> Hold {
        if let watchEvent, let shown = menuEvent(game: game, event: event) {
            return hold(watching: watchEvent, recording: shown, finished: false, now: now)
        }
        return hold(game: game, event: event, now: now)
    }

    /// A game known only by its event (a fixture with no C-R card): the same rule.
    package static func select(_ event: SportEvent, now: Date) -> Select {
        guard event.best != nil else { return .none }
        if playable(event, now: now) != nil { return .watch }
        return SportFrontText.recordChoices(event, now: now).isEmpty ? .none : .record
    }

    /// Live: the event with only its channels airing it now (any of them, not only the best), best first; nil when none
    /// does. Select plays its first.
    package static func playable(_ event: SportEvent, now: Date) -> SportEvent? {
        let onAir = WatchOn.onAir(event, now: now)
        return onAir.channels.isEmpty ? nil : onAir
    }

    /// The event a card's hold menu acts on: its C-R card's, else the page's own event for it (#345 review: a fixture
    /// whose card has no channel yet while the fixture's event has one); nil once over, or with neither.
    package static func menuEvent(game: SportsGame?, event: SportEvent?) -> SportEvent? {
        if let game, game.terminal { return nil }
        return game.flatMap { SportFrontText.event($0) } ?? event
    }

    /// A card pressed with the page's own event for it decides on that event (its channels) when the card has no
    /// channel yet and the event has one; the card's game still goes with the recording (its id, #345 review).
    package static func usesPageEvent(card: SportsGame, event: SportEvent?) -> Bool {
        !card.terminal && SportFrontText.event(card) == nil && event?.best != nil
    }

    /// The hold menu of a card that may come with the page's own event for it (`menuEvent`).
    package static func hold(game: SportsGame?, event: SportEvent?, now: Date) -> Hold {
        if let game, game.terminal || SportFrontText.event(game) != nil || event == nil { return hold(game, now: now) }
        return event.map { hold($0, now: now) } ?? Hold()
    }

    package static func hold(_ game: SportsGame, now: Date) -> Hold {
        guard !game.terminal, !SportFrontText.isNextRound(game) else { return Hold() }
        guard let event = SportFrontText.event(game) else {
            return Hold(record: SportFutureRecord.offer(game, now: now) != nil)
        }
        return hold(event, now: now)
    }

    package static func hold(_ event: SportEvent, now: Date) -> Hold {
        guard let best = event.best else { return Hold() }
        let record = !SportFrontText.recordChoices(event, now: now).isEmpty
        if let live = playable(event, now: now) {
            return Hold(watchAnother: ChannelGrouping.group(live).count > 1, record: record)
        }
        return Hold(record: record, remind: event.start(on: best) > now)
    }

    /// The recording of a finished game to play (`Recording.gameId`), in the server contract's order: a whole finished
    /// one (the Recordings list's rule, `playLabel`; the longest, then the earliest start); else one still recording
    /// (finishing late) that can be watched while it records (`live`, from its start); else a partial finished one (the
    /// longest); else nil.
    package static func recording(of game: SportsGame, in recordings: [Recording]) -> (recording: Recording, live: Bool)? {
        recording(ofGameId: game.id, in: recordings)
    }

    package static func recording(ofGameId gameId: String, in recordings: [Recording]) -> (recording: Recording, live: Bool)? {
        let mine = recordings.filter { $0.gameId == gameId }
        let first: (Recording, Recording) -> Bool = { a, b in
            let length = (a.duration_sec ?? 0, b.duration_sec ?? 0)
            if length.0 != length.1 { return length.0 > length.1 }
            let start = (a.started_at ?? .infinity, b.started_at ?? .infinity)
            if start.0 != start.1 { return start.0 < start.1 }
            return a.id < b.id
        }
        let finished = mine.filter { $0.playLabel != nil }
        if let whole = finished.filter({ ($0.is_partial ?? 0) == 0 }).min(by: first) { return (whole, false) }
        if let going = mine.filter(\.canWatchFromStart).min(by: { ($0.started_at ?? .infinity, $0.id) < ($1.started_at ?? .infinity, $1.id) }) {
            return (going, true)
        }
        if let partial = finished.min(by: first) { return (partial, false) }
        return nil
    }
}

/// D-43 (1 Nov): the Apple TV front page's layout, from the answer. Pure (tests `SportFrontLayoutTests`). Everything keeps
/// the server's order (C-R since 0427: the account's order, anything playing now first); nothing is re-sorted here.
nonisolated package enum SportFrontLayout {
    /// A sport's rails under one header ("Football ›"): its leagues' rails in the server's order.
    package struct Section: Equatable, Identifiable, Sendable {
        package let sport: String
        package let rails: [SportFront.Rail]
        package var id: String { sport }

        package init(sport: String, rails: [SportFront.Rail]) {
            self.sport = sport
            self.rails = rails
        }
    }

    /// One section per sport that has a rail with a game, in the order its first rail comes (rails put the leagues
    /// with a game on now first); a rail whose ids match no card counts as no rail.
    package static func sections(_ front: SportFront) -> [Section] {
        var order: [String] = []
        var rails: [String: [SportFront.Rail]] = [:]
        for rail in front.rails where !front.games(in: rail).isEmpty {
            let sport = sport(of: rail.league, railSport: rail.sport, in: front)
            if rails[sport] == nil { order.append(sport) }
            rails[sport, default: []].append(rail)
        }
        return order.map { Section(sport: $0, rails: rails[$0] ?? []) }
    }

    /// Every followed sport once, in the order of `sports[]` (then any only a rail names).
    package static func sports(_ front: SportFront) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for name in front.sports.map(\.sportName) + front.rails.map({ sport(of: $0.league, railSport: $0.sport, in: front) })
        where seen.insert(name).inserted {
            out.append(name)
        }
        return out
    }

    /// Mark (9 Dec 2026, round 50): a sport whose CATALOGUE has exactly one league is titled by that league's pill name
    /// ("NFL", not "American football"; "UFC" for combat); a sport with several (golf's tours, motorsport, football) keeps
    /// its own name, however many of them are followed — as the web does. The sport page, its full-list screen, the
    /// front's chips and section titles, on every platform.
    package static func sportTitle(_ sport: String, in front: SportFront? = nil, labels: [String: String] = [:]) -> String {
        if let title = clientTitles[sport] { return title }
        guard let league = oneLeagueSports[sport] else { return sport }
        return SportLabels.label(league, in: labels)
    }

    /// The catalogue's sports with a single league. Mirrors server/services/sportCatalog.js (CATALOG): keep the two in
    /// step when a league is added there. The app reads `sports/catalog` only when follows are on, so the list lives here.
    package static let oneLeagueSports: [String: String] = [
        "American football": "NFL", "Ice hockey": "NHL", "Baseball": "MLB", "Combat": "UFC", "Netball": "Super Netball"
    ]

    /// TestFlight 504 (Mark): sports the app titles by a short name of its own though the catalogue lists several leagues
    /// ("Australian football" holds AFL and AFLW; the chip and heading read "AFL").
    package static let clientTitles: [String: String] = ["Australian football": "AFL"]

    /// The sport a league belongs to: the rail's own, else its `sports[]` entry's, else the league itself.
    /// D1 (build 2, server 1017; the server's Codex review): the server's `sections` decide the page when present and
    /// none is a "fill" (1017+ never fills): an empty list then means no sections (the quiet state) and More sports is
    /// the server's `more`, never rebuilt from the cards. An older server's filled list keeps the old behaviour.
    package static func serverDecides(_ front: SportFront) -> Bool {
        guard let sections = front.sections else { return false }
        return !sections.contains { $0.reason == "fill" }
    }

    package static func sport(of league: String, railSport: String? = nil, in front: SportFront) -> String {
        railSport ?? front.sports.first { $0.league == league }?.sport ?? league
    }

    /// A section header's line: "EPL · 2 live", "F1 · Mon 7:00 am" (its leagues, then live or the next start).
    package static func headerLine(_ section: Section, in front: SportFront, now: Date, labels: [String: String] = [:],
                           calendar: Calendar = .current) -> String {
        let leagues = section.rails.map(\.league).filter { $0 != section.sport }.map { SportLabels.label($0, in: labels) }
        let entries = front.sports.filter { $0.sportName == section.sport }
        let live = entries.reduce(0) { $0 + $1.live }
        var parts = leagues.isEmpty ? [] : [leagues.joined(separator: ", ")]
        if live > 0 {
            parts.append("\(live) live")
        } else if let next = entries.compactMap(\.next).map(\.start).min() {
            parts.append(SportFrontText.when(SportFrontText.date(next), now: now, calendar: calendar))
        }
        return parts.joined(separator: " · ")
    }

    /// An "Also in your sports" button's line: the next start when the server has one, else nothing.
    package static func alsoLine(_ sport: String, in front: SportFront, now: Date, calendar: Calendar = .current) -> String? {
        front.sports.filter { $0.sportName == sport }.compactMap(\.next).map(\.start).min()
            .map { SportFrontText.when(SportFrontText.date($0), now: now, calendar: calendar) }
    }

    /// The other side of a two-sided game, when the follow is one of them.
    package static func opponent(of follow: SportFront.Follow, in game: SportsGame) -> String? {
        guard game.competitors.count == 2, let mine = followedSide(game, names: [follow.name]) else { return nil }
        return game.competitors[1 - mine].name
    }

    /// Every competitor that is a followed team (both, when the account follows both sides).
    package static func followedSides(_ game: SportsGame, names: [String]) -> [Int] {
        // #249: the server's own match when it sends one; names only for an older server.
        if let sides = game.followedSides { return sides.filter { game.competitors.indices.contains($0) } }
        return game.competitors.indices.filter { matches(game.competitors[$0].name, names: names) }
    }

    /// The sides a game card stars. #279 (Apple 202): on the television a followed card has no outline, so a followed
    /// two-sided game whose followed side cannot be told (a server before 0493 sends no `followedSides`, and the follow
    /// matched an alias the names here miss) stars its first line rather than nothing. Touch keeps its outline instead.
    package static func cardStars(_ game: SportsGame, names: [String], firstWhenUnknown: Bool) -> (sides: [Int], unknown: Bool) {
        guard game.followed == true else { return ([], false) }
        let sides = followedSides(game, names: names)
        guard sides.isEmpty, firstWhenUnknown, !game.competitors.isEmpty else { return (sides, false) }
        return ([0], true)
    }

    private static func matches(_ competitor: String, names: [String]) -> Bool {
        let name = competitor.lowercased()
        return names.map { $0.lowercased() }.contains { $0 == name || $0.hasSuffix(" " + name) || name.hasSuffix(" " + $0) }
    }

    /// Which competitor is a followed team (its name or the follow's, either ending the other: "Packers" in "Green Bay
    /// Packers"), for the card's star; nil when none matches.
    package static func followedSide(_ game: SportsGame, names: [String]) -> Int? {
        // #249: a name that matches decides (a follow's own side when both are followed); else the server's match
        // ("ARI" never ends "Arizona Cardinals"), but only when it names one side: with both followed it cannot say which
        // is this follow's (176 Codex round 1, high: Record from SEA's card would have offered ARI's rule).
        if let byName = game.competitors.firstIndex(where: { matches($0.name, names: names) }) { return byName }
        let sides = (game.followedSides ?? []).filter { game.competitors.indices.contains($0) }
        return sides.count == 1 ? sides[0] : nil
    }

    /// The hero's words in the banner. `hidden`: spoiler-free (the answer's or the preference): no score, no situation.
    /// `labels`: the catalogue's league labels (D-43: "PREMIER LEAGUE", not "EPL"); a followed name is "YOUR DRIVER",
    /// "Your player", "Your fighter" or "Your team" by sport.
    package static func hero(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date, labels: [String: String] = [:],
                     calendar: Calendar = .current) -> SportBannerHero {
        let drawn = SportFrontText.drawn(game, in: front, hidden: hidden)
        let sport = sport(of: game.league, in: front)
        let league = SportLabels.label(game.league, in: labels)
        var kicker = [drawn.kicker]
        if sport.caseInsensitiveCompare(game.league) != .orderedSame && sport.caseInsensitiveCompare(league) != .orderedSame {
            kicker.append(sport)
        }
        kicker.append(league)
        if game.followed == true { kicker.append(SportLabels.yours(sport: sport)) }
        var line: [String] = []
        if let scores = drawn.scores, scores.count == 2 { line.append(scores.joined(separator: "–")) }
        if let situation = drawn.situation { line.append(situation) }
        if game.status == "scheduled" {
            let when = game.isOnAir ? SportFrontText.onAirLine(game, calendar: calendar)
                : SportFrontText.startLine(game, now: now, calendar: calendar)
            line.append(game.session.map { "\($0) · \(when)" } ?? when)
        }
        if !SportFrontText.isNextRound(game) {
            line.append(game.channels.first?.name ?? (game.terminal ? game.availabilityLabel : "No TV listing found"))
        }
        return SportBannerHero(kicker: kicker.joined(separator: " · "), live: SportFrontText.showsLive(game),
                               title: game.title, line: line.joined(separator: " · "),
                               liveWord: game.isOnAir ? "On air" : "Live")
    }
}
