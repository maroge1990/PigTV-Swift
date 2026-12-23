import SwiftUI

package enum DetailMetrics {
    #if os(tvOS)
    /// Round 53 (R53TvProgramme): the hero x 80–1206, "Later on" from x 1270.
    package static let tvHeroWidth: CGFloat = 1126
    package static let tvColumnGap: CGFloat = 64
    package static let pageWidth: CGFloat = .infinity
    package static let readingWidth: CGFloat = 1100
    package static let heroPadding: CGFloat = 52
    package static let logo = CGSize(width: 208, height: 117)
    package static let smallLogo = CGSize(width: 104, height: 58)
    package static let timeColumn: CGFloat = 170
    package static let spacing: CGFloat = PigSpacing.xl
    package static let radius = PigRadius.hero
    #else
    package static let pageWidth: CGFloat = 820
    package static let readingWidth: CGFloat = 680
    package static let heroPadding: CGFloat = 20
    package static let logo = CGSize(width: 112, height: 63)
    package static let smallLogo = CGSize(width: 72, height: 40)
    package static let timeColumn: CGFloat = 84
    package static let spacing: CGFloat = PigSpacing.xl
    package static let radius = PigRadius.hero
    #endif
}

extension Notification.Name {
    /// #14: close every detail page, so the player can present (AppModel.playOverCovers).
    package static let pigCloseCovers = Notification.Name("PigTV.closeCovers")
}

extension GuideProgramme {
    /// "8:30 – 10:00 pm".
    nonisolated package var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
    /// "1 h 30 min", "45 min".
    nonisolated package var durationText: String { DetailText.duration(end.timeIntervalSince(start)) }
}

nonisolated package enum DetailText {
    /// "1 h 30 min", "45 min", "2 h".
    package static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    /// "Today", "Tomorrow", else "Saturday 27 September", all in the calendar's time zone.
    package static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
