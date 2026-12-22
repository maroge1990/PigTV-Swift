import SwiftUI

// A4.4: iPhone (compact width) guide. A vertical "On now" list replaces the
// one-hour grid: logo, number, channel name, the programme on now with its
// progress, and what is next. Tap plays; the trailing info button opens the
// channel's schedule. Filters and search are GuideView's, unchanged.

/// One row's programme data, computed per visible row (the guide holds
/// ~18 000 channels, so nothing is precomputed for the whole list).
nonisolated package struct OnNowRow: Equatable, Sendable {
    package let current: GuideProgramme?
    package let next: GuideProgramme?
    /// 0…1 through `current` (0 without one).
    package let progress: Double

    package static func make(programmes: [GuideProgramme], now: Date) -> OnNowRow {
        let current = GuideNavigation.programme(in: programmes, at: now)
        let next = programmes
            .filter { $0.end > $0.start && $0.start >= (current?.end ?? now) }
            .min { $0.start < $1.start }
        var progress = 0.0
        if let current {
            let length = current.end.timeIntervalSince(current.start)
            progress = length > 0 ? min(1, max(0, now.timeIntervalSince(current.start) / length)) : 0
        }
        return OnNowRow(current: current, next: next, progress: progress)
    }

    package init(current: GuideProgramme?, next: GuideProgramme?, progress: Double) {
        self.current = current
        self.next = next
        self.progress = progress
    }
}
