import SwiftUI
import PigBase
import SportCore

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
    /// `live`: Change recording's booking as it is now; one that has moved since the page opened shows its new times.
    package static func when(_ request: RecordRequest, airing: RecordRequest.Airing?, live: ScheduledRecording? = nil, now: Date) -> String? {
        if let live, let opened = request.schedule, opened.id == live.id, opened.program_start != live.program_start {
            let slot = GuideProgramme(title: live.title, description: nil, startTime: live.program_start, endTime: live.guideEnd)
            return "\(DetailText.day(slot.start, now: now)) · \(slot.timeRange)"
        }
        if let airing {
            return "\(DetailText.day(airing.programme.start, now: now)) · \(airing.programme.timeRange)"
        }
        guard let listing = request.listing else { return nil }
        let start = SportFrontText.date(listing.game.start)
        var calendar = Calendar.current
        if let zone = listing.timeZone { calendar.timeZone = zone }
        let day = DetailText.day(start, now: now, calendar: calendar)
        guard listing.timeKnown else { return day }
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.timeZone = calendar.timeZone
        return "\(day) · \(start.formatted(time))"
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

        package init(before: Int? = nil, after: Int? = nil) {
            self.before = before
            self.after = after
        }
    }

    /// Settings' padding as the server has it (`GET /api/settings`, C-M #358: `defaultPreBufferMin`, `defaultPostBufferMin`;
    /// any signed-in user or paired device may read it). Codex review of 366 (high): the steppers started from the
    /// server's shipped 1 and 5, so with Settings' Finish late 30 one + sent 6 and shortened the recording.
    package struct PadDefaults: Equatable, Sendable {
        package let before: Int
        package let after: Int

        package init(before: Int, after: Int) {
            self.before = before
            self.after = after
        }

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
        /// The booking the page opened with has another start now (the guide moved it): the page's times are old, so
        /// nothing is sent for them (Codex round 1, high: the booking went back to the slot the game had left).
        case changed(ScheduledRecording)
        /// Set to record on a channel the game's card doesn't have, so nothing says whether the page's times are still the
        /// game's: it is kept, and the viewer can cancel it first (Codex, third check of round 2, high).
        case unlisted(ScheduledRecording)
    }

    /// 1.15.0 (Codex R2 high): what a create-only press says when it finds the game already booked (`move` found it).
    package static func keptText(_ found: Move) -> String {
        let live: ScheduledRecording
        switch found {
        case .move(let row), .recordingNow(let row), .changed(let row), .unlisted(let row): live = row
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
            let opened = bound.values.first { $0.id == live.id }
            let left = opened.map { abs($0.program_start - start) >= 1000 && $0.program_start < chosen.end && chosen.start < $0.guideEnd } ?? false
            guard left || (start < chosen.end && chosen.start < end) else { continue } // another day: a recording of its own
            // Codex 1.6.2 round 2 (medium): the row as read at the press says where it is now (another device may have
            // moved it since the page opened): on the chosen airing already, nothing is sent.
            // Codex fix check: the feed by its identity (two qualities of a channel can share a name); by name only for a row
            // the server gave no identity.
            func isOn(_ channel: GuideChannel) -> Bool {
                live.channel_stable_id.map { live.source_id == channel.sourceId && $0 == channel.stableId } ?? (live.channel_name == channel.name)
            }
            if isOn(airing.channel), abs(start - airing.programme.startTime) < 1000 { return nil }
            // The page can also open on old times with the booking already moved, so not bound to it (Codex round 2, high): its
            // own channel is on the game's card, but not at the time it is booked for now. Also where the page doesn't offer
            // it, as its airing is over by those old times (Codex, round 2's check, high).
            let own = (request.listedAirings ?? request.airings).filter { isOn($0.channel) }
            let elsewhere = !own.isEmpty && !own.contains { abs($0.programme.startTime - start) < 1000 }
            if left || elsewhere { return .changed(live) }
            if boundAiring[live.id] == airing.id, live.channel_name == nil { return nil } // no name to go by: the binding
            if live.status == "recording" { return .recordingNow(live) }
            return own.isEmpty && boundAiring[live.id] == nil ? .unlisted(live) : .move(live)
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

    /// Something already set to record, on the Apple TV (Mark, 23 Dec 2026): "Save changes", and only once there is a change;
    /// until then Back closes the page and no button repeats it (N5). A schedule that has gone keeps "Done": every other
    /// control is off then, and the remote needs somewhere to stand.
    package static func savingTitle(changed: Bool, gone: Bool) -> String? { gone ? "Done" : changed ? saveTitle : nil }

    /// The iPhone's: Set to record has no Done; this shows once something has changed, as on the Apple TV.
    package static let saveTitle = "Save changes"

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
