import Foundation
import Observation
import PigBase

// Audit R05: BrowseModel used to be one ObservableObject with ~25 @Published
// properties, so any publish (a guide page arriving, a busy flag flipping)
// re-evaluated every screen that held it. These are the seams it is split
// along; BrowseModel owns one of each and forwards its old properties to them.
// #51: the stores are @Observable, so a view is re-evaluated only by the
// properties its body reads (through BrowseModel's forwarding too); nothing
// has to be spelled out. A property marked @ObservationIgnored is one no
// change of which redraws anything (it was never published).

/// A store whose changes can be suppressed when equal.
@MainActor
package protocol ChangeSuppressing: AnyObject {}

@MainActor
extension ChangeSuppressing {
    /// Assigns only when the value differs, so a repeated flag or an equal
    /// refresh publishes nothing.
    package func change<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, to value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}

/// Recordings and schedules, with the load's busy and error state.
@MainActor @Observable
final package class RecordingsStore: ChangeSuppressing {
    package var recordings: [Recording] = []
    package var schedules: [ScheduledRecording] = [] { didSet { marks?.follow(schedules, hiding: pendingRemovals) } }
    /// #51: the marks derived from `schedules` and `pendingRemovals`, told of every change to either (`ScheduleMarks`).
    @ObservationIgnored weak package var marks: ScheduleMarks?
    package var recordingsBusy = false
    package var recordingsError: String?
    /// #280: an answer has come since sign-in (until then the page is loading, never "No recordings yet").
    package var loaded = false
    /// #620: the last load's scheduled list came, whatever its recordings did: Scheduled is then no failure, nor old.
    package var schedulesCurrent = false
    /// When the list shown was received (the stale notice's time). Not published: it changes with every quiet refresh.
    @ObservationIgnored package var updatedAt: Date?
    /// When the scheduled list on show was asked for (Codex review of #347: a card's `recordingCancelling` older than it
    /// is reconciled against it).
    @ObservationIgnored package var schedulesAskedAt: Date?
    /// Bookings whose start a scheduled-list read found changed, with when it was read: the guide on show may be older than
    /// the one that moved them (`activeSchedule`).
    @ObservationIgnored package var movedStarts: [Int: Date] = [:]
    /// The bookings of the first list read since sign-in, with when it was read: one moved before then left no start to compare.
    @ObservationIgnored package var firstListed: [Int: Date] = [:]
    /// #450 (Codex R2, medium): a scheduled-list read has been accepted since sign-in. Observed, unlike `schedulesAskedAt`,
    /// and set once (never again on later reads, so a quiet refresh still publishes nothing): a view deciding from the list
    /// held here (the team rule's Next ring) is told of the first read even when its list equals the one stored (empty),
    /// which `schedules` alone never publishes.
    package var schedulesRead = false

    /// #450 (Codex R2, medium): the scheduled list this app holds once one has been read; nil before (`schedulesRead`).
    package var heldSchedules: [ScheduledRecording]? { schedulesRead ? schedules : nil }
    /// Codex sign-off of #347: open record pages whose card lists cancellations (they wait for a newer read). While any
    /// waits, every accepted read is published (`readsSeen`), even one with the same rows; otherwise a quiet refresh
    /// that finds nothing new still publishes nothing (ObservationTests).
    @ObservationIgnored package var readWaiters = 0
    package var readsSeen = 0
    /// #280 (one retry clock): the next request the polling makes (AppFreshness, or the Recordings page's own loop);
    /// published only while the list has failed.
    package var schedule: RefreshSchedule?
    /// #280: the rules have answered once (Scheduled shows their shape until then, not "No rules yet").
    package var rulesLoaded = false
    /// C-M (Apple 120): the recording rules Scheduled lists, and why they could not be loaded.
    package var rules: [RecordingRule] = []
    package var rulesError: String?
    #if DEBUG
    /// 1.18.0 UI tests (Codex validation): the fixture's cancels, by schedule id, in the order sent (`fixture.cancels`).
    package var fixtureCancels: [Int] = []
    #endif
    /// Apple 122 (D-44 point 9): what a destructive action hid at once while its Undo runs (`RecordingsHome.key`).
    package var pendingRemovals: Set<String> = [] { didSet { marks?.follow(schedules, hiding: pendingRemovals) } }
    /// Apple 125 (Codex 5b round 1, medium): removals the server confirmed, by key, with when. Each stays hidden (and is
    /// filtered out of any list fetched before it) until a refresh that began after it has loaded. #51: observed (a view
    /// reading it, `cancellingHere`, is told when it changes; it used to be redrawn by the store's next publish).
    package var tombstones: [String: Date] = [:]
    /// Removals whose answer never came (a transport error or a timeout), by key, with when: the server may or may not
    /// have done them, so they stay in progress until a scheduled-list refresh that began after then has answered
    /// (Mark, 19 Nov 2026: nothing races a cancellation in progress).
    package var uncertainRemovals: [String: Date] = [:]
    /// #357 (Codex review of 359-360): Records the server refused 409 "cancelling", by the cancellation key of the
    /// schedule it named, with the airing tried: that airing waits (Cancelling…) until an accepted scheduled-list read
    /// asked for after the refusal lists the schedule not "cancelling", or not at all, whether or not the list on show
    /// has its row. Every distinct airing refused for a schedule is kept, each settled by a read asked for after its own
    /// refusal (Codex sign-off of 359-364: a second refusal replaced the first's airing). Never an empty list.
    package var refusedAirings: [String: [RefusedAiring]] = [:]

    package init() {}
}

