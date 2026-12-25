import SwiftUI
import PigBase
import PlayerCore
import SportCore

/// #334 (D-67): one live game in the player's list, as drawn. Pure (`PlayerGames`, tests `PlayerGamesTests`).
nonisolated package struct PlayerGame: Equatable, Identifiable, Sendable {
    package struct Side: Equatable, Sendable {
        package let name: String
        /// The competitor's abbreviation, else the first three letters of its name in capitals.
        package let code: String
        /// A same-server logo path, or nil (the monogram disc).
        package let logo: String?
        /// Nil: no score drawn (hidden, recording, no scores feed, or none sent).
        package let score: String?
        /// L1 (live switcher, 14 Dec 2026): the TV switcher's name, ESPN's short name ("Eagles"), else the abbreviation,
        /// else the name (`SportsGame.Competitor.switcherName`).
        package var shortName: String? = nil
        /// L1: this side has the ball (NFL, the served `situation.possession`, while play is on).
        package var possession = false

        /// The name the TV switcher's rows draw.
        package var switcherName: String { shortName ?? name }

        package init(
            name: String,
            code: String,
            logo: String?,
            score: String?,
            shortName: String? = nil,
            possession: Bool = false
        ) {
            self.name = name
            self.code = code
            self.logo = logo
            self.score = score
            self.shortName = shortName
            self.possession = possession
        }
    }

    package let game: SportsGame
    package let league: String
    /// Where the game is up to ("Q4 0:17", "2nd half 67'", "On air · starts 3:10 pm", "LIVE").
    package let clock: String
    /// Both competitors in the server's order; nil for a game without two (a race): its title and clock only.
    package let sides: [Side]?
    /// The household has a schedule for it: no score is drawn (D-66). The mark comes from `recordingStatus`.
    package let recording: Bool
    /// S1, N7 (D-85): under way (the red dot and red clock); false for coverage on air before play (grey, no dot).
    package var live: Bool = true
    /// S4: the sides the household follows (the follow tint and a star after the name).
    package var followedSides: [Int] = []
    /// The channel it plays on now (the status column's detail: "League · channel"): the playable airing's, not the
    /// first listed (Codex review of 465, finding 5).
    package var channel: String? = nil
    /// Codex review of 465 (finding 3): the schedule's status ("scheduled", "waiting", "recording", "completed"); the mark
    /// and the spoken words come from it: a ring when set, the words while waiting, filled only while it captures.
    package var recordingStatus: String? = nil
    /// L2: the competition badge, as on the Sport home tiles (`SportRowTile.badge`, `badgeColorName`); nil: none.
    package var badge: String? = nil
    package var badgeColor: String? = nil

    package var id: String { game.id }

    /// The rose mark in the row's corner, from the schedule's status.
    package var recordingMark: PigRecordingState? { PigScheduleMark.state(status: recordingStatus) }
    /// What the row says about its recording ("Set to record", "Waiting to record", "Recording").
    package var recordingWords: String? { PigScheduleMark.words(status: recordingStatus) }

    /// Q7 C (D-85): the status column: the clock (red with the dot while live), then "League · channel", or
    /// "League · Watching" for the game playing.
    package func status(playing: Bool) -> SportSkeletonStatus {
        SportSkeletonStatus(text: Self.statusText(clock, live: live), tone: live ? .live : .upcoming,
                            detail: Self.statusDetail(league: league, channel: channel, playing: playing))
    }

    /// Codex review of 478 (finding E): a waiting schedule says so above the sides ("Waiting to record"), so the status
    /// column keeps the channel that will play the game.
    package var waitingLine: String? { recordingStatus == "waiting" ? PigScheduleMark.waitingWords : nil }

    /// The status column's first line. Codex review of 465 (finding 6): the column is 124 pt on touch, so coverage on air
    /// before play says "Starts 3:10 pm" (it was "On air · starts 3:10 pm", clipped); N2: the Sport fallback word in
    /// sentence case.
    package static func statusText(_ clock: String, live: Bool) -> String {
        if clock.caseInsensitiveCompare("live") == .orderedSame { return "Live" }
        guard !live, let range = clock.range(of: "starts ", options: .caseInsensitive) else { return clock }
        let rest = clock[range.upperBound...]
        return "Starts \(rest)"
    }

    /// The status column's detail. "Watching" leads for the game playing, so a truncated line never loses it (finding 6);
    /// otherwise the league and the channel it plays on, also while its schedule waits (that is `waitingLine`, Codex
    /// review of 478, finding E).
    package static func statusDetail(league: String, channel: String?, playing: Bool) -> String {
        if playing { return ["Watching", league].joined(separator: " · ") }
        return [league, channel].compactMap { $0 }.joined(separator: " · ")
    }
    package var title: String { game.title }
}

