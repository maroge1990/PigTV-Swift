import Foundation

/// 1.12.0 (item 12, Q5 A + Q5b C): a followed team's row in Settings › Sport is the switch for "record every game".
/// Disc and name, then the rose recording mark (filled = records every game, ring = not). Select (a tap on iPad) toggles
/// it; Unfollow is hold Select (touch and hold, a swipe, or the context menu on iPad). No buttons on the row and no ★
/// (the page is already the followed-teams list). Pure, so the rules are tested without SwiftUI (SportTeamRowTests).
nonisolated struct SportTeamRow: Equatable, Sendable {
    let name: String
    /// The rules can be read and written for this sport (not people, not offline fixtures without rules).
    let records: Bool
    /// "Record every game" is on for the team.
    let on: Bool
    /// The account can change follows.
    let canEdit: Bool
    /// A rule change for this team is in flight.
    let busy: Bool
    /// "(set by Name)" when another person set the rule, else "".
    let by: String

    /// What a press of the row does.
    enum Action: Equatable, Sendable {
        /// Send the existing team-rule change: On (`.enable`/`.add`) or Off (asks first, then deletes).
        case setRecording(on: Bool)
        case none
    }

    /// Select (tap): flips record every game. Nothing while busy, read-only, or where rules do not apply.
    var select: Action { records && canEdit && !busy ? .setRecording(on: !on) : .none }

    /// Hold Select (touch and hold, swipe, context menu): whether Unfollow is offered.
    var canUnfollow: Bool { canEdit }

    /// The row's controls: it is the control. No buttons on it, no ★.
    static let buttonTitles: [String] = []
    static let showsStar = false

    /// The rose mark's shape: filled when it records every game, a ring when not; nil where it does not apply.
    enum Mark: Equatable, Sendable { case filled, ring }
    var mark: Mark? { records ? (on ? .filled : .ring) : nil }

    /// VoiceOver: the row is a toggle, valued On / Off, named for what it does.
    var accessibilityLabel: String { records ? "\(name), Records every game\(by)" : name }
    var accessibilityValue: String? { records ? (on ? "On" : "Off") : nil }
    static let unfollowActionName = "Unfollow"

    /// Codex R1 #9: where the row is the switch. Q5b C is "Apple TV and iPad"; the iPhone keeps its row from before
    /// 1.12.0 (the name with ★ and an Unfollow button, then a Record every game toggle).
    static func isSwitch(isPad: Bool) -> Bool {
        #if os(tvOS)
        true
        #else
        isPad
        #endif
    }

    /// 1.12.0 (Codex R2 #12, Q5b C): whether the Settings › Sport overview's followed names (`FollowedNames`) carry a ★:
    /// the iPhone only, as its team row. The Apple TV and the iPad show no ★ anywhere in Settings › Sport.
    static func overviewShowsStar(isPad: Bool) -> Bool { !isSwitch(isPad: isPad) }
}
