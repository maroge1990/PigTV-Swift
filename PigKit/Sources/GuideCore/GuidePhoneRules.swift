import Foundation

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

    package static func category(id: String, title: String) -> String { id == "all" ? all : title }
}
