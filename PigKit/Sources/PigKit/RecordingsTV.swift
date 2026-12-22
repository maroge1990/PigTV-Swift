import SwiftUI

// What a recording's row says and shows (its Sport game, status, date, mark and monograms), pure (RecordingsTVTests):
// Recorded on the Apple TV and iPad, and the player, draw from it. Named for round 53's Apple TV tab, where it began.

nonisolated enum RecordingsTV {
    /// The Sport game a recording is of: the one it links to (#345 `gameId`), else a loaded game whose two competitors
    /// are the title's two sides.
    static func game(for item: Recording, in games: [SportsGame]) -> SportsGame? {
        if let id = item.gameId, let linked = games.first(where: { $0.id == id }) { return linked }
        guard let (a, b) = RecordingTeams.sides(item.title) else { return nil }
        return games.first { game in
            guard game.competitors.count == 2,
                  let first = game.competitors.first(where: { RecordingTeams.same($0.name, a) }),
                  let second = game.competitors.first(where: { RecordingTeams.same($0.name, b) }) else { return false }
            return first.id != second.id
        }
    }

    /// The league the row names (R53: "Premier League"), when the recording's game is known.
    static func league(_ item: Recording, games: [SportsGame]) -> String? { game(for: item, in: games)?.league }

    /// Sport or a show: the server's sport metadata first (a game link, or a loaded game it is of); "A v B" in the
    /// title only as the fallback.
    static func isSport(_ item: Recording, games: [SportsGame] = []) -> Bool {
        item.gameId != nil || game(for: item, in: games) != nil || RecordingTeams.sides(item.title) != nil
    }

    /// The row's status column: its first line (strong) and its second (grey): the league when known (R53), else the
    /// channel.
    static func status(_ item: Recording, progress: RecordingProgress, league: String? = nil, now: Date,
                       calendar: Calendar = .current) -> (String, String?) {
        let channel = league ?? item.channel_name
        let day = item.started.map { date(of: $0, now: now, calendar: calendar) }
        if item.status == "recording" { return (RecordingsHome.recordingWord, channel) }
        if item.isPreparingForPlayback { return ("Preparing", channel) }
        if progress.watched { return ("Watched", day) }
        return (day ?? channel ?? "Recorded", day == nil ? nil : channel)
    }

    /// "Today", "Yesterday", else "Fri 4 Dec".
    static func date(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return GuideDayStrip.date(date, calendar: calendar)
    }

    /// The row's mark (N9: top-right): filled while it records and when not yet watched, half when partly watched,
    /// none once watched.
    static func mark(_ item: Recording, progress: RecordingProgress) -> PigRecordingState? {
        if item.status == "recording" { return .recording }
        if progress.watched { return nil }
        return progress.fraction == nil ? .recorded : .partlyWatched
    }

    /// A team's monogram disc: its first three letters.
    static func monogram(_ name: String) -> String {
        String(name.filter { $0.isLetter }.prefix(3)).uppercased()
    }
}

/// Sizes (R53TvRecordings, in points).
enum RecordingsTVMetrics {
    static let comingUpWidth: CGFloat = 570
    static let comingUpRowHeight: CGFloat = 84
}

#if os(tvOS)

/// "All N recordings ›", "All N scheduled ›".
struct RecordingsTVAllRow: View {
    let title: String
    let height: CGFloat
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: PigType.cardTitle, weight: .semibold)).pigFigures()
                    .foregroundStyle(Color.pigSecondary)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: PigType.secondary, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: .clear))
        .accessibilityIdentifier(identifier)
    }
}

#endif
