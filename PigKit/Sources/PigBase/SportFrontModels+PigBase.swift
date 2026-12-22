import Foundation

/// What the front page says. Pure.
nonisolated package enum SportFrontText {
    /// The empty state's help: Settings › Sport when the server has per-account follows (C-U), else the web app.
    package static func followHelp(settings: Bool) -> String {
        settings
            ? "Choose the sports, leagues and teams you follow in Settings › Sport. They appear here on every device."
            : "Choose the sports, teams and drivers you follow in the PigTV web app, under Settings › Sport."
    }
}
