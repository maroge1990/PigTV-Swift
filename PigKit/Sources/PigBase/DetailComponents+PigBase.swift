import SwiftUI

enum DetailMetrics {
    #if os(tvOS)
    /// Round 53 (R53TvProgramme): the hero x 80–1206, "Later on" from x 1270.
    static let tvHeroWidth: CGFloat = 1126
    static let tvColumnGap: CGFloat = 64
    static let pageWidth: CGFloat = .infinity
    static let readingWidth: CGFloat = 1100
    static let heroPadding: CGFloat = 52
    static let logo = CGSize(width: 208, height: 117)
    static let smallLogo = CGSize(width: 104, height: 58)
    static let timeColumn: CGFloat = 170
    static let spacing: CGFloat = PigSpacing.xl
    static let radius = PigRadius.hero
    #else
    static let pageWidth: CGFloat = 820
    static let readingWidth: CGFloat = 680
    static let heroPadding: CGFloat = 20
    static let logo = CGSize(width: 112, height: 63)
    static let smallLogo = CGSize(width: 72, height: 40)
    static let timeColumn: CGFloat = 84
    static let spacing: CGFloat = PigSpacing.xl
    static let radius = PigRadius.hero
    #endif
}

extension Notification.Name {
    /// #14: close every detail page, so the player can present (AppModel.playOverCovers).
    static let pigCloseCovers = Notification.Name("PigTV.closeCovers")
}

extension GuideProgramme {
    /// "8:30 – 10:00 pm".
    nonisolated var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
    /// "1 h 30 min", "45 min".
    nonisolated var durationText: String { DetailText.duration(end.timeIntervalSince(start)) }
}

nonisolated enum DetailText {
    /// "1 h 30 min", "45 min", "2 h".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    /// "Today", "Tomorrow", else "Saturday 27 September".
    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