/// #334 (D-67): a live play started from Sport lists the live games instead of the channels: the Sport front page's
/// games that are under way (live, at a break, suspended) or on air before play, with a channel to play them on,
/// followed games first, each group in the answer's order. Scores follow D-66: hidden when the household hides them
/// (or the preference is unknown), when the game is being recorded, without the scores feed, or when the server sent
/// none (fail closed).
nonisolated package enum PlayerGames {
    package static let header = "Live games"
    package static let channelsHeader = "Channels"
    package static let noOthers = "No other games live"

    /// A game picked from the list is no longer on air on its channel.
    package static func notOnAir(_ title: String) -> String { "\(title) isn’t on air now" }

    /// `hidden`: the screen's decision (`SportSpoilers.hidden`, from the account's preference); the answer's own switch
    /// still hides here. `labels`: the catalogue's league names.
    /// `now`: a game none of whose channels airs it now (a cached answer) is left out (`SportFrontText.playable`, #345:
    /// any channel on air, not only the preferred one).
    /// `sportOrder` (Codex review of 465, finding 7; rule 48): the server's sport order (`sportOrder`), leagues or sports
    /// in the household's order. Within the followed group and the rest, games take that order; ties and older servers
    /// (nil) keep the feed's order. The production callers (`current`, `TopShelfGames`) pass
    /// the answer's `SportFront.sportOrder`.
    package static func list(_ front: SportFront?, hidden: Bool, labels: [String: String] = [:], sportOrder: [String]? = nil,
                     calendar: Calendar = .current, now: Date = Date()) -> [PlayerGame] {
        guard let front else { return [] }
        let live = front.games.filter {
            SportFrontText.inLiveNow($0, at: front.now) && !$0.channels.isEmpty && SportFrontText.playable($0, at: now) != nil
        }
        let sportOf = Dictionary(front.sports.map { ($0.league, $0.sportName) }, uniquingKeysWith: { first, _ in first })
        let ordered = ordered(live.filter { $0.followed == true }, sportOrder: sportOrder, sportOf: sportOf)
            + ordered(live.filter { $0.followed != true }, sportOrder: sportOrder, sportOf: sportOf)
        let withheld = SportSpoilers.hidden(preference: hidden, answer: front.spoilerFree, page: false)
        return ordered.map { row($0, in: front, hidden: withheld, labels: labels, calendar: calendar, now: now) }
    }

    /// Rule 48: the games in the server's sport order (by league, else the league's sport), stable: the feed's order for
    /// ties and for games the order does not name (after those it does).
    package static func ordered(_ games: [SportsGame], sportOrder: [String]?, sportOf: [String: String] = [:]) -> [SportsGame] {
        guard let sportOrder, !sportOrder.isEmpty else { return games }
        func rank(_ game: SportsGame) -> Int {
            if let index = sportOrder.firstIndex(of: game.league) { return index }
            if let sport = sportOf[game.league], let index = sportOrder.firstIndex(of: sport) { return index }
            return sportOrder.count
        }
        return games.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }

    package static func row(_ game: SportsGame, in front: SportFront, hidden: Bool, labels: [String: String] = [:],
                    calendar: Calendar = .current, now: Date = Date()) -> PlayerGame {
        let recording = game.recording != nil
        let withheld = hidden || recording
        let scores = SportFrontText.drawn(game, in: front, hidden: withheld).scores
        var sides: [PlayerGame.Side]?
        if game.competitors.count == 2, game.family != .motorsport {
            // Codex 1.6.2 round 1 (medium): who has the ball is a spoiler too: shown only with the scores.
            let holder = scores == nil ? nil : possession(game)
            sides = game.competitors.enumerated().map { index, team in
                PlayerGame.Side(name: team.name, code: code(team), logo: team.cachedLogo,
                                score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                shortName: team.switcherName, possession: holder != nil && team.id == holder)
            }
        }
        let followedSides = game.followedSides ?? []
        return PlayerGame(game: game, league: labels[game.league] ?? game.league,
                          clock: clock(game, in: front, hidden: withheld, calendar: calendar),
                          sides: sides, recording: recording, live: SportStatus.underWay(game.status),
                          followedSides: followedSides,
                          channel: SportFrontText.playable(game, at: now)?.channels.first?.name ?? game.channels.first?.name,
                          recordingStatus: game.recording.map { $0.status ?? "scheduled" },
                          badge: SportRowTile.badge(game), badgeColor: SportRowTile.badgeColorName(game, in: front))
    }

    /// Where the game is up to. L2: at a break, its served words ("Half", "End Q1", "HT"), else "Break": never the clock
    /// it stopped on ("Q2 0:00", photo 13 Dec 2026). 1.12.0 (fix 5): `SportFrontText.cardClock` (the Sport home tiles) does
    /// that itself now, so this is the same line.
    package static func clock(_ game: SportsGame, in front: SportFront, hidden: Bool, calendar: Calendar = .current) -> String {
        SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar)
    }

    /// L1: the competitor id with the ball: NFL, while play is on, from the served `situation.possession`.
    package static func possession(_ game: SportsGame) -> String? {
        guard game.family == .americanFootball, game.status == "live",
              let holder = game.situation?.possession, !holder.isEmpty else { return nil }
        return holder
    }

    /// L4 (live switcher, Mark 13 Dec 2026): the Apple TV's Live games rows: every live game but the one playing (the same
    /// match on its other channels is This game). The pill's count is `liveCount` of these.
    package static func switcherGames(_ games: [PlayerGame], playing: Int?) -> [PlayerGame] {
        guard let playing, games.indices.contains(playing) else { return games }
        let id = games[playing].id
        return games.filter { $0.id != id }
    }

    /// L4: the row Live games opens on: the game next to the one playing in list order (the one after it, or before it
    /// when it was last), with the one playing left out; the first when no game in the list is playing. Replaces K4 for
    /// Live games.
    package static func switcherOpeningRow(playing: Int?, count: Int) -> Int {
        guard let playing, count > 0 else { return 0 }
        return min(max(0, playing), count - 1)
    }

    /// The competitor's abbreviation, else the first three letters (or digits) of its name in capitals.
    package static func code(_ team: SportsGame.Competitor) -> String {
        SportTeamCode.code(name: team.name, abbreviation: team.abbreviation)
    }

    /// A badge without a logo shows the team code ("GB"), as the row does, not the name's initials ("GP").
    package static func monogram(_ side: PlayerGame.Side) -> String { side.code }

    /// L1 (the switcher's game peek), #464 (the iPad's Live games rows): "21 – 17" when the row draws both scores, else
    /// "v" (Scores off, a recording, none sent: D-66).
    package static func switcherScore(_ sides: [PlayerGame.Side]) -> String {
        guard sides.count == 2, let home = sides[0].score, let away = sides[1].score else { return PlayerRecordingScore.hiddenMark }
        return "\(home) – \(away)"
    }

    /// The row of the game playing: the event the play began with, else the game whose preferred channel is the one
    /// playing, else one that is on it at all.
    package static func playing(_ games: [PlayerGame], eventID: String?, channelID: String?) -> Int? {
        if let eventID, let index = games.firstIndex(where: { $0.id == eventID || SportFrontText.event($0.game)?.id == eventID }) {
            return index
        }
        guard let channelID else { return nil }
        return games.firstIndex { $0.game.channels.first?.id == channelID }
            ?? games.firstIndex { $0.game.channels.contains { $0.id == channelID } }
    }

    /// The section that lists the channels of the game playing ("Watch another channel" inside the player, #348).
    package static let gameChannelsHeader = "Other channels"

    /// #348: the channels of the game playing, as its C-I event lists them (best first), when it has more than one: the
    /// Other channels section. A play not from Sport, or a game on one channel, has none.
    @MainActor
    package static func gameChannels(sportPlay: SportPlay?, zapList: [Channel]) -> [Channel] {
        guard sportPlay != nil, zapList.count > 1 else { return [] }
        return zapList
    }

    /// The sections a play from Sport has somewhere to go in, in the order they are drawn (Mark, 8 Dec 2026: the game's
    /// other channels and the other live games are separate lists, no longer one list under two sub-headers): Other
    /// channels when the game is on more than one, Live games when a game other than the one playing is live.
    @MainActor
    package static func sections(_ games: [PlayerGame], playing: Int?, gameChannels: [Channel]) -> [PlayerListSection] {
        var result: [PlayerListSection] = []
        if games.indices.contains(where: { $0 != playing }) { result.append(.liveGames) }
        if gameChannels.count > 1 { result.append(.otherChannels) }
        return result
    }

    /// The section a list opens on: the one asked for when it has somewhere to go, else the other one; nil when
    /// neither has (the list stays closed and the player says `noOthers`).
    package static func openingSection(_ available: [PlayerListSection],
                               preferred: PlayerListSection = .liveGames) -> PlayerListSection? {
        available.contains(preferred) ? preferred : available.first
    }

    /// The TV's Left/Right in the open list: the section beside the open one in the heading's order (Live games, then
    /// Other channels), in the direction pressed, when it has somewhere to go; nil at the end or with nowhere to go.
    package static func neighbour(of current: PlayerListSection, step: Int,
                          in available: [PlayerListSection]) -> PlayerListSection? {
        let order = PlayerListSection.order
        guard let index = order.firstIndex(of: current) else { return nil }
        var next = index + step
        while order.indices.contains(next) {
            if available.contains(order[next]) { return order[next] }
            next += step
        }
        return nil
    }

    /// The TV heading's tabs: the sections with somewhere to go, and the open one even if it has emptied since it opened
    /// (Codex review of #373: the heading never hides the section shown or the one Left/Right still reaches).
    package static func tabs(open: PlayerListSection, available: [PlayerListSection]) -> [PlayerListSection] {
        PlayerListSection.order.filter { $0 == open || available.contains($0) }
    }

    /// The row a section opens on: Other channels on the channel playing, Live games on the game playing, else the first.
    @MainActor
    package static func openingRow(section: PlayerListSection, gameChannels: [Channel], playingChannel: String,
                           playingGame: Int?) -> Int {
        switch section {
        case .otherChannels: gameChannels.firstIndex { $0.id == playingChannel } ?? 0
        case .liveGames: playingGame ?? 0
        }
    }

    /// The heading's count: the games under way (coverage on air before play is not counted).
    package static func liveCount(_ games: [PlayerGame]) -> Int { games.filter(\.live).count }

    /// Q7 C (D-85): the open list's heading: "Live games · 3 live" (the count of games under way), else its title.
    package static func heading(_ section: PlayerListSection, live: Int?) -> String {
        guard section == .liveGames, let live, live > 0 else { return title(section) }
        return "\(header) · \(live) live"
    }

    /// The section's title (the panel's and the TV list's heading, the touch player's pill).
    package static func title(_ section: PlayerListSection) -> String {
        switch section {
        case .otherChannels: gameChannelsHeader
        case .liveGames: header
        }
    }
}

