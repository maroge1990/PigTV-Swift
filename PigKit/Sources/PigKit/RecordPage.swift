import SwiftUI

// D-44 batch 5 (Apple 114), remade to Mark's final design (#358, 20 Nov 2026; the web's Record window, server 0882): the
// one record page, opened from the long-press menu's More options… (the TV Guide and Sport alike) and from every Record
// button. A centred sheet on Apple TV and iPad, a half-height sheet on iPhone. Its main page: the header (the date and
// time once), What (this one, or a rule: every new episode / every episode; every <team> game / every <league> game) as a
// switch, then two rows: Channel (a page of the channels that carry it) and Extra time (a page of two steppers, Start
// early and Finish late), then Record and Cancel. A programme already scheduled opens as "Set to record": its padding can
// change (C-M since 0444, `PUT recordings/scheduled/:id`; Finish late only once it records) with Done, and Cancel
// recording acts at once with the 10 s Undo. The choices are pure (`RecordPlan`, tested in RecordPageTests and
// RecordSheetTests).
// 1.12.0 (items 2 and 12, Mark 15 Dec): on the Apple TV a game's pop-up has no What pills (header, Quality, Extra time,
// one Record button); a show keeps its three, in one row of one width, never cut (`RecordPopUpRules`). The Channel row
// is Quality there (S17, Q6 A): the feed's quality over its channel's name, ›, opening the ✓ list of feeds inside the card
// (`FeedQualityLabel`).

/// A team on the page's header (a Sport card's competitor) and the name "Every <team> game" follows.
nonisolated package struct RecordTeam: Equatable, Sendable {
    package let name: String
    /// A cached same-server logo, or nil (a monogram disc).
    package var logo: String? = nil

    package init(name: String, logo: String? = nil) {
        self.name = name
        self.logo = logo
    }
}

/// What the record page records.
nonisolated package struct RecordRequest: Identifiable, Sendable {
    /// One channel that carries it, on that channel's own times.
    package struct Airing: Identifiable, Sendable {
        package let channel: GuideChannel
        package let programme: GuideProgramme
        package var quality: SportQuality? = nil
        /// D-65 (#265): the measured quality, else nil (the badge then comes from `quality`).
        package var measured: MeasuredQuality? = nil
        /// D-65 (#266): the server's name key, else nil (grouped on the name).
        package var nameKey: String? = nil
        /// C-R #353: the airing's own guide end when the card's `end` is rolled on (an overrun); nil: the programme's end.
        package var guideEnd: Double? = nil
        /// A channel can carry several airings (a Test's two days, C-R `slots`): each is its own choice.
        package var id: String { "\(channel.id)@\(Int64(programme.startTime))" }
        package var chip: QualityChip? { QualityChip.make(measured: measured, quality: quality) }
        /// Its guide bounds (C-R #353): what schedules and cancellations are matched by, never the rolled end.
        package var guideBounds: (start: Double, end: Double) { (programme.startTime, guideEnd ?? programme.endTime) }

        package init(
            channel: GuideChannel,
            programme: GuideProgramme,
            quality: SportQuality? = nil,
            measured: MeasuredQuality? = nil,
            nameKey: String? = nil,
            guideEnd: Double? = nil
        ) {
            self.channel = channel
            self.programme = programme
            self.quality = quality
            self.measured = measured
            self.nameKey = nameKey
            self.guideEnd = guideEnd
        }
    }

    package let title: String
    /// The league (Sport), shown in the kicker.
    package var league: String? = nil
    /// Best first; one for a guide programme.
    package let airings: [Airing]
    /// C-M since 0440: the Sport card's game, sent with the schedule.
    package var gameId: String? = nil
    package var teams: [RecordTeam] = []
    /// The team a rule is for: the one the caller named (a follow's card, the hero's follow), else the one followed side;
    /// nil when neither or both sides are followed (#49: never the first match of two).
    package var followedTeam: String? = nil
    /// Every followed side (both when the account follows both teams).
    package var followedTeams: [String] = []

    /// "Record every <team> game"'s team: `followedTeam`, else (nobody followed) the first side, else nil: with both sides
    /// followed and no team named, the record page offers each (#49).
    package var everyGameTeam: String? { followedTeam ?? (followedTeams.isEmpty ? teams.first?.name : nil) }
    /// The league's catalogue sport ("Football"), for a `team` rule.
    package var sport: String? = nil
    package var isGame = false
    /// Change recording: the active schedule this is.
    package var schedule: ScheduledRecording? = nil
    /// C-R #353: the card's `recordingCancelling` (its game's schedules being cancelled, with their guide slots); nil when
    /// the card has none or the server is older (then the client's own inference decides Cancelling…).
    package var serverCancelling: [SportsGame.CancellingSlot]? = nil
    /// When the request was built (its card's `recordingCancelling` is that old, or older).
    package var builtAt = Date()
    /// Shown on opening (a quick Record from a menu that failed).
    package var error: String? = nil
    /// The channel to start on (a channel row's "Record on <channel>"), by its id; else the best.
    package var preferredChannel: String? = nil
    /// A sport request's bound schedule per airing (`Airing.id`), when it has several: the page is Change recording for
    /// a chosen airing that has one and Record for one that has none (Codex review of #347). Nil: `schedule` is the
    /// whole request's (a guide programme).
    package var airingSchedules: [String: ScheduledRecording]? = nil
    /// The airing to start on (`Airing.id`: its channel and guide start), when the bound schedule is one of several
    /// airings of that channel (C-R `slots`); else the first airing of `preferredChannel`.
    package var preferredAiring: String? = nil
    /// #345: a game to come that the guide does not list yet (#234), with no airings: "This game" is its `game` rule.
    package var listing: Listing? = nil

    /// #345: Record when it's listed (or Don't record it, once set) on the record page, as the card's question did.
    package struct Listing: Sendable {
        package let game: SportsGame
        package let offer: SportFutureRecord.Offer
        /// This device's answer, so the cards say it at once: the rule added, or nil once removed (`SportPresenter`).
        package var answered: @MainActor @Sendable (Int?) -> Void = { _ in }
    }

    package var id: String {
        if let listing { return "listing|\(listing.game.id)" }
        return "\(schedule.map { "s\($0.id)" } ?? "new")|\(airings.first?.id ?? "")|\(Int64(airings.first?.programme.startTime ?? 0))"
    }

    package init(
        title: String,
        league: String? = nil,
        airings: [Airing],
        gameId: String? = nil,
        teams: [RecordTeam] = [],
        followedTeam: String? = nil,
        followedTeams: [String] = [],
        sport: String? = nil,
        isGame: Bool = false,
        schedule: ScheduledRecording? = nil,
        serverCancelling: [SportsGame.CancellingSlot]? = nil,
        builtAt: Date = Date(),
        error: String? = nil,
        preferredChannel: String? = nil,
        airingSchedules: [String: ScheduledRecording]? = nil,
        preferredAiring: String? = nil,
        listing: Listing? = nil
    ) {
        self.title = title
        self.league = league
        self.airings = airings
        self.gameId = gameId
        self.teams = teams
        self.followedTeam = followedTeam
        self.followedTeams = followedTeams
        self.sport = sport
        self.isGame = isGame
        self.schedule = schedule
        self.serverCancelling = serverCancelling
        self.builtAt = builtAt
        self.error = error
        self.preferredChannel = preferredChannel
        self.airingSchedules = airingSchedules
        self.preferredAiring = preferredAiring
        self.listing = listing
    }
}

