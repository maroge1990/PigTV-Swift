import SwiftUI
import Combine
import PigBase

// D-44 (batch 6, R5-Settings-*): Settings is a menu beside its page. On the Apple TV and the iPad (regular width) the
// system split view holds the menu in its sidebar and the chosen page beside it; on the iPhone (compact width) the menu is
// a list whose rows push their pages. Diagnostics (the Top Shelf) is on the Apple TV only.

/// One page of Settings, in the menu's order.
nonisolated package enum SettingsPage: String, CaseIterable, Hashable, Identifiable, Sendable {
    /// 1.16.0 (SPEC-sport-home.md, Mock 8): no Recording item; a team's Record all games is in Settings › Sport's team
    /// pop-up.
    /// C-AD: `notifications` on the iPhone and iPad, where the server can send alerts.
    case sport, tvGuide, notifications, account, appearance, labs, diagnostics, about
    package var id: String { rawValue }

    package var title: String {
        switch self {
        case .sport: "Sport"
        case .tvGuide: "TV Guide"
        case .notifications: "Notifications"
        case .account: "Account"
        case .appearance: "Appearance"
        case .labs: "Labs"
        case .diagnostics: "Diagnostics"
        case .about: "About"
        }
    }

    package var systemImage: String {
        switch self {
        case .sport: "sportscourt"
        case .tvGuide: "calendar"
        case .notifications: "bell"
        case .account: "person.crop.circle"
        case .appearance: "circle.lefthalf.filled"
        case .labs: "flask"
        case .diagnostics: "waveform.path.ecg"
        case .about: "info.circle"
        }
    }
}
