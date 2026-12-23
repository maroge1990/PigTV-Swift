import Foundation
import PigBase

// The iPhone's TV Guide (iPhone design spec, sections 3 and 4; Mark, 22 Dec 2026): upright, a card for each channel with
// what is on now and next; sideways, the iPad's grid and day buttons at the phone's sizes. The day buttons' rules are the
// iPad's (`GuidePadDays`), a tap's and a hold's too (`GuideTapRule`).

/// The sideways page: one band, then the grid from the leading safe edge to the screen's trailing edge.
nonisolated package struct GuidePhoneLayout: Equatable, Sendable {
    package static let bandHeight: Double = 40
    package static let bandTop: Double = 14
    package static let bandGap: Double = 10
    /// The time header, then the rows.
    package static let headerHeight: Double = 28
    package static let gridTop: Double = 58
    package static let margin: Double = 16
    package static let logoWidth: Double = 84
    package static let cellHeight: Double = 46
    package static let gap: Double = 6
    package static var rowPitch: Double { cellHeight + gap }
    package static var channelColumn: Double { logoWidth + gap }
    package static let headingHeight: Double = 28
    package static let titleSize: Double = 15
    package static let lineSize: Double = 13
    package static let buttonSize: Double = 15
    /// What shows between the logo column and the trailing safe edge.
    package static let span: TimeInterval = 2 * 3600

    /// The safe area's edges, or the page's margin on a phone without them.
    package let leading: Double
    package let trailing: Double
    package let categoryWidth: Double
    package let daysWidth: Double
    package let gridWidth: Double
    package let gridHeight: Double
    /// The whole timeline's: it runs on past the two hours to the screen's edge, where it fades.
    package let visibleDuration: TimeInterval

    /// `width` and `height` are the whole screen's; `leading` and `trailing` its safe area's.
    package static func make(width: Double, height: Double, leading: Double, trailing: Double) -> GuidePhoneLayout {
        let left = max(margin, leading), right = max(margin, trailing)
        let band = max(0, width - left - right)
        let category = min(210, (band * 0.32).rounded())
        let timeline = max(1, width - left - channelColumn)
        return GuidePhoneLayout(leading: left, trailing: right, categoryWidth: category,
                                daysWidth: max(0, band - category - bandGap),
                                gridWidth: max(0, width - left), gridHeight: max(0, height - gridTop),
                                visibleDuration: span * timeline / max(1, timeline - right))
    }

    /// Whole rows on screen under the time header.
    package var rowsShown: Int { Int(((gridHeight - Self.headerHeight + Self.gap) / Self.rowPitch).rounded(.down)) }
}

/// The upright list's card for one channel.
nonisolated package enum GuidePhoneRowMetrics {
    package static let margin: CGFloat = 16
    package static let height: CGFloat = 88
    package static let gap: CGFloat = 8
    package static let padding: CGFloat = 12
    package static let logo = CGSize(width: 66, height: 46)
    package static let name: CGFloat = 13
    package static let title: CGFloat = 17
    package static let progress: CGFloat = 4
    /// The Category button over the list.
    package static let category: CGFloat = 44
    /// Its chevron, this much smaller than its words.
    package static let chevronLess: CGFloat = 3
}

/// The chosen category's words on the iPhone's button and list.
nonisolated package enum GuidePhoneWords {
    package static let all = "All channels"
    package static let category = "Category"
    package static let editCategories = "Edit categories\u{2026}"
    /// The programme sheet's status once the guide has moved or dropped it.
    package static let gone = "No longer in the guide"

    package static func category(id: String, title: String) -> String { id == "all" ? all : title }
}

/// The programme an open sheet is about, as the loaded guide has it now. Pure.
nonisolated package enum GuideAiring {
    /// The same programme in the same slot, or moved to overlap it (the nearest start). nil: something else has its slot, or
    /// the loaded guide covers it without it. Where the guide has not loaded, the one the sheet opened with.
    package static func current(_ opened: GuideProgramme, in programmes: [GuideProgramme]) -> GuideProgramme? {
        let found = programmes.filter { same($0, opened) && $0.startTime < opened.endTime && opened.startTime < $0.endTime }
            .min { abs($0.startTime - opened.startTime) < abs($1.startTime - opened.startTime) }
        if let found { return found }
        let replaced = programmes.contains { !same($0, opened) && $0.startTime < opened.endTime && opened.startTime < $0.endTime }
        let covered = programmes.contains { $0.startTime <= opened.startTime } && programmes.contains { $0.endTime >= opened.endTime }
        return replaced || covered ? nil : opened
    }

    /// Another episode of the series is another programme: by its number, else by its title, when the guide has both.
    private static func same(_ one: GuideProgramme, _ other: GuideProgramme) -> Bool {
        guard one.title == other.title else { return false }
        if let a = one.episode, let b = other.episode { return a == b }
        if let a = one.subtitle, let b = other.subtitle { return a == b }
        return true
    }
}

/// What the iPhone's upright Guide lists: always what is on now. Pure.
nonisolated package enum GuidePhoneList: Equatable, Sendable {
    case channels, loading, failed

    /// `window`: where the loaded guide begins; `rows`: where the guide the listed rows came from did (a large one is
    /// filtered after it loads). Later than now it is another day's, left from the sideways grid: today's is on its way, or
    /// did not come (`stale`).
    package static func shows(window: Date, rows: Date, now: Date, stale: Bool) -> GuidePhoneList {
        guard max(window, rows) > now else { return .channels }
        return stale ? .failed : .loading
    }
}