/// The page's choices. Pure; tested.
nonisolated package enum RecordPlan {
    package enum What: Hashable, Sendable {
        case this
        case everyNewEpisode
        case everyEpisode
        case everyTeam(String)
        case everyLeague(String)
    }

    /// The What choices: this one, then the rules. A game: every game of the followed team
    /// (else of each side), then every game of its league. A programme: every new episode, every episode. Change
    /// recording has none (it is one schedule).
    package static func whats(_ request: RecordRequest) -> [What] {
        guard request.schedule == nil else { return [] }
        var out: [What] = [.this]
        if request.isGame || request.league != nil {
            // #49: the team named or the one followed side; both sides when both (or neither) are followed.
            let teams = request.followedTeam.map { [$0] } ?? request.teams.prefix(2).map(\.name)
            out += teams.map(What.everyTeam)
            if let league = request.league?.trimmingCharacters(in: .whitespaces), !league.isEmpty,
               league.lowercased() != "sport" {
                out.append(.everyLeague(league))
            }
        } else {
            out += [.everyNewEpisode, .everyEpisode]
        }
        return out
    }

    /// 1.12.0 (items 2 and 12, Mark 06:04Z): the choices the pop-up shows. A game's pop-up on the Apple TV shows none (it
    /// records this game alone: `.this`, the single-game schedule); a show keeps its three; Change recording has none.
    /// `gamePills`: the look's (`RecordPopUpLook.gamePlanPills`: the iPhone alone keeps a game's pills since 1.12.1).
    package static func shownWhats(_ request: RecordRequest, gamePills: Bool) -> [What] {
        let choices = Self.whats(request)
        let isGame = request.isGame || request.league != nil
        return RecordPopUpRules.offersPlans(isGame: isGame, choices: choices.count, gamePills: gamePills) ? choices : []
    }

    /// A What choice's words on the switch (#358: the date and time are the header's alone). `short`: the iPhone's
    /// narrow switch ("All Bulls", "All NBA", Mark's iPhone design).
    package static func title(_ what: What, request: RecordRequest, leagueLabel: String? = nil, short: Bool = false) -> String {
        switch what {
        case .this:
            return request.isGame || request.league != nil ? "This game" : "This programme"
        case .everyNewEpisode:
            return "Every new episode"
        case .everyEpisode:
            return "Every episode"
        case .everyTeam(let team):
            let named = shortTeam(team, league: request.league)
            return short ? "All \(named)" : "Every \(named) game"
        case .everyLeague(let league):
            let name = leagueLabel ?? league
            if short { return "All \(name)" }
            return request.teams.count == 2 ? "Every \(name) game" : "Everything in \(name)"
        }
    }

    /// The header's one date line (#358: shown once, never under the rows): the chosen airing's day and times, or a game
    /// the guide does not list yet's day and start.
    package static func when(_ request: RecordRequest, airing: RecordRequest.Airing?, now: Date) -> String? {
        if let airing {
            return "\(DetailText.day(airing.programme.start, now: now)) · \(airing.programme.timeRange)"
        }
        guard let listing = request.listing else { return nil }
        let start = SportFrontText.date(listing.game.start)
        return "\(DetailText.day(start, now: now)) · \(start.formatted(date: .omitted, time: .shortened))"
    }

    /// The rule a What makes (nil for "this one").
    package static func rule(_ what: What, request: RecordRequest, before: Int?, after: Int?) -> RuleBody? {
        let channel = request.airings.first?.channel
        switch what {
        case .this:
            return nil
        case .everyNewEpisode, .everyEpisode:
            return RuleBody(kind: "series", match: request.title, sourceId: channel?.sourceId, channelId: channel?.rawID,
                            channelName: channel?.name, preBufferMin: before, postBufferMin: after,
                            newOnly: what == .everyNewEpisode)
        case .everyTeam(let team):
            // C-M `team` (0414) needs the team's sport; without it, a keyword `sport` rule on the name.
            if let sport = request.sport, !sport.isEmpty {
                return RuleBody(kind: "team", match: team, preBufferMin: before, postBufferMin: after, sport: sport)
            }
            return RuleBody(kind: "sport", match: team, preBufferMin: before, postBufferMin: after)
        case .everyLeague(let league):
            return RuleBody(kind: "sport", match: league, preBufferMin: before, postBufferMin: after)
        }
    }

    // MARK: Extra time (#358)

    /// The server's ranges (C-M since 0444: whole minutes, 0-60 and 0-180, as a rule's).
    package static let maxStartEarly = 60
    package static let maxFinishLate = 180

    /// The usual Start early and Finish late: what the server applies when the page sends none; nil while not known.
    package struct Usual: Equatable, Sendable {
        package var before: Int?
        package var after: Int?
    }

    /// Settings' padding as the server has it (`GET /api/settings`, C-M #358: `defaultPreBufferMin`, `defaultPostBufferMin`;
    /// any signed-in user or paired device may read it). Codex review of 366 (high): the steppers started from the
    /// server's shipped 1 and 5, so with Settings' Finish late 30 one + sent 6 and shortened the recording.
    package struct PadDefaults: Equatable, Sendable {
        package let before: Int
        package let after: Int

        /// The two fields from the settings answer: whole minutes within the server's ranges, else nil (not known).
        package static func decode(_ data: Data) -> PadDefaults? {
            struct Body: Decodable {
                let defaultPreBufferMin: Lenient<Double>?
                let defaultPostBufferMin: Lenient<Double>?
            }
            guard let body = try? JSONDecoder().decode(Body.self, from: data),
                  let pre = body.defaultPreBufferMin?.value, let post = body.defaultPostBufferMin?.value,
                  pre.isFinite, post.isFinite, pre == pre.rounded(), post == post.rounded(),
                  (0...Double(maxStartEarly)).contains(pre), (0...Double(maxFinishLate)).contains(post) else { return nil }
            return PadDefaults(before: Int(pre), after: Int(post))
        }

        package init(before: Int, after: Int) {
            self.before = before
            self.after = after
        }
    }

    /// #358 (C-M "a game's usual Finish late is 0"): what the server stops at ESPN's end, with no Finish late, when the
    /// page sends none: a Sport card's game recorded on its own (its id is sent; a game the guide does not list yet is its
    /// `game` rule), a `team` rule's games, and a schedule made for a game. A keyword `sport` rule (a league, a team whose
    /// sport is not known) and a guide programme keep Settings' Finish late.
    package static func followsGame(_ what: What, request: RecordRequest) -> Bool {
        if let schedule = request.schedule { return schedule.game != nil }
        switch what {
        case .this: return request.gameId != nil
        case .everyTeam: return rule(what, request: request, before: nil, after: nil)?.kind == "team"
        case .everyNewEpisode, .everyEpisode, .everyLeague: return false
        }
    }

    /// The usual padding for this choice: Settings' Start early, and Finish late 0 for a game ESPN follows, else Settings';
    /// nil where it depends on Settings and they are not known (the stepper waits).
    package static func usual(_ what: What, request: RecordRequest, settings: PadDefaults?) -> Usual {
        Usual(before: settings?.before, after: followsGame(what, request: request) ? 0 : settings?.after)
    }

    /// The Extra time row's value: "Usual" while both are the usual, else "2 min early, 8 min late" (the web's words).
    /// `before`/`after`: the values shown (the edit, the schedule's, or the usual), nil while not known; a side not
    /// known is left out.
    package static func extraWords(before: Int?, after: Int?, usual: Usual) -> String {
        let early = before ?? usual.before, late = after ?? usual.after
        if early == usual.before && late == usual.after { return "Usual" }
        return [early.map { "\($0) min early" }, late.map { "\($0) min late" }].compactMap { $0 }.joined(separator: ", ")
    }

    /// A stepper's value in words ("8 min").
    package static func minutes(_ value: Int) -> String { "\(value) min" }

    /// One press of − or + (`delta` ±1): the new value, within 0 and `limit`. A new recording's value that comes back to
    /// the usual is nil again, so nothing is sent and a later switch to a rule with another usual follows that rule
    /// (Codex on the web window, #358); Change recording keeps the number (it is compared with the schedule's).
    /// `shown`: the value the stepper shows (nil while none is known: nothing changes).
    package static func stepped(_ shown: Int?, by delta: Int, usual: Int?, limit: Int, keepsValue: Bool) -> Int? {
        guard let shown else { return nil }
        let next = min(limit, max(0, shown + delta))
        return !keepsValue && next == usual ? nil : next
    }

    /// Whether − (`delta` < 0) or + can still move the value shown (never while it is not known).
    package static func canStep(_ shown: Int?, by delta: Int, limit: Int) -> Bool {
        guard let shown else { return false }
        return delta < 0 ? shown > 0 : shown < limit
    }

    /// The Extra time draft: what the person changed, per field (nil: untouched). Codex review of 366 (high): Set to
    /// record's draft was seeded from the schedule as the page opened, so once the list refreshed (another device changed
    /// Finish late) every difference counted as an edit and Done sent the old value back. Now nothing is seeded: an
    /// untouched field shows the schedule as the list has it now and is never sent.
    package struct PadDraft: Equatable, Sendable {
        package var before: Int? = nil
        package var after: Int? = nil

        /// The draft a page opens with, a new recording and Set to record alike: nothing changed.
        package static func opening(_ request: RecordRequest) -> PadDraft { PadDraft() }

        /// A stepper's value: the person's edit, else the schedule's as the list has it now (Set to record), else the
        /// usual; nil while none is known.
        package static func shown(_ edit: Int?, schedule: Int?, usual: Int?) -> Int? { edit ?? schedule ?? usual }

        /// What Done sends: only the fields the person changed, and of those only what differs from the schedule now.
        package func change(_ live: ScheduledRecording) -> ScheduleChangeBody? { RecordPlan.change(live, before: before, after: after) }
    }

    /// Start early can change only before it records.
    package static func canChangeStartEarly(_ schedule: ScheduledRecording) -> Bool { schedule.status != "recording" }

    /// What Done sends: only what changed (Start early not once it records); nil when nothing has.
    package static func change(_ schedule: ScheduledRecording, before: Int?, after: Int?) -> ScheduleChangeBody? {
        var body = ScheduleChangeBody()
        if canChangeStartEarly(schedule), let before, before != schedule.startEarly { body.preBufferMin = before }
        if let after, after != schedule.finishLate { body.postBufferMin = after }
        return body == ScheduleChangeBody() ? nil : body
    }

    /// The line where What is when it is already set to record (the web's words).
    package static func stateWords(_ schedule: ScheduledRecording?, gone: Bool) -> String {
        if gone { return "Ended" }
        switch schedule?.status {
        case "recording": return "Recording now"
        case "waiting": return "Waiting to record"
        default: return "Set to record"
        }
    }

    // MARK: Channel (#358)

    /// Whether the Channel row opens the Channel page: when there is more than one airing to choose. Set to record, it
    /// records where it was set; a sport request's airings stay choosable while one of them is set to record (Codex review
    /// of #347: another day of a Test stays recordable), as before.
    package static func channelChoosable(_ opened: RecordRequest, changing: Bool) -> Bool {
        opened.airings.count > 1 && (!changing || opened.airingSchedules != nil)
    }

    /// Whether the airings differ in time (a Test's two days, a later showing): only then does the Channel page show each
    /// row's day and times.
    package static func channelsTimed(_ request: RecordRequest) -> Bool {
        guard let first = request.airings.first else { return false }
        return request.airings.contains {
            $0.programme.startTime != first.programme.startTime || $0.programme.endTime != first.programme.endTime
        }
    }

    /// A Channel page row's second line: its day and times when the airings differ in time, else nothing.
    package static func channelDetail(_ airing: RecordRequest.Airing, timed: Bool, now: Date) -> String? {
        timed ? "\(DetailText.day(airing.programme.start, now: now)) \(airing.programme.timeRange)" : nil
    }

    /// 1.12.0 (item 12, S17, Q6 A): the Apple TV's Quality list, one row per feed (quality first, the channel's name
    /// under it, no numbers), best first (the airings' order); the ✓ starts on the best (`openingAiring`).
    package static func qualityRows(_ request: RecordRequest) -> [FeedQualityLabel.Row] {
        FeedQualityLabel.rows(request.airings.map {
            FeedQualityLabel.Feed(measured: $0.measured, server: $0.quality, channelName: $0.channel.name,
                                  start: $0.programme.startTime)
        })
    }

    /// 1.12.0 (item 12, Q6 A): whether the Quality row opens the list: a choice to make (`channelChoosable`) of more than
    /// one row. A single feed shows its quality and takes no focus.
    package static func qualityChoosable(_ opened: RecordRequest, changing: Bool) -> Bool {
        channelChoosable(opened, changing: changing) && FeedQualityLabel.isChoice(qualityRows(opened))
    }

    /// The copy a Channel page row shows and selects: the chosen one when it is in the row, else the row's best. Codex
    /// review of 366 (medium): the row showed the chosen copy (a later HD airing, the bound schedule) but selected the
    /// row's best (an earlier UHD airing), so pressing the ticked row switched airing and turned Set to record into Record.
    package static func rowCopy(_ group: ChannelNameGroup<Int>, chosen: Int) -> Int {
        group.indices.contains(chosen) ? chosen : group.best.copy
    }

    /// D-65 (#266): the Channel page's rows: one per channel name, its copies' qualities as chips (best first; copies with
    /// the same name and quality fold into one chip). Each copy is its index in `request.airings`; a chip selects its first.
    package static func channelGroups(_ request: RecordRequest) -> [ChannelNameGroup<Int>] {
        // C-R #353 `slots`: a channel with several airings (a Test's two days) is a row per airing, each with its day.
        let repeated = Set(Dictionary(grouping: request.airings, by: \.channel.id).filter { $0.value.count > 1 }.keys)
        return ChannelGrouping.group(Array(request.airings.indices), name: { request.airings[$0].channel.name },
                              serverKey: { index in
                                  let airing = request.airings[index]
                                  guard repeated.contains(airing.channel.id) else { return airing.nameKey }
                                  return "\(airing.nameKey ?? airing.channel.name)@\(Int64(airing.programme.startTime))"
                              },
                              airing: { (start: request.airings[$0].programme.startTime, end: request.airings[$0].programme.endTime) },
                              chip: { request.airings[$0].chip })
    }

    // MARK: Binding the page to its schedule

    /// Codex 5a round 1 (medium): which schedule the page is about. A channel chosen explicitly (`preferred`) is that
    /// channel's schedule, or a new recording when it has none; otherwise the first channel that has one, and the page
    /// shows that channel (its id is returned), so Change recording never shows one channel and changes another.
    /// A channel can carry several airings (C-R `slots`): the airing returned (`index`) is the one whose schedule is bound,
    /// so the page opens on it (a Test's scheduled day two, not day one), matched by channel plus guide start.
    package static func bind(schedules: [ScheduledRecording?], channels: [String], preferred: String?)
        -> (schedule: ScheduledRecording?, channel: String?, index: Int?) {
        if let preferred {
            let indices = channels.indices.filter { channels[$0] == preferred }
            if let first = indices.first {
                let index = indices.first { schedules.indices.contains($0) && schedules[$0] != nil } ?? first
                return (schedules.indices.contains(index) ? schedules[index] : nil, preferred, index)
            }
        }
        for (index, schedule) in schedules.enumerated() where schedule != nil && channels.indices.contains(index) {
            return (schedule, channels[index], index)
        }
        return (nil, nil, nil)
    }

    /// The request as the page shows it for the airing at `index` (Codex review of #347): with several airings, Change
    /// recording when that airing has its schedule, else Record (another day of a Test stays recordable while one day is
    /// set to record); a guide programme's request as it is.
    package static func forAiring(_ opened: RecordRequest, _ index: Int) -> RecordRequest {
        guard let perAiring = opened.airingSchedules, opened.airings.indices.contains(index) else { return opened }
        var shown = opened
        shown.schedule = perAiring[opened.airings[index].id]
        return shown
    }

    /// 1.6.2 (item 29, #329): what Record on `airing` does when this game is already set to record on another of its
    /// airings at the same time (another channel, or another quality of it): that schedule moves to `airing` ("Record on B
    /// instead", as the web), or, once it is recording, cannot. Nil: record as usual (no such schedule, `airing` is the
    /// one set to record, another day of a Test, or the schedule has gone or is being cancelled). `schedules`: the list
    /// as read at the press.
    package enum Move: Equatable, Sendable {
        case move(ScheduledRecording)
        case recordingNow(ScheduledRecording)
    }

    /// 1.15.0 (Codex R2 high): what a create-only press says when it finds the game already booked (`move` found it).
    package static func keptText(_ found: Move) -> String {
        let live: ScheduledRecording
        switch found {
        case .move(let row), .recordingNow(let row): live = row
        }
        guard let name = live.channel_name, !name.isEmpty else { return "Already set to record." }
        return live.status == "recording" ? "Already recording on \(name)." : "Already set to record on \(name)."
    }

    package static func move(_ request: RecordRequest, to airing: RecordRequest.Airing, schedules: [ScheduledRecording]) -> Move? {
        // Codex 1.6.2 round 1 (medium): decided on the press-time list, never on the bindings the page opened with: a
        // schedule another device made since then is found by its game, and a bound row is checked where it is now.
        guard let gameId = request.gameId else { return nil }
        let bound = request.airingSchedules ?? [:]
        let boundAiring = Dictionary(bound.map { ($0.value.id, $0.key) }, uniquingKeysWith: { a, _ in a })
        let chosen = airing.guideBounds
        for live in schedules where live.isActive && live.game == gameId {
            let start = live.program_start, end = live.guideEnd // ms, as the guide's times
            guard start < chosen.end, chosen.start < end else { continue } // another day: a recording of its own
            // Codex 1.6.2 round 2 (medium): the row as read at the press says where it is now (another device may have
            // moved it since the page opened): on the chosen airing already, nothing is sent.
            // Codex fix check: the feed by its identity (two qualities of a channel can share a name); by name only for a row
            // the server gave no identity.
            let sameFeed = live.channel_stable_id.map { stable in
                live.source_id == airing.channel.sourceId && stable == airing.channel.stableId
            } ?? (live.channel_name == airing.channel.name)
            if sameFeed, abs(start - airing.programme.startTime) < 1000 { return nil }
            if boundAiring[live.id] == airing.id, live.channel_name == nil { return nil } // no name to go by: the binding
            return live.status == "recording" ? .recordingNow(live) : .move(live)
        }
        return nil
    }

    /// The airing the page opens on: the bound airing (`preferredAiring`), else the first of `preferredChannel`, else the best.
    package static func openingAiring(_ request: RecordRequest) -> Int {
        request.preferredAiring.flatMap { id in request.airings.firstIndex { $0.id == id } }
            ?? request.preferredChannel.flatMap { id in request.airings.firstIndex { $0.channel.id == id } }
            ?? 0
    }

    /// Codex 5a round 1 (medium): the schedule as the refreshed list has it now, while the page is open; nil once it has
    /// finished, been cancelled or gone (the page then changes nothing).
    package static func live(_ opened: ScheduledRecording, in schedules: [ScheduledRecording]) -> ScheduledRecording? {
        schedules.first { $0.id == opened.id && $0.isActive }
    }

    package static let goneText = "This recording has finished or no longer exists, so it cannot be changed."

    /// It stops when the game ends: a Sport card's game (its id is sent), or a schedule the server links to one.
    package static func stopsWithGame(_ request: RecordRequest) -> Bool {
        if let schedule = request.schedule { return schedule.stopsWithEvent }
        return request.gameId != nil
    }

    /// #345: the note under a game the guide does not list yet (the words of #234's question).
    /// #341: only the offer to record says anything; a game already set to record has no note.
    package static func listingNote(_ listing: RecordRequest.Listing) -> String? {
        listing.offer == .record
            ? "It isn't in the TV guide yet. PigTV records it on its best channel as soon as it's listed."
            : nil
    }

    /// The primary button. 1.5.0 (R5): its words follow the chosen pill (Record game, Record every Bulls game, Record
    /// every NBA game).
    package static func primaryTitle(_ what: What, request: RecordRequest, leagueLabel: String? = nil) -> String {
        if request.schedule != nil { return "Done" }
        if what == .this, let listing = request.listing {
            return listing.offer == .record ? SportFutureRecord.recordTitle : SportFutureRecord.cancelTitle
        }
        switch what {
        case .this: return request.isGame || request.league != nil ? "Record game" : "Record programme"
        case .everyNewEpisode, .everyEpisode, .everyTeam, .everyLeague:
            let pill = title(what, request: request, leagueLabel: leagueLabel)
            return "Record " + pill.prefix(1).lowercased() + pill.dropFirst()
        }
    }

    /// 1.5.0 (R5): a team's name in a pill and its Record button: the nickname of a North American club ("Chicago
    /// Bulls" → "Bulls", "Boston Red Sox" → "Red Sox"), else the name as given ("Real Madrid", "Arsenal").
    package static func shortTeam(_ name: String, league: String?) -> String {
        let leagues: Set<String> = ["NBA", "NFL", "MLB", "NHL", "MLS", "WNBA"]
        guard let league = league?.uppercased(), leagues.contains(league) else { return name }
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return name }
        let twoWord: Set<String> = ["Red Sox", "White Sox", "Blue Jays", "Trail Blazers", "Maple Leafs", "Red Wings",
                                    "Blue Jackets", "Golden Knights", "Red Bulls"]
        let lastTwo = words.suffix(2).joined(separator: " ")
        return twoWord.contains(lastTwo) ? lastTwo : words[words.count - 1]
    }

    /// A programme already on air: only the rest of it is recorded. #341: no line about waiting for a provider connection.
    package static func streamNote(_ airing: RecordRequest.Airing?, now: Date) -> String? {
        guard let programme = airing?.programme, programme.start <= now else { return nil }
        return "It has started: only the rest of it is recorded."
    }
}

