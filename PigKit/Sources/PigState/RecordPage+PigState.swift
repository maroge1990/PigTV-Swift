import SwiftUI
import PigBase
import RecordingsCore
import SportCore

// MARK: Building a request

extension BrowseModel {
    /// A guide programme on its channel: Record, or Change recording when it is scheduled.
    package func recordRequest(channel: GuideChannel, programme: GuideProgramme) -> RecordRequest {
        RecordRequest(title: programme.title, airings: [.init(channel: channel, programme: programme, quality: quality(of: channel),
                                                              measured: channel.measured?.known, nameKey: channel.nameKey)],
                      // Never Change recording of a schedule whose cancellation is in progress: the page shows
                      // Cancelling… then (Codex check of 320).
                      schedule: bindableSchedule(channel: channel, programme: programme))
    }

    /// #363: `changeRequest` for the booking with this id as the list has it now. When there is none to change, the page
    /// says why.
    package func changeRequestOrSay(id: Int, now: Date = Date()) -> RecordRequest? {
        let latest = schedules.first { $0.id == id }
        if let latest, let request = changeRequest(for: latest, now: now) { return request }
        let cancelling = latest.map { cancellationInProgress($0) } ?? false
        actionError = cancelling ? PageWords.cancellingEarlierText : RecordPlan.goneText
        return nil
    }

    /// #681: Change recording of a booking, from Recordings › Scheduled. A game whose Sport card carries this booking
    /// opens that card's page (its other channels too); anything else opens the booking's own channel and times. Nil for
    /// a booking that is not active or is being cancelled, or whose channel the server does not identify.
    package func changeRequest(for schedule: ScheduledRecording, now: Date = Date()) -> RecordRequest? {
        guard schedule.canChangeRecording, !cancellationInProgress(schedule), let source = schedule.source_id else { return nil }
        if let game = sportFront.front?.game(schedule.game), let event = SportFrontText.event(game) {
            let mine = event.channels.map { recordingRow(event, on: $0) }.first { Self.identifiesChannel(schedule, $0) }
            if let request = recordRequest(event: event, game: game, now: now, preferredChannel: mine?.id),
               request.schedule?.id == schedule.id {
                return request
            }
        }
        let channel = guide.first { Self.identifiesChannel(schedule, $0) }
            ?? GuideChannel(rawID: schedule.channel_item_id ?? "", sourceId: source, name: schedule.channel_name ?? "", logo: nil,
                            category: nil, programmes: [], stableId: schedule.channel_stable_id)
        let programme = GuideProgramme(title: schedule.title, description: nil, startTime: schedule.program_start,
                                       endTime: schedule.guideEnd)
        var request = RecordRequest(title: schedule.title, airings: [.init(channel: channel, programme: programme,
                                                                           quality: quality(of: channel),
                                                                           measured: channel.measured?.known, nameKey: channel.nameKey)],
                                    gameId: schedule.game, isGame: schedule.game != nil, schedule: schedule)
        request.fromBooking = true
        return request
    }

    /// A Sport event (with its C-O/C-R card when there is one: the game's id, its teams and their logos): every channel
    /// carrying it that has not ended, best first; Change recording on the channel that is scheduled (`RecordPlan.bind`),
    /// or on `preferredChannel` when it is, else a new recording there.
    /// `card` (#347): a sport page item's front card id, the recording's game when there is no card (`game`) itself.
    package func recordRequest(event: SportEvent, game: SportsGame? = nil, team: String? = nil, now: Date = Date(),
                       preferredChannel: String? = nil, card: String? = nil) -> RecordRequest? {
        // C-R #353: the card's `slots` (each later airing of its channels too, a Test's day two), else its channels.
        let offered = game.flatMap { $0.slots?.value }.flatMap { $0.isEmpty ? nil : $0 }
            .map { SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime,
                              endTime: event.endTime, channels: $0, kind: event.kind, serverEventID: event.serverEventID) } ?? event
        let channels = SportFrontText.recordChoices(offered, now: now)
        func airing(_ channel: SportEventChannel) -> RecordRequest.Airing {
            RecordRequest.Airing(channel: recordingRow(offered, on: channel), programme: offered.programme(on: channel),
                                 quality: channel.quality, measured: channel.measured, nameKey: channel.nameKey,
                                 guideEnd: channel.guideEndTime)
        }
        let airings = (channels.isEmpty ? offered.best.map { [$0] } ?? [] : channels).map(airing)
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
        request.listedAirings = offered.channels.map(airing)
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
    package func recordRequest(listing game: SportsGame, team: String? = nil, answered: SportFutureRecord.Answer? = nil,
                       timeKnown: Bool = true, timeZone: TimeZone? = nil, now: Date = Date(),
                       note: @escaping @MainActor @Sendable (Int?) -> Void = { _ in }) -> RecordRequest? {
        guard let offer = SportFutureRecord.offer(game, now: now, answered: answered) else { return nil }
        let sides = recordSides(title: game.title, league: game.league, game: game, team: team)
        return RecordRequest(title: game.title, league: game.league, airings: [], gameId: game.id, teams: sides.teams,
                             followedTeam: sides.followed, followedTeams: sides.followedTeams,
                             sport: sportFront.front?.sports.first { $0.league == game.league }?.sport, isGame: true,
                             listing: .init(game: game, offer: offer, timeKnown: timeKnown, timeZone: timeZone, answered: note))
    }

    /// A game's teams for the header and the team rules, and the team those rules follow (#49). Also the Choose a
    /// channel card's discs (item 18).
    package func recordSides(title: String, league: String, game: SportsGame?, team: String?)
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
    package func recordRequest(event: SportEvent, on channel: SportEventChannel) -> RecordRequest? {
        recordRequest(event: SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime,
                                        endTime: event.endTime, channels: [channel], kind: event.kind))
    }
}

extension AppModel {
    /// Opens the record page for a Sport event (its card when there is one) through the app's presentation layer.
    /// `card` (#347): a sport page item's front card id (an F1 session, a fixture, a cricket match), sent as its `gameId`.
    package func record(_ event: SportEvent, game: SportsGame? = nil, team: String? = nil, error: String? = nil,
                onChannel channel: String? = nil, card: String? = nil) {
        guard let browse, var request = browse.recordRequest(event: event, game: game, team: team, preferredChannel: channel,
                                                             card: card) else { return }
        request.error = error
        presenter.present(.record(request))
    }

    /// #345: the record page of a game the guide does not list yet (Record when it's listed); the Sport screen's
    /// presenter hears the answer, so its cards change at once (Apple 154).
    package func recordWhenListed(_ game: SportsGame, team: String? = nil, presenter sport: SportPresenter?) {
        guard let browse,
              let request = browse.recordRequest(listing: game, team: team, answered: sport?.futureAnswer(game),
                                                 note: { [weak sport] rule in sport?.noteFuture(game, rule: rule) })
        else { return }
        presenter.present(.record(request))
    }
}
