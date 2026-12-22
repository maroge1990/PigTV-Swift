import SwiftUI
import PigBase
import SportCore

extension GuideProgramme {
    /// "8:30 – 10:00 pm".
    nonisolated package var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
    /// "1 h 30 min", "45 min".
    nonisolated package var durationText: String { DetailText.duration(end.timeIntervalSince(start)) }
}