/// A Record refused 409 "cancelling" (#357): the schedule the server named, the airing tried (its game, channel identity
/// and guide bounds) and when.
nonisolated package struct RefusedAiring: Equatable, Sendable {
    package let scheduleId: Int
    package let gameId: String?
    package let sourceId: Int
    package let rawID: String
    package let stableId: String?
    package let channelName: String
    package let start: Double
    package let end: Double
    package let since: Date

    /// The same airing tried (whenever it was refused).
    package func sameAiring(_ other: RefusedAiring) -> Bool {
        scheduleId == other.scheduleId && gameId == other.gameId && sourceId == other.sourceId && rawID == other.rawID
            && stableId == other.stableId && channelName == other.channelName && start == other.start && end == other.end
    }

    /// An airing that overlaps this one and is the same game or on the same channel (by identity, as
    /// `BrowseModel.sameChannel`) waits with it.
    package func covers(gameId: String?, channel: GuideChannel, start: Double, end: Double) -> Bool {
        guard start < self.end, self.start < end else { return false }
        if let gameId, gameId == self.gameId { return true }
        guard channel.sourceId == sourceId else { return false }
        if let stable = stableId, !stable.isEmpty, let mine = channel.stableId, !mine.isEmpty { return stable == mine }
        return channel.rawID == rawID
    }

    package init(
        scheduleId: Int,
        gameId: String?,
        sourceId: Int,
        rawID: String,
        stableId: String?,
        channelName: String,
        start: Double,
        end: Double,
        since: Date
    ) {
        self.scheduleId = scheduleId
        self.gameId = gameId
        self.sourceId = sourceId
        self.rawID = rawID
        self.stableId = stableId
        self.channelName = channelName
        self.start = start
        self.end = end
        self.since = since
    }
}

/// Which programmes are scheduled and which channels are recording now,
/// derived from the schedules and republished only when those sets change
/// (the Guide marks cells with them; it does not care that a recordings
/// refresh happened).
@MainActor @Observable
final package class ScheduleMarks: ChangeSuppressing {
    private(set) package var scheduledKeys: Set<String> = []
    /// Codex review of 465: each airing's schedule status by guide key (active schedules and completed ones), so a mark
    /// says what the schedule is doing, not what the clock suggests.
    private(set) package var statusByKey: [String: String] = [:]
    private(set) package var recordingChannels: Set<String> = []

    private(set) package var recordingChannelKeys: Set<String> = []
    package func isRecording(_ channel: SportEventChannel) -> Bool {
        recordingChannelKeys.contains(channel.identityKey)
    }

    /// #51: the recordings store calls `follow` on every change of its schedules or the removals it hides (it used to be a
    /// Combine subscription to their publishers), and once now.
    package init(following store: RecordingsStore) {
        store.marks = self
        follow(store.schedules, hiding: store.pendingRemovals)
    }

    /// Apple 122: a schedule cancelled with Undo leaves the guide's marks at once.
    package func follow(_ all: [ScheduledRecording], hiding hidden: Set<String>) {
        let schedules = all.filter { !hidden.contains(RecordingsHome.key($0)) }
        change(\.scheduledKeys, to: Set(schedules.filter(\.isActive).map(\.guideKey)))
        var statuses: [String: String] = [:]
        for schedule in schedules where schedule.isActive || PigScheduleMark.state(status: schedule.status) == .recorded {
            // an active schedule wins over a completed one for the same airing
            if statuses[schedule.guideKey].map({ ["scheduled", "waiting", "recording"].contains($0) }) != true {
                statuses[schedule.guideKey] = schedule.status
            }
        }
        change(\.statusByKey, to: statuses)
        change(\.recordingChannels, to: Set(schedules.filter { $0.status == "recording" }.compactMap(\.channel_name)))
        change(\.recordingChannelKeys, to: Set(schedules.filter { $0.status == "recording" }.compactMap(\.channelIdentityKey)))
    }
}
