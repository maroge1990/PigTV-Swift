import Foundation
import Observation
import PigBase

/// Settings › Sport (#200, C-U, D-41): what this account follows, synced through the server. One per signed-in session,
/// owned by BrowseModel; used only with the server's `sportFollows` flag. The web's "Your sport" panel
/// (public/js/pages/SportSettings.js) ported: every change is a whole-list `PUT sports/follows`, sent one at a time and
/// built from the state its turn finds (so two quick changes never build on the same old list), and the server's answer
/// is what is shown. "Record every game" is a C-M rule of kind `team`; #278: those rules have one owner, `BrowseModel`
/// and its `RecordingsStore` (what Scheduled lists), which this model reads and changes through `ruleOwner`.
@MainActor @Observable
final package class SportFollowSettingsModel {
    /// Asks a question (an alert) and answers with the choice; injectable so tests choose.
    package typealias Ask = @MainActor (SportQuestion) async -> Bool

    /// What the account follows: the server's last answer, or (offline) the last copy kept on this device.
    private(set) package var follows: SportFollows?
    private(set) package var catalog = SportCatalog()
    /// League -> its names (absent: not asked yet).
    private(set) package var names: [String: [String]] = [:]
    /// League -> `team` or `person`.
    private(set) package var kinds: [String: String] = [:]
    private(set) package var suggestions: [SportSuggestions.Suggestion] = []
    /// The line under the controls: what the last change did, or why it was not saved.
    package var message = ""
    /// #250: how long a "what the change did" line stays ("Removed NFL."). The model lives as long as the app, so it
    /// stayed until the next save or a relaunch. A "Not saved" line stays until the next change. Tests shorten it.
    @ObservationIgnored package var doneLingers: Duration = .seconds(6)
    @ObservationIgnored private var doneExpiry: Task<Void, Never>?

    /// A line saying what a change did, cleared after `doneLingers` unless something else has replaced it.
    package func showDone(_ text: String) {
        message = text
        doneExpiry?.cancel()
        guard !text.isEmpty else { return }
        let lingers = doneLingers
        doneExpiry = Task { [weak self] in
            try? await Task.sleep(for: lingers)
            guard !Task.isCancelled, let self, self.message == text else { return }
            self.message = ""
        }
    }
    /// The follows could not be read: `follows` is this device's last copy, and nothing can be changed.
    private(set) package var offline = false
    /// The follows could not be read and there is no copy.
    private(set) package var loadFailed = false
    /// Changes waiting for their turn or their answer.
    private(set) package var pending = 0
    /// Rules being switched (sport|name), so a second press waits for the first.
    private(set) package var ruleBusy: Set<String> = []
    /// #431 (1.19.0): the logos of the Add favourite results followed on this device (`SettingsSportHome.keptLogoKey`),
    /// so a new favourite's card shows its badge at once, before (or without) the follows carrying it.
    private(set) package var keptLogos: [String: String] = [:]

    package var canEdit: Bool { follows != nil && !offline }

    /// #280: what Settings › Sport shows: its shape until the first answer, the error (with its own 20 s retry: nothing
    /// polls this page) when there is neither an answer nor a copy, E1 with Add a sport when nothing is followed, or the
    /// sports, with the slim notice while they are this device's last copy (`offline`).
    package var state: PageState {
        PageState.of(loaded: loadFailed, hasAnswer: follows != nil, isEmpty: follows?.sports.isEmpty == true,
                     failed: loadFailed, stale: offline, since: nil, failure: PageWords.sportSettingsFailed)
    }
    /// "Record every game" is offered (C-M recording rules; a fixture says whether).
    package var rulesAvailable: Bool { isFixture ? fixtureRules : ruleOwner != nil }
    /// #278: the one owner of the recording rules (set by `BrowseModel` when it makes this model).
    @ObservationIgnored weak package var ruleOwner: (any RecordingRuleOwner)?
    /// Where the rules are kept: the page observes it, so a change made in Scheduled redraws the switches.
    package var ruleStore: RecordingsStore { ruleOwner?.recordingStore ?? Self.noRules }
    private static let noRules = RecordingsStore()
    /// False when the rules could not be read: never taken as "no rules" (web 0421).
    package var rulesKnown: Bool {
        if isFixture { return fixtureRules }
        return ruleOwner != nil && ruleStore.rulesLoaded && ruleStore.rulesError == nil
    }
    /// The rules as this page shows them: the store's, less any removed in Recordings (its Undo still open, or the
    /// removal sent and not yet reloaded); none while they could not be read.
    private var rules: [RecordingRule] {
        guard rulesKnown else { return [] }
        let store = ruleStore
        return store.rules.filter { !removed($0) }
    }
    private func removed(_ rule: RecordingRule) -> Bool {
        let key = RecordingsHome.key(rule)
        return ruleStore.pendingRemovals.contains(key) || ruleStore.tombstones[key] != nil
    }
    /// After a save that changed the spoiler-free switch: the sport pages forget their copy of it.
    @ObservationIgnored package var onSpoilerFreeChange: (@MainActor () -> Void)?

    package let client: APIClient
    /// Codex review of 478 (finding B): the account's score delay, one model for Settings › Sport's editor and the TV
    /// summary beside the menu, so a change made in the editor is what the summary shows on Back.
    @ObservationIgnored private(set) lazy package var scoreDelay = ScoreDelaySetting(client: client, fixture: isFixture)
    private let defaults: UserDefaults
    private(set) package var isFixture = false
    private var fixtureRules = false
    @ObservationIgnored private var queue: Task<Bool, Never>?
    /// Moves on every load; only the latest one applies its follows.
    @ObservationIgnored private var loadGeneration = 0
    /// Moves on every save answer (or its re-read): a load that began before one does not overwrite it.
    @ObservationIgnored private var answers = 0

    package init(client: APIClient, defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
    }

    /// Where this account's last copy is kept: per server and account, the key never contains the server's address.
    package var cacheKey: String { "sportFollows.lastCopy.\(CacheScope(address: client.address, accountID: client.accountID).digest)" }

    private nonisolated struct Copy: Codable, Sendable {
        let follows: SportFollows
        let catalog: SportCatalog
    }

    package func namesOf(_ league: String) -> [String]? { names[league] }
    package func label(_ league: String) -> String { catalog.label(league) }
    package func entry(_ sport: String) -> SportFollows.Entry? { follows?.entry(sport) }
    package func followsPeople(_ entry: SportFollows.Entry) -> Bool { SportFollowLogic.followsPeople(entry, kinds: kinds) }
    package func offered(_ entry: SportFollows.Entry) -> [String] { SportFollowLogic.offered(entry, namesOf: namesOf) }
    package func rule(_ sport: String, _ name: String) -> RecordingRule? { SportFollowLogic.ruleFor(rules, sport: sport, name: name) }
    /// The iPhone row's rule (its switch, On and Off): for a name followed as two or more teams only a name rule (no
    /// `espnId`), never one of its teams' id rules (Codex fix check); else the name's rule.
    package func rowRule(_ sport: String, _ name: String) -> RecordingRule? {
        let several = (entry(sport)?.ids(of: name).count ?? 0) >= 2
        return SportFollowLogic.ruleFor(several ? rules.filter { $0.espnId == nil } : rules, sport: sport, name: name)
    }
    /// #278: a team's rule removed in Recordings and not yet settled (Undo open, or the DELETE on its way): until then
    /// its switch waits, so nothing here brings it back or sends a second DELETE.
    package func ruleRemovalPending(_ sport: String, _ name: String) -> Bool {
        guard rulesKnown else { return false }
        return SportFollowLogic.ruleFor(ruleStore.rules.filter(removed), sport: sport, name: name) != nil
    }
    /// The row's switch is busy: its own change is waiting or on its way, or its rule's removal is, or the rules could not
    /// be read (#278, Codex high on 214: it would offer a change it cannot decide, so it waits for a read that answers).
    package func ruleIsBusy(_ sport: String, _ name: String) -> Bool {
        !rulesKnown || ruleBusy.contains("\(sport)|\(name)") || ruleRemovalPending(sport, name)
    }
    /// The catalogue sports not followed yet, in its order.
    package var unfollowedSports: [SportCatalog.Sport] { catalog.sports.filter { s in follows?.entry(s.sport) == nil } }
    /// A sport the catalogue has one league for: added with it, and no league editing.
    package func isOneLeague(_ sport: String) -> Bool { (catalog.sport(sport)?.leagues.count ?? 0) <= 1 }

    // MARK: Loading

    /// The follows and the catalogue, then the rules, suggestions and names. Each time the section appears, so a change
    /// made on another device shows.
    /// Answers whether it read the rules (1.13.0, Codex R1 sign-off: Settings › Recording reads them itself when not).
    @discardableResult
    package func load() async -> Bool {
        guard !isFixture else { return false }
        switch await readFollows() {
        case .applied, .overtaken: break
        case .superseded, .failed: return false
        }
        async let rulesRead: Void = loadRules()
        async let suggestionsRead: Void = loadSuggestions()
        async let namesRead: Void = loadNames()
        _ = await (rulesRead, suggestionsRead, namesRead)
        return true
    }

    /// 1.13.0 (Codex R1): Settings › Recording's load. `load` reads the rules only when its own read of the follows is
    /// the latest, and Settings' menu row can start a later one (`loadFollowsIfNeeded`) while the page's waits: the page
    /// then had the teams but rules never read (no marks, every switch inert, no line saying why). So the page reads the
    /// rules itself whenever this load did not (sign-off: also over an earlier failure, which a read that answers clears;
    /// a failure of this read stands, with its line).
    package func loadRecording() async {
        guard !(await load()), !isFixture, let ruleOwner else { return }
        await ruleOwner.reloadRules()
    }

    /// #368: the follows alone, for Settings' menu row (its sub text) before the Sport page has ever opened. Nothing is
    /// asked when they are already held (an answer, or this device's last copy), and the page's own `load` still runs
    /// when it appears. A failed read leaves this device's last copy, as `load` does.
    package func loadFollowsIfNeeded() async {
        guard !isFixture, follows == nil else { return }
        _ = await readFollows()
    }

    /// What one read of the follows came to.
    private enum FollowsRead {
        /// Its answer is what `follows` holds now.
        case applied
        /// It answered, but a save answered meanwhile (or is waiting), so its answer was not shown.
        case overtaken
        /// A later read began before it answered: nothing was applied.
        case superseded
        /// It failed: `follows` is this device's last copy (`offline`), the old list, or nothing.
        case failed
    }

    /// The follows and the catalogue (the catalogue goes into this device's copy with them), with the load's rules: only
    /// the latest read applies, and a failed one falls back to this device's last copy. `load` and the chip's save both
    /// read through here (#278, review M1).
    private func readFollows() async -> FollowsRead {
        loadGeneration += 1
        let mine = loadGeneration
        let startedAnswers = answers
        async let catalogAnswer: SportCatalog = client.request("sports/catalog")
        let followsAnswer: Result<SportFollows, Error>
        do { followsAnswer = .success(try await client.request("sports/follows")) } catch { followsAnswer = .failure(error) }
        let catalogResult: SportCatalog? = try? await catalogAnswer
        guard mine == loadGeneration else { return .superseded }
        if let catalogResult { catalog = catalogResult }
        switch followsAnswer {
        case .success(let answer):
            // Apple 93 Codex round 2 (high): only an answer that is shown reopens changes; one a save overtook (or that
            // overlapped a save whose answer was lost) leaves `offline` as that save left it.
            guard answers == startedAnswers && pending == 0 else { return .overtaken }
            follows = answer
            offline = false
            loadFailed = false
            keepCopy()
            return .applied
        case .failure(let error):
            if UserMessage.isCancellation(error) { return .failed }
            if let copy = lastCopy() {
                follows = copy.follows
                if catalogResult == nil { catalog = copy.catalog }
                offline = true
                loadFailed = false
            } else if follows == nil {
                loadFailed = true
            } else {
                offline = true
            }
            return .failed
        }
    }

    private func keepCopy() {
        guard let follows, let data = try? JSONEncoder().encode(Copy(follows: follows, catalog: catalog)) else { return }
        defaults.set(data, forKey: cacheKey)
    }

    private func lastCopy() -> Copy? {
        defaults.data(forKey: cacheKey).flatMap { try? JSONDecoder().decode(Copy.self, from: $0) }
    }

    /// #278: the rules are read by their owner (one generation for every reader, tombstones applied).
    package func loadRules() async {
        guard !isFixture, let ruleOwner else { return }
        await ruleOwner.reloadRules()
    }

    package func loadSuggestions() async {
        guard !isFixture else { return }
        do {
            let answer: SportSuggestions = try await client.request("sports/suggestions")
            suggestions = answer.suggestions
        } catch { suggestions = [] }
    }

    /// The names of every followed league not asked yet; one that fails stays unknown for now.
    package func loadNames() async {
        guard !isFixture else { return }
        let wanted = Array(Set((follows?.sports ?? []).flatMap(\.leagues))).filter { names[$0] == nil }
        var reads: [Task<(String, SportNames?), Never>] = []
        for league in wanted {
            reads.append(Task { [client] in
                (league, try? await client.request("sports/names", query: [URLQueryItem(name: "league", value: league)]) as SportNames)
            })
        }
        for read in reads {
            let (league, answer) = await read.value
            guard let answer else { continue }
            names[league] = answer.names
            kinds[league] = answer.kind
        }
    }

    // MARK: Saving

    /// Saves the whole list (PUT replaces it) after any earlier change, built by `next` from the state when its turn
    /// comes (nil: nothing to change), then shows what the server kept; on failure "Not saved" and what it has.
    /// -> whether `follows` is now the server's own list, read after the change: nothing to change, the PUT answered, or
    /// its answer was lost and the list was read again (1.3.1, Codex: an older copy is never taken as proof). The caller
    /// checks that the list says what it wanted.
    @discardableResult
    /// `check` (optional) runs on the list just read, before `next`: false sends nothing (it has said why).
    /// `kept` (optional) runs on the list the server answered (or, its answer lost, the list read again), just before it
    /// is shown (before any further await), so
    /// what the change leaves behind (a stop's Undo snapshot) is in place by the time a press can see it.
    /// `answered` (optional): as `kept`, but only on the answer to this change, never on a list read again after it was lost.
    package func save(_ next: @escaping @MainActor (SportFollows) -> SportFollows?, order: [String]? = nil,
              check: (@MainActor (SportFollows) async -> Bool)? = nil,
              kept: (@MainActor (SportFollows) -> Void)? = nil,
              answered: (@MainActor (SportFollows) -> Void)? = nil,
              done: @escaping @MainActor () -> String = { "" }) async -> Bool {
        pending += 1
        let previous = queue
        let task = Task { [weak self] () -> Bool in
            _ = await previous?.value
            guard let self else { return false }
            defer { self.pending -= 1 }
            guard var current = self.follows, !self.offline else { return false }
            // Build 2 (Codex highs: Follow from Search): the whole list is built from what the server holds now, read just
            // before it is sent, so a follow or Hide scores saved meanwhile on another device is not undone. When that read
            // fails nothing is sent: "Not saved", and the change can be tried again.
            if !self.isFixture, order == nil {
                do {
                    current = try await self.client.request("sports/follows")
                    self.answers += 1
                    self.follows = current
                } catch {
                    self.answers += 1
                    self.message = "Not saved: \(UserMessage.text(for: error) ?? "the server could not be read.") Try again."
                    return false
                }
            }
            if let check, !(await check(current)) { return true }
            guard let body = next(current) else { return true }
            // 1.6.1 (A2, Codex round 1): a change the list read just now already holds sends nothing
            if !self.isFixture, order == nil, SportFollowsPatch.between(current, body) == nil { return true }
            if self.isFixture {
                kept?(body)
                answered?(body)
                self.follows = body
                self.showDone(done())
                return true
            }
            do {
                let answer: SportFollows
                if let order {
                    // Build 2 D10 (Codex highs): a reorder is sent as the order alone, applied to what the server holds
                    // then, so a follow or Hide scores saved meanwhile on another device is kept. Never the whole list
                    // in its place: an older server that does not know `order` refuses it (400), and "Not saved" shows.
                    answer = try await self.client.request("sports/follows", method: "PUT", body: SportOrderPatch(order: order))
                } else {
                    answer = try await self.client.request("sports/follows", method: "PUT",
                                                           body: SportFollowsPatch.between(current, body, teamIds: self.hasTeamIds)
                                                               ?? SportFollowsPatch())
                }
                self.answers += 1
                kept?(answer)
                answered?(answer)
                self.follows = answer
                self.keepCopy()
                self.showDone(done())
                if answer.spoilerFree != current.spoilerFree { self.onSpoilerFreeChange?() }
                async let namesRead: Void = self.loadNames()
                async let suggestionsRead: Void = self.loadSuggestions()
                _ = await (namesRead, suggestionsRead)
                return true
            } catch {
                self.answers += 1
                self.message = "Not saved: \(UserMessage.text(for: error) ?? "the change was cancelled.")"
                var readAgain = false
                if let again: SportFollows = try? await self.client.request("sports/follows") {
                    self.answers += 1
                    if again.spoilerFree != current.spoilerFree { self.onSpoilerFreeChange?() }
                    // 1.19.0 Codex R2 fix check (high): the change kept although its answer was lost is confirmed by this
                    // read, so what it leaves behind (a stop's Undo snapshot) is kept here too, before it is shown.
                    kept?(again)
                    self.follows = again
                    self.keepCopy()
                    readAgain = true
                } else {
                    // Apple 92 Codex round 1 (high): the change may have been kept although its answer was lost, so the
                    // list shown may be old. Nothing more is sent until a load reads the server again (a queued change
                    // finds `offline` and drops), and the sport pages ask for Hide scores again in case it changed.
                    self.offline = true
                    self.onSpoilerFreeChange?()
                    self.message += " The server could not be read again, so nothing more can be changed until it answers."
                }
                return readAgain
            }
        }
        queue = task
        return await task.value
    }

    package func setSpoilerFree(_ on: Bool) async {
        await save({ s in var n = s; n.spoilerFree = on; return n }, done: { on ? "Scores are hidden." : "Scores are shown." })
    }

    /// #256: a sport dragged to a new place in the list (iPhone, iPad; always on, saved at the drop).
    package func moveSports(from source: IndexSet, to destination: Int) async {
        guard let shown = follows?.sports.map(\.sport) else { return }
        await setSportOrder(SportFollowLogic.moved(shown, from: source, to: destination))
    }

    /// The sports in `order`, saved at once: a drag's drop (iPhone, iPad) or a move's drop on the Apple TV (build 2
    /// D10/D14). The same whole-list save; a sport `order` does not name keeps its place after them.
    package func setSportOrder(_ order: [String]) async {
        await save({ SportFollowLogic.orderSports($0, order) }, order: order)
    }

    /// A league dragged to a new place on its sport's page (iPhone, iPad; always on, saved at the drop).
    package func moveLeagues(_ sport: String, from source: IndexSet, to destination: Int) async {
        guard let shown = follows?.entry(sport)?.leagues else { return }
        let order = SportFollowLogic.moved(shown, from: source, to: destination)
        await save { SportFollowLogic.orderLeagues($0, sport, order) }
    }

    /// Follows a sport with its first league. -> whether it is followed now.
    @discardableResult
    package func addSport(_ sport: String) async -> Bool {
        let one = isOneLeague(sport)
        await save({ [catalog] in SportFollowLogic.addSport($0, sport, catalog: catalog) },
                   done: { one ? "Following \(sport)." : "Following \(sport). Open it to choose its leagues." })
        let followed = follows?.entry(sport) != nil
        if followed { PigHaptic.play(.follow) }
        return followed
    }

    package func addLeague(_ sport: String, _ league: String) async {
        let label = label(league)
        await save({ SportFollowLogic.addLeague($0, sport, league) }, done: { "Added \(label)." })
    }

    package func removeLeague(_ sport: String, _ league: String, ask: Ask) async {
        guard let follows else { return }
        let label = label(league)
        let (_, orphans, error) = SportFollowLogic.removeLeague(follows, sport, league, namesOf: namesOf)
        if let error { message = error; return }
        if !orphans.isEmpty, !(await ask(SportFollowLogic.removeLeagueQuestion(orphans: orphans, sport: sport, label: label))) { return }
        settleRemovedRules(sport, orphans)
        let left = await forgetRules(sport, orphans, ask: ask)
        await save({ s in
            let removed = SportFollowLogic.removeLeague(s, sport, league)
            return removed.error == nil ? SportFollowLogic.removeNames(removed.state, sport, orphans) : nil
        }, done: { SportFollowLogic.after("Removed \(label).", left) })
    }

    /// -> whether the sport was stopped.
    @discardableResult
    package func removeSport(_ sport: String, ask: Ask) async -> Bool {
        guard let entry = entry(sport) else { return false }
        guard await ask(SportFollowLogic.stopFollowingQuestion(entry)) else { return false }
        settleRemovedRules(sport, entry.teams)
        let left = await forgetRules(sport, entry.teams, ask: ask)
        await save({ SportFollowLogic.removeSport($0, sport) }, done: { SportFollowLogic.after("Stopped following \(sport).", left) })
        return self.entry(sport) == nil
    }

    /// Follows one of the names the sport's leagues offer (or, before any are known, the name as typed). -> whether it is
    /// followed now.
    @discardableResult
    package func follow(_ sport: String, _ value: String) async -> Bool {
        guard let follows, let entry = follows.entry(sport) else { return false }
        let chosen = SportFollowLogic.choose(value, sport: sport, offered: offered(entry))
        guard let name = chosen.name else { message = chosen.error ?? ""; return false }
        if let error = SportFollowLogic.addName(follows, sport, name).error { message = error; return false }
        await save({ state in
            let added = SportFollowLogic.addName(state, sport, name)
            return added.error == nil ? added.state : nil
        }, done: { "Following \(name)." })
        let followed = self.entry(sport)?.teams.contains { SportFollowLogic.same($0, name) } ?? false
        if followed {
            PigHaptic.play(.follow)
        } else if let now = self.follows, let refused = SportFollowLogic.addName(now, sport, name).error {
            // 1.6.1 (A1, Codex round 1): the list read before the save refused the name (another device filled the
            // sport meanwhile): say why, never the last save's success line
            message = refused
        } else if self.entry(sport) == nil {
            // Codex fix check: another device stopped following the sport meanwhile
            message = Self.sportGone(sport)
        }
        return followed
    }

    /// 1.3.1: Search's line when its follows cannot be changed now (offline, or never read).
    /// 1.6.1 (Codex fix check): a Follow whose sport another device stopped following before the save read the list.
    nonisolated package static func sportGone(_ sport: String) -> String { "Not saved: \(sport) isn't followed any more." }

    nonisolated package static let cannotChange = "Not saved: your follows can't be changed until the server answers. Try again."

    /// 1.6.1 (A1): the line a Follow press shows: nil once followed, else why not (the model's `message`, or
    /// `cannotChange` when it has none).
    nonisolated package static func followLine(followed: Bool, message: String) -> String? {
        followed ? nil : (message.isEmpty ? cannotChange : message)
    }

    /// 1.3.1: Follow from Search. The team's name as the search spells it (the server's rosters), followed in `sport`,
    /// with the sport and `league` added first when the account does not follow them, in one save. Nothing is tried
    /// while the follows cannot be changed (`canEdit`). -> whether it is followed now; when not, `message` says why.
    @discardableResult
    package func followTeam(_ name: String, sport: String, league: String) async -> Bool {
        guard let follows, canEdit else { message = Self.cannotChange; return false }
        if LibrarySearchFollow.followedName(name, sport: sport, in: follows) == nil,
           let error = LibrarySearchFollow.following(follows, name: name, sport: sport, league: league).error {
            message = error
            return false
        }
        message = ""
        let known = await save({ state in
            let next = LibrarySearchFollow.following(state, name: name, sport: sport, league: league)
            return next.error == nil && next.state != state ? next.state : nil
        }, done: { "Following \(name)." })
        let followed = known && (self.follows.map { LibrarySearchFollow.followedName(name, sport: sport, in: $0) != nil } ?? false)
        if followed { PigHaptic.play(.follow) } else if message.isEmpty { message = Self.cannotChange }
        return followed
    }

    /// 1.3.1: Search's line for a team whose league neither the follows nor the catalogue know.
    package static func unknownLeague(_ name: String) -> String { "\(name) can't be followed: PigTV has no sport for its league." }

    /// 1.3.1: a press on Search's team row: the team followed, or not, as the row offered (`wanted`). Follows that cannot
    /// be changed (never read, or offline after a failed read or save) are read again first; the press keeps its meaning
    /// whatever they say now (Codex: a lost answer's retry never does the opposite). -> the line Search shows, nil when
    /// all went well.
    package func setFollowed(_ wanted: Bool, team name: String, league: String, ask: Ask) async -> String? {
        if !canEdit { await load() }
        guard canEdit else { return Self.cannotChange }
        guard let change = LibrarySearchFollow.toggle(name: name, league: league, followed: !wanted, follows: follows,
                                                      catalog: catalog) else { return Self.unknownLeague(name) }
        switch change {
        case .follow(let sport, let league):
            if await followTeam(name, sport: sport, league: league) { return nil }
            return message.isEmpty ? Self.cannotChange : message
        case .unfollow(let sport, let stored):
            let result = await unfollowTeam(sport, stored, ask: ask)
            if result.done { return result.warning }
            return message.isEmpty ? Self.cannotChange : message
        }
    }

    /// What `unfollowTeam` came to: whether the team is unfollowed, and what to say of a "Record every game" that could
    /// not be stopped (or read), which must be seen although the team is unfollowed.
    nonisolated package struct Unfollowed: Equatable, Sendable {
        package let done: Bool
        package var warning: String? = nil
    }

    /// 1.3.1 (Codex high): Unfollow from Search. The "Record every game" choice is asked first, then the follows are
    /// saved, and only once that save has taken the name out are the rules the user chose to stop deleted (each only if
    /// it is still the one asked about). A save that cannot be sent (`canEdit`) or fails leaves the team followed and its
    /// rule recording; `message` then says why. Every stored spelling of the name goes (`personKey`: the server can hold
    /// both "Atletico" and "Atlético"), found in the list as the save reads it.
    @discardableResult
    package func unfollowTeam(_ sport: String, _ name: String, ask: Ask) async -> Unfollowed {
        guard canEdit else { message = Self.cannotChange; return Unfollowed(done: false) }
        message = ""
        var left = SportFollowLogic.Leftover()
        var stop: [(name: String, id: Int)] = []
        if rulesAvailable, !isFixture {
            await loadRules() // what is set now
            if !rulesKnown {
                left.unknown = true
            } else {
                // Found among the rules themselves, whatever spelling each has: after a lost answer the follows no longer
                // name them (Codex). Each is asked about on its own.
                for rule in SportFollowLogic.rulesFor(rules, sport: sport, name: name) where rule.isOn {
                    let keep = await ask(SportFollowLogic.keepRecordingQuestion(rule.match))
                    if !keep { stop.append((name: rule.match, id: rule.id)) }
                }
            }
        }
        let known = await save({ state in
            let stored = LibrarySearchFollow.followedNames(name, sport: sport, in: state)
            return stored.isEmpty ? nil : SportFollowLogic.removeNames(state, sport, stored)
        })
        let gone = follows.map { LibrarySearchFollow.followedName(name, sport: sport, in: $0) == nil } ?? false
        guard known, gone, !offline else {
            if message.isEmpty { message = Self.cannotChange }
            return Unfollowed(done: false)
        }
        // Saved: a removal of its rule in Recordings whose Undo is open goes ahead (#301), then those chosen here.
        if rulesKnown { settleRemovedRules(sport, SportFollowLogic.rulesFor(ruleStore.rules, sport: sport, name: name).map(\.match)) }
        for chosen in stop {
            do {
                if try await deleteRule(asked: chosen.id) == .rulesUnknown { left.unknown = true }
            } catch { left.failed.append(chosen.name) }
        }
        let said = SportFollowLogic.after("Unfollowed \(name).", left)
        showDone(said)
        return Unfollowed(done: true, warning: left == SportFollowLogic.Leftover() ? nil : said)
    }

    package func unfollow(_ sport: String, _ name: String, ask: Ask) async {
        settleRemovedRules(sport, [name])
        let left = await forgetRules(sport, [name], ask: ask)
        await save({ SportFollowLogic.removeNames($0, sport, [name]) }, done: { SportFollowLogic.after("Unfollowed \(name).", left) })
    }

    package func accept(_ suggestion: SportSuggestions.Suggestion) async {
        await save({ SportFollowLogic.addLeague($0, suggestion.sport, suggestion.league) }, done: { "Added \(suggestion.label)." })
    }

    package func decline(_ suggestion: SportSuggestions.Suggestion) async {
        guard !isFixture else { suggestions.removeAll { $0 == suggestion }; return }
        struct Body: Encodable { let team: String; let league: String }
        struct Done: Decodable { let success: Bool? }
        do {
            let _: Done = try await client.request("sports/suggestions/decline", method: "POST", body: Body(team: suggestion.team, league: suggestion.league))
        } catch {
            message = "Not saved: \(UserMessage.text(for: error) ?? "the change was cancelled.")"
        }
        await loadSuggestions()
    }

    // MARK: Record every game (C-M kind `team`, D-41 point 11)

    /// #301: a team's rule removed in Scheduled whose Undo is still open is settled (the removal goes ahead) before an
    /// unfollow decides about its rule: otherwise no question is asked and Undo would bring back a rule for a team no
    /// longer followed. The user has already said they do not want that rule.
    /// #313 item 3: only those teams' rules: another action's open Undo is not committed by it.
    private func settleRemovedRules(_ sport: String, _ names: [String]) {
        guard rulesKnown, let ruleOwner else { return }
        let pending = ruleStore.rules.filter(removed)
        for name in names {
            if let rule = SportFollowLogic.ruleFor(pending, sport: sport, name: name) {
                ruleOwner.settlePendingRemoval(RecordingsHome.key(rule))
            }
        }
    }

    /// D-41 point 11: unfollowing a team asks whether to keep its "Record every game"; not kept, it is deleted. -> the
    /// names whose rule could not be stopped, or that the rules could not be read (said, never hidden behind "Unfollowed").
    package func forgetRules(_ sport: String, _ names: [String], ask: Ask) async -> SportFollowLogic.Leftover {
        var left = SportFollowLogic.Leftover()
        guard !names.isEmpty, rulesAvailable, !isFixture else { return left }
        await loadRules() // what is set now, not when the section opened
        guard rulesKnown else { left.unknown = true; return left }
        for name in names {
            guard let rule = rule(sport, name), rule.isOn else { continue }
            if await ask(SportFollowLogic.keepRecordingQuestion(name)) { continue }
            do {
                if try await deleteRule(sport, name, asked: rule.id) == .rulesUnknown { left.unknown = true }
            } catch { left.failed.append(name) }
        }
        return left
    }

    /// What a change through the rules' owner came to.
    private enum RuleOutcome { case sent, unchanged, rulesUnknown }

    /// #278: one change through the rules' owner, chosen by `choose` once its turn comes. Codex (high, on 214): while the
    /// rules cannot be read (the first read has not answered, or a read failed, also one made by the change it waited
    /// for), nothing is chosen: an existing rule would look absent, and On would POST a new one instead of switching it
    /// on, or bring back one whose removal is pending.
    private func changeRule(_ ruleOwner: any RecordingRuleOwner, _ choose: () -> RuleChange?) async throws -> RuleOutcome {
        var unknown = false
        let sent = try await ruleOwner.changeRule { [self] in
            guard rulesKnown else { unknown = true; return nil }
            return choose()
        }
        return sent ? .sent : unknown ? .rulesUnknown : .unchanged
    }

    /// #278: deletes the rule the user was asked about, through the owner once its turn comes, unless it has gone or
    /// been removed in Recordings meanwhile (never a second DELETE). The owner reloads the rules after it.
    @discardableResult
    private func deleteRule(_ sport: String, _ name: String, asked id: Int) async throws -> RuleOutcome {
        guard let ruleOwner else { return .unchanged }
        return try await changeRule(ruleOwner) { [self] in
            guard let now = rule(sport, name), now.id == id else { return nil }
            return .delete(id: id)
        }
    }

    /// 1.3.1: the same for the very rule asked about, whatever its spelling.
    private func deleteRule(asked id: Int) async throws -> RuleOutcome {
        guard let ruleOwner else { return .unchanged }
        return try await changeRule(ruleOwner) { [self] in rules.contains { $0.id == id } ? .delete(id: id) : nil }
    }

    /// On: a rule switched off in Recordings is switched back on (its settings kept), else a new one. Off: asks, then
    /// deletes it (recordings already made stay).
    /// #278: through the rules' one owner, after any recordings change in flight (the row shows busy meanwhile), and
    /// decided from the rules as they are when its turn comes. A rule whose removal in Recordings is pending is left
    /// alone (its switch waits for it). The owner reloads the rules after a change, so Scheduled has it at once.
    package func setRecording(_ sport: String, _ name: String, on: Bool, ask: Ask) async {
        let key = "\(sport)|\(name)"
        #if DEBUG
        if isFixture, on { fixtureRecordAll(sport, name); return }
        #endif
        guard !ruleBusy.contains(key), !isFixture, let ruleOwner else { return }
        ruleBusy.insert(key)
        defer { ruleBusy.remove(key) }
        do {
            var outcome = RuleOutcome.unchanged
            if on {
                var unknown = false
                var byName = false
                let answered = try await ruleOwner.changeRuleAnswering { [self] in
                    guard rulesKnown else { unknown = true; return nil }
                    guard !ruleRemovalPending(sport, name) else { return nil }
                    // Codex fix check: the row's rule (`rowRule`); with none it asks by name for a name of two teams.
                    if let current = rowRule(sport, name) { return .enable(id: current.id) }
                    // 1.16.0: with the server's `sportTeamIds`, the follow's ESPN team goes with the rule.
                    let team = teamID(sport, name)
                    byName = team == nil
                    return .add(RuleBody(kind: "team", match: name, sport: sport, espnId: team?.espnId, league: team?.league))
                }
                outcome = answered.sent ? .sent : unknown ? .rulesUnknown : .unchanged
                if outcome == .sent, byName, answered.rule?.espnId != nil {
                    // Codex fix check: asked by name, answered with one team's id rule: not this row's rule.
                    message = Self.notSavedTryAgain
                    await loadRules()
                    return
                }
                if outcome == .sent { showDone("Recording every \(name) game.") }
            } else if let current = rowRule(sport, name), await ask(SportFollowLogic.stopRecordingQuestion(name)) {
                // Codex fix check: decided again when its turn comes: only the very rule confirmed, if it is still the
                // row's (it may have become one team's id rule meanwhile); else nothing, and the rules are read again.
                outcome = try await changeRule(ruleOwner) { [self] in
                    rowRule(sport, name)?.id == current.id ? .delete(id: current.id) : nil
                }
                if outcome == .sent { message = "" }
            }
            // The rules could not be read when its turn came: nothing was sent, and the page says so.
            if outcome == .rulesUnknown { message = "Not saved: \(PageWords.rulesFailed)" }
            // Nothing sent: the rules are read again, as before #278 (the owner reloads after a change).
            if outcome != .sent { await loadRules() }
        } catch {
            message = "Not saved: \(UserMessage.text(for: error) ?? "the change was cancelled.")"
        }
    }

    // MARK: 1.16.0 Settings › Sport on the Apple TV and the iPad (SPEC-sport-home.md Mocks 8-11)

    /// The server keeps ESPN team ids (`sportTeamIds`): the PUT carries `teamIds`, a team rule its `espnId`, and Add
    /// favourite is offered (its search route is new with the flag).
    package var hasTeamIds: Bool { isFixture ? fixtureTeamIds : client.info?.features.sportTeamIds == true }
    private var fixtureTeamIds = false

    /// The followed name's ESPN team, with the server's flag and only when the name is one team (else nil: by name).
    package func teamID(_ sport: String, _ name: String) -> SportTeamID? {
        guard hasTeamIds, let ids = entry(sport)?.ids(of: name), ids.count == 1 else { return nil }
        // Independent review (medium): a name followed as two teams (Sydney FC in two leagues) asks by name, so its rule
        // keeps covering both; one team sends its id.
        return ids.first
    }

    /// Codex R1 (H2): a favourite card's team rule, by identity (`SettingsSportHome.teamRule`).
    /// 1.19.0 Codex R2 (medium): over the club's stored names (`storedAliases`), so the ring, Next recording and Record
    /// on/off of a card merged from two names see a name rule saved under either.
    package func teamRule(_ sport: String, _ name: String, team: SportTeamID?) -> RecordingRule? {
        SettingsSportHome.teamRule(rules, sport: sport, name: name, team: team,
                                   aliases: SettingsSportHome.storedAliases(of: team, entry: entry(sport), name: name))
    }

    /// Q1: a favourite's rose ring: its Record all games rule is on (and not being removed).
    package func recordsAll(_ sport: String, _ name: String, team: SportTeamID? = nil) -> Bool {
        teamRule(sport, name, team: team)?.isOn == true
    }

    /// The My favourites cards, with the follows' teams' logos (`logos`), the Add favourite results' (`keptLogos`) and
    /// their rings.
    package func favourites(logos: [SportFront.Follow]) -> [SettingsSportHome.Favourite] {
        guard let follows else { return [] }
        return SettingsSportHome.favourites(follows, logos: logos, kept: keptLogos, label: { self.label($0) }) { sport, name, team in
            self.recordsAll(sport, name, team: team)
        }
    }

    /// Q4 (act, then Undo): Favourite off. The card's team (`team`; nil: the name, which has no id) leaves the sport at
    /// once, with no question; the name goes with its last id. Its Record all games rule is left as it is (Recordings ›
    /// Recurring still lists it). Decided on the follows the save reads (Codex R1, H2/M4). -> exactly what Undo puts
    /// back; nil when nothing was saved (`message` says why) or it was already gone.
    package func unfollowNow(_ sport: String, _ name: String, team: SportTeamID? = nil) async -> SettingsSportHome.Removed? {
        let changed = SaveDecision<Bool>()
        let removed = await unfollowQueued { state in
            // Codex R2 (M3): a card drawn with no id acts only while its name still has none (else it would take every
            // team of that name another device has since chosen).
            if SettingsSportHome.nameCardIsStale(state, sport: sport, name: name, team: team) {
                changed.value = true
                return nil
            }
            return SettingsSportHome.removingTeam(state, sport: sport, name: name, team: team)
        }
        if changed.value == true { message = Self.teamChanged }
        return removed
    }

    nonisolated package static let teamChanged = "That team changed. Try again."

    /// The queued unfollow `remove` decides; Undo is offered only for one the server kept.
    private func unfollowQueued(_ remove: @escaping @MainActor (SportFollows) -> (state: SportFollows, removed: SettingsSportHome.Removed)?)
        async -> SettingsSportHome.Removed? {
        guard canEdit else { message = Self.cannotChange; return nil }
        let decided = SaveDecision<SettingsSportHome.Removed>()
        let known = await save({ state in
            guard let next = remove(state) else { return nil }
            decided.value = next.removed
            return next.state
        })
        guard known, !offline, let removed = decided.value, SettingsSportHome.isGone(removed, in: follows) else {
            if !known, message.isEmpty { message = Self.cannotChange }
            return nil
        }
        return removed
    }

    /// Undo of `unfollowNow` (and of Add favourite's off): exactly the name and ids it took, back in their sport (nothing
    /// when the sport has gone meanwhile; never a competition).
    package func restore(_ removed: SettingsSportHome.Removed) async {
        await save({ SettingsSportHome.restoring($0, removed) })
    }

    /// Choose competitions: a competition's switch, saved at once. Codex R1 (H1): what it does is decided when the save's
    /// turn comes, on the follows read then: the competition followed or unfollowed, or, when it is the sport's last (a
    /// sport keeps at least one, the server's rule), the sport stopped. Two quick offs on a two-league sport therefore end
    /// with the sport stopped, whatever the pop-up showed. Its team rules are left as they are: while none of the sport's
    /// competitions is followed they book nothing (the server, Q2). An older server (no `sportTeamIds`) books every
    /// competition for them, so there the stop waits while one of this account's (`me`) records. -> what was kept; nil
    /// when nothing was (or nothing needed changing).
    package func setCompetition(_ sport: String, _ league: String, on: Bool, me: String?,
                        keepsLast: Bool = false) async -> SettingsSportHome.CompetitionChange? {
        guard canEdit else { message = Self.cannotChange; return nil }
        let decided = SaveDecision<SettingsSportHome.CompetitionChange>()
        let blocked = SaveDecision<Bool>()
        let unreadable = SaveDecision<Bool>()
        // Codex fix check (#408): a server without `sportTeamIds` books every competition for a team rule whose maker
        // follows none of its sport's, so there the sport is not stopped while a team rule of it is on. The rules are read
        // fresh and unfiltered (one behind an open Undo counts) on the list the PUT is built from, just before it.
        var check: (@MainActor (SportFollows) async -> Bool)?
        if !hasTeamIds, rulesAvailable, !on {
            check = { [self] state in
                guard case .some(.stopSport) = SettingsSportHome.competitionChange(state, sport: sport, league: league, on: on, keepsLast: keepsLast)?.change
                else { return true }
                let read: [RecordingRule]
                if isFixture {
                    read = ruleStore.rules
                } else {
                    do {
                        read = try await client.request("recordings/rules")
                    } catch {
                        unreadable.value = true
                        blocked.value = true
                        return false
                    }
                }
                guard SettingsSportHome.stopWouldWiden(sport, rules: read) else { return true }
                blocked.value = true
                return false
            }
        }
        let known = await save({ state in
            guard let next = SettingsSportHome.competitionChange(state, sport: sport, league: league, on: on, keepsLast: keepsLast) else { return nil }
            decided.value = next.change
            return next.state
        }, check: check)
        if blocked.value == true {
            message = unreadable.value == true ? SettingsSportHome.rulesUnreadable : SettingsSportHome.updateToStop(sport)
            return nil
        }
        guard known, !offline, let change = decided.value else { return nil }
        switch change {
        case .add:
            return entry(sport)?.leagues.contains(league) == true ? change : nil
        case .remove:
            // (first Mac run) a later off that stopped the sport took this one's competition with it: still removed
            return entry(sport)?.leagues.contains(league) != true ? change : nil
        case .stopSport:
            // Codex fix check (server: a team rule whose maker follows none of its sport's competitions books nothing,
            // Q2): the sport stopped is the plain follows PUT; its team rules are left alone and resume with its Undo.
            return entry(sport) == nil ? change : nil
        }
    }

    /// Undo of a sport stopped: the sport back in its place, as it was (its team rules book again on their own). ->
    /// whether it is back.
    /// 1.19.0 Codex R2 (medium): the Undo uses the snapshot up as it starts (its toast has already gone), so one that is
    /// not saved leaves nothing behind: a later tile press follows the sport afresh, never reviving its old competitions
    /// and favourites (and so their recording rules) with no toast left to say so.
    @discardableResult
    package func restoreSport(_ removed: SettingsSportHome.RemovedSport) async -> Bool {
        forgetStopped(removed)
        let known = await save({ SettingsSportHome.restoringSport($0, removed) })
        return known && !offline && entry(removed.entry.sport) != nil
    }

    /// 1.19.0 Codex R1 (medium): the sports stopped whose Undo is open, by sport (`SettingsSportUndo.stoppedFollowing`
    /// keeps one until its toast ends, its Undo is pressed or the sport is back), so the tile's press restores the entry
    /// (`followingSport`).
    @ObservationIgnored private(set) package var stoppedSports: [String: SettingsSportHome.RemovedSport] = [:]

    package func keepStopped(_ removed: SettingsSportHome.RemovedSport) { stoppedSports[removed.entry.sport] = removed }

    /// The Undo of `removed` has ended (or the sport is back): a later press follows it afresh.
    package func forgetStopped(_ removed: SettingsSportHome.RemovedSport) {
        if stoppedSports[removed.entry.sport] == removed { stoppedSports[removed.entry.sport] = nil }
    }

    /// #436 (Board D2): a sport tile pressed while not followed: the sport followed at once with its first competition
    /// on (`SportFollowLogic.addSport`, today's rule); the tile's line says what was switched on, so no words. -> whether
    /// it is followed now.
    /// 1.19.0 Codex R1 (medium): while its stop's Undo is open, the stopped entry comes back instead (`followingSport`);
    /// its snapshot is kept until the sport is followed again (a press that was not saved can be tried again, or Undone).
    @discardableResult
    package func followSportNow(_ sport: String) async -> Bool { await followSportAdding(sport).followed }

    /// `followSportNow`, and what this press added for its own Undo: nil when the save found the sport followed already (on
    /// another device), brought back a stopped one, or had no answer (what a later read finds may be another device's).
    package func followSportAdding(_ sport: String) async -> (followed: Bool, added: SportFollows.Entry?) {
        guard canEdit else { message = Self.cannotChange; return (false, nil) }
        let stopped = stoppedSports[sport]
        let adds = SaveDecision<Bool>()
        let added = SaveDecision<SportFollows.Entry>()
        await save({ [catalog] state in
            adds.value = stopped == nil && state.entry(sport) == nil
            return SettingsSportHome.followingSport(state, sport, stopped: stopped, catalog: catalog)
        }, answered: { answer in
            if adds.value == true { added.value = answer.entry(sport) }
        })
        let followed = entry(sport) != nil
        if followed, let stopped { forgetStopped(stopped) }
        if followed { PigHaptic.play(.follow) }
        return (followed, followed ? added.value : nil)
    }

    /// #436 (Board D2): a followed sport's tile pressed: the sport stopped at once, no question (Q4: act, then Undo),
    /// decided on the follows the save reads. Its team rules are left alone (while none of its competitions is followed
    /// they book nothing, Q2, and they resume with the Undo). An older server (no `sportTeamIds`) books every
    /// competition for them, so there the stop waits while a team rule of the sport records (as Choose competitions'
    /// last competition did, Codex fix check #408). -> the entry and its place for Undo; nil when nothing was stopped.
    /// `only`: an Undo of following it stops the entry it added, never one changed since (a competition or a team chosen).
    package func stopFollowingNow(_ sport: String, only: SportFollows.Entry? = nil) async -> SettingsSportHome.RemovedSport? {
        guard canEdit else { message = Self.cannotChange; return nil }
        let decided = SaveDecision<SettingsSportHome.RemovedSport>()
        let blocked = SaveDecision<Bool>()
        let unreadable = SaveDecision<Bool>()
        var check: (@MainActor (SportFollows) async -> Bool)?
        if !hasTeamIds, rulesAvailable {
            check = { [self] state in
                guard state.entry(sport) != nil else { return true }
                let read: [RecordingRule]
                if isFixture {
                    read = ruleStore.rules
                } else {
                    do {
                        read = try await client.request("recordings/rules")
                    } catch {
                        unreadable.value = true
                        blocked.value = true
                        return false
                    }
                }
                guard SettingsSportHome.stopWouldWiden(sport, rules: read) else { return true }
                blocked.value = true
                return false
            }
        }
        // 1.19.0 Codex R2 (high): the stop's snapshot is kept the moment the server confirms it, before the tile shows
        // Off (the names and suggestions are read after that), so a press in that window restores the entry.
        let known = await save({ state in
            guard let index = state.sports.firstIndex(where: { $0.sport == sport }),
                  only == nil || state.sports[index] == only else { return nil }
            decided.value = SettingsSportHome.RemovedSport(entry: state.sports[index], index: index)
            return SportFollowLogic.removeSport(state, sport)
        }, check: check, kept: { [self] answer in
            guard answer.entry(sport) == nil, let removed = decided.value else { return }
            keepStopped(removed)
            // #439 (1.20.0): a stop whose answer was lost but which the read again confirms is kept: the "Not saved" line
            // that loss wrote is wrong beside its Undo toast, so it goes (as an answered stop clears the line).
            message = SettingsSportHome.messageAfterConfirmedStop(message)
        })
        if blocked.value == true {
            message = unreadable.value == true ? SettingsSportHome.rulesUnreadable : SettingsSportHome.updateToStop(sport)
            return nil
        }
        guard known, !offline, let removed = decided.value, entry(sport) == nil else {
            // no Undo is offered: nothing may be left behind for a later press
            if let removed = decided.value { forgetStopped(removed) }
            return nil
        }
        return removed
    }

    /// Add favourite: whether a search row is followed (`SettingsSportHome.isFavourite`).
    package func isFavourite(_ result: SportNameSearch.Result) -> Bool { SettingsSportHome.isFavourite(result, in: follows) }

    /// Add favourite's switch, saved at once: on adds the name with its ESPN id (and the sport, or the competition, when
    /// not followed yet); off takes that row's id (and the name once it has none left). -> whether the row now says `on`.
    @discardableResult
    package func setFavourite(_ result: SportNameSearch.Result, on: Bool) async -> Bool {
        guard on else { return await unfavourite(result) != nil }
        guard canEdit, let follows else { message = Self.cannotChange; return false }
        if let error = SettingsSportHome.adding(follows, result, catalog: catalog).error { message = error; return false }
        // #431: the result's logo is kept for the new card (the follows' own may come later, or not from an older server).
        if let logo = FixtureText.cached(result.logo) { keptLogos[SettingsSportHome.keptLogoKey(result)] = logo }
        await save({ [catalog = self.catalog] state in
            let next = SettingsSportHome.adding(state, result, catalog: catalog)
            return next.error == nil ? next.state : nil
        })
        let now = isFavourite(result)
        if now { PigHaptic.play(.follow) }
        return now
    }

    /// Codex R1 (M4): Add favourite's off, decided on the follows the save reads. -> exactly the name and ids it took
    /// (Undo restores those, and adds no competition); nil when nothing was kept.
    package func unfavourite(_ result: SportNameSearch.Result) async -> SettingsSportHome.Removed? {
        await unfollowQueued { SettingsSportHome.removingResult($0, result) }
    }

    /// Record all games on, for a favourite card's team (Codex R1, H2): its own rule switched back on when it has one
    /// (`teamRule`), else a new rule with that team's ESPN id and competition (the server's `sportTeamIds`).
    package func startRecording(_ sport: String, _ name: String, team: SportTeamID?) async {
        let key = "\(sport)|\(name)"
        // Codex R2 (M3): a card drawn with no id acts only while its name still has none.
        if let follows, SettingsSportHome.nameCardIsStale(follows, sport: sport, name: name, team: team) {
            message = Self.teamChanged
            return
        }
        #if DEBUG
        if isFixture { fixtureRecordAll(sport, name, team: team); return }
        #endif
        guard !ruleBusy.contains(key), let ruleOwner else { return }
        ruleBusy.insert(key)
        defer { ruleBusy.remove(key) }
        do {
            let sendsId = hasTeamIds
            var unknown = false
            var byName = false
            let first = try await ruleOwner.changeRuleAnswering { [self] in
                guard rulesKnown else { unknown = true; return nil }
                guard !ruleRemovalPending(sport, name) else { return nil }
                switch SettingsSportHome.recordOn(teamRule(sport, name, team: team), team: team, sendsId: sendsId) {
                case .none: return nil
                case .some(.enable(let id)): return .enable(id: id)
                case .some(.add(let id)):
                    byName = id == nil
                    return .add(RuleBody(kind: "team", match: name, sport: sport, espnId: id?.espnId, league: id?.league))
                }
            }
            let outcome: RuleOutcome = first.sent ? .sent : unknown ? .rulesUnknown : .unchanged
            // Codex fix check: the rule the server answered (id, enabled, dormant) decides, not the list read after it
            // (that read may fail, and a server before 1100 answers no `espnLeague` to find the card's rule by). An add
            // answered off has been switched on by the owner already, in the same change (its answer is the PUT's).
            if outcome == .sent, let answer = first.rule, answer.id != nil, let enabled = answer.enabled {
                if byName, answer.espnId != nil {
                    // Codex fix check: asked by name, answered with one team's id rule: not this card's rule.
                    message = Self.notSavedTryAgain
                    await loadRules()
                    return
                }
                if answer.dormant == true {
                    message = Self.followToRecord(sport, name)
                    await loadRules()
                    return
                }
                guard enabled else {
                    message = Self.notRecording(name)
                    await loadRules()
                    return
                }
                showDone("Recording every \(name) game.")
                return
            }
            if outcome == .sent, teamRule(sport, name, team: team)?.isOn == false {
                // Codex fix check (#408): an id rule that took over a name rule switched off may answer off (servers
                // before 1098): it is switched on before the page says it records.
                let again = try await changeRule(ruleOwner) { [self] in
                    guard let now = teamRule(sport, name, team: team), !now.isOn else { return nil }
                    return .enable(id: now.id)
                }
                guard again == .sent || teamRule(sport, name, team: team)?.isOn == true else {
                    message = again == .rulesUnknown ? "Not saved: \(PageWords.rulesFailed)" : Self.notRecording(name)
                    await loadRules()
                    return
                }
            }
            if outcome == .sent {
                guard teamRule(sport, name, team: team)?.isOn == true else {
                    message = Self.notRecording(name)
                    return
                }
                showDone("Recording every \(name) game.")
            }
            if outcome == .rulesUnknown { message = "Not saved: \(PageWords.rulesFailed)" }
            if outcome != .sent { await loadRules() }
        } catch {
            message = "Not saved: \(UserMessage.text(for: error) ?? "the change was cancelled.")"
        }
    }

    nonisolated package static func notRecording(_ name: String) -> String { "Not saved: \(name) is not recording yet. Try again." }
    nonisolated package static let notSavedTryAgain = "Not saved: try again."
    /// The rule answered dormant (its maker follows none of the sport's competitions, so it books nothing).
    nonisolated package static func followToRecord(_ sport: String, _ name: String) -> String {
        "Not saved: follow a \(sport) competition to record \(name)."
    }

    /// Codex R2 (H2): the other cards of this name that share the card's name-only rule (its other ESPN teams with no
    /// rule of their own); nil when the card's rule is its own. A shared name rule is one setting for all of them: Record
    /// off on any turns it off (their rings all go).
    package func sharingCards(_ sport: String, _ name: String, team: SportTeamID?) -> [SportTeamID]? {
        guard let entry = entry(sport) else { return nil }
        return SettingsSportHome.sharingCards(rules, entry: entry, name: name, team: team)
    }

    /// Codex R2 (H2): Record all games can be switched off on this card unless its rule is a name rule it shares with
    /// another card that another account made (as other people's rules, it is left to them).
    package func recordingOffIsLocked(_ sport: String, _ name: String, team: SportTeamID?, me: String?) -> Bool {
        guard sharingCards(sport, name, team: team) != nil, let shared = teamRule(sport, name, team: team) else { return false }
        return shared.createdByName != nil && shared.createdByName != me
    }

    /// Record all games off (Q4): the card's rule (`teamRule`, never another team's) goes at once with the Undo toast
    /// ("Stopped recording Arsenal games"), sent once the Undo has run out, as Recordings removes a rule. -> whether it
    /// was offered.
    @discardableResult
    package func stopRecordingWithUndo(_ sport: String, _ name: String, team: SportTeamID? = nil, aliases: [String] = [],
                               presenter: AppPresenter) -> Bool {
        if let follows, SettingsSportHome.nameCardIsStale(follows, sport: sport, name: name, team: team) {
            message = Self.teamChanged
            return false
        }
        guard rulesKnown, !ruleIsBusy(sport, name), let current = teamRule(sport, name, team: team), current.isOn,
              let owner = ruleOwner else {
            return false
        }
        // Codex fix check: Undo only for a card that is then off (another rule would still record it: nothing done).
        guard !SettingsSportHome.stillRecords(after: current, rules: rules, sport: sport, name: name, team: team,
                                              aliases: aliases) else {
            message = SettingsSportHome.stillRecording(name)
            return false
        }
        return owner.removeRuleWithUndo(current, message: SettingsSportHome.stoppedRecording(name), presenter: presenter)
    }

    /// Add favourite's search (`GET sports/names/search?q=`; the fixture's own list offline).
    package func searchNames(_ query: String) async throws -> [SportNameSearch.Result] {
        #if DEBUG
        if isFixture { return SportFollowFixtures.search(query) }
        #endif
        let answer: SportNameSearch = try await client.request("sports/names/search", query: [URLQueryItem(name: "q", value: query)])
        return answer.results
    }

    #if DEBUG
    /// The fixture's Record all games on: the card's rule switched on in the owner's store, else a new one with its team's
    /// id (nothing is requested).
    private func fixtureRecordAll(_ sport: String, _ name: String, team: SportTeamID? = nil) {
        guard let store = ruleOwner?.recordingStore else { return }
        let current = SettingsSportHome.teamRule(store.rules, sport: sport, name: name, team: team,
                                                 aliases: SettingsSportHome.storedAliases(of: team, entry: entry(sport), name: name))
        switch SettingsSportHome.recordOn(current, team: team, sendsId: hasTeamIds) {
        case .none: break
        case .some(.enable(let id)):
            if let index = store.rules.firstIndex(where: { $0.id == id }) { store.rules[index].enabled = true }
        case .some(.add(let teamID)):
            // As the server (C-U, 1099): another account's dormant rule of the team (or of its name, with no id) is taken
            // over, switched on.
            if let index = store.rules.firstIndex(where: { rule in
                rule.dormant == true && rule.kind == "team" && rule.sport == sport
                    && ((teamID.map { SettingsSportHome.isRule(rule, of: $0, name: name) } ?? false)
                        || (rule.espnId == nil && SportFollowLogic.same(rule.match, name)))
            }) {
                store.rules[index].dormant = false
                store.rules[index].enabled = true
                store.rules[index].createdByName = "tester"
                if let teamID { store.rules[index].espnId = teamID.espnId; store.rules[index].espnLeague = teamID.league }
            // As the server (C-U): an id rule asked for by the maker of a name rule of that name takes it over.
            } else if let teamID, let current, current.espnId == nil, let index = store.rules.firstIndex(where: { $0.id == current.id }) {
                store.rules[index].espnId = teamID.espnId
                store.rules[index].espnLeague = teamID.league
                store.rules[index].enabled = true
            } else {
                let id = (store.rules.map(\.id).max() ?? 0) + 1
                store.rules.append(RecordingRule(id: id, kind: "team", match: name, enabled: true, sport: sport,
                                                 createdByName: "tester", espnId: teamID?.espnId,
                                                 espnLeague: teamID?.league))
            }
        }
    }

    #endif

    #if DEBUG
    /// Offline UI fixtures: nothing is requested; changes apply locally.
    /// #280 (`PIGTV_UI_TEST_SETTINGS_SPORT_STATE`): Settings › Sport in one of its states: `loading` (no answer, and
    /// none comes), `failed` (no answer and no copy), `empty` (nothing followed), `stale` (the last copy, offline).
    package func setFixtureState(_ state: String) {
        isFixture = true
        scoreDelay.useFixture()
        switch state {
        case "loading":
            follows = nil
            loadFailed = false
        case "failed":
            follows = nil
            loadFailed = true
        case "empty":
            follows = SportFollows(spoilerFree: follows?.spoilerFree ?? false, sports: [])
            suggestions = []
        case "stale":
            offline = true
        case "many": // a full account: the page scrolls, and its rows hold long names
            follows = SportFollowFixtures.many
            suggestions = []
        default: break
        }
    }

    package func setFixture(_ follows: SportFollows, catalog: SportCatalog, names: [String: SportNames.Fixture] = [:],
                    suggestions: [SportSuggestions.Suggestion] = [], rules: [RecordingRule]? = nil, teamIds: Bool = false) {
        isFixture = true
        fixtureTeamIds = teamIds
        scoreDelay.useFixture()
        self.follows = follows
        self.catalog = catalog
        self.names = names.mapValues(\.names)
        self.kinds = names.mapValues(\.kind)
        self.suggestions = suggestions
        fixtureRules = rules != nil
        // The fixture's rules go where the page reads them: the owner's store (no request is made).
        ruleOwner?.recordingStore.rules = rules ?? []
    }
    #endif
}

