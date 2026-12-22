import Foundation
import Combine
import SportCore

/// Follow on a team row: the sport whose followed leagues include the team's league. Pure; tested.
nonisolated package enum LibrarySearchFollow {
    /// nil: the league is not followed (Follow is not offered: Settings › Sport adds a league first).
    package static func sport(forLeague league: String, in follows: SportFollows?) -> String? {
        let wanted = league.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        return follows?.sports.first { entry in
            entry.leagues.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        }?.sport
    }

    /// 1.3.1: the sport a team's league belongs to, and the league as it is to be stored: a followed league's sport (its
    /// spelling there), else the catalogue's (its canonical name). nil: neither knows the league.
    package static func home(ofLeague league: String, in follows: SportFollows?,
                     catalog: SportCatalog) -> (sport: String, league: String)? {
        let wanted = league.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        func same(_ a: String) -> Bool { a.caseInsensitiveCompare(wanted) == .orderedSame }
        for entry in follows?.sports ?? [] {
            if let found = entry.leagues.first(where: same) { return (entry.sport, found) }
        }
        for sport in catalog.sports {
            if let found = sport.leagues.first(where: { same($0.league) }) { return (sport.sport, found.league) }
        }
        return nil
    }

    /// The followed name that is this team, as the follows store it: matched as the server matches Search's `followed`
    /// (`SportFollowLogic.personKey`: accents, case and punctuation aside), so "Atlético Madrid" from a roster is the
    /// stored "Atletico Madrid". nil: not followed in `sport`.
    package static func followedName(_ name: String, sport: String, in follows: SportFollows) -> String? {
        followedNames(name, sport: sport, in: follows).first
    }

    /// Every stored spelling of this team (the server keeps "Atletico Madrid" and "Atlético Madrid" as two names).
    package static func followedNames(_ name: String, sport: String, in follows: SportFollows) -> [String] {
        let key = SportFollowLogic.personKey(name)
        guard !key.isEmpty else { return [] }
        return follows.entry(sport)?.teams.filter { SportFollowLogic.personKey($0) == key } ?? []
    }

    /// Whether the account follows the team: its name is among its league's sport's followed names (C-U: one list for
    /// the whole sport). nil when that cannot be told (no follows, or the league is unknown): the search's own `followed`
    /// then stands. The search's `followed` is from before the search, so it is not used once the follows are known.
    package static func isFollowed(name: String, league: String, in follows: SportFollows?, catalog: SportCatalog) -> Bool? {
        guard let follows, let home = home(ofLeague: league, in: follows, catalog: catalog) else { return nil }
        return followedName(name, sport: home.sport, in: follows) != nil
    }

    /// What Select on a team row does.
    nonisolated package enum FollowChange: Equatable, Sendable {
        /// Follow the name in `sport`, adding the sport and `league` first when the account does not follow them.
        case follow(sport: String, league: String)
        /// Stop following `name` (the spelling the follows store) in `sport`; its leagues and the sport stay followed.
        case unfollow(sport: String, name: String)
    }

    /// 1.3.1: Select on a team row toggles it. `followed`: what the row shows. nil: nothing can be done (the follows are
    /// not known, or neither they nor the catalogue know the team's league).
    package static func toggle(name: String, league: String, followed: Bool, follows: SportFollows?,
                       catalog: SportCatalog) -> FollowChange? {
        guard let follows, let home = home(ofLeague: league, in: follows, catalog: catalog) else { return nil }
        guard followed else { return .follow(sport: home.sport, league: home.league) }
        return .unfollow(sport: home.sport, name: followedName(name, sport: home.sport, in: follows) ?? name)
    }

    /// The follows after following `name` in `sport` from a search: the sport is added at the end when not followed, the
    /// league after the sport's own when not among them, then the name (`SportFollowLogic.addName`'s limits). An error
    /// (followed already, in any spelling the server takes for the same name; too many names) leaves the state as it was.
    package static func following(_ state: SportFollows, name: String, sport: String,
                          league: String) -> (state: SportFollows, error: String?) {
        if let stored = followedName(name, sport: sport, in: state) { return (state, "\(stored) is followed already.") }
        var next = state
        if let i = next.sports.firstIndex(where: { $0.sport == sport }) {
            if !next.sports[i].leagues.contains(where: { $0.caseInsensitiveCompare(league) == .orderedSame }) {
                next.sports[i].leagues.append(league)
            }
        } else {
            next.sports.append(.init(sport: sport, leagues: [league]))
        }
        let added = SportFollowLogic.addName(next, sport, name)
        if let error = added.error { return (state, error) }
        if added.state == next { return (state, nil) } // an empty name: nothing to follow, nothing added
        return (added.state, nil)
    }
}
