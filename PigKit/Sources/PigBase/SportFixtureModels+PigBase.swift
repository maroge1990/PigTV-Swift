import Foundation

nonisolated enum FixtureText {
    /// Only same-server logo-cache paths (as `cachedLogo`).
    static func cached(_ logo: String?) -> String? {
        logo.flatMap { $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil }
    }
}
