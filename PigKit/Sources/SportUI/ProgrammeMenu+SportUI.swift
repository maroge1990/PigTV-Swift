import SwiftUI
import PigBase

// D-44 (Apple 107): the one long-press menu (R5-Menu-TV, -iPad, -iPhone). A card beside the focused programme on the
// Apple TV and the iPad; the system context menu, with a preview, on the iPhone. RECORD first (this programme, every
// new episode or every game, More options…), then Watch from start, Programme details, Channel schedule and the
// channel's favourite. Its items are pure (`ProgrammeMenu.items`, tested in ProgrammeMenuTests); the screen that opens
// it (the Guide now, Sport cards next) supplies what each one does (`ProgrammeMenuActions`).

/// One menu item.
nonisolated package enum ProgrammeMenuItem: Equatable, Identifiable, Sendable {
    /// `game`: a Sport card's ("Record this game").
    case recordThis(game: Bool = false)
    /// D-44 batch 5 (Apple 114): already scheduled or recording: the record page as "Change recording" (its times, and
    /// Cancel recording with Undo). Replaces batch 4's "Cancel this recording".
    case changeRecording(status: String)
    /// "Record every new episode" (a series rule) or, for sport, "Record every game".
    case recordEvery(title: String)
    case moreOptions
    /// #257 (Mark, 8 Nov): a live event carried by several channels: choose which to watch, before the player opens.
    case watchOn(channels: Int)
    case watchFromStart
    case details
    case schedule
    case favourite(channel: String, isFavourite: Bool)
    /// Mark, 19 Nov 2026: an earlier recording of this is being cancelled: the RECORD section is this, disabled.
    case cancelling

    package var id: String {
        switch self {
        case .cancelling: "cancelling"
        case .recordThis: "recordThis"
        case .changeRecording: "changeRecording"
        case .recordEvery: "recordEvery"
        case .moreOptions: "moreOptions"
        case .watchOn: "watchOn"
        case .watchFromStart: "watchFromStart"
        case .details: "details"
        case .schedule: "schedule"
        case .favourite: "favourite"
        }
    }

    package var title: String {
        switch self {
        case .cancelling: PageWords.cancelling
        case .recordThis(let game): game ? "Record this game" : "Record this programme"
        case .changeRecording: "Change recording"
        case .recordEvery(let title): title
        case .moreOptions: "More options…"
        case .watchOn(let channels): "Watch on… (\(channels) channels)"
        case .watchFromStart: "Watch from start"
        case .details: "Programme details"
        case .schedule: "Channel schedule"
        case .favourite(let channel, let isFavourite): isFavourite ? "Remove \(channel) from favourites" : "Add \(channel) to favourites"
        }
    }

    /// The second line of a RECORD item (#341: only a scheduled recording's state; the others say it in their title).
    package var detail: String? {
        switch self {
        case .changeRecording(let status): status
        default: nil
        }
    }

    /// Whether choosing it does anything: Cancelling… (an earlier recording of this being cancelled) is shown disabled,
    /// in every menu that draws these items (ProgrammeMenuCard, the iPhone's On Now menu).
    package var isAvailable: Bool { self != .cancelling }
    /// VoiceOver's label for it.
    package var accessibilityTitle: String { self == .cancelling ? PageWords.cancellingLabel : title }

    package var isRecordSection: Bool {
        switch self {
        case .recordThis, .changeRecording, .recordEvery, .moreOptions, .cancelling: true
        default: false
        }
    }

    package var systemImage: String {
        switch self {
        case .cancelling: "hourglass"
        case .recordThis: "record.circle"
        case .changeRecording: "record.circle.fill"
        case .recordEvery: "repeat.circle"
        case .moreOptions: "slider.horizontal.3"
        case .watchOn: "play.rectangle.on.rectangle"
        case .watchFromStart: "backward.end.fill"
        case .details: "info.circle"
        case .schedule: "list.bullet.rectangle"
        case .favourite(_, let isFavourite): isFavourite ? "heart.slash" : "heart"
        }
    }
}

