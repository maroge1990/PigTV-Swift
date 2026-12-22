import Foundation
import PigBase
import SportCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What the cards say (P2, P3).
nonisolated package enum PadPlayerCard {
    /// P3: the live sport card has no Next; the general card keeps "Next …" on its progress row.
    package static func showsNext(sport: Bool) -> Bool { !sport }

    /// P2: the Live games circle: how many other games are live (the one playing is not counted).
    package static func liveGamesCircle(otherLiveGames: Int) -> String { "\(max(0, otherLiveGames))" }

    /// P2: the Quality circle: the quality playing now (4K, HD or SD): the picture's decoded height, else the server's
    /// measure of the channel, else the channel's name ("… UHD", "… 4K", "… HD"); a dash before any is known.
    package static func qualityCircle(measured: MeasuredQuality?, channelName: String, decodedHeight: CGFloat) -> String {
        // Codex 1.10.0: what is decoding beats the server's measure and the name ("Fox Sports 4K" playing 720p says HD).
        let height = max(0, decodedHeight)
        if height >= 2000 { return "4K" }
        if height >= 700 { return "HD" }
        if height > 0 { return "SD" }
        if let label = measured?.known?.label { return word(label) }
        return nameQuality(channelName) ?? "–"
    }

    /// P2: what a Quality row says about its feed: its quality, in more detail than the circle ("4K · 50 fps", "HD 1080",
    /// "HD 720", "SD"), else what the name says, else nothing. (Commentary is not known to the app yet: nothing is said.)
    /// 1.12.1 (#399 item 9): the server label for the feed (`server`) before the name, as the Record pop-up list reads it.
    package static func feedDetail(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String) -> String? {
        FeedQualityLabel.quality(measured: measured, server: server, channelName: channelName)
    }

    /// 1.11.1 (items 15, 16): a row of the player's Channel list: the channel's name alone (no number), the programme on now
    /// as its sub text.
    package static func channelListRow(channelName: String, programme: String?) -> (title: String, detail: String?) {
        (channelName, programme)
    }

    /// 1.11.1 (items 15, 16): a row of the Quality list: the quality is the main line ("4K · 50 fps", "HD 1080"; "Quality
    /// unknown" when nothing says), the channel's name (no number) the sub text.
    package static func qualityListRow(quality: String?, channelName: String) -> (title: String, detail: String?) {
        (quality ?? FeedQualityLabel.unknown, channelName)
    }

    /// #464 (live-switcher-rows B): a row of the Live games list, as the Apple TV switcher's game peek: the home side's
    /// badge, "short name score short name" (`PlayerGames.switcherScore`: "v" while a score is withheld), the away side's
    /// badge; the league alone under it (no channel). A game without two sides (a race) has its title and no badges.
    package struct GameListRow: Equatable, Sendable {
        package let title: String
        package let detail: String
        package let home: PlayerGame.Side?
        package let away: PlayerGame.Side?
    }

    package static func gameListRow(_ game: PlayerGame) -> GameListRow {
        guard let sides = game.sides, sides.count == 2 else {
            return GameListRow(title: game.title, detail: game.league, home: nil, away: nil)
        }
        let title = "\(sides[0].switcherName) \(PlayerGames.switcherScore(sides)) \(sides[1].switcherName)"
        return GameListRow(title: title, detail: game.league, home: sides[0], away: sides[1])
    }

    package static func word(_ label: MeasuredQuality.Label) -> String {
        switch label {
        case .uhd: return "4K"
        case .fhd, .hd: return "HD"
        case .sd: return "SD"
        }
    }

    /// The quality a channel's name gives ("Fox Sports 4K", "Kayo UHD", "Seven HD"), as a word: nil when it says none.
    package static func nameQuality(_ name: String) -> String? { FeedQualityLabel.nameQuality(name) }

    /// P2: the Live games list: every live game but the one playing (`PlayerGames.switcherGames`, the TV's L4).
    package static func liveGames(_ games: [PlayerGame], playing: Int?) -> [PlayerGame] {
        PlayerGames.switcherGames(games, playing: playing)
    }

    /// P5: a name too long at 20 bold (scaled to 0.85) shows the short name ("Eagles").
    package static let nameScale: CGFloat = 0.85
}