// MARK: Building a request

extension BrowseModel {
    /// A guide programme on its channel: Record, or Change recording when it is scheduled.
    func recordRequest(channel: GuideChannel, programme: GuideProgramme) -> RecordRequest {
        RecordRequest(title: programme.title, airings: [.init(channel: channel, programme: programme, quality: quality(of: channel),
                                                              measured: channel.measured?.known, nameKey: channel.nameKey)],
                      // Never Change recording of a schedule whose cancellation is in progress: the page shows
                      // Cancelling… then (Codex check of 320).
                      schedule: bindableSchedule(channel: channel, programme: programme))
    }

    /// A Sport event (with its C-O/C-R card when there is one: the game's id, its teams and their logos): every channel
    /// carrying it that has not ended, best first; Change recording on the channel that is scheduled (`RecordPlan.bind`),
    /// or on `preferredChannel` when it is, else a new recording there.
    /// `card` (#347): a sport page item's front card id, the recording's game when there is no card (`game`) itself.
    func recordRequest(event: SportEvent, game: SportsGame? = nil, team: String? = nil, now: Date = Date(),
                       preferredChannel: String? = nil, card: String? = nil) -> RecordRequest? {
        // C-R #353: the card's `slots` (each later airing of its channels too, a Test's day two), else its channels.
        let offered = game.flatMap { $0.slots?.value }.flatMap { $0.isEmpty ? nil : $0 }
            .map { SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime,
                              endTime: event.endTime, channels: $0, kind: event.kind, serverEventID: event.serverEventID) } ?? event
        let channels = SportFrontText.recordChoices(offered, now: now)
        let airings = (channels.isEmpty ? offered.best.map { [$0] } ?? [] : channels).map { channel in
            RecordRequest.Airing(channel: recordingRow(offered, on: channel), programme: offered.programme(on: channel),
                                 quality: channel.quality, measured: channel.measured, nameKey: channel.nameKey,
                                 guideEnd: channel.guideEndTime)
        }
        guard !airings.isEmpty else { return nil }
        let sides = recordSides(title: event.title, league: event.league, game: game, team: team)
        // A schedule whose cancellation is in progress is never bound as Change recording (the page waits with
        // Cancelling… until its outcome is known, Mark, 19 Nov 2026).
        // The card's game binds first (Codex review of #347, high): a row naming another game is never this one's.
        let gameId = game?.id ?? card
        let perAiring = airings.map { bindableSchedule(channel: $0.channel, programme: $0.programme, gameId: gameId) }
        let bound = RecordPlan.bind(schedules: perAiring,
                                    channels: airings.map(\.channel.id), preferred: preferredChannel)
        var request = RecordRequest(title: event.title, league: event.league, airings: airings, gameId: gameId,
                                    teams: sides.teams, followedTeam: sides.followed, followedTeams: sides.followedTeams,
                                    sport: sportFront.front?.sports.first { $0.league == event.league }?.sport, isGame: true,
                                    schedule: bound.schedule)
        request.preferredChannel = bound.channel
        // 1.12.0 (Codex R2 #10, Q6 A): a new recording (nothing bound, no channel asked for) opens on the best feed airing
        // the game now, else the first still to come, never a better feed starting later while the game is on.
        request.preferredAiring = bound.index.map { airings[$0].id }
            ?? RecordPopUpRules.defaultFeed(airings.map { (start: $0.programme.start, end: $0.programme.end) }, now: now)
                .map { airings[$0].id }
        if airings.count > 1 {
            request.airingSchedules = Dictionary(zip(airings, perAiring).compactMap { airing, schedule in
                schedule.map { (airing.id, $0) } }, uniquingKeysWith: { first, _ in first })
        }
        request.serverCancelling = game?.recordingCancelling?.value
        return request
    }

    /// #345: a game to come that the guide does not list yet (#234): the page with no airings, "This game" its `game`
    /// rule. Nil when there is nothing to offer (it has a listing, has started, or is not a two-sided game).
    func recordRequest(listing game: SportsGame, team: String? = nil, answered: SportFutureRecord.Answer? = nil,
                       now: Date = Date(), note: @escaping @MainActor @Sendable (Int?) -> Void = { _ in }) -> RecordRequest? {
        guard let offer = SportFutureRecord.offer(game, now: now, answered: answered) else { return nil }
        let sides = recordSides(title: game.title, league: game.league, game: game, team: team)
        return RecordRequest(title: game.title, league: game.league, airings: [], gameId: game.id, teams: sides.teams,
                             followedTeam: sides.followed, followedTeams: sides.followedTeams,
                             sport: sportFront.front?.sports.first { $0.league == game.league }?.sport, isGame: true,
                             listing: .init(game: game, offer: offer, answered: note))
    }

    /// A game's teams for the header and the team rules, and the team those rules follow (#49). Also the Choose a
    /// channel card's discs (item 18).
    func recordSides(title: String, league: String, game: SportsGame?, team: String?)
        -> (teams: [RecordTeam], followed: String?, followedTeams: [String]) {
        let teams: [RecordTeam]
        if let game, game.competitors.count == 2 {
            teams = game.competitors.map { RecordTeam(name: $0.name, logo: $0.cachedLogo) }
        } else if game == nil {
            let trimmed = league.trimmingCharacters(in: .whitespaces)
            teams = RuleChoices.sport(title: title, league: league)
                .filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }.prefix(2).map { RecordTeam(name: $0) }
        } else {
            teams = []
        }
        let front = sportFront.front
        // #49: the followed sides, all of them; the team named by the caller wins, never a guess between two.
        let followedTeams = game.map { game in
            game.followed == true
                ? SportFrontLayout.followedSides(game, names: front?.follows.map(\.name) ?? []).map { game.competitors[$0].name }
                : []
        } ?? []
        // A named team counts only when it is a side of this game (Codex 7a round 2): a driver or player follow on a
        // session card (F1, no competitors) names nobody a team rule could ever match, so no "every <name>" rule.
        let named = team.flatMap { team -> String? in
            if let game {
                guard game.competitors.count == 2 else { return nil }
                return SportFrontLayout.followedSide(game, names: [team]).map { game.competitors[$0].name }
            }
            return teams.first { $0.name.caseInsensitiveCompare(team) == .orderedSame }?.name
        }
        let followed = named ?? (followedTeams.count == 1 ? followedTeams[0] : nil)
        return (teams, followed, followedTeams)
    }
}

