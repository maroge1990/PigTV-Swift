import Foundation
import PigBase

// D-43 (1 Nov): what the hero and a kicker say, Foundation only so the contract checks compile them with the C-R models.

/// The hero's words, spoiler-free already applied.
nonisolated package struct SportBannerHero: Equatable, Sendable {
    /// "LIVE · FOOTBALL · PREMIER LEAGUE".
    package let kicker: String
    /// The kicker's dot and colour: something is on now.
    package let live: Bool
    package let title: String
    /// "1–1 · 2nd half 67' · Optus Sport 1 HD".
    package let line: String
    /// The word on the live dot's pill where one is drawn (the strip): "Live", or "On air" before play (#203).
    package var liveWord: String = "Live"
}

/// D-43 (1 Nov): what a banner row and a kicker call a league and a followed name. Pure (tests `SportLabelsTests`).
nonisolated package enum SportLabels {
    /// The catalogue's labels by canonical league (C-U `GET sports/catalog`: "EPL" → "Premier League", "Cricket" →
    /// "International (men)").
    package static func labels(_ catalog: SportCatalog) -> [String: String] {
        var out: [String: String] = [:]
        for league in catalog.sports.flatMap(\.leagues) where !league.label.isEmpty { out[league.league] = league.label }
        return out
    }

    /// A league's label, else its canonical code (no catalogue yet, an older server, or a league it does not list).
    package static func label(_ league: String, in labels: [String: String]) -> String {
        labels[league].flatMap { $0.isEmpty ? nil : $0 } ?? league
    }

    /// The hero kicker's word for a followed name in the sport: a driver, a player, a fighter, else a team.
    package static func yours(sport: String) -> String {
        switch sport {
        case "Motorsport": return "Your driver"
        case "Tennis", "Golf": return "Your player"
        case "Combat": return "Your fighter"
        default: return "Your team"
        }
    }
}
