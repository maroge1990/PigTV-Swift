import SwiftUI
import GuideCore
import PigBase

// D-44 (Apple 110, #57's Apple half, R5-Search-*), D-66: Search, pushed on the TV Guide's NavigationStack, or opened by any tab's magnifier (the app-level page, `AppSearchHost`). Search asks the
// server's index (`LibrarySearchRunner`: teams, games, programmes, channels, recordings), grouped in that order, four rows
// a group then "Show all"; an older server (404) is searched through the loaded guide as before (channels by name,
// programmes in the next 24 hours by title), off the main actor. Before typing: this device's recent searches.
// 1.12.0 (Codex R1 #9): item 11's removal is the Apple TV's only; touch keeps the day and hour panel beside Search (a day,
// an hour, then its button moves the grid there), as before 1.12.0.

/// The search over the loaded guide. Pure; tested (GuidePagesTests).
nonisolated package enum GuideSearch {
    package struct Results: Equatable, Sendable {
        package var channels: [GuideChannel] = []
        package var programmes: [GuideSearchHit] = []
        package static func == (a: Results, b: Results) -> Bool {
            a.channels.map(\.id) == b.channels.map(\.id) && a.programmes == b.programmes
        }
    }

    /// The window programmes are searched in.
    package static let horizon: TimeInterval = 24 * 3600

    /// Channels whose name contains `query` (each listing once, by its stable identity), and programmes whose title
    /// contains it that have not ended and start within the next 24 hours, soonest first. Two letters at least.
    package static func run(_ query: String, in guide: [GuideChannel], now: Date, channelLimit: Int = 12,
                    programmeLimit: Int = 60) -> Results {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return Results() }
        var seen = Set<String>()
        // #372: divider channels (the Guide's section headings) are neither found nor searched.
        let guide = GuideHeading.playable(guide)
        let channels = guide.filter { $0.name.localizedStandardContains(text) && seen.insert($0.identityKey).inserted }
        let until = now.addingTimeInterval(horizon)
        var hits: [GuideSearchHit] = []
        for channel in guide {
            for programme in GuideNavigation.ordered(channel.programmes)
            where programme.end > now && programme.start < until && programme.title.localizedStandardContains(text) {
                hits.append(GuideSearchHit(channel: channel, programme: programme))
            }
        }
        hits.sort { ($0.programme.startTime, $0.channel.name) < ($1.programme.startTime, $1.channel.name) }
        return Results(channels: Array(channels.prefix(channelLimit)), programmes: Array(hits.prefix(programmeLimit)))
    }
}
