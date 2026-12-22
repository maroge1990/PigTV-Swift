import Foundation
import PigBase

// Which international cricket games are in the Sport front's row, and the ICC's full members (moved out of
// SportFrontBannerRules in 1.11.1, unchanged, so CricketPageModels and Tools/test-contracts.sh need only this file).
nonisolated package enum CricketNations {
    /// Mark, 9 Dec 2026 (on 426: "Canada v Italy, Jersey v Uganda"): an international cricket game is in the row when
    /// it is followed or both sides are full members (the twelve Test nations); the associates' games stay on the
    /// Cricket page. 1.3.1: the server decides (C-R `inRow`, on every card); this rule is for an older server.
    package static func inRow(_ game: SportsGame) -> Bool {
        if let server = game.inRow?.value { return server }
        guard internationalCricket.contains(game.league), game.followed != true else { return true }
        guard game.competitors.count == 2 else { return true } // a guide listing with no sides: nothing to judge by
        return game.competitors.allSatisfy { fullMember($0.name) }
    }

    package static let internationalCricket: Set<String> = ["Cricket", "Women's Cricket"]

    /// The ICC's twelve full members, by the side's name ("England", "India Women", "West Indies Men").
    package static func fullMember(_ name: String) -> Bool {
        var nation = name.trimmingCharacters(in: .whitespaces)
        for suffix in [" Women", " Men"] where nation.hasSuffix(suffix) { nation = String(nation.dropLast(suffix.count)) }
        return fullMembers.contains(nation)
    }

    package static let fullMembers: Set<String> = ["Afghanistan", "Australia", "Bangladesh", "England", "India", "Ireland",
                                           "New Zealand", "Pakistan", "South Africa", "Sri Lanka", "West Indies", "Zimbabwe"]
}
