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
nonisolated struct RecordTeam: Equatable, Sendable {
    let name: String
    /// A cached same-server logo, or nil (a monogram disc).
    var logo: String? = nil
}

/// What the record page records.
nonisolated struct RecordRequest: Identifiable, Sendable {
    /// One channel that carries it, on that channel's own times.
    struct Airing: Identifiable, Sendable {
        let channel: GuideChannel
        let programme: GuideProgramme
        var quality: SportQuality? = nil
        /// D-65 (#265): the measured quality, else nil (the badge then comes from `quality`).
        var measured: MeasuredQuality? = nil
        /// D-65 (#266): the server's name key, else nil (grouped on the name).
        var nameKey: String? = nil
        /// C-R #353: the airing's own guide end when the card's `end` is rolled on (an overrun); nil: the programme's end.
        var guideEnd: Double? = nil
        /// A channel can carry several airings (a Test's two days, C-R `slots`): each is its own choice.
        var id: String { "\(channel.id)@\(Int64(programme.startTime))" }
        var chip: QualityChip? { QualityChip.make(measured: measured, quality: quality) }
        /// Its guide bounds (C-R #353): what schedules and cancellations are matched by, never the rolled end.
        var guideBounds: (start: Double, end: Double) { (programme.startTime, guideEnd ?? programme.endTime) }
    }

    let title: String
    /// The league (Sport), shown in the kicker.
    var league: String? = nil
    /// Best first; one for a guide programme.
    let airings: [Airing]
    /// C-M since 0440: the Sport card's game, sent with the schedule.
    var gameId: String? = nil
    var teams: [RecordTeam] = []
    /// The team a rule is for: the one the caller named (a follow's card, the hero's follow), else the one followed side;
    /// nil when neither or both sides are followed (#49: never the first match of two).
    var followedTeam: String? = nil
    /// Every followed side (both when the account follows both teams).
    var followedTeams: [String] = []

    /// "Record every <team> game"'s team: `followedTeam`, else (nobody followed) the first side, else nil: with both sides
    /// followed and no team named, the record page offers each (#49).
    var everyGameTeam: String? { followedTeam ?? (followedTeams.isEmpty ? teams.first?.name : nil) }
    /// The league's catalogue sport ("Football"), for a `team` rule.
    var sport: String? = nil
    var isGame = false
    /// Change recording: the active schedule this is.
    var schedule: ScheduledRecording? = nil
    /// C-R #353: the card's `recordingCancelling` (its game's schedules being cancelled, with their guide slots); nil when
    /// the card has none or the server is older (then the client's own inference decides Cancelling…).
    var serverCancelling: [SportsGame.CancellingSlot]? = nil
    /// When the request was built (its card's `recordingCancelling` is that old, or older).
    var builtAt = Date()
    /// Shown on opening (a quick Record from a menu that failed).
    var error: String? = nil
    /// The channel to start on (a channel row's "Record on <channel>"), by its id; else the best.
    var preferredChannel: String? = nil
    /// A sport request's bound schedule per airing (`Airing.id`), when it has several: the page is Change recording for
    /// a chosen airing that has one and Record for one that has none (Codex review of #347). Nil: `schedule` is the
    /// whole request's (a guide programme).
    var airingSchedules: [String: ScheduledRecording]? = nil
    /// The airing to start on (`Airing.id`: its channel and guide start), when the bound schedule is one of several
    /// airings of that channel (C-R `slots`); else the first airing of `preferredChannel`.
    var preferredAiring: String? = nil
    /// #345: a game to come that the guide does not list yet (#234), with no airings: "This game" is its `game` rule.
    var listing: Listing? = nil

    /// #345: Record when it's listed (or Don't record it, once set) on the record page, as the card's question did.
    struct Listing: Sendable {
        let game: SportsGame
        let offer: SportFutureRecord.Offer
        /// This device's answer, so the cards say it at once: the rule added, or nil once removed (`SportPresenter`).
        var answered: @MainActor @Sendable (Int?) -> Void = { _ in }
    }

    var id: String {
        if let listing { return "listing|\(listing.game.id)" }
        return "\(schedule.map { "s\($0.id)" } ?? "new")|\(airings.first?.id ?? "")|\(Int64(airings.first?.programme.startTime ?? 0))"
    }
}
