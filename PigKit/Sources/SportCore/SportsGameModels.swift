import Foundation

/// C-O is a complete server-projected delayed state. Never tick its game clocks locally.
nonisolated struct SportsPreferences: Codable, Equatable, Sendable {
  var avoidSpoilers: Bool
  var scoreDelaySeconds: Int
  var revision: Int
}

/// The one answer to "is a game under way" (polling, liveness): `live`, `break` (half-time and the like) and `suspended`
/// (play stopped, expected to resume). Sites that choose what to DRAW for a status keep their own words.
nonisolated enum SportStatus {
  static let underWayStatuses: Set<String> = ["live", "break", "suspended"]
  static func underWay(_ status: String) -> Bool { underWayStatuses.contains(status) }
}