#if DEBUG
extension SportNames {
    /// A league's names for an offline fixture.
    nonisolated package struct Fixture: Sendable {
        package let kind: String
        package let names: [String]

        package init(kind: String, names: [String]) {
            self.kind = kind
            self.names = names
        }
    }
}
#endif

#if DEBUG
/// Offline data for Settings › Sport (PIGTV_UI_TEST_SCREEN=settings-sport).
package enum SportFollowFixtures {
    package static let catalog = SportCatalog(sports: [
        .init(sport: "Football", leagues: [
            .init(league: "Premier League", heading: "Domestic leagues"), .init(league: "A-League", heading: "Domestic leagues"),
            .init(league: "League Cup", heading: "Cups"), .init(league: "Champions League", heading: "Europe"),
            .init(league: "Internationals", label: "International (men)", heading: "International")]),
        .init(sport: "Cricket", leagues: [.init(league: "Cricket", label: "International (men)", heading: "International"),
                                          .init(league: "BBL", heading: "Franchise")]),
        .init(sport: "Rugby league", leagues: [.init(league: "NRL")]),
        .init(sport: "Tennis", leagues: [.init(league: "Grand Slams"), .init(league: "ATP Tour"), .init(league: "WTA Tour")])
    ])
    package static let follows = SportFollows(spoilerFree: true, sports: [
        .init(sport: "Football", leagues: ["Premier League", "Champions League"], teams: ["Arsenal", "Liverpool"],
              // 1.16.0: Arsenal's ESPN team (Liverpool has none: saved before the server kept ids).
              teamIds: [SportTeamID(name: "Arsenal", espnId: "359", league: "Premier League")]),
        .init(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"])
    ])

    /// 1.3.1 (Mark's photo): more sports than the page is high, the longest names in each.
    package static let many = SportFollows(spoilerFree: true, sports: [
        .init(sport: "Football", leagues: ["Premier League", "Champions League", "Internationals", "A-League"],
              teams: ["Wolverhampton Wanderers", "Western Sydney Wanderers", "Borussia Mönchengladbach", "Arsenal"]),
        .init(sport: "Cricket", leagues: ["Cricket", "BBL"], teams: ["Royal Challengers Bengaluru", "Sunrisers Eastern Cape", "Australia"]),
        .init(sport: "Rugby league", leagues: ["NRL"], teams: ["Canterbury-Bankstown Bulldogs", "South Sydney Rabbitohs", "Brisbane Broncos"]),
        .init(sport: "Tennis", leagues: ["Grand Slams", "ATP Tour", "WTA Tour"], teams: ["Alejandro Davidovich Fokina", "Botic van de Zandschulp"]),
        .init(sport: "Basketball", leagues: ["NBA"], teams: ["Minnesota Timberwolves", "Oklahoma City Thunder"]),
        .init(sport: "Baseball", leagues: ["MLB"], teams: ["Arizona Diamondbacks", "Philadelphia Phillies"]),
        .init(sport: "Motorsport", leagues: ["F1"], teams: ["Andrea Kimi Antonelli", "Max Verstappen"]),
        .init(sport: "Golf", leagues: ["PGA Tour"], teams: ["Christiaan Bezuidenhout"])
    ])

    package static func apply(to model: SportFollowSettingsModel?) {
        let day = 86_400_000.0
        let soon = (Date().timeIntervalSince1970 * 1000).rounded() + 3 * day
        model?.setFixture(follows, catalog: catalog, names: [
            "Premier League": .init(kind: "team", names: ["Arsenal", "Aston Villa", "Chelsea", "Liverpool", "Manchester City", "Tottenham Hotspur"]),
            "Champions League": .init(kind: "team", names: ["Arsenal", "Barcelona", "Liverpool", "Real Madrid"]),
            "Cricket": .init(kind: "team", names: ["Australia", "England", "India", "South Africa"])
        ], suggestions: [
            .init(sport: "Football", team: "Arsenal", league: "League Cup", label: "League Cup", start: soon)
        ], rules: [RecordingRule(id: 7, kind: "team", match: "Arsenal", enabled: true, sport: "Football", createdByName: "mark")],
           // 1.16.0: the server keeps ESPN ids (Add favourite shows) unless PIGTV_UI_TEST_NO_TEAM_IDS=1.
           teamIds: ProcessInfo.processInfo.environment["PIGTV_UI_TEST_NO_TEAM_IDS"] != "1")
        // 1.16.0 (Mock 9): Arsenal's rule has booked its next game, the team pop-up's Next recording.
        let booked = #"{"id":41,"title":"Arsenal v Liverpool","channel_name":"Optus Sport 1","program_start":\#(soon),"program_end":\#(soon + 7_200_000),"status":"scheduled","rule_id":7}"#
        if let schedule = try? JSONDecoder().decode(ScheduledRecording.self, from: Data(booked.utf8)) {
            model?.ruleOwner?.recordingStore.schedules = [schedule]
        }
    }

    /// 1.16.0: Add favourite's offline answers (the server's order: teams first, then people), by name.
    package static let searchResults: [SportNameSearch.Result] = [
        .init(name: "Arsenal", espnId: "359", league: "Premier League", sport: "Football"),
        .init(name: "Aston Villa", espnId: "362", league: "Premier League", sport: "Football"),
        .init(name: "Sydney FC", espnId: "8200", league: "A-League", sport: "Football"),
        .init(name: "Sydney FC", espnId: "8201", league: "League Cup", sport: "Football"),
        .init(name: "Australia", espnId: "2", league: "Cricket", sport: "Cricket"),
        .init(name: "Alex de Minaur", espnId: nil, league: "ATP Tour", sport: "Tennis", kind: "person")
    ]

    package static func search(_ query: String) -> [SportNameSearch.Result] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SportNameSearch.asks(q) else { return [] }
        return searchResults.filter { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
#endif

/// Build 2 D10: `PUT sports/follows` with the sports' order alone (server 1022, C-U "Follows order").
nonisolated package struct SportOrderPatch: Encodable, Sendable {
    package let order: [String]
}

/// 1.6.1 (A2): `PUT sports/follows` with only what changed, `{ spoilerFree }` or `{ sports }` (the server has taken either
/// alone since 0391, C-U), so a Hide scores saved on another device between this one's read and its save is not undone
/// by a follow change, nor a follow by a Hide scores change. A nil field is left out of the body.
/// 1.16.0: each sport carries its `teamIds` only when the server has `sportTeamIds` (`teamIds`); an older server refuses an
/// unknown field (400). Sent without them, the server keeps the ids of the names still followed.
nonisolated package struct SportFollowsPatch: Encodable, Equatable, Sendable {
    package var spoilerFree: Bool?
    package var sports: [SportFollows.Entry]?
    /// Whether the sports carry their `teamIds` (the server's `sportTeamIds`).
    package var teamIds = false

    /// What `next` changes in `current`, each field only if it changed; nil when nothing did (Codex round 1, high: a
    /// no-op Follow sent Hide scores as the read found it, over a change saved meanwhile).
    package static func between(_ current: SportFollows, _ next: SportFollows, teamIds: Bool = false) -> SportFollowsPatch? {
        let patch = SportFollowsPatch(spoilerFree: next.spoilerFree == current.spoilerFree ? nil : next.spoilerFree,
                                      sports: next.sports == current.sports ? nil : next.sports, teamIds: teamIds)
        return patch.spoilerFree == nil && patch.sports == nil ? nil : patch
    }

    /// One sport as sent: its ids only with the flag (and only those of names it follows), each as name, espnId and
    /// league (`SportTeamID.Sent`; 1.19.0 Codex R1: the id's own encoding keeps the logo and short name for the cache).
    private struct Sent: Encodable {
        let sport: String
        let leagues: [String]
        let teams: [String]
        let teamIds: [SportTeamID.Sent]?
    }

    private enum CodingKeys: String, CodingKey { case spoilerFree, sports }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(spoilerFree, forKey: .spoilerFree)
        if let sports {
            let sent = sports.map { Sent(sport: $0.sport, leagues: $0.leagues, teams: $0.teams, teamIds: teamIds ? $0.sentTeamIds.map(\.sent) : nil) }
            try c.encode(sent, forKey: .sports)
        }
    }

    package init(spoilerFree: Bool? = nil, sports: [SportFollows.Entry]? = nil, teamIds: Bool = false) {
        self.spoilerFree = spoilerFree
        self.sports = sports
        self.teamIds = teamIds
    }
}

/// Codex R1: what a queued save's closure decided on the follows its turn read (set inside the closure, read once the save
/// is over). Main-actor isolated (the module's default), as the save's closure is.
final package class SaveDecision<Value> {
    package var value: Value?
    package init() {}
}

