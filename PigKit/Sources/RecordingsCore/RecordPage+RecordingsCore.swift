import SwiftUI
import PigBase
import SportCore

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
