import Foundation
import PigBase

/// 1.12.0 (item 12, Q5 A + Q5b C): a followed team's row in Settings › Sport is the switch for "record every game".
/// Disc and name, then the rose recording mark (filled = records every game, ring = not). Select (a tap on iPad) toggles
/// it; Unfollow is hold Select (touch and hold, a swipe, or the context menu on iPad). No buttons on the row and no ★
/// (the page is already the followed-teams list). Pure, so the rules are tested without SwiftUI (SportTeamRowTests).
nonisolated package struct SportTeamRow: Equatable, Sendable {
    package let name: String
    /// The rules can be read and written for this sport (not people, not offline fixtures without rules).
    package let records: Bool
    /// "Record every game" is on for the team.
    package let on: Bool
    /// The account can change follows.
    package let canEdit: Bool
    /// A rule change for this team is in flight.
    package let busy: Bool
    /// "(set by Name)" when another person set the rule, else "".
    package let by: String

    /// What a press of the row does.
    package enum Action: Equatable, Sendable {
        /// Send the existing team-rule change: On (`.enable`/`.add`) or Off (asks first, then deletes).
        case setRecording(on: Bool)
        case none
    }

    /// Select (tap): flips record every game. Nothing while busy, read-only, or where rules do not apply.
    package var select: Action { records && canEdit && !busy ? .setRecording(on: !on) : .none }

    /// Hold Select (touch and hold, swipe, context menu): whether Unfollow is offered.
    package var canUnfollow: Bool { canEdit }

    /// The row's controls: it is the control. No buttons on it, no ★.
    package static let buttonTitles: [String] = []
    package static let showsStar = false

    /// The rose mark's shape: filled when it records every game, a ring when not; nil where it does not apply.
    package enum Mark: Equatable, Sendable { case filled, ring }
    package var mark: Mark? { records ? (on ? .filled : .ring) : nil }

    /// VoiceOver: the row is a toggle, valued On / Off, named for what it does.
    package var accessibilityLabel: String { records ? "\(name), Records every game\(by)" : name }
    package var accessibilityValue: String? { records ? (on ? "On" : "Off") : nil }
    package static let unfollowActionName = "Unfollow"

    /// Codex R1 #9: where the row is the switch. Q5b C is "Apple TV and iPad"; the iPhone keeps its row from before
    /// 1.12.0 (the name with ★ and an Unfollow button, then a Record every game toggle).
    package static func isSwitch(isPad: Bool) -> Bool {
        #if os(tvOS)
        true
        #else
        isPad
        #endif
    }

    /// 1.12.0 (Codex R2 #12, Q5b C): whether the Settings › Sport overview's followed names (`FollowedNames`) carry a ★:
    /// the iPhone only, as its team row. The Apple TV and the iPad show no ★ anywhere in Settings › Sport.
    package static func overviewShowsStar(isPad: Bool) -> Bool { !isSwitch(isPad: isPad) }

    package init(name: String, records: Bool, on: Bool, canEdit: Bool, busy: Bool, by: String) {
        self.name = name
        self.records = records
        self.on = on
        self.canEdit = canEdit
        self.busy = busy
        self.by = by
    }
}