extension BrowseModel {
    /// The event on one chosen channel only (the Sports dashboard's "Record on <channel>").
    func recordRequest(event: SportEvent, on channel: SportEventChannel) -> RecordRequest? {
        recordRequest(event: SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime,
                                        endTime: event.endTime, channels: [channel], kind: event.kind))
    }
}

extension AppModel {
    /// Opens the record page for a Sport event (its card when there is one) through the app's presentation layer.
    /// `card` (#347): a sport page item's front card id (an F1 session, a fixture, a cricket match), sent as its `gameId`.
    func record(_ event: SportEvent, game: SportsGame? = nil, team: String? = nil, error: String? = nil,
                onChannel channel: String? = nil, card: String? = nil) {
        guard let browse, var request = browse.recordRequest(event: event, game: game, team: team, preferredChannel: channel,
                                                             card: card) else { return }
        request.error = error
        presenter.present(.record(request))
    }

    /// #345: the record page of a game the guide does not list yet (Record when it's listed); the Sport screen's
    /// presenter hears the answer, so its cards change at once (Apple 154).
    func recordWhenListed(_ game: SportsGame, team: String? = nil, presenter sport: SportPresenter?) {
        guard let browse,
              let request = browse.recordRequest(listing: game, team: team, answered: sport?.futureAnswer(game),
                                                 note: { [weak sport] rule in sport?.noteFuture(game, rule: rule) })
        else { return }
        presenter.present(.record(request))
    }
}

// MARK: The page