extension PlayerGames {
    /// The list from the models as they are now (the TV player's remote reads it at the moment of a press).
    @MainActor package static func current(front: SportFrontModel, preferences: HideScoresModel) -> [PlayerGame] {
        let hidden = SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: front.front?.spoilerFree, page: false)
        return list(front.front, hidden: hidden, labels: front.labels, sportOrder: front.front?.sportOrder)
    }
}

/// The seekable (live buffer) window in the player item's
/// seconds, for the touch scrub bar (build 31). Pure: position ↔ fraction
/// mapping and the behind-live readout, tested in `PlayerSharedTests`.
/// #7 (D-36, build 72): a live play starts without a fixed hold, which turned a new play's first delivery pause into a
/// ~26 s frozen picture, and builds the same hold by playing slightly slower (pitch kept) until it is
/// `PlayerSeekWindow.liveOffset` behind the edge; measured in the server's docs/evidence/2026-10-30-live-hold-variants.
nonisolated package enum LiveCatchUp {
    package static let slowRate: Float = 0.97
    /// The rate for a play `behind` seconds behind the live edge (not finite while unknown). A source that ends plays at 1.
    package static func rate(behind: Double, live: Bool) -> Float {
        guard live else { return 1 }
        return behind.isFinite && behind >= PlayerSeekWindow.liveOffset ? 1 : slowRate
    }
}

