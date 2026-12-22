import SwiftUI
import PigBase
import SportCore


/// Round 53 (R53TvProgramme): the TV programme page's words and its "Later on" list. Pure (ProgrammeLaterOnTests).
nonisolated package enum ProgrammeLaterOn {
    /// Six rows under "Later on <channel>".
    package static let count = 6

    /// The programmes after this one on the channel, the next six, one per start (a guide can list a slot twice).
    package static func programmes(after programme: GuideProgramme, in programmes: [GuideProgramme]) -> ArraySlice<GuideProgramme> {
        var seen = Set<Double>()
        return programmes.filter { $0.startTime >= programme.endTime }.sorted { $0.startTime < $1.startTime }
            .filter { seen.insert($0.startTime).inserted }.prefix(count)
    }

    /// "Today · 7:30 pm · set to record", "On now", "Ended".
    package static func kicker(_ programme: GuideProgramme, now: Date, live: Bool, scheduled: Bool, calendar: Calendar = .current) -> String {
        let lead: [String]
        if live { lead = ["On now"] }
        else if programme.end <= now { lead = ["Ended"] }
        else { lead = [DetailText.day(programme.start, now: now), GuideDayStrip.time(programme.start, calendar: calendar)] }
        return (lead + (scheduled && programme.end > now ? ["set to record"] : [])).joined(separator: " · ")
    }

    /// "Ends 9:45 pm · 2 h 15 min".
    package static func meta(_ programme: GuideProgramme, calendar: Calendar = .current) -> String {
        "Ends \(GuideDayStrip.time(programme.end, calendar: calendar)) · \(programme.durationText)"
    }
}
