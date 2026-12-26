import SwiftUI
import PigBase
import SportCore

/// The badge's sizes, words and colour, pure (`SportFrontBannersTests`).
package enum SportRowTile {
    #if os(tvOS)
    package static let badgeHeight: CGFloat = 34
    package static let badgeText: CGFloat = 19
    package static let badgePadding: CGFloat = 10
    package static let badgeRadius: CGFloat = 8
    #else
    package static let badgeHeight: CGFloat = 22
    package static let badgeText: CGFloat = 12
    package static let badgePadding: CGFloat = 6
    package static let badgeRadius: CGFloat = 5
    #endif

    /// The badge's words: a cricket match's format ("TEST", "ODI", "T20"), else a short league code, else the league's
    /// initials.
    nonisolated package static func badge(_ game: SportsGame) -> String {
        if let format = game.format?.lowercased(), SportFrontBannerRules.internationalCricket.contains(game.league)
            || game.league.localizedCaseInsensitiveContains("cricket") {
            switch format {
            case "test", "first-class": return "TEST"
            case "odi", "list-a": return "ODI"
            case "t20", "t20i": return "T20"
            default: break
            }
        }
        if let known = shortLeagues[game.league] { return known }
        if game.league.count <= 5 { return game.league.uppercased() }
        let initials = game.league.split(whereSeparator: { $0 == " " || $0 == "-" }).compactMap(\.first).map { String($0) }
        return String(initials.joined().uppercased().prefix(4))
    }

    nonisolated package static let shortLeagues: [String: String] = ["Champions League": "UCL", "Europa League": "UEL", "A-League": "ALM",
                                                 "Big Bash": "BBL", "Six Nations": "6N", "Super Rugby": "SR",
                                                 "Rugby World Cup": "RWC", "Cricket": "INTL", "Women's Cricket": "INTL"]

    /// The colour of the sport button the game's sport has below the row (its first league's), so badge and button match.
    nonisolated package static func badgeColorName(_ game: SportsGame, in front: SportFront) -> String {
        let sport = front.sports.first { $0.league == game.league }?.sportName ?? game.league
        let league = front.sports.first { $0.sportName == sport }?.league ?? front.sections?.first { $0.sport == sport }?.leagues.first
            ?? front.more?.first { $0.sport == sport }?.leagues.first
        return SportFrontText.leagueColorName(league ?? game.league)
    }
}