/// #37 (Mark, 30 Oct; C-W): a paused live play keeps its stream up to 30 minutes on the server. The
/// server keeps about 6 minutes of the channel, so a longer pause resumes at live, and past 30 minutes the stream has
/// gone and the play starts again at live. A warning 2 minutes before the end.
nonisolated package enum LivePause {
    package static let maxSeconds: TimeInterval = 30 * 60
    package static let warnSeconds: TimeInterval = 28 * 60
    /// The server's window (90 four-second pieces) less a margin.
    package static let windowSeconds: TimeInterval = 5 * 60 + 30

    package enum Resume: Equatable { case inPlace, toLive, again }

    /// PigTV #616. `placed`: how long ago the paused picture was put where it is, when the viewer has moved it since the
    /// pause. `rewound`: how much further behind live than usual (`PlayerSeekWindow.liveOffset`) it was then; the window has
    /// that much less left. Not at once: the window's start, which a scan or a scrub goes back to, is still in it then.
    package static func resume(after paused: TimeInterval, placed: TimeInterval? = nil, rewound: TimeInterval = 0) -> Resume {
        if paused >= maxSeconds { return .again }
        let placed = placed ?? paused
        return placed + (placed >= shortSeconds ? max(0, rewound) : 0) >= windowSeconds ? .toLive : .inPlace
    }
    private static let shortSeconds: TimeInterval = 10

    /// What the player says while paused, or nil.
    package static func notice(after paused: TimeInterval) -> String? {
        if paused >= maxSeconds { return "Paused for 30 minutes, so the stream was stopped. Play goes back to live." }
        if paused >= warnSeconds { return "Paused for 28 minutes: the stream stops in 2 minutes unless you play." }
        return nil
    }
}

/// Where a playing channel is in a list the player steps through.
package enum PlayerChannels {
    /// Its own listing, else (#646: the list was read since, in another order) the channel itself wherever it is now.
    package static func index(of channel: Channel, in list: [Channel]) -> Int? {
        list.firstIndex { $0.isSameListing(as: channel) } ?? list.firstIndex { $0.isSame(as: channel) }
    }

    /// Whether the row at `index` is the one that `channel`, playing, is marked on: one row, wherever the channel is now.
    package static func isPlaying(_ index: Int, in list: [Channel], playing channel: Channel) -> Bool {
        list.indices.contains(index) && list[index].isSame(as: channel)
            && (list[index].id == channel.id || Self.index(of: channel, in: list) == index)
    }
}
