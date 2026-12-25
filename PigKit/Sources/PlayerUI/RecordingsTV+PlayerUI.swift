import SwiftUI
import PigBase
import SportCore

// What a recording's row says and shows (its Sport game, status, date, mark and monograms), pure (RecordingsTVTests):
// Recorded on the Apple TV and iPad, and the player, draw from it. Named for round 53's Apple TV tab, where it began.

nonisolated package enum RecordingsTV {
    /// The Sport game a recording is of: the one it links to (#345 `gameId`), else a loaded game whose two competitors
    /// are the title's two sides.
    package static func game(for item: Recording, in games: [SportsGame]) -> SportsGame? {
        game(for: item, in: games, names: names(games))
    }

    /// #619: each game's competitors' names, ready to compare: made once for many recordings.
    package static func names(_ games: [SportsGame]) -> [[RecordingTeams.Name]] {
        games.map { $0.competitors.map { RecordingTeams.Name($0.name) } }
    }

    /// `names`: `names(games)`.
    package static func game(for item: Recording, in games: [SportsGame], names: @autoclosure () -> [[RecordingTeams.Name]]) -> SportsGame? {
        if let id = item.gameId, let linked = games.first(where: { $0.id == id }) { return linked }
        guard let (a, b) = RecordingTeams.sides(item.title) else { return nil }
        let one = RecordingTeams.Name(a), two = RecordingTeams.Name(b)
        return zip(games, names()).first { game, names in
            guard game.competitors.count == 2,
                  let first = names.firstIndex(where: { RecordingTeams.same($0, one) }),
                  let second = names.firstIndex(where: { RecordingTeams.same($0, two) }) else { return false }
            return game.competitors[first].id != game.competitors[second].id
        }?.0
    }

    /// The league the row names (R53: "Premier League"), when the recording's game is known.
    package static func league(_ item: Recording, games: [SportsGame]) -> String? { game(for: item, in: games)?.league }

    /// Sport or a show: the server's sport metadata first (a game link, or a loaded game it is of); "A v B" in the
    /// title only as the fallback.
    package static func isSport(_ item: Recording, games: [SportsGame] = []) -> Bool {
        item.gameId != nil || game(for: item, in: games) != nil || RecordingTeams.sides(item.title) != nil
    }

    /// The row's status column: its first line (strong) and its second (grey): the league when known (R53), else the
    /// channel.
    package static func status(_ item: Recording, progress: RecordingProgress, league: String? = nil, now: Date,
                       calendar: Calendar = .current) -> (String, String?) {
        let channel = league ?? item.channel_name
        let day = item.started.map { date(of: $0, now: now, calendar: calendar) }
        if item.status == "recording" { return (RecordingsHome.recordingWord, channel) }
        if item.isPreparingForPlayback { return ("Preparing", channel) }
        if progress.watched { return ("Watched", day) }
        return (day ?? channel ?? "Recorded", day == nil ? nil : channel)
    }

    /// "Today", "Yesterday", else "Fri 4 Dec".
    package static func date(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return GuideDayStrip.date(date, calendar: calendar)
    }

    /// The row's mark (N9: top-right): filled while it records and when not yet watched, half when partly watched,
    /// none once watched.
    package static func mark(_ item: Recording, progress: RecordingProgress) -> PigRecordingState? {
        if item.status == "recording" { return .recording }
        if progress.watched { return nil }
        return progress.fraction == nil ? .recorded : .partlyWatched
    }

    /// A team's monogram disc: its first three letters.
    package static func monogram(_ name: String) -> String {
        String(name.filter { $0.isLetter }.prefix(3)).uppercased()
    }
}