/// What the menu is about.
nonisolated package struct ProgrammeMenuSubject: Equatable, Sendable {
    package let channelName: String
    /// nil for the channel tile (its menu has no RECORD section).
    package let programme: GuideProgramme?
    /// The active schedule's state, when this programme is scheduled ("Recording scheduled", "Recording now").
    package var recordingStatus: String? = nil
    /// Sport (Apple 115): the team "Record every <team> game" follows, instead of a series rule; nil: no team rule.
    package var everyGameTeam: String? = nil
    /// A Sport card's menu: "Record this game".
    package var isGame = false
    package var canWatchFromStart = false
    package var isFavourite = false
    /// #257: how many channels carry this live event (0 or 1: no Watch on…).
    package var watchOnChannels = 0
    /// Mark, 19 Nov 2026: an earlier recording of this is being cancelled (`BrowseModel.cancellingEarlier`).
    package var cancelling = false

    /// "ABC TV · 10:20 pm – 11:20 pm" under the menu's title.
    package var subtitle: String { [channelName, programme?.timeRange].compactMap { $0 }.joined(separator: " · ") }
    package var title: String { programme?.title ?? channelName }

    package init(
        channelName: String,
        programme: GuideProgramme?,
        recordingStatus: String? = nil,
        everyGameTeam: String? = nil,
        isGame: Bool = false,
        canWatchFromStart: Bool = false,
        isFavourite: Bool = false,
        watchOnChannels: Int = 0,
        cancelling: Bool = false
    ) {
        self.channelName = channelName
        self.programme = programme
        self.recordingStatus = recordingStatus
        self.everyGameTeam = everyGameTeam
        self.isGame = isGame
        self.canWatchFromStart = canWatchFromStart
        self.isFavourite = isFavourite
        self.watchOnChannels = watchOnChannels
        self.cancelling = cancelling
    }
}

nonisolated package enum ProgrammeMenu {
    package static func items(_ subject: ProgrammeMenuSubject, now: Date) -> [ProgrammeMenuItem] {
        var items: [ProgrammeMenuItem] = []
        if let programme = subject.programme, programme.end > now, subject.cancelling {
            items.append(.cancelling)
        } else if let programme = subject.programme, programme.end > now {
            if let status = subject.recordingStatus {
                items.append(.changeRecording(status: status))
            } else {
                items.append(.recordThis(game: subject.isGame))
            }
            if subject.isGame {
                if let team = subject.everyGameTeam {
                    items.append(.recordEvery(title: "Record every \(team) game"))
                }
            } else {
                items.append(.recordEvery(title: "Record every new episode"))
            }
            items.append(.moreOptions)
        }
        if subject.watchOnChannels > 1 { items.append(.watchOn(channels: subject.watchOnChannels)) }
        if subject.canWatchFromStart { items.append(.watchFromStart) }
        if subject.programme != nil { items.append(.details) }
        items.append(.schedule)
        items.append(.favourite(channel: subject.channelName, isFavourite: subject.isFavourite))
        return items
    }
}

extension ScheduledRecording {
    /// The menu's and the pages' word for an active schedule.
    nonisolated package var statusWord: String {
        switch status {
        case "recording": "Recording now"
        case "waiting": "Waiting to record"
        default: "Recording scheduled"
        }
    }

    /// D-85 (N9): the rose mark that shows an active schedule: a ring until it records, filled while it does; nil while
    /// it waits (that is plain warning words).
    nonisolated package var markState: PigRecordingState? { Self.markState(status: status) }

    nonisolated package static func markState(status: String?) -> PigRecordingState? {
        // Codex review of 465: the shared status mapping (waiting: words only).
        status == nil ? .willRecord : PigScheduleMark.state(status: status)
    }
}
