import Foundation
import PigBase

/// C-O is a complete server-projected delayed state. Never tick its game clocks locally.
nonisolated package struct SportsPreferences: Codable, Equatable, Sendable {
  package var avoidSpoilers: Bool
  package var scoreDelaySeconds: Int
  package var revision: Int
}

/// The one answer to "is a game under way" (polling, liveness): `live`, `break` (half-time and the like) and `suspended`
/// (play stopped, expected to resume). Sites that choose what to DRAW for a status keep their own words.
nonisolated package enum SportStatus {
  package static let underWayStatuses: Set<String> = ["live", "break", "suspended"]
  package static func underWay(_ status: String) -> Bool { underWayStatuses.contains(status) }
}
