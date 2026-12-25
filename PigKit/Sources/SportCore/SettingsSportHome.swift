import Foundation
import Observation
import PigBase

// 1.16.0 (SPEC-sport-home.md › Settings › Sport, Mock 8; Team pop-up, Mock 9; Choose competitions, Mock 10; Add favourite,
// Mock 11; Consistency review Q1, Q2, Q4, Q5): Settings › Sport on the Apple TV and the iPad. Scores (Hide scores, Score
// delay), My sports (#435, #436 Board D2: a tile per catalogue sport; #438 D1, 1.20.0: the followed tiles first in the
// account's order, a hold lifts one to move it (`SportTileReorder`), a press opens a followed sport's pop-up or follows
// one not followed; was My competitions with rows and "+ Add sport") and My favourites (a 3-column grid
// of the followed teams and people across sports, the rose ring on one whose Record all games is on, "+ Add favourite" with
// the server's `sportTeamIds`). What the page and its pop-ups say and do is decided here (pure, `SettingsSportHomeTests`);
// the views are `SettingsSportHomeView.swift`. The iPhone draws the same page two across (`phoneTileColumns`). #447
// (1.20.1): the sections run My sports, My favourites, then Scores (`sections`; the iPhone's `phoneSections`).

nonisolated package enum SettingsSportHome {
    // MARK: The page

    /// #447 (1.20.1, Mark): Settings › Sport's sections, top to bottom, on the Apple TV and the iPad.
    package enum PageSection: Hashable, CaseIterable, Sendable {
        case mySports, myFavourites, scores
    }

    /// #447 (1.20.1): My sports, then My favourites, then Scores (Hide scores, Score delay) at the bottom; Scores led until
    /// 1.20.0. The Apple TV's focus arrives on the first sport tile.
    package static let sections: [PageSection] = [.mySports, .myFavourites, .scores]

    /// The iPhone's: Scores first (iPhone design spec, section 8). Its sport tiles are two across, so all of them above
    /// Scores would push it off the screen.
    package static let phoneSections: [PageSection] = [.scores, .mySports, .myFavourites]

    // MARK: My sports

    /// #435 (1.19.0, Mark): the followed sports' heading, everywhere the user sees it (was "My competitions").
    package static let mySports = "My sports"

    /// #436 (1.19.0, Board D2): "My sports" is the catalogue's sport tiles, 4 to a row on the Apple TV and the iPad: no
    /// "+ Add sport", no rows. #438 (1.20.0, D1): a press on a followed tile opens its pop-up (Following, then its
    /// competitions); a press on one not followed follows it; holding a followed tile lifts it to move; holding one not
    /// followed does nothing.
    package static let tileColumns = 4
    /// The iPhone's sport tiles, and its favourites' cards, are two across.
    package static let phoneTileColumns = 2

    /// #447 (1.20.1): how far (pt) the finger moves on a lifted iPad tile before its drag begins. Never zero: a
    /// zero-distance drag in the tile's hold-then-drag claimed every touch that began on a tile, so a swipe from a tile
    /// never scrolled Settings › Sport.
    package static let touchDragStart: Double = 2

    /// #447 (1.20.1): the narrowest My favourites card (pt) on the iPad: three cards across the 680 page were ~205.
    package static let favouriteMinWidth: Double = 200

    /// #447 (1.20.1): My favourites' columns on the iPad, for its grid's `width`: four when four cards of at least
    /// `favouriteMinWidth` fit (Settings › Sport filling a landscape detail column), else three, as before (and while the
    /// width is not measured yet). The Apple TV keeps three.
    package static func favouriteColumns(width: Double, gap: Double) -> Int {
        guard width.isFinite, width > 0 else { return 3 }
        let fits = Int(((width + gap) / (favouriteMinWidth + gap)).rounded(.down))
        return min(4, max(3, fits))
    }

    /// One tile: a catalogue sport, whether it is followed, and (followed) its small grey line's two forms: the
    /// competitions' names (shown when they fit on one line) and the count ("3 of 19 competitions").
    package struct SportTile: Equatable, Identifiable, Sendable {
        package let sport: String
        package let followed: Bool
        package var names: String? = nil
        package var count: String? = nil
        package var id: String { sport }
        package var identifier: String { "settings.sport.tile.\(sport)" }

        /// The line as drawn on a tile whose one line holds the names when `fits` says so.
        package func line(fits: (String) -> Bool) -> String? {
            guard followed, let names, let count else { return nil }
            return fits(names) ? names : count
        }
    }

    /// #438 (1.20.0, D1): the followed tiles first, in the account's order (the Sport home's; a followed sport the
    /// catalogue does not list yet among them), then the others in the catalogue's order. `order` (a lifted tile's move,
    /// or a dropped order while it saves) is shown in place of the account's (`SportFollowLogic.orderSports`).
    package static func tiles(catalog: SportCatalog, follows: SportFollows?, order: [String]? = nil) -> [SportTile] {
        let shown = follows.map { follows in order.map { SportFollowLogic.orderSports(follows, $0) } ?? follows }
        let followed = (shown?.sports ?? []).map { entry in
            SportTile(sport: entry.sport, followed: true, names: tileNames(entry, catalog: catalog),
                      count: tileCount(entry, catalog: catalog))
        }
        let others = catalog.sports.map(\.sport).filter { shown?.entry($0) == nil }.map { SportTile(sport: $0, followed: false) }
        return followed + others
    }

    /// The followed sports in the order the tiles show them (what a lift starts from).
    package static func followedOrder(_ tiles: [SportTile]) -> [String] { tiles.filter(\.followed).map(\.sport) }

    /// The followed competitions by label, in the account's order ("AFL", "BBL, International (men)").
    package static func tileNames(_ entry: SportFollows.Entry, catalog: SportCatalog) -> String {
        entry.leagues.map(catalog.label).joined(separator: ", ")
    }

    /// "3 of 19 competitions" (the D2 tweak keeps the full line); "3 competitions" while the catalogue is not read.
    package static func tileCount(_ entry: SportFollows.Entry, catalog: SportCatalog) -> String {
        let on = entry.leagues.count
        let all = catalog.sport(entry.sport)?.leagues.count ?? 0
        guard all >= on, all > 0 else { return on == 1 ? "1 competition" : "\(on) competitions" }
        return "\(on) of \(all) \(all == 1 ? "competition" : "competitions")"
    }

    /// What a press on a tile does (#438, 1.20.0, D1).
    package enum TilePress: Equatable, Sendable {
        /// Follow the sport, with its first competition on (`SportFollowLogic.addSport`; it joins the end of the followed
        /// tiles); `opensCompetitions`: then open its pop-up at once (`opensCompetitions(_:catalog:)`).
        case follow(String, opensCompetitions: Bool)
        /// A followed sport: open its pop-up (Following, then its competitions).
        case open(String)
        /// Nothing can be changed (offline, or the follows not read).
        case ignored
    }

    package static func tilePress(_ sport: String, follows: SportFollows?, catalog: SportCatalog, canEdit: Bool) -> TilePress {
        guard canEdit, let follows else { return .ignored }
        guard follows.entry(sport) == nil else { return .open(sport) }
        return .follow(sport, opensCompetitions: opensCompetitions(sport, catalog: catalog))
    }

    /// #438 (D1): a sport newly followed from its tile opens its competitions pop-up at once when the catalogue has more
    /// than one for it (AFL, Football, Cricket, Rugby league, Rugby union, Basketball, Motorsport, Tennis, Golf today);
    /// a one-competition sport (American football, Ice hockey, Baseball, Combat, Netball) just follows.
    package static func opensCompetitions(_ sport: String, catalog: SportCatalog) -> Bool {
        (catalog.sport(sport)?.leagues.count ?? 0) > 1
    }

    /// What a hold on a tile does (#438, D1): a followed tile lifts, to move; one not followed does nothing.
    package enum TileHold: Equatable, Sendable {
        case lift(String)
        case nothing
    }

    package static func tileHold(_ sport: String, follows: SportFollows?) -> TileHold {
        follows?.entry(sport) != nil ? .lift(sport) : .nothing
    }

    /// Apple TV: holding Select on a tile not followed must not also fire its press (follow it). A Button's press comes
    /// on Select's release, also after a hold was recognised, so the release that ends a hold is dropped; a press long
    /// after (the release never came as a press) acts as usual. A followed tile's hold lifts it, and its release is the
    /// lift's (`SportTileReorder.press`).
    package struct TileHoldGuard: Equatable, Sendable {
        package static let releaseWindow: TimeInterval = 10
        private(set) package var held: String?
        private(set) package var heldAt: Date?

        /// A hold on `sport` was recognised (`now`): what it opens.
        mutating package func hold(_ sport: String, follows: SportFollows?, now: Date) -> TileHold {
            held = sport
            heldAt = now
            return SettingsSportHome.tileHold(sport, follows: follows)
        }

        /// A press on `sport` (`now`): whether it acts. The hold's own release does not.
        mutating package func press(_ sport: String, now: Date) -> Bool {
            defer { reset() }
            guard held == sport, let heldAt else { return true }
            return now.timeIntervalSince(heldAt) > Self.releaseWindow
        }

        /// A pop-up has closed, or the hold lifted a tile (its release is the lift's): nothing is held.
        mutating package func reset() {
            held = nil
            heldAt = nil
        }

        package init(held: String? = nil, heldAt: Date? = nil) {
            self.held = held
            self.heldAt = heldAt
        }
    }

    /// The sport pop-up (opened by a followed tile's press): a sport's last competition can't be switched off there (stop
    /// following with its Following switch). Every other row switches.
    package static func canSwitch(_ row: CompetitionRow, entry: SportFollows.Entry?) -> Bool {
        !(row.on && entry?.leagues == [row.league])
    }

    /// 1.19.0 (Mac gate): where Choose competitions puts focus on the Apple TV: the first row that can be switched (the
    /// sport's last competition is disabled and cannot take focus), else the first row. Nil with no rows.
    /// #438 (1.20.0): the sport pop-up's rows, for the Apple TV's focus: Following, then a competition by its league.
    package enum PopUpFocus: Hashable, Sendable {
        case following
        case competition(String)
    }

    /// #438 (1.20.0): the sport pop-up's first focus: its Following switch when the account can edit (always switchable),
    /// else `firstFocusable`'s row (706).
    package static func popUpStartFocus(_ rows: [CompetitionRow], entry: SportFollows.Entry?, canEdit: Bool) -> PopUpFocus? {
        canEdit ? .following : firstFocusable(rows, entry: entry, canEdit: canEdit).map { .competition($0) }
    }

    package static func firstFocusable(_ rows: [CompetitionRow], entry: SportFollows.Entry?, canEdit: Bool) -> String? {
        (canEdit ? rows.first { canSwitch($0, entry: entry) } : nil)?.league ?? rows.first?.league
    }

    /// #438 (1.20.0): the last competition's hint names the pop-up's Following switch (the tile's press opens the pop-up).
    package static func lastCompetitionHint(_ sport: String) -> String { "To stop following \(sport), switch Following off." }

    /// A sport row's right side: its competitions by label, in the account's order ("Premier League, Champions League").
    /// The row draws it on one line and truncates it.
    package static func competitions(_ entry: SportFollows.Entry, catalog: SportCatalog) -> String {
        entry.leagues.map(catalog.label).joined(separator: ", ")
    }

    // MARK: My favourites

    /// One card of My favourites: a followed team or person, its logo (nil: the name alone, e.g. a driver), and the
    /// rose ring when its Record all games rule is on (Q1). Codex R1 (H2): a name followed with two ESPN teams (both
    /// Sydney FCs) is two cards, one per team, each with its competition (`competition`) so they can be told apart; a
    /// card's `teamID` is the team it acts on (nil: a name with no id, matched by name as before).
    /// #428 (1.19.0): a card is a club, not a stored id: `teamIDs` are every competition's id of the club (Arsenal in the
    /// Premier League, FA Cup and Champions League is one card), `teamID` the first of them.
    package struct Favourite: Equatable, Identifiable, Sendable {
        package let sport: String
        package let name: String
        package let logo: String?
        package let records: Bool
        package var teamID: SportTeamID? = nil
        package var competition: String? = nil
        package var teamIDs: [SportTeamID] = []
        /// #431: ESPN's short display name for the club (from the follows), shown in place of the stored name.
        package var shortName: String? = nil
        /// #431: the card's one display name: ESPN's short name when the follows carry it, else the stored name. The
        /// stored name (`name`) stays the identity every action uses.
        package var title: String { shortName ?? name }
        /// #435 (1.19.0): the card's small grey line is its sport ("Australian football", "Cricket"); the league line
        /// went. Only when one name is two clubs (the two Sydney FCs) the competition follows, to tell them apart.
        package var line: String { competition.map { "\(sport) · \($0)" } ?? sport }
        package var id: String { teamID.map { "\(sport)|\(name)|\($0.espnId)|\($0.league)" } ?? "\(sport)|\(name)" }
        /// The UI tests' name for the card (its competition added only when the name has two cards).
        package var identifier: String {
            "settings.sport.favourite.\(sport).\(name)" + (competition != nil ? ".\(teamID?.league ?? "")" : "")
        }
    }

    /// Every followed name across sports, in the account's sport order and each sport's own order (teams and people
    /// alike); a name with two or more ESPN teams once per team, in the order the ids were followed. `records`: whether
    /// that card's Record all games rule is on (`teamRule`).
    /// #428: one card per club (`clubs`), never one per stored id: a club followed in three competitions is one card,
    /// whose actions take every one of its ids.
    /// #431: the card's logo is its club's roster badge from the follows (`teamIds[].logo`), else the logo the Add
    /// favourite result had when it was added on this device (`kept`, by `keptLogoKey`), else the Sport front page's
    /// follow of that name (`logos`); its display name is `shortName` from the follows when there is one.
    /// 1.19.0 Codex R1 (medium): a club is one card across the sport, not only within one stored name: the same ESPN id
    /// followed under two names (in two Football competitions) is the first name's card, carrying every id of the club
    /// (`clubIds`); Favourite off takes it under every name (`removingTeam`). Two clubs that share a name stay two cards.
    package static func favourites(_ follows: SportFollows, logos: [SportFront.Follow], kept: [String: String] = [:],
                           label: (String) -> String = { $0 },
                           records: (_ sport: String, _ name: String, _ team: SportTeamID?) -> Bool) -> [Favourite] {
        follows.sports.flatMap { entry -> [Favourite] in
            var carded: [SportTeamID] = []
            return SettingsSportLogos.names(entry, follows: logos).flatMap { named -> [Favourite] in
                let found = Self.clubs(entry.ids(of: named.name), sport: entry.sport)
                var cards: [(ids: [SportTeamID], competition: String?)] = []
                if found.isEmpty {
                    cards.append((ids: [], competition: nil))
                }
                for ids in found {
                    // A club already carded under an earlier name is that card.
                    if carded.contains(where: { sameTeam($0, espnId: ids[0].espnId, league: ids[0].league, sport: entry.sport) }) {
                        continue
                    }
                    carded.append(ids[0])
                    cards.append((ids: Self.clubIds(ids, entry: entry), competition: found.count > 1 ? label(ids[0].league) : nil))
                }
                return cards.map { card -> Favourite in
                    let ids = card.ids, competition = card.competition
                    let logo = ids.compactMap { FixtureText.cached($0.logo) }.first
                        ?? kept[keptLogoKey(sport: entry.sport, team: ids.first, name: named.name)]
                        ?? named.logo
                    return Favourite(sport: entry.sport, name: named.name, logo: logo,
                                     records: records(entry.sport, named.name, ids.first), teamID: ids.first,
                                     competition: competition, teamIDs: ids, shortName: ids.compactMap(\.shortName).first)
                }
            }
        }
    }

    /// #431: where a logo kept from an Add favourite result is filed: its club (as `sameTeam`: the ESPN id in the
    /// shared-id sports, id + league elsewhere), or the name for a result with no ESPN id.
    package static func keptLogoKey(sport: String, team: SportTeamID?, name: String) -> String {
        guard let team else { return "\(sport)|name:\(name.lowercased())" }
        return idsShared(sport) ? "\(sport)|espn:\(team.espnId)" : "\(sport)|espn:\(team.espnId)|\(team.league)"
    }

    /// The key of an Add favourite result's logo (`keptLogoKey`).
    package static func keptLogoKey(_ result: SportNameSearch.Result) -> String {
        keptLogoKey(sport: result.sport, team: result.teamID, name: result.name)
    }

    /// #428 (1.19.0): a name's ids grouped by club, in the order they were followed: ESPN numbers a club once across a
    /// sport's competitions in `sharedIdSports` (Arsenal is 359 in every football competition), and per league
    /// elsewhere (NBA 5 is not WNBA 5), as `sameTeam`. Two clubs of one name (the two Sydney FCs) stay two.
    package static func clubs(_ ids: [SportTeamID], sport: String) -> [[SportTeamID]] {
        var clubs: [[SportTeamID]] = []
        for id in ids {
            if let i = clubs.firstIndex(where: { sameTeam($0[0], espnId: id.espnId, league: id.league, sport: sport) }) {
                if !clubs[i].contains(id) { clubs[i].append(id) }
            } else {
                clubs.append([id])
            }
        }
        return clubs
    }

    /// 1.19.0 Codex R1 (medium): every id of the club `ids` is (`sameTeam`) across the sport's followed names: `ids`
    /// first, then those stored under another name, each once.
    package static func clubIds(_ ids: [SportTeamID], entry: SportFollows.Entry) -> [SportTeamID] {
        guard let first = ids.first else { return ids }
        var all = ids
        for id in entry.sentTeamIds where !all.contains(id)
            && sameTeam(first, espnId: id.espnId, league: id.league, sport: entry.sport) {
            all.append(id)
        }
        return all
    }

    /// How many clubs a followed name is (its cards; at least one).
    package static func clubCount(_ entry: SportFollows.Entry?, name: String) -> Int {
        guard let entry else { return 1 }
        return max(1, clubs(entry.ids(of: name), sport: entry.sport).count)
    }

    /// Codex R1/R2 (H2): the team rule of a favourite card, by identity: the sport's rule whose `espnId` is the card's
    /// team, whatever its name (a rule saved under another spelling still counts: the server keeps one rule per sport and
    /// id); only when there is none, a rule of that name with no `espnId` (a name rule, from before ids or an older
    /// server). Never a rule whose `espnId` is another team's (the other Sydney FC). The ring, Next recording, Record on
    /// and off all use it.
    /// Server 1099: a dormant rule (`RecordingRule.dormant`) is no rule here, so the ring is off and Record on asks (the
    /// server hands it over, on); an id rule is the card's only in the card's id space (`isRule`).
    /// 1.19.0 Codex R2 (medium): `aliases`, the card's club's other stored names (`storedAliases`: one club followed under
    /// two names is one card), are looked at after its own name: a name rule under the name whose card merged away is
    /// still this card's rule (the server books it), so the ring shows it and Record on/off manage it.
    package static func teamRule(_ rules: [RecordingRule], sport: String, name: String, team: SportTeamID?,
                         aliases: [String] = []) -> RecordingRule? {
        let teamRules = rules.filter { $0.kind == "team" && $0.sport == sport && $0.dormant != true }
        if let team, let exact = teamRules.first(where: { isRule($0, of: team, name: name) }) { return exact }
        for match in [name] + aliases {
            if let byName = teamRules.first(where: { $0.espnId == nil && SportFollowLogic.same($0.match, match) }) { return byName }
        }
        return nil
    }

    /// 1.19.0 Codex R2 (medium): the other names the card's club (`team`) is stored under in its sport, in follow order:
    /// those whose ids are this club and only this club (a name that is also another club, the two Sydney FCs, keeps its
    /// name rule to itself, as `sharingCards` decides). None for a card with no id.
    /// 1.19.0 Codex R2 fix check (medium): names are told apart as `teamRule` matches them (`SportFollowLogic.same`), not
    /// by `personKey`, which folds accents and punctuation: "Atletico Madrid" stored beside "Atlético Madrid" is an alias
    /// of its own, so a name rule under that spelling is found.
    package static func storedAliases(of team: SportTeamID?, entry: SportFollows.Entry?, name: String) -> [String] {
        guard let team, let entry else { return [] }
        var seen = [name]
        return entry.teams.filter { other in
            guard !seen.contains(where: { SportFollowLogic.same($0, other) }) else { return false }
            let ids = entry.ids(of: other)
            guard ids.contains(where: { sameTeam(team, espnId: $0.espnId, league: $0.league, sport: entry.sport) }),
                  clubs(ids, sport: entry.sport).count == 1 else { return false }
            seen.append(other)
            return true
        }
    }

    /// Server 1099 (C-U, as its SHARED_IDS): ESPN numbers a team once across these sports' competitions; in every other
    /// sport an id is its league's only (NBA 5, the Cavaliers, is not WNBA 5, the Fever).
    package static let sharedIdSports: Set<String> = ["Football", "Cricket", "Rugby union"]

    package static func idsShared(_ sport: String?) -> Bool {
        guard let sport else { return false }
        return sharedIdSports.contains(sport)
    }

    /// Whether `espnId` of `league` in `sport` is `team`: the same id, and outside `sharedIdSports` the same league.
    package static func sameTeam(_ team: SportTeamID, espnId: String?, league: String?, sport: String?) -> Bool {
        guard let espnId, espnId == team.espnId else { return false }
        return idsShared(sport) || league == team.league
    }

    /// Whether the id rule `rule` is the card's (`team`): the same `espnId`, and outside `sharedIdSports` the same
    /// `espnLeague` (server 1100), so the NBA 5 rule never rings, or is switched by, the WNBA 5 card.
    package static func isRule(_ rule: RecordingRule, of team: SportTeamID, name: String) -> Bool {
        sameTeam(team, espnId: rule.espnId, league: rule.espnLeague, sport: rule.sport)
    }

    /// Codex R2 (H2): the name's other ESPN teams whose rule is the same name rule as this card's (a name rule from before
    /// ids covers every team of the name); nil when the card's rule is not shared (or it has none, or no id).
    package static func sharingCards(_ rules: [RecordingRule], entry: SportFollows.Entry, name: String,
                             team: SportTeamID?) -> [SportTeamID]? {
        // 1.19.0 Codex R2: a name rule under the club's other stored name is the card's own (no other card resolves it).
        guard let team, let shared = teamRule(rules, sport: entry.sport, name: name, team: team,
                                              aliases: storedAliases(of: team, entry: entry, name: name)),
              shared.espnId == nil else {
            return nil
        }
        // #428: the card's own club's other competitions are the card itself, never another card.
        let others = clubs(entry.ids(of: name), sport: entry.sport).map { $0[0] }.filter { other in
            !sameTeam(team, espnId: other.espnId, league: other.league, sport: entry.sport)
                && teamRule(rules, sport: entry.sport, name: name, team: other)?.id == shared.id
        }
        return others.isEmpty ? nil : others
    }

    /// What Record all games on asks for, on the card's rule (`teamRule`): nothing while it is on; a rule switched off is
    /// switched back on, except a name rule (no `espnId`) for a card with an id (Codex fix check: a name rule is the
    /// setting of every card of the name, so one card gets a rule of its own, which takes the name rule over, C-U); no
    /// rule: a new one (with the card's id where the server keeps them).
    package enum RecordOn: Equatable, Sendable {
        case enable(Int)
        case add(SportTeamID?)
    }

    package static func recordOn(_ rule: RecordingRule?, team: SportTeamID?, sendsId: Bool) -> RecordOn? {
        guard let rule else { return .add(sendsId ? team : nil) }
        if rule.isOn { return nil }
        if rule.espnId == nil, sendsId, let team { return .add(team) }
        return .enable(rule.id)
    }

    /// Codex fix check: whether the card would still record with `rule` gone (another rule resolves for it and is on):
    /// its Record off then does nothing, and offers no Undo.
    /// Codex fix check (#408): the server matches a name rule on a side's aliases too, so an enabled name rule of the
    /// sport under another name the app knows for the team (`aliases`: its other spellings in the follows and the sides
    /// of the Sport page's games with its id) still records it.
    package static func stillRecords(after rule: RecordingRule, rules: [RecordingRule], sport: String, name: String,
                             team: SportTeamID?, aliases: [String] = []) -> Bool {
        let others = rules.filter { $0.id != rule.id }
        if teamRule(others, sport: sport, name: name, team: team)?.isOn == true { return true }
        let keys = Set(([name] + aliases).map(SportFollowLogic.personKey).filter { !$0.isEmpty })
        return others.contains { other in
            other.kind == "team" && other.sport == sport && other.espnId == nil && other.isOn && other.dormant != true
                && keys.contains(SportFollowLogic.personKey(other.match))
        }
    }

    /// The other names the app knows for a card's team: its id's names in the follows (another competition's spelling),
    /// and the names and short codes of the games' sides with its id. None for a card with no id.
    package static func aliases(of team: SportTeamID?, entry: SportFollows.Entry?, games: [SportsGame]) -> [String] {
        guard let team else { return [] }
        let sport = entry?.sport
        var names = (entry?.teamIds ?? []).filter { sameTeam(team, espnId: $0.espnId, league: $0.league, sport: sport) }
            .map(\.name)
        // Server 1099: a side's id is an ESPN id only in ESPN's games (other feeds number their own), and the card's
        // only in its id space (its league, outside `sharedIdSports`).
        for game in games where game.id.hasPrefix("espn:") {
            for side in game.competitors where sameTeam(team, espnId: side.id, league: game.league, sport: sport) {
                names.append(side.name)
                // Codex fix check: the server matches a name rule on ESPN's short name too ("Man City").
                if let short = side.shortName { names.append(short) }
                if let code = side.abbreviation { names.append(code) }
            }
        }
        var seen = Set<String>()
        return names.filter { seen.insert(SportFollowLogic.personKey($0)).inserted }
    }

    /// Codex fix check (#408): on a server without `sportTeamIds`, whether stopping `sport` would leave a team rule of it
    /// on, booking every competition: any enabled team rule of the sport, whoever made it (`rules` read fresh and
    /// unfiltered, a rule behind an open Undo included).
    package static func stopWouldWiden(_ sport: String, rules: [RecordingRule]) -> Bool {
        rules.contains { $0.kind == "team" && $0.sport == sport && $0.isOn }
    }

    package static func updateToStop(_ sport: String) -> String {
        "Update the PigTV server to stop following \(sport) while its teams record."
    }

    /// Independent review (low): the older-server stop guard when the rules could not be read.
    package static let rulesUnreadable = "Couldn't check your recordings. Try again."

    package static func stillRecording(_ name: String) -> String { "Another rule still records \(name) games." }

    /// Codex R2 (M3): a card drawn for a name with no id whose name now has ids (chosen on another device): its actions
    /// would act on every one of them, so they do nothing (the list is read again and redrawn).
    package static func nameCardIsStale(_ state: SportFollows, sport: String, name: String, team: SportTeamID?) -> Bool {
        guard team == nil, let entry = state.entry(sport) else { return false }
        return !entry.ids(of: name).isEmpty
    }

    /// What "+ Add favourite" (always the grid's last cell) opens. Codex R1 (M6): with the server's `sportTeamIds` the
    /// search across sports; without it (an older server has no names search) the sport's own name picker, after a choice
    /// of sport when more than one is followed; nothing while no sport is followed ("+ Add sport" comes first).
    package enum AddFavourite: Equatable, Sendable {
        case search
        case names(sport: String)
        case chooseSport([String])
        case none
    }

    package static func addFavourite(teamIds: Bool, follows: SportFollows?) -> AddFavourite {
        if teamIds { return .search }
        let sports = follows?.sports.map(\.sport) ?? []
        switch sports.count {
        case 0: return .none
        case 1: return .names(sport: sports[0])
        default: return .chooseSport(sports)
        }
    }

    // MARK: Choose competitions

    /// One row of Choose competitions: a catalogue competition of the sport and whether it is followed.
    package struct CompetitionRow: Equatable, Identifiable, Sendable {
        package let league: String
        package let label: String
        package let on: Bool
        package var id: String { league }
    }

    /// The sport's catalogue competitions in the catalogue's order. #438 (1.20.0, D1): the pop-up's search is gone.
    package static func competitionRows(_ sport: String, catalog: SportCatalog, follows: SportFollows?) -> [CompetitionRow] {
        let followed = Set(follows?.entry(sport)?.leagues ?? [])
        return (catalog.sport(sport)?.leagues ?? []).map {
            CompetitionRow(league: $0.league, label: $0.label, on: followed.contains($0.league))
        }
    }

    /// What a competition's switch did once its save's turn came: the competition followed, unfollowed, or (it was the
    /// sport's last: a sport keeps at least one, the server's rule) the sport stopped, with the entry and its place as they
    /// were then, for Undo.
    package enum CompetitionChange: Equatable, Sendable {
        case add
        case remove
        case stopSport(RemovedSport)
    }

    /// Codex R1 (H1): a competition switched to `on`, decided on the follows as the save reads them (never as the pop-up
    /// drew them: another device, or this pop-up's previous press, may have changed them). nil: nothing to change (the
    /// sport is not followed, or the competition already is as asked).
    /// #436: `keepsLast` (Choose competitions opened from a tile): the sport's last competition is never switched off, so
    /// the sport is never stopped there (nil: nothing changes), even when a press only the save finds was the last.
    package static func competitionChange(_ state: SportFollows, sport: String, league: String, on: Bool, keepsLast: Bool = false)
        -> (state: SportFollows, change: CompetitionChange)? {
        guard let index = state.sports.firstIndex(where: { $0.sport == sport }) else { return nil }
        let entry = state.sports[index]
        if on {
            guard !entry.leagues.contains(league) else { return nil }
            return (SportFollowLogic.addLeague(state, sport, league), .add)
        }
        guard entry.leagues.contains(league) else { return nil }
        if entry.leagues.count == 1 {
            if keepsLast { return nil }
            return (SportFollowLogic.removeSport(state, sport), .stopSport(RemovedSport(entry: entry, index: index)))
        }
        let removed = SportFollowLogic.removeLeague(state, sport, league)
        return removed.error == nil ? (removed.state, .remove) : nil
    }

    // MARK: Undo (Q4: act, then Undo)

    /// A name (or one of its ESPN teams) unfollowed, as Undo puts it back: exactly the name and the ids the save took.
    /// 1.19.0 Codex R1 (medium): `others`, the same club's ids under its other stored names (Favourite off of a club
    /// followed under two names takes both), put back with it.
    package struct Removed: Equatable, Sendable {
        package let sport: String
        package let name: String
        package let ids: [SportTeamID]
        package var others: [Removed] = []

        /// This name's part, then each other name's.
        package var parts: [Removed] { [Removed(sport: sport, name: name, ids: ids)] + others.flatMap(\.parts) }
    }

    /// A sport stopped from Choose competitions, as Undo puts it back (its place in the order). Its team rules are left
    /// alone: while nothing of the sport is followed they book nothing (the server, Q2), and they resume with the Undo.
    package struct RemovedSport: Equatable, Sendable {
        package let entry: SportFollows.Entry
        package let index: Int
    }

    /// Codex R1 (H2, M4): a name's teams matching `matches` unfollowed. The name goes when no id is left, or it never had
    /// one. -> the state and exactly what went; nil when none of it is followed.
    package static func removingTeams(_ state: SportFollows, sport: String, name: String,
                              matches: (SportTeamID) -> Bool) -> (state: SportFollows, removed: Removed)? {
        guard let i = state.sports.firstIndex(where: { $0.sport == sport }),
              let stored = state.sports[i].teams.first(where: { SportFollowLogic.same($0, name) }) else { return nil }
        let ids = state.sports[i].ids(of: stored)
        let gone = ids.filter(matches)
        if !ids.isEmpty, gone.isEmpty { return nil }
        if gone.count == ids.count {
            return (SportFollowLogic.removeNames(state, sport, [stored]), Removed(sport: sport, name: stored, ids: ids))
        }
        var next = state
        next.sports[i].teamIds.removeAll { SportFollowLogic.same($0.name, stored) && matches($0) }
        return (next, Removed(sport: sport, name: stored, ids: gone))
    }

    /// A team card's Favourite off: its team unfollowed (nil: the name, which has no id). #428: the card is a club, so
    /// every competition's id of that club goes (`sameTeam`), never another club of the name.
    /// 1.19.0 Codex R1 (medium): and under every other stored name the club is followed by (its id in another
    /// competition saved under another spelling), each such name going once it has no id left (`Removed.others`).
    package static func removingTeam(_ state: SportFollows, sport: String, name: String,
                             team: SportTeamID?) -> (state: SportFollows, removed: Removed)? {
        guard let team else { return removingTeams(state, sport: sport, name: name) { _ in true } }
        let matches: (SportTeamID) -> Bool = { sameTeam(team, espnId: $0.espnId, league: $0.league, sport: sport) }
        let others = (state.entry(sport)?.teams ?? []).filter { stored in
            !SportFollowLogic.same(stored, name) && state.entry(sport)?.ids(of: stored).contains(where: matches) == true
        }
        var next = state
        var parts: [Removed] = []
        for stored in [name] + others {
            guard let removed = removingTeams(next, sport: sport, name: stored, matches: matches) else { continue }
            next = removed.state
            parts.append(removed.removed)
        }
        guard let first = parts.first else { return nil }
        return (next, Removed(sport: first.sport, name: first.name, ids: first.ids, others: Array(parts.dropFirst())))
    }

    /// Whether what `removed` took is no longer followed in `state` (its save was kept): every name's part.
    package static func isGone(_ removed: Removed, in state: SportFollows?) -> Bool {
        removed.parts.allSatisfy { part in
            guard let entry = state?.entry(part.sport),
                  let stored = entry.teams.first(where: { SportFollowLogic.same($0, part.name) }) else { return true }
            let ids = entry.ids(of: stored)
            return !part.ids.isEmpty && part.ids.allSatisfy { !ids.contains($0) }
        }
    }

    /// Undo of an unfollow: the name back at the end of its sport with its ids (once each). Nothing when the sport is no
    /// longer followed or the name is followed again. 1.19.0 Codex R1: each of the club's other names too (`others`).
    package static func restoring(_ state: SportFollows, _ removed: Removed) -> SportFollows {
        removed.parts.reduce(state) { restoringPart($0, $1) }
    }

    private static func restoringPart(_ state: SportFollows, _ removed: Removed) -> SportFollows {
        guard let i = state.sports.firstIndex(where: { $0.sport == removed.sport }) else { return state }
        var next = state
        if !next.sports[i].teams.contains(where: { SportFollowLogic.same($0, removed.name) }) {
            next.sports[i].teams.append(removed.name)
        }
        for id in removed.ids where !next.sports[i].teamIds.contains(id) { next.sports[i].teamIds.append(id) }
        return next
    }

    /// Undo of a sport stopped: the sport back at its place, as it was (nothing when it is followed again).
    package static func restoringSport(_ state: SportFollows, _ removed: RemovedSport) -> SportFollows {
        guard state.entry(removed.entry.sport) == nil else { return state }
        var next = state
        next.sports.insert(removed.entry, at: min(max(0, removed.index), next.sports.count))
        return next
    }

    /// #436 (1.19.0 Codex R1, medium): a tile pressed on a sport not followed. While the Undo of that sport's stop is
    /// open (`stopped`, kept until it ends), the press is that Undo: the entry comes back as it was (its competitions,
    /// favourites and ids, at its place), never a fresh one with only the first competition (whose Undo would then find
    /// the sport followed and do nothing, losing them). Otherwise the first competition on (`SportFollowLogic.addSport`).
    package static func followingSport(_ state: SportFollows, _ sport: String, stopped: RemovedSport?,
                               catalog: SportCatalog) -> SportFollows {
        if let stopped, stopped.entry.sport == sport { return restoringSport(state, stopped) }
        return SportFollowLogic.addSport(state, sport, catalog: catalog)
    }

    /// #439 (1.20.0): the page's line once a stop is confirmed (its PUT answered, or its answer lost and the read again
    /// found the sport stopped): a "Not saved" line goes, since the stop was saved; any other line stays.
    package static func messageAfterConfirmedStop(_ message: String) -> String {
        message.hasPrefix("Not saved") ? "" : message
    }

    package static func unfollowed(_ name: String) -> String { "Unfollowed \(name)" }
    package static func stoppedRecording(_ name: String) -> String { "Stopped recording \(name) games" }
    package static func stoppedFollowing(_ sport: String) -> String { "Stopped following \(sport)" }
    package static func followed(_ sport: String) -> String { "Following \(sport)" }

    // MARK: Add favourite (identity: espnId + league, or name + league without an id)

    /// Whether a search row is followed: its name followed in its sport and, when the name has ESPN ids, that row's id
    /// among them (a name with no ids is matched by name, so every row of it is on).
    package static func isFavourite(_ result: SportNameSearch.Result, in follows: SportFollows?) -> Bool {
        if followedName(result, in: follows) != nil { return true }
        guard let entry = follows?.entry(result.sport),
              let stored = entry.teams.first(where: { SportFollowLogic.same($0, result.name) }) else { return false }
        let ids = entry.ids(of: stored)
        guard !ids.isEmpty else { return true }
        if let espnId = result.espnId { return ids.contains { $0.espnId == espnId && $0.league == result.league } }
        return ids.contains { $0.league == result.league }
    }

    /// Codex R2 (M4): the stored name a search row's ESPN team (sport, id, competition) is followed under, whatever the
    /// row calls it ("Man United" for "Manchester United"); nil when that team is not followed or the row has no id.
    package static func followedName(_ result: SportNameSearch.Result, in follows: SportFollows?) -> String? {
        guard let espnId = result.espnId, let entry = follows?.entry(result.sport),
              let id = entry.teamIds.first(where: { $0.espnId == espnId && $0.league == result.league }) else { return nil }
        return entry.teams.first { SportFollowLogic.same($0, id.name) }
    }

    package static func unknownLeague(_ name: String) -> String { "\(name) can't be followed: PigTV has no sport for its league." }

    /// A search row switched on: the name in its sport with its ESPN id; the sport followed with that competition when it
    /// is not, the competition added when the sport is followed without it. -> the state, or why not.
    package static func adding(_ state: SportFollows, _ result: SportNameSearch.Result, catalog: SportCatalog)
        -> (state: SportFollows, error: String?) {
        // Codex R2 (M4): that team is followed already (under its stored name): never a second name for it.
        if followedName(result, in: state) != nil { return (state, nil) }
        let catalogued = catalog.sport(result.sport)?.leagues.contains { $0.league == result.league }
        var next = state
        if next.entry(result.sport) == nil {
            guard catalogued == true else { return (state, unknownLeague(result.name)) }
            next.sports.append(.init(sport: result.sport, leagues: [result.league]))
        }
        guard let i = next.sports.firstIndex(where: { $0.sport == result.sport }) else { return (state, nil) }
        // A competition the catalogue does not list for the sport is never sent (the server refuses it); an unread
        // catalogue (nil) is not taken to lack it.
        if !next.sports[i].leagues.contains(result.league), catalogued != false { next.sports[i].leagues.append(result.league) }
        var stored = next.sports[i].teams.first { SportFollowLogic.same($0, result.name) }
        if stored == nil {
            let added = SportFollowLogic.addName(next, result.sport, result.name)
            if let error = added.error { return (state, error) }
            next = added.state
            stored = next.sports[i].teams.last
        }
        if let id = result.teamID, let stored {
            let kept = SportTeamID(name: stored, espnId: id.espnId, league: id.league)
            if !next.sports[i].teamIds.contains(where: { $0.espnId == kept.espnId && $0.league == kept.league }) {
                next.sports[i].teamIds.append(kept)
            }
        }
        return (next, nil)
    }

    /// A search row switched off: that row's id goes; the name goes too once it has no id left (or never had one).
    package static func removing(_ state: SportFollows, _ result: SportNameSearch.Result) -> SportFollows {
        removingResult(state, result)?.state ?? state
    }

    /// Codex R1 (M4): the same, with exactly what went (for its Undo); nil when the row is not followed.
    package static func removingResult(_ state: SportFollows,
                               _ result: SportNameSearch.Result) -> (state: SportFollows, removed: Removed)? {
        removingTeams(state, sport: result.sport, name: followedName(result, in: state) ?? result.name) { id in
            id.league == result.league && (result.espnId.map { id.espnId == $0 } ?? true)
        }
    }

    // MARK: The team pop-up's Next recording

    /// The next game the team's rule has booked: its title ("Arsenal v Liverpool"), "Premier League · Sun 7 Mar 5:00
    /// pm" (the competition, when the Sport front page has the game), and its mark (Q1: the rose ring; the dot while
    /// recording).
    package struct NextRecording: Equatable, Sendable {
        package let title: String
        package let line: String
        package let mark: PigRecordingState
        package let scheduleID: Int
    }

    /// The soonest active booking made by `rule` (on) that has not ended and is not being removed; nil: none (the pop-up
    /// leaves the section out).
    package static func nextRecording(rule: RecordingRule?, schedules: [ScheduledRecording], hidden: (ScheduledRecording) -> Bool,
                              games: [SportsGame], label: (String) -> String, now: Date,
                              calendar: Calendar = .current) -> NextRecording? {
        guard let rule, rule.isOn else { return nil }
        let nowMs = now.timeIntervalSince1970 * 1000
        let booked = schedules.filter { $0.rule_id == rule.id && $0.isActive && $0.guideEnd > nowMs && !hidden($0) }
            .min { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
        guard let booked else { return nil }
        let game = booked.game.flatMap { id in games.first { $0.id == id } }
        let title: String
        if let game, game.competitors.count == 2 {
            title = "\(game.competitors[0].name) v \(game.competitors[1].name)"
        } else {
            title = booked.title
        }
        let when = SportHomeRules.when(booked.program_start, calendar: calendar)
        let line = [game.map { label($0.league) }, "\(when.day) \(when.time)"].compactMap { $0 }.joined(separator: " · ")
        return NextRecording(title: title, line: line, mark: PigScheduleMark.state(status: booked.status) ?? .willRecord,
                             scheduleID: booked.id)
    }
}

/// 1.16.0 (Add favourite): the search under the field. A query is asked once it has rested `debounce` (300 ms) and has 2
/// to 60 characters; only the latest query's answer is shown (an older one arriving late is dropped), and a shorter query
/// clears the list. `fetch` is the model's `searchNames` (tests give their own).
@MainActor @Observable
final package class SportNameSearchModel {
    package typealias Fetch = @MainActor (String) async throws -> [SportNameSearch.Result]

    private(set) package var results: [SportNameSearch.Result] = []
    /// The latest query's search failed (its words: `failedWords`).
    private(set) package var failed = false
    /// A query is waiting or being asked.
    private(set) package var searching = false
    /// The query whose answer `results` is ("" before any).
    private(set) package var answered = ""

    package static let failedWords = "Search isn't working right now. Try again."
    package static let noneWords = "No matches"

    @ObservationIgnored package var debounce: Duration = .milliseconds(300)
    private let fetch: Fetch
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    package init(fetch: @escaping Fetch) { self.fetch = fetch }

    /// The field changed.
    package func query(_ text: String) {
        task?.cancel()
        generation += 1
        let mine = generation
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SportNameSearch.asks(q) else {
            results = []
            failed = false
            searching = false
            answered = ""
            return
        }
        // Codex R1 (M5): the rows shown belong to the query asked last; another one hides them at once (a press on one would
        // follow or unfollow a name the field no longer asks for) until its own answer comes. The same query keeps them.
        if q == answered, !failed {
            searching = false
            return
        }
        results = []
        failed = false
        answered = ""
        searching = true
        let wait = debounce
        task = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, self.generation == mine else { return }
            let found: Result<[SportNameSearch.Result], Error>
            do { found = .success(try await self.fetch(q)) } catch { found = .failure(error) }
            // A newer query has been typed meanwhile: this answer is stale.
            guard self.generation == mine else { return }
            switch found {
            case .success(let rows):
                self.results = rows
                self.failed = false
            case .failure(let error):
                if UserMessage.isCancellation(error) { return }
                self.results = []
                self.failed = true
            }
            self.answered = q
            self.searching = false
        }
    }

    /// Tests: waits for the query in flight.
    package func settled() async { await task?.value }
}