package struct RecordPage: View {
    /// Not observed (audit R05): the page draws the action state and the logos.
    package let model: BrowseModel
    private let actions: ActionState
    /// The schedules, so Change recording follows its schedule while open (it starts recording, or ends).
    private let store: RecordingsStore
    package let presenter: AppPresenter
    /// The request as opened; `request` is it for the chosen airing (`RecordPlan.forAiring`).
    package let opened: RecordRequest
    package let close: () -> Void
    private var request: RecordRequest { RecordPlan.forAiring(opened, airingIndex) }

    /// #358: the main page, or one of the two pages its rows open (inside the same sheet, with Back).
    package enum Screen: Hashable { case main, channel, extra }

    @State private var screen: Screen = .main
    @State private var what: RecordPlan.What = .this
    /// What the person changed in Extra time, per field (nil: untouched, never sent).
    @State private var draft: RecordPlan.PadDraft
    /// Settings' padding as this opening read it (`BrowseModel.loadRecordDefaults`); nil until then: the steppers that
    /// depend on it wait (never a copy from an earlier page).
    @State private var defaults: RecordPlan.PadDefaults?
    @State private var airingIndex = 0
    @State private var error: String?
    @State private var busy = false
    /// #452 (Codex R2, high): the presenter's presentation this card is (`AppPresenter.generation` as it first drew).
    @State private var shownAs: Int
    private enum Focus: Hashable { case primary, cancel, channelRow, extraRow, channel(Int), before, after }
    @FocusState private var focus: Focus?
    /// 1.11.1 (item 13): non-nil in the iPad's pop-up host (a card over the blurred page, not a form sheet).
    @Environment(\.pigPopUpCard) private var hosted

    package init(model: BrowseModel, presenter: AppPresenter, request: RecordRequest, close: @escaping () -> Void) {
        self.model = model
        self.actions = model.actions
        self.store = model.recordingStore
        self.presenter = presenter
        self.opened = request
        self.close = close
        _draft = State(initialValue: .opening(request))
        _error = State(initialValue: request.error)
        _airingIndex = State(initialValue: RecordPlan.openingAiring(request))
        _shownAs = State(initialValue: presenter.generation)
        #if DEBUG
        // T3 screenshots: PIGTV_UI_TEST_RECORD_PAGE=channel | extra opens the page on the Channel or Extra time page.
        switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORD_PAGE"] {
        case "channel", "quality": _screen = State(initialValue: .channel)
        case "extra": _screen = State(initialValue: .extra)
        default: break
        }
        #endif
    }

    private var airing: RecordRequest.Airing? {
        request.airings.indices.contains(airingIndex) ? request.airings[airingIndex] : request.airings.first
    }
    private var changing: Bool { request.schedule != nil }
    /// Change recording's schedule as it is now (nil: gone, or not Change recording).
    private var live: ScheduledRecording? { request.schedule.flatMap { RecordPlan.live($0, in: model.schedules) } }
    private var gone: Bool { changing && live == nil }
    private var primaryOff: Bool { busy }
    private var leagueLabel: String? { request.league.flatMap { model.sportFront.labels[$0] } }
    /// #345: "Don't record it" (a game set to record once listed): nothing to pad.
    private var stopsWaiting: Bool { what == .this && request.listing?.offer != nil && request.listing?.offer != .record }
    private var usual: RecordPlan.Usual { RecordPlan.usual(what, request: request, settings: defaults) }
    /// The schedule as the list has it now (Set to record), else as it opened.
    private var scheduleNow: ScheduledRecording? { live ?? request.schedule }
    private var shownBefore: Int? { RecordPlan.PadDraft.shown(draft.before, schedule: scheduleNow?.startEarly, usual: usual.before) }
    private var shownAfter: Int? { RecordPlan.PadDraft.shown(draft.after, schedule: scheduleNow?.finishLate, usual: usual.after) }
    /// Start early cannot change once it records, nor anything once the schedule has gone.
    private var startLocked: Bool { changing && (live.map { !RecordPlan.canChangeStartEarly($0) } ?? true) }
    private var started: Bool { changing && live?.status == "recording" }
    /// The iPhone's layout (Mark's iPhone design). By the device, not the size class: inside the iPad's card the width
    /// can be compact too, and the iPad takes the Apple TV's design (1.12.1, I1).
    private var compact: Bool {
        #if os(tvOS)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .phone
        #endif
    }
    /// 1.12.1 (I1): the design drawn: the Apple TV's, its iPad translation, or the iPhone's own.
    private var look: RecordPopUpLook {
        #if os(tvOS)
        .tv
        #else
        compact ? .phone : .pad
        #endif
    }
    /// The rows' group: filled with no border in the Apple TV design (the TV and iPad), outlined on the iPhone.
    private var groupFill: Color { look.groupBorder ? Metrics.groupFill : Color.pigRaised }

    package var body: some View {
        let now = Date()
        page(now: now)
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        // Back (Menu) on the Channel or Extra time page returns to the main page; on the main page it closes the sheet.
        .onExitCommand(perform: screen == .main ? nil : { show(.main) })
        #endif
        #if os(tvOS)
        // 1.5.0 (R5, Q2 A): a centred card over the page it came from, dimmed and blurred, not a full-screen page.
        // 1.12.0 (item 1): through the one pop-up background (S16), never one of its own.
        .pigPopUpBackground()
        #endif
        .modifier(SheetSize(screen: screen, compact: compact, hosted: hosted != nil))
        .interactiveDismissDisabled(busy)
        // 1.11.1 (item 13): the iPad's pop-up stays up while it saves, as its sheet did.
        .pigPopUpDismissDisabled(busy)
        .defaultFocus($focus, .primary)
        .accessibilityIdentifier("record.page")
        // Codex 5a round 1: once it records, Start early shows (and keeps) the schedule's own value, never an edit that
        // the server would refuse; the list is refreshed while Change recording is open.
        // Codex sign-off of #347: a card listing cancellations waits for a newer scheduled-list read; while open, every
        // accepted read is published to it, even one with the same rows.
        .onAppear { if opened.serverCancelling != nil { store.readWaiters += 1 } }
        .onDisappear { if opened.serverCancelling != nil { store.readWaiters = max(0, store.readWaiters - 1) } }
        // Another airing chosen: nothing changed on it yet (its own schedule's padding, else the usual), and "This game".
        .onChange(of: airingIndex) {
            draft = .opening(request)
            what = .this
        }
        // Codex review of 366 and sign-off of 368 (high): Settings' padding, read each time the page opens; the steppers
        // wait for it (a failed read leaves them off, and Record still works with the padding untouched, so the server
        // applies its own).
        .task { defaults = await model.loadRecordDefaults() }
        .task(id: changing) {
            guard changing, !model.isFixture else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                await model.loadRecordingsIfStale(maxAge: 19, quietly: true) // #239: shared with any other page
            }
        }
    }

    /// Opens a page of the sheet and puts focus where it belongs: on a page, its chosen row; back on the main page, the
    /// row that opened it (the web's window does the same).
    private func show(_ next: Screen) {
        let from = screen
        screen = next
        let target: Focus?
        switch next {
        case .main: target = from == .channel ? .channelRow : from == .extra ? .extraRow : .primary
        case .channel:
            if look.qualityRow {
                // 1.12.0 (item 12): the ticked feed's row (a folded twin focuses the row it is in).
                let rows = RecordPlan.qualityRows(request)
                target = .channel(FeedQualityLabel.tickedRow(rows, chosen: airingIndex).map { rows[$0].copy } ?? airingIndex)
            } else {
                target = .channel(airingIndex)
            }
        case .extra: target = startLocked ? .after : .before
        }
        Task { @MainActor in focus = target }
    }

    /// The sheet's page (the iPhone; the television's cover), or on the iPad the pop-up host's card.
    @ViewBuilder
    private func page(now: Date) -> some View {
        #if os(iOS)
        if hosted != nil {
            // 1.11.1 (items 13-14): a card over the blurred page, as every iPad pop-up, not a form sheet with a page
            // background of its own: the medium card's width, hugging its page up to the screen's room. A tap outside
            // closes it unless it is saving.
            GeometryReader { proxy in
                PadCard(width: .medium, chrome: false, close: { if !busy { close() } }) {
                    PadHugScroll(cap: CGFloat(PadCardMetrics.maxHeight(screen: Double(proxy.size.height)))) {
                        card(now: now).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(width: CGFloat(PadCardWidth.medium.fitted(screen: Double(proxy.size.width))))
                    .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                }
            }
            .ignoresSafeArea(.container)
        } else {
            sheetPage(now: now)
        }
        #else
        sheetPage(now: now)
        #endif
    }

    private func sheetPage(now: Date) -> some View {
        ZStack {
            #if !os(tvOS)
            PigPageBackground().ignoresSafeArea()
            #endif
            GeometryReader { geometry in
                ScrollView {
                    VStack {
                        card(now: now)
                            .frame(maxWidth: Metrics.cardWidth)
                            .padding(Metrics.outer)
                    }
                    .frame(maxWidth: .infinity, minHeight: Metrics.centred ? geometry.size.height : nil,
                           alignment: Metrics.centred ? .center : .top)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func card(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            switch screen {
            case .main: mainPage(now: now)
            case .channel:
                // 1.12.0 (item 12): the Quality ✓ list; 1.12.1 (I1, S17): the iPad's too. The iPhone keeps its Channel page.
                if look.qualityRow { qualityPage(now: now) } else { channelPage(now: now) }
            case .extra: extraPage
            }
        }
        .padding(Metrics.padding)
        // #340: flat, as the rest of the app: no drop shadow. On iPhone and iPad the sheet itself is the surface (Mark's
        // designs); the television's cover draws the card.
        .background(Metrics.cardFill, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(changing ? "Change recording of \(request.title)" : "Record \(request.title)")
    }

    // MARK: Main page

    @ViewBuilder
    private func mainPage(now: Date) -> some View {
        header(now: now)
        if changing {
            stateLine
        } else {
            // 1.12.0 (item 12): a game's pop-up on the TV has no pills (header, Quality, Extra time, Record); 1.12.1 (I1):
            // the iPad's neither.
            let whats = RecordPlan.shownWhats(request, gamePills: look.gamePlanPills)
            if whats.count > 1 { whatSwitch(whats) }
        }
        rows
        if let note = cardNote(now: now) {
            Text(note).font(Metrics.note).foregroundStyle(Color.pigSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        errorText
        buttons
    }

    /// The one note under the rows, if any (#341).
    private func cardNote(now: Date) -> String? {
        if changing { return gone ? RecordPlan.goneText : nil }
        if let listing = request.listing { return RecordPlan.listingNote(listing) }
        return RecordPlan.streamNote(airing, now: now)
    }

    @ViewBuilder
    private var errorText: some View {
        if let error {
            Text(error).font(Metrics.note.weight(.semibold)).foregroundStyle(Color.pigWarning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("record.error")
        }
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .center, spacing: Metrics.headerGap) {
            if request.teams.count == 2 {
                HStack(spacing: compact ? -PigSpacing.s : PigSpacing.s) {
                    ForEach(Array(request.teams.enumerated()), id: \.offset) { _, team in
                        SportBadge(name: team.name, logo: team.logo, league: request.league ?? "", client: model.client,
                                   size: Metrics.badge)
                    }
                }
                .accessibilityHidden(true)
            } else if let airing {
                ChannelLogoTile(logo: model.logo(for: airing.channel), client: model.client, name: airing.channel.name,
                                size: Metrics.logo)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                // Mark's iPhone design: no kicker line; the league leads the date line.
                if look.kicker {
                    Text(kicker).font(Metrics.kicker).tracking(Self.kickerTracking).foregroundStyle(Metrics.kickerColour).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(request.title).font(Metrics.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let when = metaLine(now: now) {
                    Text(when).font(Metrics.meta).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(2)
                        .accessibilityIdentifier("record.when")
                }
            }
        }
    }

    private var kicker: String { Self.kicker(league: leagueLabel ?? request.league) }

    /// Round 53, F6 A: the TV kicker is the word "Record" in sentence case, rose, untracked (the league is on the date
    /// line). 1.12.1 (I1): the iPad's too (it was "RECORD · LEAGUE", tracked, grey). The iPhone draws no kicker.
    package static func kicker(league: String?) -> String { "Record" }
    package static let kickerTracking: CGFloat = 0

    /// F6 A: the chosen option's name is rose on its 14% rose tint (TV; 1.12.1 I1: the iPad's Quality list too).
    package static func optionNameColor(chosen: Bool) -> Color {
        chosen ? Color.pigAccentText : Color.primary
    }

    /// F6 A: the league leads the date line ("NRL · Today · 7:50 am – 9:50 am") on every device: the kicker is "Record"
    /// (TV, and the iPad since 1.12.1) or absent (Mark's iPhone design).
    package static func metaLine(_ when: String, league: String?) -> String {
        guard let league, !league.isEmpty else { return when }
        return "\(league) · \(when)"
    }

    private func metaLine(now: Date) -> String? {
        RecordPlan.when(request, airing: airing, now: now).map { Self.metaLine($0, league: leagueLabel ?? request.league) }
    }

    /// Set to record: its state where What is (Recording now, Waiting to record, Ended).
    private var stateLine: some View {
        HStack(spacing: PigSpacing.s) {
            Circle().fill(gone ? Color.pigSecondary : Color.pigAccent).frame(width: Metrics.dot, height: Metrics.dot)
                .accessibilityHidden(true)
            Text(RecordPlan.stateWords(live ?? request.schedule, gone: gone))
                .font(Metrics.state).foregroundStyle(gone ? Color.pigSecondary : Color.pigAccentText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("record.state")
    }

    // MARK: What

    /// What as a switch: one choice per segment (#358, Mark's design A). 1.5.0 (R5) on the TV: three pills in the filter
    /// pills' look (chosen: the rose tint; focus: the rose fill), the team's short name in its pill.
    @ViewBuilder
    private func whatSwitch(_ whats: [RecordPlan.What]) -> some View {
        if look.pills {
            // 1.12.0 (item 2): one width, never cut. Codex R1 #14: a show's three always one row, the words shrinking to
            // fit their share (never 2 + 1); only four choices go 2 × 2 when they do not fit. Follow-up: past the smallest
            // size they wrap (`RecordPillLabel`), never "…". 1.12.1 (I1): the iPad's pills, at touch sizes.
            RecordPillRows(spacing: Metrics.pillSpacing) {
                ForEach(whats, id: \.self) { option in
                    let words = Self.pillWords(RecordPlan.title(option, request: request, leagueLabel: leagueLabel))
                    Button { what = option } label: {
                        RecordPillLabel(words: words, size: Metrics.pillSize, floor: Metrics.pillFloor)
                    }
                    #if os(tvOS)
                    .buttonStyle(PigRootPillStyle(selected: what == option, wraps: true))
                    #else
                    .buttonStyle(RecordPadPillStyle(selected: what == option))
                    #endif
                    .accessibilityLabel(words)
                    .accessibilityIdentifier("record.what.\(whatID(option))")
                }
            }
            .frame(maxWidth: .infinity)
            #if os(tvOS)
            .focusSection()
            #endif
            .accessibilityElement(children: .contain)
            .accessibilityLabel("What to record")
        } else {
            segmentSwitch(whats)
        }
    }

    /// A show pill's words. A show's three are fixed and short, so the UI tests drive the never-cut rule with longer
    /// ones (`PIGTV_UI_TEST_RECORD_LONG_PILLS=1`, DEBUG only; RecordPageUITests).
    package static func pillWords(_ words: String) -> String {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORD_LONG_PILLS"] == "1" {
            return RecordPopUpRules.longFixturePillWords(words)
        }
        #endif
        return words
    }

    private func segmentSwitch(_ whats: [RecordPlan.What]) -> some View {
        HStack(spacing: PigSpacing.xs) {
            ForEach(whats, id: \.self) { option in
                let words = RecordPlan.title(option, request: request, leagueLabel: leagueLabel, short: compact)
                let on = what == option
                Button { what = option } label: {
                    Text(words).font(on ? Metrics.segmentOn : Metrics.segment)
                        .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(on ? Metrics.segmentOnText : Color.pigText)
                        .padding(.horizontal, PigSpacing.xs).padding(.vertical, Metrics.segmentPad)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(on ? Metrics.segmentOnFill : Color.clear,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .contentShape(Rectangle())
                }
                #if os(tvOS)
                .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.compact, lift: .control))
                #else
                .buttonStyle(PigPressStyle())
                #endif
                .accessibilityLabel(words)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("record.what.\(whatID(option))")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(PigSpacing.xs)
        .background(Metrics.segmentTrack, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to record")
    }

    private func whatID(_ what: RecordPlan.What) -> String {
        switch what {
        case .this: "this"
        case .everyNewEpisode: "newEpisodes"
        case .everyEpisode: "episodes"
        case .everyTeam: "team"
        case .everyLeague: "league"
        }
    }

    // MARK: The two rows

    /// Channel (only for this one: a rule records each on its own channel; none for a game the guide does not list yet)
    /// and Extra time (not for "Don't record it").
    @ViewBuilder
    private var rows: some View {
        let showsChannel = what == .this && airing != nil
        if showsChannel || !stopsWaiting {
            VStack(spacing: 0) {
                if showsChannel, let shown = airing, look.qualityRow {
                    // 1.12.0 (item 12, S17, Q6 A): Quality, not Channel: the feed's quality over its channel's name, ›
                    // opening the ✓ list inside the card; a single feed shows its quality and takes no focus. 1.12.1
                    // (I1): the iPad's too.
                    let text = FeedQualityLabel.lines(measured: shown.measured, server: shown.quality, channelName: shown.channel.name)
                    row("Quality", id: "quality", opens: RecordPlan.qualityChoosable(opened, changing: changing), focus: .channelRow,
                        label: "Quality, \(text.title), \(text.detail)") {
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            Text(text.title).font(Metrics.rowValue).lineLimit(1)
                            Text(text.detail).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                    } action: { show(.channel) }
                } else if showsChannel, let shown = airing {
                    row("Channel", id: "channel", opens: RecordPlan.channelChoosable(opened, changing: changing), focus: .channelRow,
                        label: "Channel, \(shown.channel.name)\(shown.chip.map { ", \($0.spoken)" } ?? "")") {
                        Text(shown.channel.name).font(Metrics.rowValue).lineLimit(1)
                        if let chip = shown.chip { QualityBadge(chip: chip, font: Metrics.badgeFont) }
                    } action: { show(.channel) }
                }
                if showsChannel && !stopsWaiting { divider }
                if !stopsWaiting {
                    let words = RecordPlan.extraWords(before: shownBefore, after: shownAfter, usual: usual)
                    row("Extra time", id: "extra", opens: !gone, focus: .extraRow, label: "Extra time, \(words)") {
                        Text(words).font(Metrics.rowValue).lineLimit(1).pigFigures()
                    } action: { show(.extra) }
                }
            }
            .background(groupFill, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .overlay {
                if look.groupBorder {
                    RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
                }
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.pigBorder).frame(height: 1).padding(.leading, Metrics.rowInsets.leading)
            .accessibilityHidden(true)
    }

    /// A row of the main page: its name, its value, and › when it opens a page; otherwise plain words.
    @ViewBuilder
    private func row<Value: View>(_ name: String, id: String, opens: Bool, focus target: Focus, label: String,
                                  @ViewBuilder value: () -> Value, action: @escaping () -> Void) -> some View {
        let content = HStack(spacing: Metrics.rowGap) {
            Text(name).font(Metrics.rowName).foregroundStyle(Color.pigSecondary)
                .frame(width: Metrics.rowNameWidth, alignment: .leading)
            HStack(spacing: PigSpacing.s) { value() }
            Spacer(minLength: 0)
            if opens && Metrics.chevrons {
                Image(systemName: "chevron.right").font(Metrics.chevron).foregroundStyle(Color.pigSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(Metrics.rowInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        if opens {
            Button(action: action) { content.contentShape(Rectangle()) }
                #if os(tvOS)
                .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card, lift: .row))
                #else
                .buttonStyle(PigPressStyle())
                .pigTouchTarget()
                #endif
                .focused($focus, equals: target)
                .accessibilityLabel(label)
                .accessibilityIdentifier("record.row.\(id)")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityIdentifier("record.row.\(id)")
        }
    }

    // MARK: Channel page

    private func subHeader(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            #if os(tvOS)
            // Menu is Back on the television; the line says where it goes.
            Label(request.title, systemImage: "chevron.left").font(Metrics.back).foregroundStyle(Color.pigSecondary)
                .lineLimit(1)
                .accessibilityHidden(true)
            #else
            Button { show(.main) } label: {
                Label("Back", systemImage: "chevron.left").font(Metrics.back).foregroundStyle(Color.pigAccentText)
            }
            .buttonStyle(PigPressStyle())
            .pigTouchTarget(alignment: .leading)
            .accessibilityIdentifier("record.back")
            #endif
            Text(title).font(Metrics.pageTitle).accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func channelPage(now: Date) -> some View {
        subHeader("Channel")
        let groups = RecordPlan.channelGroups(request)
        let timed = RecordPlan.channelsTimed(request)
        VStack(alignment: .leading, spacing: Metrics.channelGap) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                channelRow(group, index: index, last: index == groups.count - 1, timed: timed, now: now)
            }
        }
        .background(Metrics.listFill, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay {
            if look.groupBorder {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
    }

    /// One channel name: a tick on the chosen one, BEST on the first, its quality (D-65: a name carried in several
    /// qualities has a chip per quality to choose from); its day and times only when the airings differ in time.
    /// Choosing returns to the main page.
    @ViewBuilder
    private func channelRow(_ group: ChannelNameGroup<Int>, index: Int, last: Bool, timed: Bool, now: Date) -> some View {
        let on = group.indices.contains(airingIndex)
        // The row's words and its action follow the copy chosen in it, else its best; other airings stay their chips.
        let copy = RecordPlan.rowCopy(group, chosen: airingIndex)
        let option = request.airings[copy]
        let detail = RecordPlan.channelDetail(option, timed: timed, now: now)
        let name = group.choosesQuality ? group.name : option.channel.name
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            Button { choose(copy) } label: {
                HStack(spacing: Metrics.rowGap) {
                    Image(systemName: "checkmark").font(Metrics.tick).foregroundStyle(Color.pigAccentText)
                        .opacity(on ? 1 : 0)
                        .frame(width: Metrics.tickWidth)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(name).font(Metrics.channelName).lineLimit(1).foregroundStyle(Self.optionNameColor(chosen: on))
                        if let detail {
                            Text(detail).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if index == 0 {
                        Text("BEST").font(Metrics.best).tracking(1).foregroundStyle(Color.pigSecondary)
                    }
                    if !group.choosesQuality, let chip = option.chip { QualityBadge(chip: chip, font: Metrics.badgeFont) }
                }
                .padding(Metrics.rowInsets)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            #if os(tvOS)
            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row,
                                               restingFill: on ? Color.pigSelection : Color.pigRaised))
            #else
            .buttonStyle(PigPressStyle())
            .pigTouchTarget()
            #endif
            .focused($focus, equals: .channel(copy))
            .accessibilityLabel([name, detail, index == 0 ? "best" : nil, group.choosesQuality ? nil : option.chip?.spoken]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("record.on.\(index)")
            if group.choosesQuality { qualityChips(group, index: index, name: name) }
        }
        if !last && look.listDividers { divider }
    }

    /// D-65 (#266): a channel name carried in several qualities: a chip per quality (best first) that chooses that copy.
    private func qualityChips(_ group: ChannelNameGroup<Int>, index: Int, name: String) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.s) {
                ForEach(Array(group.choices.enumerated()), id: \.element.id) { chipIndex, choice in
                    let picked = choice.indices.contains(airingIndex)
                    let starts = group.startsDifferently(choice)
                        ? request.airings[choice.copy].programme.start.formatted(date: .omitted, time: .shortened) : nil
                    Button { choose(choice.copy) } label: {
                        HStack(spacing: PigSpacing.xs) {
                            if let chip = choice.chip {
                                QualityBadge(chip: chip, font: Metrics.badgeFont)
                            } else {
                                Text("Other").font(Metrics.badgeFont).foregroundStyle(Color.pigSecondary)
                            }
                            // A copy airing at another time than the row's shows its start.
                            if let starts {
                                Text(starts).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures()
                            }
                        }
                        .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                        .background(picked ? Color.pigSelection : .clear,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .control))
                    .accessibilityLabel("\(name), \(choice.chip?.spoken ?? "other quality")" + (starts.map { ", starts \($0)" } ?? ""))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityIdentifier("record.on.\(index).\(chipIndex)")
                }
            }
            .padding(.leading, Metrics.rowInsets.leading + Metrics.tickWidth + Metrics.rowGap)
            .padding(.vertical, PigSpacing.xxs)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        #if os(tvOS)
        .focusSection()
        #endif
    }

    // MARK: Quality page (1.12.0, item 12, S17 and Q6 A; 1.12.1 I1: the iPad's too)

    /// The ✓ list inside the card, the same list as the player's Quality list: a rose "Record" kicker (Menu is Back; the
    /// iPad's touch Back button instead), "Quality", then one row per feed, best first: the quality over the channel's
    /// name (no numbers), its start only when it differs from the best feed's, ✓ on the chosen (the best to start with).
    /// Choosing returns to the main page.
    @ViewBuilder
    private func qualityPage(now: Date) -> some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text("Record").font(Metrics.kicker).foregroundStyle(Metrics.kickerColour).lineLimit(1)
                .accessibilityHidden(true)
            Text("Quality").font(Metrics.pageTitle).accessibilityAddTraits(.isHeader)
        }
        #else
        subHeader("Quality")
        #endif
        let rows = RecordPlan.qualityRows(request)
        let ticked = FeedQualityLabel.tickedRow(rows, chosen: airingIndex)
        VStack(alignment: .leading, spacing: Metrics.feedGap) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                feedRow(row, index: index, on: index == ticked, now: now)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quality")
    }

    private func feedRow(_ row: FeedQualityLabel.Row, index: Int, on: Bool, now: Date) -> some View {
        let starts = row.startsDifferently && request.airings.indices.contains(row.copy)
            ? FeedQualityLabel.startsText(feedStart(request.airings[row.copy], now: now)) : nil
        return Button { choose(row.copy) } label: {
            HStack(spacing: Metrics.rowGap) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(row.title).font(Metrics.channelName).lineLimit(1).foregroundStyle(Self.optionNameColor(chosen: on))
                    Text(row.channel).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let starts {
                    Text(starts).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                }
                Image(systemName: "checkmark").font(Metrics.tick).foregroundStyle(Color.pigAccentText)
                    .opacity(on ? 1 : 0)
                    .frame(width: Metrics.tickWidth)
                    .accessibilityHidden(true)
            }
            .padding(Metrics.rowInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row,
                                           restingFill: on ? Color.pigSelection : Color.pigRaised))
        #if os(iOS)
        .pigTouchTarget()
        #endif
        .focused($focus, equals: .channel(row.copy))
        .accessibilityLabel([row.title, row.channel, starts].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("record.feed.\(index)")
    }

    /// A feed's start as the list says it: the time, with its day when it airs on another day than the best feed.
    private func feedStart(_ airing: RecordRequest.Airing, now: Date) -> String {
        let start = airing.programme.start
        let time = start.formatted(date: .omitted, time: .shortened)
        guard let best = request.airings.first, !Calendar.current.isDate(start, inSameDayAs: best.programme.start) else {
            return time
        }
        return "\(DetailText.day(start, now: now)) \(time)"
    }

    private func choose(_ copy: Int) {
        airingIndex = copy
        error = nil
        show(.main)
    }

    // MARK: Extra time page

    @ViewBuilder
    private var extraPage: some View {
        subHeader("Extra time")
        VStack(spacing: Metrics.stepperGap) {
            stepper("Start early", id: "before", value: $draft.before, base: shownBefore, usual: usual.before,
                    limit: RecordPlan.maxStartEarly, locked: startLocked, lockedWords: started ? "Started" : nil, target: .before)
            stepper("Finish late", id: "after", value: $draft.after, base: shownAfter, usual: usual.after,
                    limit: RecordPlan.maxFinishLate, locked: gone, lockedWords: nil, target: .after)
        }
        errorText
    }

    /// Start early or Finish late: − value +, one minute per press (held: repeats), within the server's range, no words
    /// besides (Mark's design). On the television the row is one focusable item: left and right change it, select
    /// does nothing. Locked (Start early once it records, both once it has gone): the value alone ("Started"), dimmed.
    @ViewBuilder
    /// `value`: the person's edit (nil: untouched); `base`: the value shown (the edit, the schedule's now, or the usual);
    /// `usual`: what a new recording's edit clears back to.
    private func stepper(_ name: String, id: String, value: Binding<Int?>, base: Int?, usual: Int?, limit: Int, locked: Bool,
                         lockedWords: String?, target: Focus) -> some View {
        let words = lockedWords ?? base.map(RecordPlan.minutes) ?? "—"
        let less = !locked && RecordPlan.canStep(base, by: -1, limit: limit)
        let more = !locked && RecordPlan.canStep(base, by: 1, limit: limit)
        let step = { (delta: Int) in
            guard !locked, RecordPlan.canStep(base, by: delta, limit: limit) else { return }
            value.wrappedValue = RecordPlan.stepped(base, by: delta, usual: usual, limit: limit, keepsValue: changing)
        }
        let valueText = Text(words).font(Metrics.stepperValue).pigFigures().lineLimit(1)
            .frame(minWidth: Metrics.stepperValueWidth)
            .accessibilityIdentifier("record.\(id).value")
        #if os(tvOS)
        let content = HStack(spacing: Metrics.rowGap) {
            Text(name).font(Metrics.channelName)
            Spacer(minLength: 0)
            if !locked { sign("minus", on: less) }
            valueText
            if !locked { sign("plus", on: more) }
        }
        .padding(Metrics.rowInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        if locked {
            content
                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .opacity(0.45)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(words)")
                .accessibilityIdentifier("record.\(id)")
        } else {
            Button {} label: { content }
                .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row, restingFill: Color.pigRaised))
                .focused($focus, equals: target)
                .onMoveCommand { direction in
                    switch direction {
                    case .left: step(-1)
                    case .right: step(1)
                    default: break
                    }
                }
                .accessibilityLabel("\(name), \(words)")
                .accessibilityIdentifier("record.\(id)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(1)
                    case .decrement: step(-1)
                    @unknown default: break
                    }
                }
        }
        #else
        HStack(spacing: PigSpacing.m) {
            Text(name).font(Metrics.channelName)
            Spacer(minLength: 0)
            if !locked {
                stepButton("minus", on: less, label: "\(name): one minute less", id: "record.\(id).less") { step(-1) }
            }
            valueText
            if !locked {
                stepButton("plus", on: more, label: "\(name): one minute more", id: "record.\(id).more") { step(1) }
            }
        }
        .padding(Metrics.rowInsets)
        // 1.12.1 (I1): filled with no border on the iPad (the TV's look); outlined on the iPhone.
        .background(look.groupBorder ? Color.pigSurface : Color.pigRaised,
                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay {
            if look.groupBorder {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
            }
        }
        .opacity(locked ? 0.45 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("record.\(id)")
        #endif
    }

    #if os(tvOS)
    /// − or + drawn in its disc on the television's stepper row (the row takes the presses).
    private func sign(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol).font(Metrics.sign).foregroundStyle(Color.pigAccentText)
            .frame(width: Metrics.signDisc, height: Metrics.signDisc)
            .background(Color.pigCanvas, in: Circle())
            .opacity(on ? 1 : 0.35)
            .accessibilityHidden(true)
    }
    #else
    private func stepButton(_ symbol: String, on: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Metrics.sign).foregroundStyle(Color.pigAccentText)
                .frame(width: Metrics.signDisc, height: Metrics.signDisc)
                .background(Color.pigRaised, in: Circle())
        }
        .buttonStyle(PigPressStyle())
        .buttonRepeatBehavior(.enabled)
        .pigTouchTarget()
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
    #endif

    // MARK: Buttons

    /// Record and Cancel (Set to record: Done and Cancel recording). Television: centred, Record first; iPad: side by side,
    /// Cancel first; iPhone: stacked full width, the second a plain line under it (Mark's designs).
    @ViewBuilder
    private var buttons: some View {
        #if os(tvOS)
        // 1.5.0 (R5): one centred Record (no Cancel: Back); set to record, Done and Cancel recording of one width.
        HStack(spacing: PigSpacing.l) {
            PigOneWidthRow(spacing: PigSpacing.l) {
                primaryButton(stretched: true)
                secondaryButton(stretched: true)
            }
            if busy { ProgressView() }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
        #else
        if compact {
            VStack(spacing: PigSpacing.s) {
                primaryButton(stretched: true)
                secondaryButton(stretched: true)
                if busy { ProgressView() }
            }
        } else {
            // 1.12.1 (I1): the TV's buttons on the iPad: one centred Record (no Cancel: a tap outside or Escape closes the
            // card); set to record, Done and Cancel recording of one width side by side; busy, the spinner beside them.
            HStack(spacing: PigSpacing.m) {
                PigOneWidthRow(spacing: PigSpacing.m) {
                    primaryButton(stretched: true)
                    secondaryButton(stretched: true)
                }
                if busy { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        #endif
    }

    /// Mark, 19 Nov 2026: an earlier recording of this (the game, or this channel's overlapping airing) is being
    /// cancelled: Record waits until its outcome is known.
    /// The chosen airing waits (C-R #353: other airings, another day of a Test, stay recordable).
    /// 1.12.0 (item 1, fix 3): not for this device's own cancel still held by its open Undo: Record stays on, and the
    /// press commits that cancel first (`BrowseModel.record`).
    private var cancelling: Bool { airing.map { model.cancellingEarlier(request, airing: $0, exceptHeld: true) } ?? false }

    @ViewBuilder
    private func primaryButton(stretched: Bool) -> some View {
        if cancelling {
            Button {} label: {
                if look.buttonSymbols {
                    Label(PageWords.cancelling, systemImage: "hourglass").lineLimit(1).frame(maxWidth: stretched ? .infinity : nil)
                } else {
                    PigOneWidthLabel(PageWords.cancelling)
                }
            }
            .pigSecondaryButton()
            .disabled(true)
            #if os(tvOS)
            .opacity(0.45)
            #endif
            .accessibilityLabel(PageWords.cancellingLabel)
            .accessibilityIdentifier("record.cancelling")
        } else {
            Button { Task { await primary() } } label: {
                // 1.12.1 (I1): words only on the iPad, as on the TV; the iPhone keeps its symbol.
                if look.buttonSymbols {
                    Label(RecordPlan.primaryTitle(what, request: request, leagueLabel: leagueLabel),
                          systemImage: changing ? "checkmark.circle" : "record.circle")
                        .lineLimit(1)
                        .frame(maxWidth: stretched ? .infinity : nil)
                } else {
                    PigOneWidthLabel(RecordPlan.primaryTitle(what, request: request, leagueLabel: leagueLabel))
                }
            }
            .pigPrimaryButton()
            .disabled(primaryOff)
            #if os(tvOS)
            // The tvOS primary style draws no disabled look of its own; the iOS glass button dims itself.
            .opacity(primaryOff ? 0.45 : 1)
            #endif
            .focused($focus, equals: .primary)
            .accessibilityIdentifier("record.schedule")
        }
    }

    @ViewBuilder
    private func secondaryButton(stretched: Bool) -> some View {
        if changing {
            let button = Button {
                guard let live else { return }
                if model.stillBinds(live, request) { cancel(live) } else { error = PageWords.bindingChangedText }
            } label: {
                Text(live?.status == "recording" ? "Stop recording" : "Cancel recording")
                    .lineLimit(1)
                    .frame(maxWidth: stretched ? .infinity : nil)
            }
            .foregroundStyle(Color.pigDanger)
            .disabled(busy || gone)
            .opacity(gone ? 0.45 : 1)
            .focused($focus, equals: .cancel)
            .accessibilityIdentifier("record.cancelRecording")
            switch look {
            case .phone: button.buttonStyle(PigPressStyle()).pigTouchTarget()
            case .pad: button.pigSecondaryButton() // 1.12.1 (I1): Done's one-width partner, as on the TV
            case .tv: button
            }
        } else if look.cancelButton {
            // N5 (D-85): no Cancel button on the television; Menu closes the page. 1.12.1 (I1): none on the iPad either
            // (a tap outside the card or Escape closes it); the iPhone keeps its line under Record.
            Button { close() } label: {
                Text("Cancel").lineLimit(1).frame(maxWidth: stretched ? .infinity : nil)
            }
            .disabled(busy)
            .focused($focus, equals: .cancel)
            .accessibilityIdentifier("record.close")
            .buttonStyle(PigPressStyle()).foregroundStyle(Color.pigAccentText).pigTouchTarget()
        }
    }

    private func primary() async {
        busy = true
        error = nil
        defer { busy = false }
        if changing {
            // Done: the change, when there is one; else (or once the schedule has gone) it only closes.
            guard let schedule = live, let change = draft.change(schedule) else {
                close()
                return
            }
            guard model.stillBinds(schedule, request) else { error = PageWords.bindingChangedText; return }
            if await model.changeSchedule(schedule, change) { closeAfterSave() } else { error = model.actionError ?? "The recording could not be changed." }
            return
        }
        if let rule = RecordPlan.rule(what, request: request, before: draft.before, after: draft.after) {
            if await model.addRule(rule) { closeAfterSave() } else { error = model.actionError ?? "The rule could not be added." }
            return
        }
        if let listing = request.listing {
            // #345 (#234): the game's `game` rule, added or removed; the cards say so at once.
            switch listing.offer {
            case .record:
                guard let rule = await model.addGameRule(listing.game, before: draft.before, after: draft.after) else {
                    error = model.actionError ?? PageWords.recordWhenListedFailed
                    return
                }
                listing.answered(rule)
            case .cancel(let id):
                guard await model.deleteRule(id: id) else { error = model.actionError ?? "It couldn't be changed. Try again."; return }
                listing.answered(nil)
            }
            closeAfterSave()
            return
        }
        guard let airing else { return }
        // Codex review and sign-off of #347: the scheduled list read fresh, the page's per-airing check, then the write.
        if await model.record(request, airing: airing, before: draft.before, after: draft.after) {
            closeAfterSave()
        } else {
            error = model.actionError ?? "The recording could not be scheduled."
        }
    }

    /// #452 (Codex R2, high): a save has answered: the card closes only while it is still the presentation on screen.
    /// Its `close` is the presenter's unscoped dismiss, so an answer that came after this card had gone and another had
    /// opened (a Record card from another row) closed that newer card.
    private func closeAfterSave() {
        guard presenter.isShowing(shownAs) else { return }
        close()
    }

    /// At once, with Undo (D-44 point 9): the page closes, the schedule leaves the lists and the guide at once, and the
    /// cancel is sent when the Undo runs out, waiting for any change still in flight (`BrowseModel.cancelWithUndo`).
    private func cancel(_ schedule: ScheduledRecording) {
        let model = self.model
        let presenter = self.presenter
        close()
        model.cancelWithUndo(schedule, presenter: presenter)
    }

    /// iPhone (#358, Mark's iPhone design): a half-height sheet for the main and Extra time pages, the full height for the
    /// Channel page, on the page background. The television's cover is the whole screen. 1.11.1 (items 13-14): the
    /// iPad's is a card in the pop-up host (`hosted`): no sheet, so nothing to size and no background of its own.
    /// 1.12.1 (I1): no form-sheet size on the iPad at all (the card hugs its content).
    private struct SheetSize: ViewModifier {
        let screen: Screen
        let compact: Bool
        let hosted: Bool
        func body(content: Content) -> some View {
            #if os(tvOS)
            content
            #else
            if hosted {
                content
            } else {
                sized(content).presentationBackground { PigPageBackground() }
            }
            #endif
        }

        #if !os(tvOS)
        @ViewBuilder
        private func sized(_ content: Content) -> some View {
            if compact {
                content
                    .presentationDetents(Set<PresentationDetent>([screen == .channel ? .large : .medium]))
                    .presentationDragIndicator(.visible)
            } else {
                content
            }
        }
        #endif
    }

    private enum Metrics {
        #if os(tvOS)
        static let centred = true
        static let cardFill = Color.pigSurface
        static let cardWidth: CGFloat = 1120
        static let outer: CGFloat = 36
        static let padding = EdgeInsets(top: 56, leading: 72, bottom: 52, trailing: 72)
        static let gap: CGFloat = 32
        static let headerGap: CGFloat = 30
        static let badge: CGFloat = 96
        static let logo = DetailMetrics.smallLogo
        static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
        static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let meta: Font = .system(size: PigType.cardTitle)
        static let state: Font = .system(size: PigType.sectionTitle, weight: .bold)
        static let dot: CGFloat = 24
        static let segment: Font = .system(size: PigType.cardTitle, weight: .semibold)
        static let segmentOn: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let segmentPad: CGFloat = 18
        static let segmentTrack = Color.pigCanvas
        /// D-85 (relayed 10 Dec): the chosen segment is the rose selection tint, not solid white.
        static let segmentOnFill = Color.pigSelection
        static let segmentOnText = Color.pigAccentText
        static let groupFill = Color.pigRaised
        static let groupBorder = false
        static let listFill = Color.clear
        static let listDividers = false
        static let rowInsets = EdgeInsets(top: 24, leading: 32, bottom: 24, trailing: 32)
        static let rowGap: CGFloat = 24
        static let rowName: Font = .system(size: PigType.cardTitle)
        static let rowNameWidth: CGFloat = 200
        static let rowValue: Font = .system(size: PigType.cardTitle, weight: .semibold)
        static let chevron: Font = .system(size: PigType.cardTitle, weight: .semibold)
        /// 1.5.0 (R5): the rows opened their pages with no chevron. 1.12.0 (item 12, Q6 A): a row that opens its list
        /// inside the card shows › (Quality, Extra time).
        static let chevrons = true
        static let kickerColour = Color.pigAccentText
        static let back: Font = .system(size: PigType.secondary, weight: .semibold)
        static let pageTitle: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let channelGap: CGFloat = 12
        static let feedGap: CGFloat = 12
        static let pillSpacing: CGFloat = PigSpacing.m
        static let pillSize: CGFloat = PigRootHeaderMetrics.pillSize
        static let pillFloor: CGFloat = PigType.minimum
        static let channelName: Font = .system(size: PigType.sectionTitle, weight: .semibold)
        static let tick: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let tickWidth: CGFloat = 32
        static let best: Font = .system(size: PigType.caption, weight: .bold)
        static let stepperGap: CGFloat = 18
        static let stepperValue: Font = .system(size: PigType.display, weight: .heavy)
        static let stepperValueWidth: CGFloat = 150
        static let sign: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let signDisc: CGFloat = 64
        static let note: Font = .system(size: PigType.caption)
        static let badgeFont: Font = .system(size: PigType.caption, weight: .heavy)
        #else
        static let centred = false
        static let cardFill = Color.clear
        static let cardWidth: CGFloat = 600
        static let outer: CGFloat = 16
        static let padding = EdgeInsets(top: 24, leading: 20, bottom: 24, trailing: 20)
        static let gap: CGFloat = 16
        static let headerGap: CGFloat = 12
        static let badge: CGFloat = 44
        static let logo = DetailMetrics.smallLogo
        static let kicker: Font = .caption.weight(.bold)
        static let title: Font = .title3.weight(.heavy)
        static let meta: Font = .subheadline
        static let state: Font = .headline
        static let dot: CGFloat = 12
        static let segment: Font = .subheadline.weight(.medium)
        static let segmentOn: Font = .subheadline.weight(.bold)
        static let segmentPad: CGFloat = 9
        static let segmentTrack = Color.pigRaised
        static let segmentOnFill = Color.pigSurface
        static let segmentOnText = Color.pigText
        static let groupFill = Color.pigSurface
        static let groupBorder = true
        static let listFill = Color.pigSurface
        static let listDividers = true
        static let rowInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        static let rowGap: CGFloat = 12
        static let rowName: Font = .body
        static let rowNameWidth: CGFloat = 92
        static let rowValue: Font = .body.weight(.semibold)
        static let chevron: Font = .footnote.weight(.semibold)
        static let chevrons = true
        /// 1.12.1 (I1): the iPad's kicker is the TV's rose "Record" (the iPhone draws none).
        static let kickerColour = Color.pigAccentText
        static let back: Font = .body.weight(.semibold)
        static let pageTitle: Font = .title2.weight(.heavy)
        static let channelGap: CGFloat = 0
        /// 1.12.1 (I1): the iPad's Quality list: filled rows a little apart, no dividers (the TV's look at touch sizes).
        static let feedGap: CGFloat = PigSpacing.s
        /// The iPad's pills: body-size words, a 44 pt touch target (`RecordPadPillStyle`).
        static let pillSpacing: CGFloat = PigSpacing.s
        static let pillSize: CGFloat = PigType.body
        static let pillFloor: CGFloat = PigType.touchMinimum
        static let channelName: Font = .body.weight(.semibold)
        static let tick: Font = .body.weight(.bold)
        static let tickWidth: CGFloat = 20
        static let best: Font = .caption2.weight(.bold)
        static let stepperGap: CGFloat = 12
        static let stepperValue: Font = .title3.weight(.heavy)
        static let stepperValueWidth: CGFloat = 80
        static let sign: Font = .body.weight(.bold)
        static let signDisc: CGFloat = 40
        static let note: Font = .footnote
        static let badgeFont: Font = .caption2.weight(.heavy)
        #endif
    }
}

/// 1.12.0 (item 2; record-popup-compare item 5): the plan pills, each as wide as the widest, never cut. Up to three sit
/// in one row, each at most its share of the card, their words shrinking to fit (Codex R1 #14); four sit in one row when
/// the widest fits its share, else 2 × 2 (`RecordPopUpRules.pillsPerRow`, `pillWidth`), each row centred.
/// 1.12.0 (Codex R1 #14 follow-up, spec item 2 "never cut"): a show pill's words, in this order: one line at the pill's
/// size; else one line shrunk to fit its share (no smaller than `RecordPopUpRules.pillMinimumSize`, the 23 pt floor
/// kept); else wrapped onto two lines (or more), never cut short with "…". Before, a label past the smallest size was
/// truncated. The pill (`PigRootPillStyle(wraps:)`) and the row (`RecordPillRows`) grow to the wrapped height.
/// 1.12.1 (I1): the iPad's pills too, at its touch size (`size`, never under `floor`).
private struct RecordPillLabel: View {
    let words: String
    /// The pill's words' size (the TV's 26 pt, the iPad's body size) and the smallest the brand allows there.
    let size: CGFloat
    let floor: CGFloat

    /// The smallest size the words shrink to before they wrap.
    private var minimumSize: CGFloat {
        CGFloat(RecordPopUpRules.pillMinimumSize(size: Double(size), floor: Double(floor)))
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(words).lineLimit(1).multilineTextAlignment(.center)
            // Fits when the words at their smallest size do (the hidden copy, bold: the widest weight); drawn at the
            // pill's size, shrunk to the width it is given (its own ideal width is nil, so only the copy decides).
            ZStack {
                Text(words).lineLimit(1).font(.system(size: minimumSize, weight: .bold)).hidden()
                Text(words).lineLimit(1).multilineTextAlignment(.center)
                    .pigMinimumScale(CGFloat(RecordPopUpRules.pillMinimumScale), size: size)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
            }
            Text(words).lineLimit(nil).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RecordPillRows: Layout {
    var spacing: CGFloat

    /// Each pill's size and how many sit in a row, for a width offered (nil: unbounded).
    private func measure(_ subviews: Subviews, width: CGFloat?) -> (cell: CGSize, perRow: Int) {
        var widest = CGSize.zero
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            widest.width = max(widest.width, size.width)
            widest.height = max(widest.height, size.height)
        }
        let offered = width.flatMap { $0.isFinite ? Double($0) : nil }
        let perRow = RecordPopUpRules.pillsPerRow(widest: Double(widest.width), width: offered,
                                                  count: subviews.count, spacing: Double(spacing))
        // Codex R1 #14: one width, at most its share (a show's three stay one row; their words shrink to fit).
        widest.width = CGFloat(RecordPopUpRules.pillWidth(widest: Double(widest.width), width: offered, perRow: perRow,
                                                          spacing: Double(spacing)))
        // Codex R1 #14 follow-up: the height at that width, so words that wrap there (never cut) make every pill as tall.
        let atWidth = ProposedViewSize(width: widest.width, height: nil)
        widest.height = subviews.map { $0.sizeThatFits(atWidth).height }.max() ?? widest.height
        return (widest, perRow)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let (cell, perRow) = measure(subviews, width: proposal.width)
        let columns = min(perRow, subviews.count)
        let rows = (subviews.count + perRow - 1) / perRow
        return CGSize(width: cell.width * CGFloat(columns) + spacing * CGFloat(columns - 1),
                      height: cell.height * CGFloat(rows) + spacing * CGFloat(rows - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let (cell, perRow) = measure(subviews, width: bounds.width)
        for (index, view) in subviews.enumerated() {
            let row = index / perRow, column = index % perRow
            let inRow = min(perRow, subviews.count - row * perRow)
            let rowWidth = cell.width * CGFloat(inRow) + spacing * CGFloat(inRow - 1)
            let x = bounds.midX - rowWidth / 2 + CGFloat(column) * (cell.width + spacing)
            let y = bounds.minY + CGFloat(row) * (cell.height + spacing)
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(cell))
        }
    }
}

#if os(iOS)
/// 1.12.1 (I1, spec item 4): the iPad's plan pill, the TV's filter pill at touch size: the chosen one on the rose
/// selection tint with rose bold words, the others on the resting translucent fill; press feedback only (no focus fill);
/// at least 44 pt high. The words are drawn once in bold, hidden, so the chosen pill never grows and pushes the others.
package struct RecordPadPillStyle: ButtonStyle {
    package var selected = false
    @Environment(\.isEnabled) private var enabled

    package static let minHeight: CGFloat = 44

    package func makeBody(configuration: Configuration) -> some View {
        ZStack {
            configuration.label
                .font(.system(size: PigType.body, weight: .bold))
                .opacity(0)
                .accessibilityHidden(true)
            configuration.label
                .font(.system(size: PigType.body, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
        }
        .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
        .frame(minHeight: Self.minHeight)
        .background(PigRootPillStyle.fill(selected: selected, focused: false), in: Capsule())
        .contentShape(Capsule())
        .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
