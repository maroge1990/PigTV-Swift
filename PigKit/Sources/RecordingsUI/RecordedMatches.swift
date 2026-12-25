import PigBase
import PlayerUI
import SportCore

/// #619: what the Recordings pages work out of a recording or a booking from the Sport data loaded (its game, its teams, its
/// league), kept between draws. The Apple TV's page draws again at every move of the remote, and matching two hundred
/// recordings with the games takes longer than a frame. Each row's answer is worked out once, and again only when that row,
/// the Sport data or the leagues' names change. Not observed: the page that owns it is drawn again by what it reads.
@MainActor
final class RecordedMatches<Item: Identifiable & Equatable, Value> {
    private var front: SportFront?
    private var labels: [String: String] = [:]
    private var entries: [Item.ID: (item: Item, value: Value)] = [:]
    private var keptKnown: [RecordTeam]?
    private var keptNames: [[RecordingTeams.Name]]?
    /// How many answers were worked out (tests).
    private(set) var worked = 0

    /// The Sport data the answers are for: another one drops them all. Unchanged, the arrays share their storage, so the
    /// comparison ends at once.
    func use(front: SportFront?, labels: [String: String]) {
        guard front != self.front || labels != self.labels else { return }
        self.front = front
        self.labels = labels
        keptKnown = nil
        keptNames = nil
        entries = [:]
    }

    /// Every team the Sport data has a logo for (`RecordingTeams.known`).
    var known: [RecordTeam] {
        if let keptKnown { return keptKnown }
        let all = RecordingTeams.known(games: front?.games ?? [], follows: front?.follows ?? [])
        keptKnown = all
        return all
    }

    /// Its games' names, ready to compare (`RecordingsTV.names`).
    var names: [[RecordingTeams.Name]] {
        if let keptNames { return keptNames }
        let all = RecordingsTV.names(front?.games ?? [])
        keptNames = all
        return all
    }

    /// `item`'s answer: the one kept, or `make`'s.
    func value(_ item: Item, _ make: (Item) -> Value) -> Value {
        if let kept = entries[item.id], kept.item == item { return kept.value }
        let value = make(item)
        worked += 1
        #if DEBUG
        RecordedPageMatches.workedForTesting += 1
        #endif
        entries[item.id] = (item, value)
        return value
    }

    /// These are listed now: once most of the answers kept are of others, those go.
    func keep(_ items: [Item]) {
        guard entries.count > 2 * items.count + 32 else { return }
        let ids = Set(items.map(\.id))
        entries = entries.filter { ids.contains($0.key) }
    }
}

/// A recording as the Sport data loaded knows it: what the library filters and groups by, and its game.
struct RecordedMatch {
    let facts: RecordedRules.Facts
    let game: SportsGame?

    /// `names`: the front page's games' (`RecordingsTV.names`), made once for all the recordings.
    static func make(_ item: Recording, front: SportFront?, labels: [String: String], names: [[RecordingTeams.Name]]) -> RecordedMatch {
        let games = front?.games ?? []
        let follows = front?.follows.map(\.name) ?? []
        let game = RecordingsTV.game(for: item, in: games, names: names)
        // Its teams' names only, so no logos are looked up; from its own game, as every other was tried for `game`. (A
        // linked game without two sides says nothing of the title's, so there the others are tried.)
        let candidates = game.map { $0.competitors.count == 2 ? [$0] : games } ?? []
        let teams = RecordingTeams.match(item, games: candidates)?.map(\.name) ?? []
        // #460: the recording's own league and sport (server 3.15.0) once the front page no longer has its game.
        let own = RecordedRules.ownLeague(item)
        let league = game?.league ?? own.league
        var facts = RecordedRules.Facts()
        facts.isSport = item.gameId != nil || game != nil || RecordingTeams.sides(item.title) != nil || own.league != nil || own.sport != nil
        facts.league = league.map { SportLabels.label($0, in: labels) }
        facts.sport = RecordedRules.sport(league: league, own: own.sport, front: front) // #460 Codex R1
        facts.teams = teams
        facts.followed = game?.followed == true
            || teams.contains { team in follows.contains { RecordingTeams.same(team, $0) || RecordingTeams.same($0, team) } }
        return RecordedMatch(facts: facts, game: game)
    }
}

/// The Recordings page's: its recordings (the library's, and those that failed), what their pop-ups' headers show, their
/// cards, and its missed bookings.
@MainActor
final class RecordedPageMatches {
    let recordings = RecordedMatches<Recording, RecordedMatch>()
    let looks = RecordedMatches<Recording, RecordedLook>()
    let cards = RecordedMatches<RecordedRules.Tile, RecordedRules.HubCard>()
    let bookings = RecordedMatches<ScheduledRecording, BookingLook>()

    #if DEBUG
    /// Every page's draws, and the answers they worked out (tests: a draw that changes nothing works nothing out).
    static var drawsForTesting = 0
    static var workedForTesting = 0
    #endif

    func use(front: SportFront?, labels: [String: String]) {
        #if DEBUG
        Self.drawsForTesting += 1
        #endif
        recordings.use(front: front, labels: labels)
        looks.use(front: front, labels: labels)
        cards.use(front: front, labels: labels)
        bookings.use(front: front, labels: labels)
    }
}
