import Foundation
import PigBase
import RecordingsCore
import SportCore

// 1.12.0 (item 8, T2 and T3 = Q1 B; Fable review 1): on the Apple TV the programme and channel pages become pop-up cards
// in the 1120 Record pop-up family: art (or the logo) left, the words right of it, one row of one-width text buttons.
// The programme card: the "channel · series" line, the title (46 heavy) and the live status beside the art, the story
// under it (at most 3 lines, about 960 wide), Watch live · Record · Channel centred, then "Next on <channel>" in 23 pt grey.
// The channel card: a fixed height, the logo and name with Watch live · Favourite right of the name, the tinted block on
// now with its progress, then "Later today" and a heading per later day, rows 64 high scrolling inside the card. Choosing
// another card or Record replaces the card (the presenter closes it first: never stacked); Menu closes it and focus goes
// back to what opened it. These are the cards' pure rules and sizes (GuideTVCardTests); the views are GuideTVCards.swift.

/// The two cards' sizes.
nonisolated package enum GuideTVCardMetrics {
    /// The Record pop-up's width: every pop-up of the family is this wide.
    package static let width: Double = 1120
    /// The programme card's art, left of the words (16:9).
    package static let art = (width: 384.0, height: 216.0)
    /// The story stops about 960 wide, so its lines stay under about 80 characters, and at three lines.
    package static let storyWidth: Double = 960
    package static let storyLines = 3
    /// The title's lines (46 heavy, beside the art).
    package static let titleLines = 2
    /// "Next on <channel>": 23 pt grey, the smallest text on either card (Fable: no smaller).
    package static let nextSize: Double = 23
    /// The channel card's fixed height (its list scrolls inside; the cut last row is the only cue).
    package static let channelHeight: Double = 900
    /// A row of the channel card's list (N3), and the fixed column its times sit in.
    package static let row: Double = 64
    package static let timeColumn: Double = 150
}

/// The programme card's words and buttons, and what each button does.
nonisolated package enum GuideTVProgrammeCardText {
    /// A button of the card's one row, in order: Watch live · Record · Channel.
    package enum Action: Hashable, Sendable {
        case watchLive, record, recordOptions, cancelling, channel

        package var title: String {
            switch self {
            case .watchLive: ProgrammeActions.watchLive
            case .record: ProgrammeActions.record
            case .recordOptions: ProgrammeActions.recordOptions
            case .cancelling: PageWords.cancelling
            case .channel: "Channel"
            }
        }

        /// The UI tests' names (the iPad card's).
        package var identifier: String {
            switch self {
            case .watchLive: "card.watch"
            case .record, .recordOptions: "card.record"
            case .cancelling: "card.cancelling"
            case .channel: "card.channel"
            }
        }
    }

    /// What a choice on a card does with the one pop-up slot.
    package enum Next: Equatable, Sendable {
        /// The card closes, then the player opens (it cannot present over a card).
        case closeThenPlay
        /// The channel's card replaces this one: swapped, never stacked.
        case channelCard
        /// The Record pop-up replaces this one (never stacked).
        case recordPopUp
        /// Nothing (Cancelling… is disabled).
        case nothing
    }

    /// The row: Watch live while it is on; Record (Record options once set to record, Cancelling… while an earlier
    /// recording of it is being cancelled, nothing once it has ended unrecorded); then Channel. One width, words only.
    package static func actions(live: Bool, record: ProgrammeActions.Record) -> [Action] {
        var out: [Action] = live ? [.watchLive] : []
        switch record {
        case .record: out.append(.record)
        case .options: out.append(.recordOptions)
        case .cancelling: out.append(.cancelling)
        case .nothing: break
        }
        return out + [.channel]
    }

    package static func next(after action: Action) -> Next {
        switch action {
        case .watchLive: .closeThenPlay
        case .record, .recordOptions: .recordPopUp
        case .channel: .channelCard
        case .cancelling: .nothing
        }
    }

    /// The episode's own title when the guide has one that differs from the programme's, else nil.
    package static func episode(_ programme: GuideProgramme) -> String? {
        let subtitle = programme.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let subtitle, !subtitle.isEmpty, subtitle != programme.title else { return nil }
        return subtitle
    }

    /// The bold title: the episode's title, else the programme's.
    package static func title(_ programme: GuideProgramme) -> String { episode(programme) ?? programme.title }

    /// The line over the title: "ABC TV · Hard Quiz" (the channel, then the series when the title is an episode's).
    package static func line(channel: String, programme: GuideProgramme) -> String {
        episode(programme) == nil ? channel : "\(channel) \u{00B7} \(programme.title)"
    }

    /// The story, trimmed; nil when there is none.
    package static func story(_ programme: GuideProgramme) -> String? {
        let text = programme.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// The line under the buttons: "Next on ABC TV: Gruen at 8:00 pm".
    package static func next(channel: String, programme: GuideProgramme, calendar: Calendar = .current) -> String {
        "Next on \(channel): \(programme.title) at \(GuideDayStrip.time(programme.start, calendar: calendar))"
    }
}

/// The channel card's list under the block on now: "Later today" and its rows, then a heading per later day ("Tomorrow",
/// "Wed 16 Dec"), each row one programme. Choosing a row (or the block on now) swaps the card for that programme's.
nonisolated package enum GuideTVChannelCardList {
    package enum Row: Equatable, Sendable, Identifiable {
        case heading(String)
        case programme(GuideProgramme)

        package var id: String {
            switch self {
            case .heading(let title): "heading:\(title)"
            case .programme(let programme): "programme:\(programme.startTime)"
            }
        }
    }

    package static func rows(_ schedule: GuideChannelCardSchedule) -> [Row] {
        schedule.sections.flatMap { section in [Row.heading(section.title)] + section.programmes.map { Row.programme($0) } }
    }

    /// The block on now's progress, 0 to 1.
    package static func progress(_ programme: GuideProgramme, now: Date) -> Double {
        let length = programme.end.timeIntervalSince(programme.start)
        guard length > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(programme.start) / length))
    }
}
