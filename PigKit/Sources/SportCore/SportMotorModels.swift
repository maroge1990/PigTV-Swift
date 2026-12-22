import Foundation
import PigBase

// D-43 (1 Nov, mock-ups V2-Motor-1 and V2-Motor-4): the Motorsport page's leagues under the banner. Formula 1 (C-P):
// the weekend's sessions as tiles plus a circuit-stats tile, then the starting grid (or the last race) and the drivers'
// and constructors' standings side by side, ten each; spoiler-free (and while the account's choice is not known yet)
// hides the session results, the grid and the standings. MotoGP and Supercars (C-R cards only): their sessions or
// weekend cards in the same tile row, nothing else. IndyCar and NASCAR (C-V `race`): the entry list (alphabetical), the
// last winner and the next race; no standings and no running order. Pure (tests `SportMotorTests`).

nonisolated package enum SportMotorText {
    /// #345 review: an F1 session is over (`F1PageText.finished`: the server's live wins, its done is over, a scheduled
    /// one past its end); its tile then plays only its recording, never a channel still airing the coverage after it.
    package static func finished(_ session: F1Session, now: Date) -> Bool { F1PageText.finished(session, now: now) }

    /// The session's C-R card id (the one a recording of it carries). #347: the session's own `card`, whether or not the
    /// front page still has it; from an older server (no `card`), the front's F1 card for the same session, by name and
    /// start (within an hour), else nil.
    package static func gameId(_ session: F1Session, in front: SportFront?) -> String? {
        if let card = session.card { return card }
        return front?.games.first { game in
            game.league == "F1" && game.session?.caseInsensitiveCompare(session.name) == .orderedSame
                && abs(game.start - session.startTime) <= 3_600_000
        }?.id
    }

    package struct Tile: Equatable, Identifiable, Sendable {
        package enum State: Equatable, Sendable { case live, next, done, later }
        /// The session's id ("practice 1", "race").
        package var id: String
        package var title: String
        package var when: Date
        package var state: State
        /// "Fastest · Leclerc", "Pole · Antonelli", "Winner · Norris"; "Finished" with spoilers hidden; "On now" live;
        /// "On air · starts 3:10 pm" while the coverage is on before the session (#203).
        package var line: String?
        /// The live pill's word: "Live", or "On air" before the session (#203: the live dot, never as live).
        package var liveWord: String = "Live"

        package init(
            id: String,
            title: String,
            when: Date,
            state: State,
            line: String? = nil,
            liveWord: String = "Live"
        ) {
            self.id = id
            self.title = title
            self.when = when
            self.state = state
            self.line = line
            self.liveWord = liveWord
        }
    }

    /// A session's name short enough to sit beside its LIVE or NEXT pill on a narrow tile: "Practice 1" → "FP1",
    /// "Qualifying" → "Quali", "Sprint Qualifying" / "Sprint Shootout" → "Sprint Quali"; others as they are.
    package static func shortTitle(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("practice "), let n = lower.split(separator: " ").last, n.count == 1 { return "FP\(n)" }
        if lower.hasPrefix("free practice "), let n = lower.split(separator: " ").last, n.count == 1 { return "FP\(n)" }
        if lower == "sprint qualifying" || lower == "sprint shootout" { return "Sprint Quali" }
        if lower == "qualifying" { return "Quali" }
        return name
    }

    /// A session's start on two lines, so a narrow tile never cuts it: "Thu 10 Dec" and "2:40 pm".
    package static func whenLines(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> (day: String, time: String) {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        let day = formatter.string(from: date).replacingOccurrences(of: ",", with: "")
        let time = DateFormatter()
        time.locale = locale
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.setLocalizedDateFormatFromTemplate("jmm")
        return (day, time.string(from: date))
    }

    /// The weekend's sessions as tiles, in order (five on a weekend; six on a sprint weekend's older shape).
    package static func tiles(_ weekend: F1Weekend, now: Date, spoilerFree: Bool) -> [Tile] {
        weekend.sessions.map { session in
            switch F1PageText.pill(session, in: weekend, now: now, spoilerFree: spoilerFree) {
            case .live: return Tile(id: session.id, title: session.name, when: session.start, state: .live, line: "On now")
            case .onAir:
                return Tile(id: session.id, title: session.name, when: session.start, state: .live,
                            line: F1PageText.onAirLine(session), liveWord: "On air")
            case .next: return Tile(id: session.id, title: session.name, when: session.start, state: .next, line: nil)
            case .done(let text): return Tile(id: session.id, title: session.name, when: session.start, state: .done, line: text)
            case .none: return Tile(id: session.id, title: session.name, when: session.start, state: .later, line: nil)
            }
        }
    }

    package struct ListRow: Equatable, Sendable {
        package var pos: Int
        package var name: String
        /// The team (grid and drivers), else nil.
        package var detail: String?
        package var teamColor: String?
        package var points: String?
        package var followed: Bool
    }

    package struct Lists: Equatable, Sendable {
        /// "Starting grid", "Last race · Mexico City GP"; nil without results.
        package var gridTitle: String?
        package var grid: [ListRow]
        package var drivers: [ListRow]
        package var constructors: [ListRow]
        /// Spoiler-free (or the choice not known yet): every list is hidden.
        package var hidden: Bool
    }

    /// The three lists, ten rows each. `followed`: the account's followed drivers (exact names, any case).
    package static func lists(_ page: F1Page, followed: [String], spoilerFree: Bool) -> Lists {
        let wanted = Set(followed.map { $0.lowercased() })
        let grid = (page.results?.rows ?? []).prefix(10).map {
            ListRow(pos: $0.pos, name: $0.driver, detail: $0.team, teamColor: $0.teamColor, points: nil,
                    followed: wanted.contains($0.driver.lowercased()))
        }
        let drivers = (page.standings?.drivers ?? []).prefix(10).map {
            ListRow(pos: $0.pos, name: $0.name, detail: $0.team, teamColor: $0.teamColor, points: F1PageText.points($0.points),
                    followed: wanted.contains($0.name.lowercased()))
        }
        let constructors = (page.standings?.constructors ?? []).prefix(10).map {
            ListRow(pos: $0.pos, name: $0.name, detail: nil, teamColor: $0.teamColor, points: F1PageText.points($0.points),
                    followed: false)
        }
        let title = page.results.map { $0.kind == "grid" ? "Starting grid" : $0.title }
        guard !spoilerFree else {
            return Lists(gridTitle: title, grid: [], drivers: [], constructors: [], hidden: true)
        }
        return Lists(gridTitle: title, grid: Array(grid), drivers: Array(drivers), constructors: Array(constructors),
                     hidden: false)
    }

    /// The account's followed F1 drivers: the sport's names (C-U, under any of its leagues) and the older single follow.
    package static func followedDrivers(_ preferences: SportPagePreferences) -> [String] {
        var out = preferences.teams["F1"] ?? []
        if let one = preferences.f1Following, !out.contains(one) { out.append(one) }
        return out
    }

    /// MotoGP and Supercars, whose feeds have only C-R cards: the league's cards in start order, at most six.
    package static func cardTiles(_ games: [SportsGame]) -> [SportsGame] {
        Array(games.sorted { $0.start < $1.start }.prefix(6))
    }

    /// "Mon 9 Nov · 7:00 am".
    package static func nextLine(_ next: SportEventsPage.Next?) -> String? {
        guard let start = next?.start else { return nil }
        return F1PageText.when(SportFrontText.date(start))
    }
}
