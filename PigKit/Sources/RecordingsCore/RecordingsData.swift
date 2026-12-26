import Foundation
import PigBase
import SportCore

/// A Watched send's outcome, read once its queued send has run.
@MainActor
private final class WatchedSend { var error: Error? }

/// 1.5.0 (Codex validate of round 1, medium): a Watched press the lists must not undo. Kept from the press until a
/// recordings read begun after its send has been published; `sent` is nil while the send waits or runs.
package struct WatchedOverride: Equatable {
    package var press: UUID
    package var watched: Bool
    package var sent: Date?
}

/// The recordings' data: the recorded, scheduled and recurring lists, how they are loaded and changed, the Undo and the log
/// of removals still to be confirmed, and the one slot every change takes. Its one owner; `BrowseModel` makes it and
/// forwards to it. The state screens observe is in `RecordingsStore`, `ScheduleMarks` and `ActionState`; this object
/// publishes nothing.
@MainActor
final package class RecordingsData {
    package let recordingStore = RecordingsStore()
    package let actions = ActionState()
    package let marks: ScheduleMarks

    package var recordings: [Recording] { get { recordingStore.recordings } set { recordingStore.recordings = newValue } }
    package var schedules: [ScheduledRecording] { get { recordingStore.schedules } set { recordingStore.schedules = newValue } }
    package var recordingsBusy: Bool { get { recordingStore.recordingsBusy } set { recordingStore.change(\.recordingsBusy, to: newValue) } }
    package var recordingsError: String? { get { recordingStore.recordingsError } set { recordingStore.change(\.recordingsError, to: newValue) } }
    package var mutationBusy: Bool { get { actions.mutationBusy } set { actions.change(\.mutationBusy, to: newValue) } }
    package var actionMessage: String? { get { actions.actionMessage } set { actions.change(\.actionMessage, to: newValue) } }
    /// #148: the clash the last successful schedule() found (nil when none), for callers that word their own notice.
    private(set) package var scheduleClash: String?
    /// #329: the last schedule found the game already set to record: what to say instead of "scheduled".
    private(set) package var scheduleAlready: String?
    package var actionError: String? { get { actions.actionError } set { actions.change(\.actionError, to: newValue) } }
    package var scheduledKeys: Set<String> { marks.scheduledKeys }
    /// Codex review of 465: each airing's schedule status (the grid's marks).
    package var scheduleStatuses: [String: String] { marks.statusByKey }
    package var recordingChannels: Set<String> { marks.recordingChannels }
    /// The client, the offline fixture's flag and whether this session has ended, as every part reads them.
    private let session: AccountSession
    private var client: APIClient { session.client }
    private var isFixture: Bool { session.isFixture }
    private var isRetired: Bool { session.isRetired }
    /// The loaded guide's row for a channel id (`BrowseModel`): a schedule's own guide slot is read from it.
    private let loadedGuideRow: @MainActor (String) -> GuideChannel?

    package init(session: AccountSession, loadedGuideRow: @escaping @MainActor (String) -> GuideChannel?) {
        self.session = session
        self.loadedGuideRow = loadedGuideRow
        marks = ScheduleMarks(following: recordingStore)
    }

    /// Sign-out or a server/account switch, once the session has ended.
    package func retire() {
        // #357 (Codex review of 359-360): an old session's scheduled-list reads stop with it (never sent on its token).
        for worker in reconcilers.values { worker.cancel() }
        reconcilers.removeAll()
    }

    /// The offline UI fixtures' Settings padding (they make no request).
    package var fixtureRecordDefaults: RecordPlan.PadDefaults?

    /// #358: Settings' usual padding for the record page's steppers (`GET /api/settings`, C-M), read every time a record
    /// page opens and never kept: Codex sign-off of 368 (high), a session-long copy went stale once Finish late changed on
    /// the web (5 to 30) and one + sent 6. Nil when it can't be read (the page's steppers then stay off) or the session
    /// has been retired.
    package func loadRecordDefaults() async -> RecordPlan.PadDefaults? {
        if isFixture { return fixtureRecordDefaults }
        guard !isRetired, let answer = try? await client.response("settings") else { return nil }
        guard !isRetired else { return nil }
        return RecordPlan.PadDefaults.decode(answer.data)
    }

    // MARK: Loads that screens repeat on appear (build 31)

    package static let appearMaxAge: TimeInterval = 60
    private var lastLoad: Date?
    private var recordingsLoading = false
    /// #345 (Codex review): the recordings load in flight, which a second caller joins instead of returning before it
    /// has an answer; and when a load last published its answer (freshness for a choice made from the list).
    private var recordingsInFlight: RecordingsLoad?
    /// 1.5.0 (Codex validate of round 2, medium): Deletes begun per recording, Undone or not: a Watch press that saw
    /// one begin while it waited opens nothing (`deletesBegun(for:)`).
    private var deletesBegun: [Int: Int] = [:]
    package func deletesBegun(for id: Int) -> Int { deletesBegun[id] ?? 0 }
    /// 1.5.0: Watched presses the lists must not undo, by recording id (`WatchedOverride`).
    private var watchedOverrides: [Int: WatchedOverride] = [:]
    /// A recordings load: `files`, the `/recordings` answer (nil when it arrived and was published, else its error);
    /// `task`, the whole load (with `/recordings/scheduled`).
    private struct RecordingsLoad {
        let id: UUID
        let began: Date
        let files: Task<Error?, Never>
        let task: Task<Void, Never>
    }
    private(set) package var recordingsPublishedAt: Date?

    private func isFresh(maxAge: TimeInterval, now: Date = Date()) -> Bool {
        lastLoad.map { now.timeIntervalSince($0) < maxAge } ?? false
    }

    /// #239: every view that wants recordings current asks through here, so two pages (or a page and the app's minute
    /// loop, AppFreshness) asking within `maxAge` of each other make one request.
    /// #308 (Codex checks of 414 and 416): a new shared recordings load, started now (synchronously, on the main actor), when
    /// none is in flight and none began within `maxAge`; else nil, and nothing is asked. Only a caller that gets a task
    /// started a read.
    package func startRecordingsLoadIfStale(maxAge: TimeInterval) -> Task<Void, Never>? {
        guard !isFixture, !isRetired, recordingsInFlight == nil, !isFresh(maxAge: maxAge) else { return nil }
        return beginRecordingsLoad(quietly: true).task
    }

    package func loadRecordingsIfStale(maxAge: TimeInterval = appearMaxAge, quietly: Bool = false) async {
        // The offline fixture has no server: a failed load would only add a
        // "Could not connect" banner (or, on a machine with a server, replace it).
        guard !isFixture, !isFresh(maxAge: maxAge) else { return }
        await loadRecordings(quietly: quietly)
    }

    /// #345: the recordings to choose from (a finished game's Sport card): joins a load in flight, then loads unless the
    /// last recordings answer is younger than `maxAge`. Nil when there is no answer that fresh (the loads failed): the
    /// caller then chooses nothing rather than from a stale list.
    package func freshRecordings(maxAge: TimeInterval, now: () -> Date = { Date() }) async -> [Recording]? {
        guard !isFixture else { return recordings }
        // Codex sign-off: only the `/recordings` answer is waited for, never the scheduled list after it.
        if let inFlight = recordingsInFlight { _ = await inFlight.files.value }
        if let at = recordingsPublishedAt, now().timeIntervalSince(at) < maxAge { return recordings }
        if recordingsInFlight != nil {
            // maroge1990/PigTV#384 (Codex sign-off of Apple 315–318, medium): the load in flight has published its
            // `/recordings` answer and is still waiting for the scheduled list; joining it handed back that answer, older
            // than `maxAge`, so the press chose nothing. The file list is asked for again on its own instead, the
            // scheduled list still never waited for.
            _ = await refreshRecordingFiles().value
        } else {
            _ = await beginRecordingsLoad(quietly: true).files.value
        }
        if let at = recordingsPublishedAt, now().timeIntervalSince(at) < maxAge { return recordings }
        return nil
    }

    /// #384: a `/recordings` read on its own (no scheduled list), for a choice whose load in flight has only a stale file
    /// list; presses meanwhile join it. Published as a load's file list is (`fetchRecordingFiles`).
    private var recordingFilesRead: (id: UUID, task: Task<Error?, Never>)?
    /// 1.20.0 (Codex R1 of #384): one publication order for every `/recordings` read (`fetchRecordingFiles`).
    private var recordingFileTickets = ScheduleTickets()

    private func refreshRecordingFiles() -> Task<Error?, Never> {
        if let recordingFilesRead { return recordingFilesRead.task }
        let id = UUID()
        let began = Date()
        let ticket = recordingFileTickets.ask()
        let task = Task<Error?, Never> {
            let failure = await self.fetchRecordingFiles(began: began, ticket: ticket)
            if self.recordingFilesRead?.id == id { self.recordingFilesRead = nil }
            return failure
        }
        recordingFilesRead = (id, task)
        return task
    }

    /// `quietly`: a refresh nobody asked for (Home's minute loop, the Guide's
    /// periodic one) does not raise `recordingsBusy`, so the Recordings tab
    /// is not re-rendered, twice, by a refresh that finds nothing new.
    /// A call while one is in flight waits for that one's answer (#345, Codex review: it returned at once, before
    /// anything was published).
    package func loadRecordings(quietly: Bool = false) async {
        await beginRecordingsLoad(quietly: quietly).task.value
    }

    /// When the last recordings load began (in flight or done), nil before the first.
    package var recordingsLoadBegan: Date? { lastLoad }

    /// Codex sign-off of 408 (Start over's programme boundary): the shared recordings load for a boundary at `date`: one
    /// in flight that began at or after it, else a new one when none is in flight and none began since. Never the
    /// cache's age, which a load before `date` (an in-player Record, say) could make look fresh. Codex check of 410: it
    /// never waits and never queues a follow-up: with an older load in flight it returns nil ("not yet") and the
    /// player's own tick asks again later. Nil also when nothing is to do.
    package func loadRecordings(beganSince date: Date) -> Task<Void, Never>? {
        guard !isFixture, !isRetired else { return nil }
        if let inFlight = recordingsInFlight { return inFlight.began >= date ? inFlight.task : nil }
        if let began = lastLoad, began >= date { return nil }
        return beginRecordingsLoad(quietly: true).task
    }

    /// After a write (a schedule made, changed or cancelled): a load whose reads began after `write`. A load in flight
    /// that began before it is waited out, never joined: its scheduled list may have been read before the write (Codex
    /// sign-off of #347: the new schedule was then missing from the list `schedule()` returned with).
    package func loadRecordings(startedAfter write: Date) async {
        while let inFlight = recordingsInFlight, inFlight.began < write { await inFlight.task.value }
        await beginRecordingsLoad(quietly: false).task.value
    }

    /// The load in flight, else a new one: its `/recordings` answer is published as soon as it arrives (#345), and so is
    /// its scheduled list, asked for with it (#620).
    private func beginRecordingsLoad(quietly: Bool) -> RecordingsLoad {
        if let inFlight = recordingsInFlight { return inFlight }
        let id = UUID()
        let began = Date()
        lastLoad = began
        recordingsLoading = true
        if !quietly { recordingsBusy = true }
        let ticket = recordingFileTickets.ask()
        let files = Task { await self.fetchRecordingFiles(began: began, ticket: ticket) }
        let task = Task {
            await self.fetchRecordings(quietly: quietly, began: began, files: files)
            if self.recordingsInFlight?.id == id { self.recordingsInFlight = nil }
        }
        let load = RecordingsLoad(id: id, began: began, files: files, task: task)
        recordingsInFlight = load
        return load
    }

    /// `/recordings`: published, and timed, when its own answer arrives (#345, Codex sign-off), not after the scheduled
    /// list's. Its error when it failed (the whole load's), else nil.
    /// 1.20.0 (Codex R1 of #384, medium): every `/recordings` read (a load's, or a press's file-only read) takes a
    /// `recordingFileTickets` number when it is asked for, and an answer asked before the last one published is dropped
    /// before it touches the list, the Watched overrides or `recordingsPublishedAt`: a file-only read overtaken by a newer
    /// refresh (one that has since settled a delete's tombstone) never brings the deleted recording back or stamps the
    /// list fresh. Nil then too: a newer answer is already published.
    private func fetchRecordingFiles(began: Date, ticket: Int) async -> Error? {
        // Codex check of 410: nothing on a retired session's token, whoever asked.
        guard !isRetired else { return CancellationError() }
        do {
            let loaded: [Recording] = try await client.decodedOffMain("recordings")
            guard recordingFileTickets.publish(ticket) else { return nil }
            // Apple 125: nothing the server confirmed removed comes back from a list fetched before (or around) it.
            var files = loaded.filter { recordingStore.tombstones[RecordingsHome.key($0)] == nil }
            // 1.5.0: a list read before a Watched send landed keeps the pressed state; one begun after settles it.
            for (id, override) in watchedOverrides {
                if let sent = override.sent, began >= sent { watchedOverrides[id] = nil; continue }
                if let index = files.firstIndex(where: { $0.id == id }) {
                    files[index].watched = override.watched
                    if !override.watched { files[index].position_sec = 0 } // item 27: Unwatched is at the start
                }
            }
            if files != recordings { recordings = files }
            recordingsPublishedAt = Date()
            settleLostDeletes(loaded, askedAt: began)
            clearOldPositions(listed: loaded)
            return nil
        } catch {
            return error
        }
    }

    /// #620: a delete that got no answer is settled by a recordings list asked for after it: the row not there (it was
    /// made, and its failure is no longer said), or still there two reads later (it stands): the server may be stopping
    /// the recording and removing its files for longer than the request waited.
    private func settleLostDeletes(_ listed: [Recording], askedAt: Date) {
        let wait = TimeInterval(reconcileRetry.components.seconds) + TimeInterval(reconcileRetry.components.attoseconds) / 1e18
        for (key, at) in recordingStore.uncertainRemovals where key.hasPrefix(Self.recordingKeys) && at < askedAt {
            let gone = !listed.contains { RecordingsHome.key($0) == key }
            guard gone || askedAt.timeIntervalSince(at) >= 2 * wait else { continue }
            recordingStore.uncertainRemovals[key] = nil
            // Its own words alone go; a replay's said after them stay (#579).
            if gone, removalSaid == key, let said = actionError, said.hasPrefix(PageWords.removeFailed) {
                let rest = said.dropFirst(PageWords.removeFailed.count).trimmingCharacters(in: .whitespaces)
                actionError = rest.isEmpty ? nil : rest
            }
        }
    }
    /// #650: once a session, from the server's own list; an empty one is left alone (it may be a server just restored).
    private func clearOldPositions(listed: [Recording]) {
        guard !clearedOldPositions, let first = listed.first, let key = client.localResumeKey(first.id) else { return }
        clearedOldPositions = true
        var kept = Set(listed.map(\.id))
        #if os(iOS)
        kept.formUnion(RecordingDownloads.shared.items.values.map(\.recording.id)) // a download outlives its recording
        #endif
        RecordingResume.clearOld(like: key, kept: kept)
    }
    private var clearedOldPositions = false

    private func fetchRecordings(quietly: Bool, began: Date, files: Task<Error?, Never>) async {
        let sp = PigTVSignpost.begin("RecordingsLoad"); defer { PigTVSignpost.end("RecordingsLoad", sp) }
        // #280 (review of 205, H2): the last failure stays until a request succeeds, so a poll or "Try again" never swaps
        // the error for the loading placeholders, or makes the stale notice blink, while it waits for its answer.
        defer { recordingsLoading = false; if !quietly { recordingsBusy = false } }
        // #620: the scheduled list is asked for with the recordings and published as it answers, so neither waits for the
        // other, and one that fails leaves the other's answer (Scheduled shows its own: `scheduledState`). The load has failed when either has.
        let scheduled = Task { await self.fetchSchedules() }
        let filesFailure = await files.value
        if filesFailure == nil { settleTombstones(loadedSince: began) { $0.hasPrefix(Self.recordingKeys) } }
        let scheduleFailure = await scheduled.value
        guard !isRetired else { return } // signed out meanwhile: neither loaded nor failed
        if scheduleFailure == nil {
            settleTombstones(loadedSince: began) { !$0.hasPrefix("rule:") && !$0.hasPrefix(Self.recordingKeys) }
        }
        if scheduleFailure.map(UserMessage.isCancellation) != true {
            recordingStore.change(\.schedulesCurrent, to: scheduleFailure == nil)
        }
        if let error = filesFailure ?? scheduleFailure {
            // A cancelled request is not a failure (and must not clear one either).
            guard !UserMessage.isCancellation(error) else { return }
            recordingsError = UserMessage.text(for: error) ?? UserMessage.somethingFailed
            return
        }
        recordingStore.updatedAt = Date()
        if recordingsError != nil { recordingsError = nil }
        recordingStore.change(\.loaded, to: true)
    }

    /// A load's scheduled list. Its error when it failed, else nil.
    private func fetchSchedules() async -> Error? {
        guard !isRetired else { return CancellationError() } // Codex check of 410: nothing on a retired session's token
        do {
            let read = try await readSchedules()
            guard !isRetired else { return CancellationError() }
            // A list asked for before one already published is older than it (Codex check of 320): not published, and
            // it settles nothing the newer one has not. Published here, where it is used (Codex sign-off of #347).
            if scheduleTickets.publish(read.ticket) { publishSchedules(read) }
            return nil
        } catch {
            return error
        }
    }

    /// What every recording's removal key starts with (`PendingRemoval.key`).
    private static let recordingKeys = "recording:"

    // MARK: Page states (#280)

    /// #280: what an action that did not work says: `plain` (what could not be done), or a sentence the server or this
    /// app wrote to be shown (C-B, #147); never the system's description of the error or a code. Nil when it was
    /// cancelled (not a failure).
    package static func actionText(_ plain: String, _ error: Error) -> String? {
        if UserMessage.isCancellation(error) { return nil }
        switch error as? PigTVError {
        case .serverMessage(let text, _), .viewerConflict(let text), .message(let text): return text
        // Trying again cannot help an account the server refuses: say so (review of 206, low 8).
        case .forbidden: return PigTVError.forbidden.errorDescription ?? plain
        default: return plain
        }
    }

    /// What a page drawn from the recordings answer shows (`isEmpty`: what it lists is empty), with `failure` its words.
    package func recordingsState(isEmpty: Bool, failure: PageFailure = PageWords.recordingsFailed) -> PageState {
        PageState.list(loaded: recordingStore.loaded, isEmpty: isEmpty, failed: recordingsError != nil,
                       since: recordingStore.updatedAt, failure: failure)
    }

    /// The same for Scheduled (#620), which has a list of its own: held once any scheduled list has been read, and failed
    /// only when that list is what did not come.
    package func scheduledState(isEmpty: Bool) -> PageState {
        let store = recordingStore
        return PageState.list(loaded: store.loaded || store.schedulesRead, isEmpty: isEmpty,
                              failed: recordingsError != nil && !store.schedulesCurrent,
                              since: store.schedulesAskedAt ?? store.updatedAt, failure: PageWords.scheduledFailed)
    }

    /// 1.12.0 (fix 4): the Recordings tab's request to show its home page (the tab bar asks, RecordingsView obeys).
    private(set) lazy package var recordingsNavigation = RecordingsNavigation()

    /// True when a recording of this event on this channel is scheduled.
    package func isScheduled(_ event: SportEvent, on channel: SportEventChannel) -> Bool {
        scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: event.airing(on: channel).start))
    }

    /// `before`/`after` nil: the server's own start-early and finish-late minutes (D-44's "Record this programme").
    /// `gameId` (C-M since 0440): a Sport card's game, so the recording stops when the game ends.
    /// `guideEnd` (C-R #353): the airing's own guide end when `programme.endTime` is rolled on for an overrun; the
    /// Cancelling… check uses guide bounds, while `programEnd` still sends the rolled end (C-M unchanged).
    /// `context` (Codex sign-off of #347): the sport request and the airing being recorded, so the write is checked by the
    /// same rule as the page shows (its slots resolve each cancelling schedule to its own guide slot); never a stricter one.
    /// `ownsSlot` (1.12.0, Codex R1 #3): the caller already holds the mutation slot (`record`, after committing a held
    /// cancel): the write is that operation's last step, never refused as busy; the slot is released when it ends.
    /// #618: any other call waits for a change already in flight (another booking, a delete), then is checked and sent;
    /// it was refused with no reason. A cancel of this very recording is still refused at once.
    package func schedule(channel: GuideChannel, programme: GuideProgramme, guideEnd: Double? = nil, before: Int?, after: Int?,
                  gameId: String? = nil, context: (request: RecordRequest, airing: RecordRequest.Airing)? = nil,
                  ownsSlot: Bool = false, refusedBefore: Int? = nil) async -> Bool {
        let refused = refusedBefore ?? refusals
        let waits = { [self] in
            context.map { cancellingEarlier($0.request, airing: $0.airing) }
                ?? cancellingEarlier(gameId: gameId, channel: channel, start: programme.startTime, end: guideEnd ?? programme.endTime)
        }
        if !ownsSlot, mutationBusy, !waits() {
            await waitForMutation()
            guard !isRetired else { return false }
        }
        // The request is checked before anything else happens (Codex review of 320: never settle a cancellation for a
        // request that is then refused).
        guard programme.end > Date(), programme.end > programme.start else {
            refuse("This programme has ended. Refresh the guide to choose another programme.")
            return false
        }
        // Mark, 19 Nov 2026: while an earlier recording of this (the same game, or this channel's overlapping airing) is
        // being cancelled, recording it again is not offered; a path that still gets here is refused, never raced.
        if waits() {
            refuse(PageWords.cancellingEarlierText)
            return false
        }
        // #357 (Codex sign-off of 359-364, high): never on a retired session's token.
        guard !isRetired else { return false }
        mutationBusy = true
        clearForBooking(since: refused)
        actionMessage = nil
        scheduleClash = nil
        scheduleAlready = nil
        defer { mutationBusy = false }
        do {
            let made: ScheduledRecording = try await client.request("recordings/schedule", method: "POST",
                body: ScheduleBody(sourceId: channel.sourceId, channelItemId: channel.rawID,
                    channelName: channel.name, channelLogo: channel.logo, title: programme.title,
                    description: programme.description, programStart: programme.startTime,
                    programEnd: programme.endTime, preBufferMin: before, postBufferMin: after, gameId: gameId, stableId: channel.stableId))
            await loadRecordings(startedAfter: Date())
            // Codex sign-off of #347 (high): an older server answers with the existing schedule of the channel and start,
            // whatever its game. One naming another game is not this game's recording: nothing was made for it.
            if let gameId, let named = made.game, named != gameId {
                refuse(PageWords.slotTakenText)
                return false
            }
            // #329: the game was already set to record (perhaps on another channel): that one stands, nothing new.
            if let already = made.alreadyScheduledText {
                scheduleAlready = already
                actionMessage = already
            } else if let clash = made.clashText(in: schedules) {
                // #12 (D-28): a clash is said when scheduling, never found later as a wait or a miss.
                scheduleClash = clash
                actionMessage = "Recording scheduled. \(clash)"
            }
            PigHaptic.play(.record)
            return true
        } catch PigTVError.scheduleRefused(let code, let refusedBy) {
            guard !isRetired else { return false } // answered after sign-out: nothing more on its token (#357)
            // The server's refusal (0876+): the lists are read again, so the page shows why (Cancelling…, or the slot's
            // own schedule), and nothing was made.
            // #347 finding 2 (Codex sign-off, medium): a "cancelling" refusal names the schedule being cancelled. The
            // airing tried waits at once (Cancelling… on the page whatever the reload below answers), tied to the airing as well as the schedule, so it waits
            // even when the list on show has no such row (#357, Codex review of 359-360: one made and cancelled on another
            // device since the press read). Its own scheduled-list reads go on until an accepted read asked for after the
            // refusal shows that schedule not "cancelling", or gone (`publishSchedules`, `reconcileLostRemoval`).
            if code == "cancelling", let refusedBy {
                let key = PendingRemoval.key(.cancelSchedule, refusedBy)
                let refusal = RefusedAiring(
                    scheduleId: refusedBy, gameId: gameId, sourceId: channel.sourceId, rawID: channel.rawID,
                    stableId: channel.stableId, channelName: channel.name, start: programme.startTime,
                    end: guideEnd ?? programme.endTime, since: Date())
                // Codex sign-off of 359-364 (medium): added to the schedule's other refused airings, never over them (a
                // Sport attempt on one channel and a Guide attempt on another both wait); the same airing again is
                // held from this, the later refusal.
                var held = (recordingStore.refusedAirings[key] ?? []).filter { !$0.sameAiring(refusal) }
                held.append(refusal)
                recordingStore.refusedAirings[key] = held
                startReconciling(key)
            }
            await loadRecordings(startedAfter: Date())
            refuse(code == "cancelling" ? PageWords.cancellingEarlierText : PageWords.slotTakenText)
            return false
        } catch {
            refuse(Self.actionText(PageWords.scheduleUnconfirmed, error))
            return false
        }
    }

    /// The record page's Record for a sport airing (Codex sign-off of #347, high): the scheduled list is read fresh at the
    /// press, and only a successful answer lets it go on, so a cancellation another device started since the last poll is
    /// seen (Cancelling…) before anything is sent; then the page's own per-airing rule, then the write. A server that
    /// still finds the airing being cancelled answers 409 "cancelling" (`schedule()`): the lists are read again, the
    /// page shows Cancelling… for that airing and stays open.
    /// #347 finding 1 (Codex sign-off, high): only the press-time read's own answer authorizes the write. One that loses
    /// its ticket check to a newer list (a poll answered first) is discarded, and the list on show is then not what the
    /// press read: it is read again until one is published (#688). A read with no answer sends nothing.
    /// Signed out or switched while a read was out (#357, Codex sign-off of 359-364, high): nothing is sent and nothing
    /// is said (the session has gone).
    /// `keepsBooking` (1.15.0, Codex R2 high): a press that records one session at once (the Upcoming sessions panel)
    /// never moves a booking of the same game it finds at the press (another device's, on another feed of the session):
    /// it keeps it and says it is already set; a move is the Record pop-up's own choice.
    package func record(_ request: RecordRequest, airing: RecordRequest.Airing, before: Int?, after: Int?,
                keepsBooking: Bool = false) async -> Bool {
        let refused = refusals // #688: a refusal said after this press stays
        // 1.12.0 (Codex R2 #3, high): the held cancel this Record depends on is reserved at the press, before anything is
        // awaited, so its Undo cannot run out and send the cancel while the press-time read or the wait for the slot is
        // out (the Record then found it in flight and made nothing: the game lost). The read below is the revalidation;
        // the reservation ends with the Record (an Undo that ran out meanwhile and was neither taken back nor committed
        // here commits then, as it would have).
        // 1.15.0 (Codex fix check, high): a create-only press (`keepsBooking`) never reserves nor commits a held cancel:
        // one held now, or started while its read is out, makes it wait (below), as any other cancel does.
        let reserved = keepsBooking ? nil : reserveHeldCancel(request, airing: airing)
        defer { if let reserved { reserved.host.releaseUndo(reserved.reservation) } }
        // #618: a change already in flight (another booking, a delete) is waited for, never a reason to refuse. The read
        // comes after it, so it shows what that change made; another one begun while the read was out is waited for too
        // and the list read again. A cancel of this very recording, already sent, is refused at once below, as before.
        // The slot is not held across the read: two Records pressed inside one Undo each read (Codex V1).
        repeat {
            if mutationBusy, !cancellingEarlier(request, airing: airing, exceptHeld: true) {
                await waitForMutation()
                guard !isRetired else { return false }
            }
            // #688: a read overtaken by a newer one is read again, however often: only no answer refuses. It ends, because
            // each overtaking is another read being published.
            var outcome: ScheduleReadOutcome
            repeat {
                outcome = await readSchedulesOnce()
                guard !isRetired else { return false }
            } while outcome == .superseded
            guard outcome == .published else {
                refuse(PageWords.scheduleCheckFailed)
                return false
            }
            // 1.12.0 (item 1, fix 3): this device's own cancel, still held by its open Undo, is dealt with below; anything
            // else being cancelled (another device's, or one of this device's already sent) waits, as before.
            if cancellingEarlier(request, airing: airing, exceptHeld: true) {
                refuse(PageWords.cancellingEarlierText)
                return false
            }
            // Codex 1.6.2 round 1 (high): an airing that has ended never replaces a schedule (nor makes one).
            guard airing.programme.end > Date() else {
                refuse("This programme has ended. Refresh the guide to choose another programme.")
                return false
            }
        } while mutationBusy
        // Nothing is awaited from here until the slot is taken: no other change comes between the checks and the write.
        // 1.6.2 (item 29, #329): the game already set to record on another channel or quality at this time: it moves
        // there (not started), never "Already set to record on X".
        // Codex 1.6.2 round 2 (high): a server before 1083 resolves the move by position alone, so a lineup refresh could
        // send it to another feed: there the game is never moved (the pop-up says it is already set, as before).
        // Codex fix check: and only to a feed named by its stable id (a position alone can be recycled to another feed).
        let moves = client.info?.features.recordingMoveStableId == true && !(airing.channel.stableId ?? "").isEmpty
        // 1.12.0 (item 1, fix 3; TestFlight 171): Mark cancelled a game to record it again at another quality and pressed
        // Record inside the 10 s Undo: the Record was refused ("still being cancelled"), the Undo ran out, and only the
        // cancel reached the server. Now a Record whose only wait is this device's own held cancel:
        // - the same game on another feed: the cancel is taken back (never sent) and the schedule moves there, as
        //   "Record on B instead" (`moveSchedule`);
        // - otherwise: the cancel is committed at once and the Record is sent only once the server has confirmed it; a
        //   refused or unanswered cancel sends nothing and says why, as when the Undo runs out.
        // Codex R1 #3 (high): the held cancel and the replacement are ONE operation. The mutation slot is taken (after any
        // change already in flight: the wait above) before the cancel is committed and held across its send, the refresh
        // after it and the write, so no other write can come between them and leave the game cancelled with nothing made.
        if keepsBooking, heldCancel(request, airing: airing) != nil {
            refuse(PageWords.cancellingEarlierText)
            return false
        }
        var cancelled: Int?
        var holdsSlot = false
        defer { if holdsSlot { mutationBusy = false } }
        if let held = heldCancel(request, airing: airing) {
            // Codex R2 #4 (high): whether this is the same game on another feed is decided whatever the move capability
            // (it was only asked with `moves`, so without the server feature or the feed's stable id a running capture
            // fell through to DELETE and create, cut short).
            let sameGame = RecordPlan.move(request, to: airing, schedules: schedules)
            // Codex R1 #3: the same game being recorded now on another feed is never cancelled to make a new one: the
            // move is refused as it is without a cancel (`cannotMoveRecordingText`), and the running capture is kept (its
            // held stop is taken back, as Undo does).
            if case .recordingNow(let live)? = sameGame, live.id == held.id {
                withdrawHeldCancel(held)
                refuse(PageWords.cannotMoveRecordingText(live.channel_name))
                return false
            }
            if case .changed(let live)? = sameGame, live.id == held.id {
                withdrawHeldCancel(held)
                refuse(PageWords.bookingMovedText)
                return false
            }
            // Nothing says the page's times are the game's now (`.unlisted`): the cancel is the viewer's and stands, and no other
            // booking is made for those times until it has gone and Record is pressed again (Codex, high).
            if case .unlisted(let live)? = sameGame, live.id == held.id {
                refuse(PageWords.cancellingEarlierText)
                return false
            }
            if moves, !keepsBooking, case .move(let live)? = sameGame, live.id == held.id {
                withdrawHeldCancel(held)
                return await moveSchedule(live, to: airing, refusedBefore: refused)
            }
            // Not recording yet and no move available: nothing has been captured, so the cancel goes first and a new
            // schedule is made (below), as for any other Record after a held cancel.
            mutationBusy = true // nothing awaited since the checks above: no other write has taken the slot
            holdsSlot = true
            slotHeldFor = PendingRemoval.key(.cancelSchedule, held.id)
            let confirmed = await commitHeldCancel(held)
            slotHeldFor = nil
            guard confirmed else {
                refusals += 1 // its failure is this Record's refusal
                return false
            }
            guard !isRetired else { return false }
            cancelled = held.id
            if cancellingEarlier(request, airing: airing) {
                refuse(PageWords.cancellingEarlierText)
                return false
            }
            guard airing.programme.end > Date() else {
                refuse("This programme has ended. Refresh the guide to choose another programme.")
                return false
            }
        }
        // The cancelled schedule is never moved, whatever list is on show (its read may have failed).
        let listed = cancelled.map { gone in schedules.filter { $0.id != gone } } ?? schedules
        // 1.15.0 (Codex R2 high): whatever the move capability, a booking of this game found now on another feed is kept.
        if keepsBooking, let found = RecordPlan.move(request, to: airing, schedules: listed) {
            refuse(RecordPlan.keptText(found))
            return false
        }
        let found = RecordPlan.move(request, to: airing, schedules: listed)
        if case .changed? = found {
            refuse(PageWords.bookingMovedText)
            return false
        }
        if case .unlisted(let live)? = found, moves {
            refuse(RecordPlan.keptText(.unlisted(live)) + " Cancel that recording first to record it here.")
            return false
        }
        switch moves ? found : nil {
        case .recordingNow(let live)?:
            refuse(PageWords.cannotMoveRecordingText(live.channel_name))
            return false
        case .move(let live)?:
            return await moveSchedule(live, to: airing, ownsSlot: holdsSlot, refusedBefore: refused)
        case .changed?, .unlisted?, nil:
            break
        }
        return await schedule(channel: airing.channel, programme: airing.programme, guideEnd: airing.guideEnd,
                              before: before, after: after, gameId: request.gameId, context: (request, airing),
                              ownsSlot: holdsSlot, refusedBefore: refused)
    }

    /// 1.12.0 (Codex R1 #3): the held cancel `record` is committing while it holds the mutation slot: its send runs inside
    /// that operation (`sendRemoval` neither waits for nor takes the slot), by its key; nil otherwise.
    private var slotHeldFor: String?

    /// An accepted scheduled-list read: when it was asked for, and an open record page waiting on one is told.
    private func noteScheduleRead(_ askedAt: Date) {
        recordingStore.schedulesAskedAt = askedAt
        // #450 (Codex R2, medium): the first accepted read is published even when its list equals the stored one.
        if !recordingStore.schedulesRead { recordingStore.schedulesRead = true }
        if recordingStore.readWaiters > 0 { recordingStore.readsSeen += 1 }
    }

    /// What one scheduled-list read came to: `published` (its answer is the list on show), `superseded` (it answered, but
    /// a newer list was published first, so its answer was discarded), or `failed` (no answer).
    package enum ScheduleReadOutcome: Equatable { case published, superseded, failed }

    /// One read of the scheduled list now, published when it is the newest: true when it answered.
    @discardableResult
    package func readSchedulesNow() async -> Bool {
        await readSchedulesOnce() != .failed
    }

    /// One read of the scheduled list now, published when it is the newest (#347 finding 1: the press needs to know which).
    package func readSchedulesOnce() async -> ScheduleReadOutcome {
        guard let read = try? await readSchedules() else { return .failed }
        guard scheduleTickets.publish(read.ticket) else { return .superseded }
        publishSchedules(read)
        return .published
    }

    /// An accepted (newest) scheduled-list read, by any reader: shown, and it settles every cancellation in progress
    /// marked before it was asked for (#357, Codex review of 359-360: any such read, not only a cancellation's own).
    /// A removal with no answer is settled by a list asked for after it: the row there (it stands) or not (gone). A row
    /// still listed "cancelling" keeps it in progress (#347), so its own reads go on until the server has finished (Codex
    /// check of 320: a refresh then ended them, and the row stayed "cancelling"). A recording's delete is not on this
    /// list: `/recordings` settles it (#620, `fetchRecordingFiles`).
    private func publishSchedules(_ read: ScheduleRead) {
        let stones = recordingStore.tombstones
        let planned = read.list.filter { stones[RecordingsHome.key($0)] == nil }
        if !recordingStore.schedulesRead {
            recordingStore.firstListed = Dictionary(planned.map { ($0.id, Date()) }, uniquingKeysWith: { a, _ in a })
        }
        if planned != schedules {
            let starts = Dictionary(schedules.map { ($0.id, $0.program_start) }, uniquingKeysWith: { a, _ in a })
            for row in planned where starts[row.id].map({ $0 != row.program_start }) == true { recordingStore.movedStarts[row.id] = Date() }
            schedules = planned
        }
        noteScheduleRead(read.askedAt)
        let unsure = recordingStore.uncertainRemovals.filter {
            $0.value >= read.askedAt || read.cancelling.contains($0.key) || $0.key.hasPrefix(Self.recordingKeys)
        }
        if unsure.count != recordingStore.uncertainRemovals.count { recordingStore.uncertainRemovals = unsure }
        // Each refused airing by its own refusal: one made after this read was asked for still waits.
        var refused: [String: [RefusedAiring]] = [:]
        for (key, airings) in recordingStore.refusedAirings {
            let held = read.cancelling.contains(key) ? airings : airings.filter { $0.since >= read.askedAt }
            if !held.isEmpty { refused[key] = held }
        }
        if refused != recordingStore.refusedAirings { recordingStore.refusedAirings = refused }
    }

    /// A cancel, never a delete (1.18.0, Codex R1, R2 and fix checks, high; C-M "Cancel only"): the server's own
    /// cancel route, `POST recordings/scheduled/:id/cancel`, which never takes the DELETE's path that removes a failed or
    /// missed schedule with its files (409 `ended` instead). A server without the route (older, or rolled back while
    /// this device stays signed in) answers 404 and changes nothing: nothing else is sent and the app says the server
    /// needs updating. 410 is the route's "not found": done.
    /// `condition`: the cancel is only for a booking still as it was seen (`CancelCondition`).
    private func sendCancel(_ id: Int, condition: CancelCondition? = nil) async throws -> ScheduledRecording {
        #if DEBUG
        if isFixture { // UI tests: counted (no server), answered as cancelled
            recordingStore.fixtureCancels.append(id)
            return try JSONDecoder().decode(ScheduledRecording.self, from: Data(
                #"{"id":\#(id),"title":"","program_start":0,"program_end":0,"status":"cancelled"}"#.utf8))
        }
        #endif
        do {
            return try await client.request("recordings/scheduled/\(id)/cancel", method: "POST", body: condition)
        } catch PigTVError.http(404) {
            throw PigTVError.message(Self.cancelNeedsUpdate)
        } catch PigTVError.http(410) {
            throw PigTVError.http(404)
        }
    }

    package static let cancelNeedsUpdate = "Update PigTV on the server to cancel recordings from here."
    package static let chooseNeedsUpdate = "Update PigTV on the server to choose between clashing recordings from here."

    /// Nil once the server has cancelled or stopped it, else why not: this call's own answer, which `actionError` may not
    /// be (another action can fail while the lists are read again).
    @discardableResult
    package func cancel(_ item: ScheduledRecording) async -> String? {
        guard !mutationBusy else { return PageWords.cancelFailed }
        mutationBusy = true
        actionError = nil
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            let updated: ScheduledRecording = try await sendCancel(item.id)
            guard !updated.canCancel else {
                throw PigTVError.message("The server still lists this recording as active. Refresh, then try again.")
            }
            if isFixture { schedules.removeAll { $0.id == item.id } } else { await loadRecordings(startedAfter: Date()) }
            return nil
        } catch {
            let failure = Self.actionText(PageWords.cancelFailed, error)
            actionError = failure
            return failure ?? PageWords.cancelFailed
        }
    }

    package static let cannotChangeText = "This server can't change recordings yet."

    /// C-M since 0444 (Apple 114, the record page's Change recording): a schedule's padding. Only the fields given are
    /// sent (Start early not once it records: 409). An older server has no such route (404/405): it says so rather than
    /// failing quietly; a 404 for a schedule that has finished or gone says that. The server's own words for a value it
    /// refuses (400, 409) are shown. True when it changed.
    package func changeSchedule(_ item: ScheduledRecording, _ change: ScheduleChangeBody) async -> Bool {
        guard !mutationBusy else { return false }
        mutationBusy = true
        actionError = nil
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            let _: ScheduledRecording = try await client.request("recordings/scheduled/\(item.id)", method: "PUT", body: change)
            await loadRecordings(startedAfter: Date())
            return true
        } catch PigTVError.http(405) {
            actionError = Self.cannotChangeText
        } catch PigTVError.http(404) {
            await loadRecordings()
            actionError = schedules.contains(where: { $0.id == item.id && $0.isActive })
                ? Self.cannotChangeText : "This recording has finished or no longer exists."
        } catch PigTVError.serverMessage(let text, _) {
            // A 409 usually means it changed meanwhile (it started recording): the list says how it is now.
            await loadRecordings()
            actionError = text
        } catch {
            actionError = Self.actionText(PageWords.changeFailed, error)
        }
        return false
    }

    /// 1.6.2 (item 29, #329): "Record on B instead": the game's schedule (not started) moves to `airing`, keeping its id,
    /// game and padding. A move that works says nothing (#682: no descriptors). A refusal says why in the server's words
    /// (it started recording meanwhile, or something else has that slot).
    /// `ownsSlot` (1.12.0, Codex R1 #3): as `schedule`'s.
    package func moveSchedule(_ schedule: ScheduledRecording, to airing: RecordRequest.Airing, ownsSlot: Bool = false, refusedBefore: Int? = nil) async -> Bool {
        let refused = refusedBefore ?? refusals
        guard ownsSlot || !mutationBusy, !isRetired else { return false }
        mutationBusy = true
        clearForBooking(since: refused)
        actionMessage = nil
        scheduleClash = nil
        scheduleAlready = nil
        defer { mutationBusy = false }
        let channel = airing.channel
        do {
            _ = try await client.moveSchedule(id: schedule.id, to: ScheduleMoveBody(
                sourceId: channel.sourceId, channelItemId: channel.rawID, stableId: channel.stableId, channelName: channel.name,
                channelLogo: channel.logo,
                programStart: airing.programme.startTime, programEnd: airing.programme.endTime))
            await loadRecordings(startedAfter: Date())
            PigHaptic.play(.record)
            return true
        } catch PigTVError.serverMessage(let text, _) {
            await loadRecordings()
            refuse(text)
        } catch {
            refuse(Self.actionText(PageWords.changeFailed, error))
        }
        return false
    }

    /// An Undo whose time ran out (Codex, batch 4 high): `cancel` returns at once while another change is in flight,
    /// so the committed cancel waits for that change to finish instead of being dropped.
    @discardableResult
    package func cancelCommitted(_ item: ScheduledRecording) async -> String? {
        await waitForMutation()
        return await cancel(item)
    }

    /// #688: how many bookings have been refused with words. A booking clears the last message only when none has been
    /// refused since it was asked for, so one press never takes away what another said.
    private var refusals = 0
    private func refuse(_ words: String?) {
        actionError = words
        if words != nil { refusals += 1 }
    }
    private func clearForBooking(since refused: Int) {
        if refusals == refused { actionError = nil }
    }

    /// Until no other change is in flight (each mutation returns at once while one is).
    package func waitForMutation() async {
        while mutationBusy {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: Undo (Apple 122, D-44 point 9; persisted since 124)

    /// The removals this process has committed and not yet seen confirmed (shared by every session; tests use their own).
    package var removalLog = PendingRemovalLog.shared
    /// The app's Undo presenter (set by `AppModel`), so Settings › Sport can settle a removal's open Undo (#301).
    weak package var presenter: AppPresenter?

    /// This server and account, for the removal log (nil without an account: then nothing is persisted).
    package var removalScope: String? {
        client.accountID.map { CacheScope(address: client.address, accountID: $0).digest }
    }

    /// Delete a recording, cancel a schedule, remove a rule or delete a failed item: it goes from every list at once and
    /// the toast offers Undo for 10 s. When the Undo commits (its 10 s end, or the app goes to the background,
    /// `AppPresenter.commitPendingUndo`) the operation is first written to the removal log, then sent: after any change
    /// still in flight (never dropped, Codex batch 4), as background work. It leaves the log only once the server
    /// confirms it, or says the item is already gone; a process killed before that replays it at the next launch or
    /// return to the foreground (`replayPendingRemovals`, Codex 5b round 1, high). Undo puts the item back with no
    /// call; a refused call puts it back, says why and stays in the log. The server stops a recording still being made
    /// before deleting it (C-M).
    /// `stands`: checked at the press and as the Undo ends; false leaves the item as it is. `onlyFailed`: the server is
    /// asked too, just before the call. `stops` false: a recording being made by the time the Undo ends, or by
    /// the time it is sent, is kept, and the page says so.
    private func removeWithUndo(_ kind: PendingRemoval.Kind, id: Int, message: String, presenter: AppPresenter, onlyFailed: Bool = false,
                                stops: Bool = false, condition: CancelCondition? = nil, while stands: @escaping @MainActor () -> Bool = { true }) {
        let key = PendingRemoval.key(kind, id)
        // Codex check of 320: a second removal of something whose removal is already in progress is not made (it would
        // commit the first one's Undo early).
        guard !recordingStore.pendingRemovals.contains(key), recordingStore.uncertainRemovals[key] == nil else { return }
        guard stands() else { actionError = Self.noLongerFailed; return }
        PigHaptic.play(.delete)
        refusedRemovals[key] = nil // #513: a new decision
        recordingStore.pendingRemovals.insert(key)
        // Apple 126 (Codex 5b round 2, high): while its Undo is open, a logged removal of this item is never replayed.
        openUndoKeys.insert(key)
        undoHosts[key] = presenter // 1.12.0 (item 1, fix 3): so a Record pressed meanwhile can commit it (`heldHere`)
        presenter.offerUndo(message, key: key, undone: { [weak self] in
            guard let self else { return }
            self.openUndoKeys.remove(key)
            self.undoHosts[key] = nil
            self.recordingStore.pendingRemovals.remove(key)
            // Undo is a decision: nothing of this item runs later, whatever an earlier attempt left logged.
            if let scope = self.removalScope { self.removalLog.remove(scope: scope, key: key) }
        }) { [weak self] in
            guard let self else { return }
            self.openUndoKeys.remove(key)
            self.undoHosts[key] = nil
            let forRecord = self.committedForRecord.remove(key) != nil
            guard stands() else {
                self.recordingStore.pendingRemovals.remove(key)
                self.actionError = Self.noLongerFailed
                return
            }
            if kind == .recording, !stops, self.isRecordingNow(id) {
                self.recordingStore.pendingRemovals.remove(key)
                self.actionError = Self.noLongerFailed
                return
            }
            let op = self.removalScope.map {
                PendingRemoval(kind: kind, id: id, scope: $0, onlyFailed: onlyFailed ? true : nil, stops: stops,
                               condition: condition)
            }
            if let op, !self.isFixture, !(self.sessionRefused && forRecord) { self.removalLog.add(op) }
            guard !self.sessionRefused else { return self.answerRemovalWaiters(key, nil) } // #513: logged for next sign-in
            self.sendRemoval(kind, id: id, onlyFailed: onlyFailed, logged: self.isFixture ? nil : op, stops: stops, condition: condition,
                             forRecord: forRecord)
        }
    }

    /// #513: the server has refused this session: a removal whose Undo is open is ended now and written to the removal
    /// log, and so is one the server has just answered 401 (`refusedRemovals`): each is sent when this account signs in
    /// again. From here nothing is sent on the refused token.
    package func keepOpenRemoval(_ presenter: AppPresenter) {
        sessionRefused = true
        let recent = Date().addingTimeInterval(-Self.refusedHold)
        for held in refusedRemovals.values where held.at > recent { removalLog.add(held.op) }
        refusedRemovals = [:]
        guard !openUndoKeys.isEmpty else { return } // the toast, if any, is not a removal's
        presenter.commitPendingUndo()
    }
    private var sessionRefused = false
    /// #513: the confirming check did not refuse: the session stands, and what was answered 401 is not held.
    package func sessionStands() { refusedRemovals = [:] }
    /// #513: held removals a Record is committing to make way for itself. One refused is never sent later: the Record that
    /// was to follow it is not made, so it would take what the viewer asked to have recorded.
    private var committedForRecord: Set<String> = []
    /// #513: removals answered 401 before the refusal was confirmed, by key. Kept only briefly: one whose session then
    /// stands is back on the page, and is never sent later without a new decision.
    private var refusedRemovals: [String: (op: PendingRemoval, at: Date)] = [:]
    private static let refusedHold: TimeInterval = 60

    /// The items whose Undo is on screen now (never replayed meanwhile).
    private var openUndoKeys: Set<String> = []
    /// 1.12.0 (item 1, fix 3): the presenter showing each open Undo (cleared when it commits or is undone).
    private var undoHosts: [String: AppPresenter] = [:]

    // MARK: Cancellations in progress (Mark, 19 Nov 2026)

    /// A schedule's cancellation is in progress: made (its Undo open), sent and not yet answered, or sent with no answer
    /// (a transport error) until a scheduled-list refresh has answered. A refused one is not (the schedule stands); a
    /// confirmed one is not (the schedule is gone).
    /// `exceptHeld` (1.12.0 item 1, fix 3): this device's own cancel still held by its open Undo does not count.
    package func cancellationInProgress(_ schedule: ScheduledRecording, exceptHeld: Bool = false) -> Bool {
        schedule.isCancelling // the server's own state (#347 C-M "Cancelling"), whoever cancelled it
            || cancellingHere(schedule, exceptHeld: exceptHeld)
    }

    /// A cancellation this device has made and the server may not list yet: its Undo open, or sent with no answer.
    /// `exceptHeld`: one whose Undo is still open (nothing sent) does not count (`heldHere`).
    package func cancellingHere(_ schedule: ScheduledRecording, exceptHeld: Bool = false) -> Bool {
        if exceptHeld, heldHere(schedule) { return false }
        let key = PendingRemoval.key(.cancelSchedule, schedule.id)
        return (recordingStore.pendingRemovals.contains(key) && recordingStore.tombstones[key] == nil)
            || recordingStore.uncertainRemovals[key] != nil
    }

    /// 1.12.0 (item 1, fix 3; TestFlight 171: Arsenal v Bournemouth did not record): this device's own cancel of the
    /// schedule, held by its Undo (open on screen, nothing sent yet). A Record pressed then commits it first
    /// (`record`); a cancel already sent, one with no answer, or one another device made (the server lists it
    /// "cancelling") is never held.
    package func heldHere(_ schedule: ScheduledRecording) -> Bool {
        let key = PendingRemoval.key(.cancelSchedule, schedule.id)
        guard openUndoKeys.contains(key), let host = undoHosts[key], host.pendingUndo?.key == key else { return false }
        return recordingStore.pendingRemovals.contains(key) && recordingStore.tombstones[key] == nil
            && recordingStore.uncertainRemovals[key] == nil && !schedule.isCancelling
    }

    /// The held cancel (`heldHere`) an airing waits for, by the same overlap as `cancellingEarlier`.
    package func heldCancel(_ request: RecordRequest, airing: RecordRequest.Airing) -> ScheduledRecording? {
        let bounds = airing.guideBounds
        return schedules.first { schedule in
            schedule.program_start < bounds.end
                && ((request.gameId != nil && schedule.game == request.gameId) || Self.sameChannel(schedule, airing.channel))
                && heldHere(schedule)
                && scheduleGuideEnd(schedule, channel: airing.channel, slots: request.airings) > bounds.start
        }
    }

    /// 1.12.0 (item 1, fix 3): the held cancel committed now (its Undo closes), waiting for the server's answer. True
    /// once the server has confirmed it; false when it was refused or not answered (`actionError` says why, as when
    /// the Undo runs out), or was no longer held.
    private func commitHeldCancel(_ schedule: ScheduledRecording) async -> Bool {
        let key = PendingRemoval.key(.cancelSchedule, schedule.id)
        guard let host = undoHosts[key], host.pendingUndo?.key == key else { return false }
        let outcome: RemovalOutcome? = await withCheckedContinuation { done in
            removalWaiters[key, default: []].append(done)
            committedForRecord.insert(key)
            host.commitPendingUndo(key: key) // its commit sends it (`sendRemoval`), which answers the waiter
        }
        if outcome == nil { actionError = PageWords.cancellingEarlierText } // sent elsewhere meanwhile: not known yet
        return outcome == .done
    }

    /// 1.12.0 (item 1, fix 3): the held cancel taken back, as its Undo does (nothing is sent).
    private func withdrawHeldCancel(_ schedule: ScheduledRecording) {
        let key = PendingRemoval.key(.cancelSchedule, schedule.id)
        guard let host = undoHosts[key], host.pendingUndo?.key == key else { return }
        host.undoPending()
    }

    /// 1.12.0 (Codex R2 #3): the held cancel an airing waits for (`heldCancel`, by the list on show at the press), its
    /// Undo reserved (`AppPresenter.reserveUndo`); nil when there is none.
    /// Codex V1: the reservation is this Record's own (by the Undo's id), released by it alone.
    private func reserveHeldCancel(_ request: RecordRequest, airing: RecordRequest.Airing)
        -> (reservation: AppPresenter.UndoReservation, host: AppPresenter)? {
        guard let held = heldCancel(request, airing: airing) else { return nil }
        let key = PendingRemoval.key(.cancelSchedule, held.id)
        guard let host = undoHosts[key], let reservation = host.reserveUndo(key: key) else { return nil }
        return (reservation, host)
    }

    /// Who waits on a committed removal's answer (`commitHeldCancel`), by key.
    private var removalWaiters: [String: [CheckedContinuation<RemovalOutcome?, Never>]] = [:]

    /// A removal's answer to whoever waits on it: nil when it was not sent (done meanwhile by another send).
    private func answerRemovalWaiters(_ key: String, _ outcome: RemovalOutcome?) {
        guard let waiting = removalWaiters.removeValue(forKey: key) else { return }
        for done in waiting { done.resume(returning: outcome) }
    }

    /// Recording this waits for an earlier recording of it being cancelled: a schedule whose cancellation is in progress
    /// overlaps the airing and is the same game (`gameId`) or the same channel. Another day of a multi-day game does not
    /// overlap, so it stays recordable.
    /// Both sides are compared by guide bounds (C-R #353): `start`/`end` the airing's guide slot, a schedule's its guide
    /// end (`guideEnd`), never a rolled end, so the programme after an overrunning game is not the game's.
    /// `slots`: a sport request's airings, which resolve a schedule to its own slot first (`scheduleGuideEnd`).
    /// A Record the server refused 409 "cancelling" (#357) waits too, by the airing it tried, whatever the list on show.
    /// `exceptHeld` (1.12.0 item 1, fix 3): this device's own cancel held by its open Undo does not count (`heldHere`).
    package func cancellingEarlier(gameId: String?, channel: GuideChannel, start: Double, end: Double,
                           onlyHere: Bool = false, slots: [RecordRequest.Airing] = [], exceptHeld: Bool = false) -> Bool {
        if recordingStore.refusedAirings.values.joined().contains(where: { $0.covers(gameId: gameId, channel: channel, start: start, end: end) }) {
            return true
        }
        return schedules.contains { schedule in
            schedule.program_start < end
                && ((gameId != nil && schedule.game == gameId) || Self.sameChannel(schedule, channel))
                && (onlyHere ? cancellingHere(schedule, exceptHeld: exceptHeld)
                             : cancellationInProgress(schedule, exceptHeld: exceptHeld))
                && scheduleGuideEnd(schedule, channel: channel, slots: slots) > start
        }
    }

    /// A schedule's guide end (C-R #353; Codex review of #347): its own guide slot first, by channel identity and start
    /// (a sport request's airing, the channel being asked about, or the loaded guide), since a schedule made while its
    /// game overran stores the rolled end as `program_end` and may have no `program_end_original`; the stored end only
    /// when no slot is found (the server does the same since 0874).
    package func scheduleGuideEnd(_ schedule: ScheduledRecording, channel: GuideChannel? = nil, slots: [RecordRequest.Airing] = []) -> Double {
        let start = Int64(schedule.program_start)
        if let slot = slots.first(where: { Int64($0.programme.startTime) == start && Self.sameChannel(schedule, $0.channel) }) {
            return slot.guideBounds.end
        }
        if let channel, Self.sameChannel(schedule, channel),
           let own = channel.programmes.first(where: { Int64($0.startTime) == start }) {
            return own.endTime
        }
        if let source = schedule.source_id, let item = schedule.channel_item_id, !item.isEmpty,
           let listed = loadedGuideRow("\(source):\(item)"), Self.sameChannel(schedule, listed), // #646: not another's slot
           let own = listed.programmes.first(where: { Int64($0.startTime) == start }) {
            return own.endTime
        }
        return schedule.guideEnd
    }

    /// The server's identity of a schedule's channel (Codex check of 320): its source and item, or stable id where both
    /// have one; the display name only for a row without identity (an older server). A renamed channel is the same one.
    nonisolated package static func sameChannel(_ schedule: ScheduledRecording, _ channel: GuideChannel) -> Bool {
        guard let source = schedule.source_id else { return schedule.channel_name == channel.name }
        guard source == channel.sourceId else { return false }
        if let stable = schedule.channel_stable_id, !stable.isEmpty, let mine = channel.stableId, !mine.isEmpty {
            return stable == mine
        }
        if let item = schedule.channel_item_id, !item.isEmpty { return item == channel.rawID }
        return schedule.channel_name == channel.name
    }

    /// A record page's airing waits (`cancellingEarlier`), by its guide bounds. With the card's `recordingCancelling`
    /// (C-R #353) the server's list decides what it is cancelling, by overlap with the airing; the client adds only what
    /// the server cannot know yet (a cancellation made here, its Undo open or its answer not in). Without it (an older
    /// server, or nothing being cancelled) the client's own inference decides.
    /// `exceptHeld` (1.12.0 item 1, fix 3): the record pop-up's Record stays on while the only wait is this device's own
    /// cancel held by its open Undo (`record` commits it first). The server's own entries never are such a cancel.
    package func cancellingEarlier(_ request: RecordRequest, airing: RecordRequest.Airing, exceptHeld: Bool = false) -> Bool {
        let bounds = airing.guideBounds
        guard var entries = request.serverCancelling else {
            return cancellingEarlier(gameId: request.gameId, channel: airing.channel, start: bounds.start, end: bounds.end,
                                     slots: request.airings, exceptHeld: exceptHeld)
        }
        // Codex review of #347: the card's list is as old as the card. A scheduled list asked for after the request was
        // built decides instead: an entry stands only while that list still has its schedule "cancelling", and a
        // cancellation that list shows (another device's, on another airing) counts too. The open page follows it.
        if let asked = recordingStore.schedulesAskedAt, asked > request.builtAt {
            let cancelling = Set(schedules.filter(\.isCancelling).map(\.id))
            entries = entries.filter { cancelling.contains($0.scheduleId) }
            if entries.contains(where: { $0.start < bounds.end && $0.end > bounds.start }) { return true }
            return cancellingEarlier(gameId: request.gameId, channel: airing.channel, start: bounds.start, end: bounds.end,
                                     slots: request.airings, exceptHeld: exceptHeld)
        }
        if entries.contains(where: { $0.start < bounds.end && $0.end > bounds.start }) { return true }
        return cancellingEarlier(gameId: request.gameId, channel: airing.channel, start: bounds.start, end: bounds.end,
                                 onlyHere: true, slots: request.airings, exceptHeld: exceptHeld)
    }

    /// Any of a request's airings waits.
    package func cancellingEarlier(_ request: RecordRequest) -> Bool {
        request.airings.contains { cancellingEarlier(request, airing: $0) }
    }

    /// 1.12.0 (Codex R1 #2; item 1, fix 3): a hold menu's quick Record (its first airing, C-R #353) waits: by the record
    /// pop-up's own rule, so this device's own cancel still held by its open Undo does not (`exceptHeld`; the quick
    /// Record goes through `record`, which commits that cancel first). One already sent, or another device's, does.
    package func quickRecordWaits(_ request: RecordRequest) -> Bool {
        guard let first = request.airings.first else { return false }
        return cancellingEarlier(request, airing: first, exceptHeld: true)
    }

    /// After a cancellation with no answer: its own read of the scheduled list, begun after the failure and apart from
    /// the recordings files (Codex check of 320), again every `reconcileRetry` for `reconcileTries` reads, then less
    /// often (each wait doubled, at most `reconcileMaxRetry`) for as long as it is unresolved (#357, Codex review of
    /// 359-360: it gave up, and Record stayed disabled for the session while `/recordings` was down).
    /// The answer decides: the row gone (cancelled), or listed with another status than "cancelling" (the cancel failed:
    /// it stands); while the server lists it "cancelling" (C-M, #347) it is still in progress and the reads go on.
    package var reconcileRetry: Duration = .seconds(5)
    package var reconcileTries = 24
    package var reconcileMaxRetry: Duration = .seconds(60)

    /// The wait before read `attempt` (from 0) of a cancellation's own reads.
    package func reconcileWait(before attempt: Int) -> Duration {
        guard attempt > 0 else { return .zero }
        guard attempt >= reconcileTries else { return reconcileRetry }
        let doubled = reconcileRetry * (1 << min(attempt - reconcileTries + 1, 16))
        return min(doubled, max(reconcileMaxRetry, reconcileRetry))
    }

    /// The reads settling each unresolved cancellation, by its key (#357, Codex review of 359-360): one worker per
    /// schedule (a new mark replaces it, so its first read is at once), running while any mark of that schedule is
    /// set, all cancelled when the session is retired (`retirePrivateCaches`).
    private var reconcilers: [String: Task<Void, Never>] = [:]

    /// Starts the reads that settle `key` (replacing any still running for it); the task ends when they do.
    @discardableResult
    private func startReconciling(_ key: String) -> Task<Void, Never> {
        // A late answer (a 409, a lost cancel) on a retired session starts nothing (Codex sign-off of 359-364, medium).
        guard !isRetired else { return Task {} }
        reconcilers[key]?.cancel()
        let worker = Task { [weak self] in
            await self?.reconcileLostRemoval(key)
            // Only a worker nobody replaced or retired is still listed (each one replaced or retired was cancelled).
            if !Task.isCancelled { self?.reconcilers[key] = nil }
        }
        reconcilers[key] = worker
        return worker
    }

    /// What keeps a cancellation in progress: no answer to it (`uncertainRemovals`), or a Record refused for it
    /// (`refusedAirings`). Either one keeps its reads going; each is cleared only by an accepted read asked for after it
    /// was set (`publishSchedules`).
    private func cancellationPending(_ key: String) -> Bool {
        recordingStore.uncertainRemovals[key] != nil || recordingStore.refusedAirings[key] != nil
    }

    private func reconcileLostRemoval(_ key: String) async {
        // #357 (Codex sign-off of 359-364, medium): the worker is the schedule's, not one marker pair's. An accepted read
        // asked for between a refusal and a later lost cancel clears the refusal and keeps the cancel; the reads go on
        // while either is set (they ended when the pair changed, and the cancel was left with nothing to settle it).
        var attempt = 0
        while cancellationPending(key) {
            // Cancelled (signed out, switched account, or replaced): no more reads, and nothing it has read is published.
            let wait = reconcileWait(before: attempt)
            attempt += 1
            if wait > .zero { do { try await Task.sleep(for: wait) } catch { return } }
            guard !Task.isCancelled else { return }
            guard cancellationPending(key) else { return } // a read asked for after both marks has answered
            if key.hasPrefix(Self.recordingKeys) { // #620: a recording's delete is settled by the recordings
                _ = await refreshRecordingFiles().value
                continue
            }
            guard let read = try? await readSchedules() else { continue }
            guard !Task.isCancelled else { return }
            // Codex check of 320 (high): checked again after the answer, which can arrive after a newer list (a refresh,
            // a new schedule or cancel) has been published: then it is older than what is shown and decides nothing.
            // Its owner is checked before its ticket (Codex sign-off of #347, medium): an answer for a cancellation
            // already settled is dropped without taking the watermark, which would have refused a valid older-ticket answer.
            guard cancellationPending(key) else { return }
            guard scheduleTickets.publish(read.ticket) else { continue }
            publishSchedules(read) // settles each mark set before it was asked for, unless the server still lists it "cancelling"
        }
    }

    /// One read of the scheduled list, by either reader (a recordings load, or a lost cancellation's own reads). Codex
    /// check of 320 (high): answers can arrive out of order, so each read takes a number when it is asked for, and only an
    /// answer asked for after the last one published is `newest` (to be published); an older one would put back what a
    /// newer list (after a schedule or a cancel) no longer has. `cancelling`: the cancellation keys of the rows listed
    /// "cancelling" (#347). The read only takes its ticket; whoever publishes the answer advances the watermark
    /// (`ScheduleTickets.publish`), after checking it still owns the answer (Codex sign-off of #347).
    package typealias ScheduleRead = (list: [ScheduledRecording], ticket: Int, cancelling: Set<String>, askedAt: Date)

    private func readSchedules() async throws -> ScheduleRead {
        let ticket = scheduleTickets.ask()
        let askedAt = Date()
        let fetched: [ScheduledRecording] = try await client.decodedOffMain(
            "recordings/scheduled", query: [URLQueryItem(name: "include", value: "recent")])
        let cancelling = Set(fetched.filter(\.isCancelling).map { PendingRemoval.key(.cancelSchedule, $0.id) })
        return (fetched, ticket, cancelling, askedAt)
    }

    /// The scheduled-list reads asked for, and the last one published (`readSchedules`).
    private var scheduleTickets = ScheduleTickets()

    /// Sends one removal (a committed Undo, or one replayed from the log) and settles the log and the lists.
    /// `stops`: whether a recording being made may be stopped by it (it was asked about).
    /// `replay` (#579): one left over from earlier: what this page says now is left alone, and the replay says its own.
    private func sendRemoval(_ kind: PendingRemoval.Kind, id: Int, onlyFailed: Bool = false, logged op: PendingRemoval?,
                             stops: Bool, condition: CancelCondition? = nil, forRecord: Bool = false, replay: Replay? = nil,
                             reported: (@MainActor (RemovalOutcome) -> Void)? = nil) {
        let key = PendingRemoval.key(kind, id)
        // 1.12.0 (Codex R1 #3): a held cancel committed by `record`, which holds the slot for it (`slotHeldFor`).
        let insideRecord = slotHeldFor == key
        if let op { removalLog.inFlight.insert(op.flightKey) }
        BackgroundWork.run("PigTV: \(key)") {
            var kept = false
            defer {
                if let op { self.removalLog.inFlight.remove(op.flightKey) }
                // Codex fix check 2 + Opus review: told only once this flight's marker is cleared, so the session signed in
                // now does not skip it as still in flight.
                if kept { Self.keptForReplay?() }
            }
            if !insideRecord { await self.waitForMutation() }
            // #513: the session was refused while this waited: it stays logged, for this account's next sign-in.
            if self.sessionRefused {
                if forRecord, let op { self.removalLog.remove(op) }
                kept = op != nil && !forRecord
                self.answerRemovalWaiters(key, nil)
                return
            }
            // Done meanwhile by another send of the same operation: nothing to do.
            // (A delete of several counts it as done: another send of it is under way.)
            if let op, !self.removalLog.contains(op) { self.answerRemovalWaiters(key, nil); reported?(.done); return }
            var outcome = await self.performRemoval(kind, id: id, onlyFailed: onlyFailed, stops: stops, condition: condition,
                                                    takesSlot: !insideRecord, replay: replay, forRecord: forRecord)
            // #620: a delete that got no answer may have been made: the recordings are asked before its row comes back.
            if case .unknown = outcome, kind == .recording, await self.recordingIsGone(id) {
                outcome = .done
            }
            switch outcome {
            case .done:
                if let op { self.removalLog.remove(op) }
                // Apple 125: hidden until a refresh that began after now has loaded (`settleTombstones`); a refresh
                // already running, or one that fails, never shows it again.
                self.recordingStore.tombstones[key] = Date()
                // 1.18.0 (Codex R1, medium): a stopped rule's bookings stay hidden until a schedules read that began
                // after now (the rule's own key settles with the rules, which can come back first).
                if kind == .rule {
                    let bookings = ScheduledRules.key(stoppedRule: id)
                    self.recordingStore.tombstones[bookings] = Date()
                    self.recordingStore.pendingRemovals.insert(bookings)
                }
                if self.fixtureDeletesInMemory(kind, key: key) {
                    // UI tests: settled here, with no refresh (Codex check of 660, medium)
                } else {
                    await self.loadRecordings()
                }
                // 1.12.0 (item 1, fix 3): a Record waiting on this cancel goes on, with the lists read after it.
                self.answerRemovalWaiters(key, .done)
                reported?(.done)
                if kind == .rule { await self.reloadRules() }
            case .failed(let message), .unknown(let message), .notAsked(let message), .refused(let message):
                // Apple 126: the item is back with the reason; nothing of it runs later without a new decision.
                // 1.17.0 (Codex fix check, medium): one left with no answer while Sign out ends the session stays in the
                // removal log, sent again at this account's next sign-in (nobody is left to see its reason).
                // #513: nor is one the server did not do because the session ended: answered 401, or no answer.
                let unsent: Bool = switch outcome { case .unknown, .notAsked, .refused: true; default: false }
                let keep = unsent && (self.signingOut || (self.sessionRefused && !forRecord))
                if case .refused = outcome, !keep, !forRecord, let op { self.refusedRemovals[key] = (op, Date()) }
                if let op, !keep { self.removalLog.remove(op) }
                kept = keep && op != nil
                if replay == nil {
                    self.actionError = message
                    self.removalSaid = key
                }
                // No answer: still in progress until the schedules, read again at once, say whether it is there.
                if case .unknown = outcome { self.recordingStore.uncertainRemovals[key] = Date() }
                self.recordingStore.pendingRemovals.remove(key)
                self.answerRemovalWaiters(key, outcome) // before the reads that settle a lost one (they can run long)
                reported?(outcome)
                if case .unknown = outcome { await self.startReconciling(key).value }
                // Refused because it has started or moved (`CancelCondition`): shown as it is now.
                if case .failed = outcome, condition != nil { await self.readSchedulesNow() }
                // #572: kept because it records again: the library is read, so its row says so.
                if kind == .recording, outcome == .failed(Self.noLongerFailed), !self.isFixture, !self.isRetired {
                    await self.loadRecordings(startedAfter: Date())
                }
            }
        }
    }

    /// A list that began loading after a removal was confirmed has loaded: that removal is settled (no longer hidden).
    private func settleTombstones(loadedSince began: Date, _ applies: (String) -> Bool) {
        for (key, at) in recordingStore.tombstones where at < began && applies(key) {
            recordingStore.tombstones[key] = nil
            recordingStore.pendingRemovals.remove(key)
        }
    }

    /// The removals committed but never confirmed, for this server and account (a process killed in the background
    /// before they were sent): each is hidden and sent once, through the same path. At launch and on every return to
    /// the foreground while signed in (ContentView).
    package func replayPendingRemovals() {
        guard !isFixture, !isRetired, !sessionRefused, let scope = removalScope else { return }
        let ops = removalLog.pending(scope: scope).filter { !removalLog.inFlight.contains($0.flightKey) && !openUndoKeys.contains($0.key) }
        // The page keeps the last problem of them all, once every one has answered.
        let replay = Replay(left: ops.count)
        for op in ops {
            recordingStore.pendingRemovals.insert(op.key)
            // `.deleteSchedule` is only ever a failed or missed one's, also when an earlier version logged it unmarked.
            sendRemoval(op.kind, id: op.id, onlyFailed: op.onlyFailed == true || op.kind == .deleteSchedule, logged: op,
                        stops: op.stops == true, condition: op.replayCondition, replay: replay) { [weak self] outcome in
                guard let self else { return }
                switch outcome {
                case .done: break
                case .failed(Self.noLongerFailed):
                    let title = replay.titles[op.key]
                    replay.say(title.map { "\($0) has started recording again, so it was kept." } ?? Self.noLongerFailed, of: op.key)
                case .failed(let words), .unknown(let words), .notAsked(let words), .refused(let words): replay.say(words, of: op.key)
                }
                replay.left -= 1
                guard replay.left == 0, let problem = replay.problem else { return }
                // #579: after what a newer change says (one made while these were sent), never instead of it.
                if let said = self.actionError ?? self.actionMessage {
                    self.actionError = said.hasSuffix(problem) ? said : "\(said) \(problem)"
                } else {
                    self.actionError = problem
                    self.removalSaid = replay.key
                }
                self.actionMessage = nil
            }
        }
    }

    /// One replay: its answers still to come, and the last problem among them (`key`: whose).
    private final class Replay {
        var left: Int
        private(set) var problem: String?
        private(set) var key: String?
        /// #579: the titles the server gave, by key: the library may not have loaded yet.
        var titles: [String: String] = [:]
        /// #579: the server did not answer when asked about one of them. The rest are not asked, so a server that hangs holds
        /// up Record and Delete for one `replayAskTimeout`, not one for each.
        var unanswered = false
        init(left: Int) { self.left = left }

        func say(_ words: String, of key: String) {
            problem = words
            self.key = key
        }
    }

    /// How long a left-over delete waits for the server to say whether its recording is being made.
    package var replayAskTimeout: TimeInterval = 8

    /// UI tests (Mac gate, 1.18.1): a recording's delete is settled in memory (the fixture has no server to read
    /// again). Never in a release build.
    private func fixtureDeletesInMemory(_ kind: PendingRemoval.Kind, key: String) -> Bool {
        #if DEBUG
        guard isFixture, kind == .recording else { return false }
        recordingStore.tombstones[key] = nil
        recordingStore.pendingRemovals.remove(key)
        return true
        #else
        return false
        #endif
    }

    /// `unknown`: no answer came (a transport error or a timeout): the server may or may not have done it. `notAsked`: the
    /// server's list could not be read before a delete, so none was sent. `refused`: answered 401, so nothing was done.
    package enum RemovalOutcome: Equatable { case done, failed(String), unknown(String), notAsked(String), refused(String) }

    /// The item's status (and title) on the server now; nil when it is gone. The page's own list can be minutes old, and a
    /// delete stops a recording in progress and erases its file. `timeout` nil: the client's own.
    private func onServer(_ kind: PendingRemoval.Kind, id: Int, timeout: TimeInterval? = nil) async throws -> (status: String, title: String)? {
        let data = kind == .recording
            ? try await client.response("recordings", timeout: timeout).data
            : try await client.response("recordings/scheduled", query: [URLQueryItem(name: "include", value: "recent")], timeout: timeout).data
        // Off the main actor: the library can be long.
        return try await Task.detached(priority: .userInitiated) { () -> (status: String, title: String)? in
            do {
                if kind == .recording {
                    return try JSONDecoder().decode([Recording].self, from: data).first { $0.id == id }.map { ($0.status, $0.title) }
                }
                return try JSONDecoder().decode([ScheduledRecording].self, from: data).first { $0.id == id }.map { ($0.status, $0.title) }
            } catch { throw PigTVError.decoding }
        }.value
    }

    /// The server lists its recordings and this is not one of them. False when it does not answer, or the session has ended.
    private func recordingIsGone(_ id: Int) async -> Bool {
        guard !isFixture, !isRetired, !signingOut else { return false }
        do { return try await onServer(.recording, id: id) == nil } catch { return false }
    }

    /// The removal whose failure was said last: only its own settling takes the words away (`settleLostDeletes`).
    private var removalSaid: String?

    /// One removal's call. The item already gone (404, or the server's "not found") counts as done.
    /// The server is asked just before a delete that nobody was asked to stop a recording with (`stops` false): one being
    /// made is kept, whatever the page says.
    /// #572: such a delete also says `unlessRecording`, so one that starts between that answer and the delete is kept by the
    /// server (409); an older server ignores it.
    /// `takesSlot` false (1.12.0, Codex R1 #3): sent inside `record`'s operation, which holds the slot and releases it.
    private func performRemoval(_ kind: PendingRemoval.Kind, id: Int, onlyFailed: Bool = false, stops: Bool, condition: CancelCondition? = nil,
                                takesSlot: Bool = true, replay: Replay? = nil,
                                forRecord: Bool = false) async -> RemovalOutcome {
        struct Deleted: Decodable { let cancelled: Int? }
        if takesSlot { mutationBusy = true }
        if replay == nil {
            if takesSlot, !forRecord { actionError = nil } // #688: a booking's own removal never takes away what another press said
            actionMessage = nil
        }
        defer { if takesSlot { mutationBusy = false } }
        if onlyFailed || (kind == .recording && !stops), !isFixture {
            if replay?.unanswered == true { return .notAsked(PageWords.removeFailed) }
            let status: String?
            do {
                let now = try await onServer(kind, id: id, timeout: replay == nil ? nil : replayAskTimeout)
                status = now?.status
                replay?.titles[PendingRemoval.key(kind, id)] = now?.title
            } catch PigTVError.unauthorised {
                return .refused(PageWords.removeFailed)
            } catch {
                if error is URLError { replay?.unanswered = true }
                // Its own failures: a "not found" here is not the item gone, and no answer leaves nothing to settle.
                return .notAsked(Self.actionText(PageWords.removeFailed, error) ?? PageWords.removeFailed)
            }
            if onlyFailed {
                guard let status else { return .done }
                guard ["missed", "failed"].contains(status) else { return .failed(Self.noLongerFailed) }
            } else if status == "recording" {
                return .failed(Self.noLongerFailed)
            }
        }
        // #513: the session was refused while the list was read: nothing is sent.
        if sessionRefused { return .refused(PageWords.removeFailed) }
        do {
            switch kind {
            case .recording:
                #if DEBUG
                // UI tests (Mac gate, 1.18.1): no server; the toast's end deletes it from the fixture's library.
                if isFixture { recordings.removeAll { $0.id == id }; return .done }
                #endif
                let result: ActionResult = try await client.request("recordings/\(id)", method: "DELETE",
                    query: stops ? [] : [URLQueryItem(name: "unlessRecording", value: "true")])
                guard result.success else { throw PigTVError.message("The server did not confirm the change.") }
            case .cancelSchedule:
                // 1.18.0 (Codex R1, high): sent after its Undo (or replayed later), a cancel only: one that has failed or
                // been missed meanwhile answers 409 and is never deleted with its files (Needs attention's Delete is
                // `.deleteSchedule`).
                let updated: ScheduledRecording = try await sendCancel(id, condition: condition)
                guard !updated.canCancel else {
                    throw PigTVError.message("The server still lists this recording as active. Refresh, then try again.")
                }
                case .deleteSchedule:
                _ = try await client.response("recordings/scheduled/\(id)", method: "DELETE")
            case .rule:
                let result: Deleted = try await client.request("recordings/rules/\(id)", method: "DELETE")
                let n = result.cancelled ?? 0
                // #682: said only when it cancelled something.
                let words = n == 0 ? nil : "Rule deleted; \(n) upcoming recording\(n == 1 ? "" : "s") cancelled."
                if replay == nil || (actionMessage == nil && actionError == nil) { actionMessage = words }
            }
            return .done
        } catch PigTVError.http(404) {
            return .done
        } catch PigTVError.unauthorised {
            return .refused(PageWords.removeFailed)
        } catch PigTVError.http(409) where kind == .recording && !stops {
            return .failed(Self.noLongerFailed) // #572
        } catch let error as URLError {
            // Codex sign-off of 320: no answer is not a refusal; the server may still have cancelled it.
            return .unknown(Self.actionText(PageWords.removeFailed, error) ?? PageWords.removeFailed)
        } catch {
            return .failed(Self.actionText(PageWords.removeFailed, error) ?? PageWords.removeFailed)
        }
    }

    /// A failed recording's Delete (its amber card, Needs attention). Codex on the look fixes (high): only while it is still
    /// failed, at the press, as its Undo ends, and on the server just before it is sent (`onServer`; it can wait for
    /// another change, or for the next launch): one that records again meanwhile was never asked about and is kept.
    package func deleteFailedWithUndo(_ item: Recording, presenter: AppPresenter) {
        deletesBegun[item.id, default: 0] += 1
        removeWithUndo(.recording, id: item.id, message: "\(item.title) deleted", presenter: presenter, onlyFailed: true) { [weak self] in
            (self?.recordings.first { $0.id == item.id } ?? item).status == "failed"
        }
    }

    /// A finished recording that has started recording again by the time its Undo ends (a re-recording) is kept: its Stop
    /// and delete was never asked, as for a delete of several. One deleted while it was recording was asked about.
    package func deleteWithUndo(_ item: Recording, presenter: AppPresenter) {
        deletesBegun[item.id, default: 0] += 1
        removeWithUndo(.recording, id: item.id, message: "\(item.title) deleted", presenter: presenter,
                       stops: item.status == "recording")
    }

    private func isRecordingNow(_ id: Int) -> Bool { recordings.first { $0.id == id }?.status == "recording" }

    /// 1.17.0 (Mock 18, and a group's Delete in the hold menu): several recordings deleted at once, no question. Each is
    /// hidden at once and one Undo toast ("3 recordings deleted") holds them all; when it ends (10 s, or the app goes to the
    /// background) each goes through the same logged removal as one Delete (`sendRemoval`), and Undo puts every one back.
    /// One already being removed (its own Undo open, or sent with no answer) is left to that removal. A single one is an
    /// ordinary Delete.
    /// `confirmedLive` (Codex R1 high): the ones the question named; any other recording still in progress is deleted only once its Stop and delete was
    /// asked and answered; otherwise it is left out, and one that has started recording meanwhile is kept at the commit.
    package func deleteSeveralWithUndo(_ items: [Recording], presenter: AppPresenter, confirmedLive: Set<Int> = []) {
        var seen = Set<Int>()
        let fresh = items.filter { item in
            let key = PendingRemoval.key(.recording, item.id)
            let current = recordings.first { $0.id == item.id } ?? item
            return seen.insert(item.id).inserted && !recordingStore.pendingRemovals.contains(key)
                && recordingStore.uncertainRemovals[key] == nil && (confirmedLive.contains(item.id) || current.status != "recording")
        }
        guard !fresh.isEmpty else { return }
        if fresh.count == 1 {
            deleteWithUndo(fresh[0], presenter: presenter)
            return
        }
        PigHaptic.play(.delete)
        let keys = fresh.map { PendingRemoval.key(.recording, $0.id) }
        for item in fresh { deletesBegun[item.id, default: 0] += 1 }
        for key in keys {
            refusedRemovals[key] = nil // #513: a new decision
            recordingStore.pendingRemovals.insert(key)
            openUndoKeys.insert(key) // never replayed from the log while the toast is open
        }
        let ids = fresh.map(\.id)
        presenter.offerUndo(RecordedRules.deletedWords(fresh.count), key: "recordings:" + ids.map(String.init).joined(separator: ","),
                            undone: { [weak self] in
            guard let self else { return }
            for key in keys {
                self.openUndoKeys.remove(key)
                self.recordingStore.pendingRemovals.remove(key)
                // Undo is a decision: nothing of these runs later, whatever an earlier attempt left logged.
                if let scope = self.removalScope { self.removalLog.remove(scope: scope, key: key) }
            }
        }) { [weak self] in
            guard let self else { return }
            var sent: [Int] = [], kept: [Int] = []
            for id in ids {
                let key = PendingRemoval.key(.recording, id)
                self.openUndoKeys.remove(key)
                // Started recording meanwhile (a re-recording): kept, it was never asked about.
                if !confirmedLive.contains(id), self.isRecordingNow(id) {
                    self.recordingStore.pendingRemovals.remove(key)
                    kept.append(id)
                    continue
                }
                sent.append(id)
            }
            let titles = Dictionary(fresh.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            let batch = BatchRemoval(total: ids.count) { [weak self] failed, unconfirmed, restarted in
                guard let self, let words = RecordedRules.batchFailureWords(total: ids.count, failed: failed.compactMap { titles[$0] },
                                                                            unconfirmed: unconfirmed.compactMap { titles[$0] },
                                                                            restarted: restarted.compactMap { titles[$0] }) else { return }
                // One result for the whole delete: a later success no longer hides an earlier failure.
                self.actionMessage = nil
                self.actionError = words
            }
            for id in kept { batch.report(id, .failed(Self.noLongerFailed)) }
            for id in sent {
                let op = self.removalScope.map { PendingRemoval(kind: .recording, id: id, scope: $0, stops: confirmedLive.contains(id)) }
                if let op, !self.isFixture { self.removalLog.add(op) }
                guard !self.sessionRefused else { continue } // #513
                self.sendRemoval(.recording, id: id, logged: self.isFixture ? nil : op, stops: confirmedLive.contains(id)) { outcome in batch.report(id, outcome) }
            }
        }
    }

    /// 1.17.0 (Codex fix checks): Sign out has begun: a removal left with no answer from here on stays in the removal
    /// log, and `keptForReplay` tells the next session to send it (it may have run its replay pass meanwhile).
    private(set) package var signingOut = false
    /// `false`: the sign-out failed and this session goes on (one kept from here would be sent again and again).
    package func markSigningOut(_ on: Bool = true) { signingOut = on }

    /// Called (by AppModel) when a removal of a session that has gone was kept with no answer.
    package static var keptForReplay: (@MainActor () -> Void)?

    /// The answers of a delete of several, gathered; `finished` runs once with every failed and unanswered id, and those
    /// kept because they have started recording again.
    @MainActor
    final package class BatchRemoval {
        private let total: Int
        private var answered = 0
        private var failed: [Int] = []
        private var unconfirmed: [Int] = []
        private var restarted: [Int] = []
        private let finished: ([Int], [Int], [Int]) -> Void

        package init(total: Int, finished: @escaping ([Int], [Int], [Int]) -> Void) {
            self.total = total
            self.finished = finished
        }

        package func report(_ id: Int, _ outcome: RemovalOutcome) {
            switch outcome {
            case .done: break
            case .failed(RecordingsData.noLongerFailed): restarted.append(id)
            case .failed, .notAsked, .refused: failed.append(id)
            case .unknown: unconfirmed.append(id)
            }
            answered += 1
            if answered == total { finished(failed, unconfirmed, restarted) }
        }
    }

    package func cancelWithUndo(_ item: ScheduledRecording, presenter: AppPresenter) {
        let message = item.status == "recording" ? "Recording of \(item.title) stopped" : "Recording of \(item.title) cancelled"
        removeWithUndo(.cancelSchedule, id: item.id, message: message, presenter: presenter,
                       stops: item.status == "recording", condition: CancelCondition(item))
    }

    /// 1.18.0 (Mock 21): the same cancel (or skip, or stop) with the booking pop-up's own toast words ("Arsenal v
    /// Liverpool skipped"). -> whether it was offered (false: its removal is already under way).
    @discardableResult
    package func cancelWithUndo(_ item: ScheduledRecording, message: String, presenter: AppPresenter) -> Bool {
        let key = PendingRemoval.key(.cancelSchedule, item.id)
        guard !recordingStore.pendingRemovals.contains(key), recordingStore.uncertainRemovals[key] == nil else { return false }
        removeWithUndo(.cancelSchedule, id: item.id, message: message, presenter: presenter,
                       stops: item.status == "recording", condition: CancelCondition(item))
        return true
    }

    /// A failed or missed schedule (Needs attention), with its partial files.
    package func deleteScheduleWithUndo(_ item: ScheduledRecording, presenter: AppPresenter) {
        removeWithUndo(.deleteSchedule, id: item.id, message: "\(item.title) deleted", presenter: presenter, onlyFailed: true) { [weak self] in
            ["missed", "failed"].contains((self?.schedules.first { $0.id == item.id } ?? item).status)
        }
    }

    package static let noLongerFailed = "That recording has started again, so it was kept."

    package func removeRuleWithUndo(_ rule: RecordingRule, presenter: AppPresenter) {
        removeWithUndo(.rule, id: rule.id, message: "Rule removed: \(rule.summary)", presenter: presenter)
    }

    /// 1.18.0 (Codex R1, medium): a confirmed "Record this one instead" is never dropped while another change is sent:
    /// it waits for that change, then goes only if the booking still loses its clash (else it says why).
    /// Codex R2 (medium): and only to the same winners the question named; a clash that changed meanwhile asks again.
    package func chooseWhenFree(_ item: ScheduledRecording) async {
        await waitForMutation()
        guard let current = schedules.first(where: { $0.id == item.id }), current.canChoose,
              !recordingStore.pendingRemovals.contains(PendingRemoval.key(.cancelSchedule, item.id)) else {
            actionError = Self.chooseGone
            return
        }
        guard Set(current.beatenBy ?? []) == Set(item.beatenBy ?? []) else {
            actionError = Self.chooseChanged
            return
        }
        await choose(current)
    }

    package static let chooseGone = "That recording no longer clashes, or has started or gone."
    package static let chooseChanged = "That clash has changed. Look at it again, then choose."

    /// Server 0410 (#12, D-42): "Record this one instead": the schedule wins its clashes from then on, and the ones
    /// it beat wait. 404 when it has already started or is gone. The schedules are reloaded either way.
    package func choose(_ item: ScheduledRecording) async {
        guard !mutationBusy else { return }
        mutationBusy = true
        actionError = nil
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            // 1.18.0 (Codex fix check, medium; C-M `recordingChooseChecked`): the winners the question named, checked by
            // the server as it chooses (409 clashChanged: nothing chosen). An older server ignores the body.
            struct Asked: Encodable { let beatenBy: [Int] }
            // Codex fix check 2: its own route, `choose/checked`, so an older (or rolled back) server, which would ignore
            // the body, changes nothing (404) and says so; 410 is the route's "not started or gone".
            _ = try await client.response("recordings/scheduled/\(item.id)/choose/checked", method: "POST",
                                          body: Asked(beatenBy: item.beatenBy ?? []))
        } catch PigTVError.http(404) {
            actionError = Self.chooseNeedsUpdate
        } catch PigTVError.http(410) {
            actionError = "That recording has already started or no longer exists."
        } catch {
            actionError = Self.actionText(PageWords.chooseFailed, error)
        }
        await loadRecordings()
    }

    /// Resume fraction and watched state, from the server's per-login values on the recordings list.
    package func progress(for recording: Recording) -> RecordingProgress { recording.progress() }

    /// 1.5.0 (R1–R3): Watched / Unwatched. Shown at once (the Latest dot, Continue), then sent as this login's position
    /// with `watched` forced (server 0207). Codex round 1 (high): the send waits in the recording's position queue
    /// (`PositionSends`) behind any save a closing player made, and keeps the position the server has then, never the
    /// row's older one; presses go in order. A refused send is put back; a list read after the send settles it.
    package func toggleWatched(_ item: Recording, to target: Bool? = nil) async {
        guard let sent = await sendWatched(item, to: target) else { return }
        // Codex round 1 (medium): a read begun after the send, never one in flight from before it.
        await loadRecordings(startedAfter: sent)
    }

    /// #620: a group's Watched / Unwatched: every part shown at once, each sent as one is, and the lists read again once,
    /// after the last (each part read both lists before the next was sent). One that is refused is put back and said.
    package func setWatched(_ items: [Recording], to watched: Bool) async {
        let sends = items.map { item in Task { await self.sendWatched(item, to: watched) } }
        var last: Date?
        for send in sends { if let sent = await send.value { last = max(last ?? sent, sent) } }
        if let last { await loadRecordings(startedAfter: last) }
    }

    /// One recording's Watched / Unwatched: shown, sent, and put back when refused. When its answer came; nil: nothing sent.
    private func sendWatched(_ item: Recording, to target: Bool?) async -> Date? {
        let current = recordings.first { $0.id == item.id } ?? item
        var body = RecordingActions.toggleBody(current, progress: progress(for: current))
        // Codex round 2 (medium): a button that says what it sets (Sport's Watched / Unwatched) sets that.
        if let target { body.watched = target }
        let shown = RecordingActions.toggled(current, to: body)
        if let index = recordings.firstIndex(where: { $0.id == item.id }) { recordings[index] = shown }
        actionError = nil
        guard !isFixture else { return nil }
        let press = UUID()
        watchedOverrides[item.id] = WatchedOverride(press: press, watched: body.watched, sent: nil)
        let client = client, id = item.id, watched = body.watched
        let flagOnly = client.info?.features.recordingWatchedFlag == true
        let outcome = WatchedSend()
        await PositionSends.enqueue(client.localResumeKey(id) ?? "recording-\(id)") {
            do {
                // 1.6.2 (item 27, Mark): Unwatched puts it back at the start: position 0 with the flag, on every server
                // (the flag alone keeps the position). Nothing to read first. Watched stays flag-only below.
                if !watched {
                    let reply = try await client.response("recordings/\(id)/position", method: "PUT",
                                                          body: RecordingWatchedBody(position_sec: 0, watched: false), timeout: 8)
                    guard (200..<300).contains(reply.status) else { throw PigTVError.http(reply.status) }
                    return
                }
                if flagOnly {
                    // Server 1046 (Mark's choice on Codex round 2's high): only the flag, in one statement; a newer
                    // position another device saved is kept. A 400 is a server rolled back since sign-in (its info is
                    // read at launch): that press goes the older way below (Codex validate, medium).
                    let status: Int
                    do {
                        status = try await client.response("recordings/\(id)/position", method: "PUT",
                                                           body: RecordingWatchedFlagBody(watched: watched), timeout: 8).status
                    } catch PigTVError.http(let code) { status = code }
                    if (200..<300).contains(status) { return }
                    guard status == 400 else { throw PigTVError.http(status) }
                }
                // An older server: read the position and send it back with the flag.
                // Codex validate of round 1 (high): only the position the server has now is sent back with the flag;
                // when it cannot be read nothing is sent (the row's older position would overwrite a newer save).
                // A read answered without a position (never played) is the start.
                guard let answer = await client.recordingPosition(id: id) else {
                    throw PigTVError.message("Couldn't read where you are in it. Try again.")
                }
                let saved = answer.position_sec.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
                let reply = try await client.response("recordings/\(id)/position", method: "PUT",
                                                      body: RecordingWatchedBody(position_sec: saved, watched: watched), timeout: 8)
                guard (200..<300).contains(reply.status) else { throw PigTVError.http(reply.status) }
            } catch { outcome.error = error }
        }.value
        let sent = Date()
        if let error = outcome.error {
            // Only this change is put back (a newer press or list may already say otherwise).
            if watchedOverrides[item.id]?.press == press { watchedOverrides[item.id] = nil }
            if let index = recordings.firstIndex(where: { $0.id == item.id }), recordings[index] == shown { recordings[index] = current }
            actionError = Self.actionText(PageWords.actionFailed, error)
        } else {
            if watchedOverrides[item.id]?.press == press { watchedOverrides[item.id]?.sent = sent }
            // Item 27: back at the start on this device too: the position kept here (used when the server cannot be
            // asked) and an offline play's position waiting to be sent would otherwise bring the Resume ask back.
            if !watched, let key = client.localResumeKey(id) {
                UserDefaults.standard.removeObject(forKey: key)
                UserDefaults.standard.removeObject(forKey: RecordingResume.offlineKey(key))
            }
        }
        return sent
    }

    /// 1.5.0 (R1, R4; Codex round 2, medium): Watch decides from where this login is now: once any save a closing
    /// player queued has landed, from the server's position, else from the row. Partly watched asks; else from the start.
    /// #620: all of it within `watchBudget` (a slow server held Watch for 8 s a save and 5 s more): past it, a save still
    /// on its way is where this device left it, else the row says.
    package func watchStart(_ item: Recording) async -> RecordingActions.Start {
        var current = recordings.first { $0.id == item.id } ?? item
        guard !isFixture else { return RecordingActions.start(current, progress: progress(for: current)) }
        let client = client, id = item.id, sends = client.localResumeKey(id) ?? "recording-\(id)"
        let saving = PositionSends.waiting(sends)
        let answer = await RecordingResume.within(watchBudget) {
            await PositionSends.settled(sends)
            return await client.recordingPosition(id: id)
        }
        if let answer {
            current.position_sec = answer.position_sec ?? 0
            if let watched = answer.watched { current.watched = watched }
        } else if saving, watchedOverrides[id] == nil, let key = client.localResumeKey(id) {
            let local = UserDefaults.standard.double(forKey: key)
            if local > 0 {
                current.position_sec = local
                current.watched = false
            }
        }
        return RecordingActions.start(current, progress: progress(for: current))
    }

    /// How long Watch waits for the server before it plays or asks from what this device knows (tests shorten it).
    package var watchBudget: Duration = .seconds(4)

    /// The removals of recordings whose Undo is open, and those done and not yet gone from the lists (`PendingRemoval.key`).
    package var recordingRemovalKeys: Set<String> {
        recordingStore.pendingRemovals.union(recordingStore.tombstones.keys).filter { $0.hasPrefix("recording:") }
    }

    package func isBeingRemoved(_ recording: Recording) -> Bool {
        recordingRemovalKeys.contains(PendingRemoval.key(.recording, recording.id))
    }

    // MARK: C-M recording rules

    package func loadRules() async throws -> [RecordingRule] {
        try await client.request("recordings/rules")
    }

    /// Apple 120: Scheduled's rules, kept in the recordings store (the fixture keeps its own).
    /// Apple 127 (Codex 5b round 2, medium): rule loads may overlap. Each takes a generation; an answer older than the
    /// last one published is dropped (it could hold a rule removed since), and the tombstones are read when an answer
    /// is accepted, not when its request went.
    package func reloadRules() async { _ = await readRules() }

    /// What a rules read came to: published (the one now held), superseded (one begun later was published first, so the rules
    /// held are newer), or failed.
    nonisolated package enum RulesRead: Equatable, Sendable { case published, superseded, failed }

    package func readRules() async -> RulesRead {
        guard !isFixture else { return .failed }
        rulesGeneration += 1
        let generation = rulesGeneration
        let began = Date()
        do {
            let fetched = try await loadRules()
            guard generation > rulesPublished else { return .superseded }
            rulesPublished = generation
            let stones = recordingStore.tombstones
            let loaded = fetched.filter { stones[RecordingsHome.key($0)] == nil }
            if loaded != recordingStore.rules { recordingStore.rules = loaded }
            settleTombstones(loadedSince: began) { $0.hasPrefix("rule:") }
            recordingStore.change(\.rulesError, to: nil)
            recordingStore.change(\.rulesLoaded, to: true)
            return .published
        } catch {
            guard generation > rulesPublished else { return .superseded }
            guard !UserMessage.isCancellation(error) else { return .failed }
            // #280: plain words, never the system's text.
            recordingStore.change(\.rulesError, to: PageWords.rulesFailed)
            return .failed
        }
    }
    private var rulesGeneration = 0
    private var rulesPublished = 0

    /// Adds a rule; the message says how many it scheduled. False on failure. #618: it waits for a change in flight.
    @discardableResult
    package func addRule(_ body: RuleBody) async -> Bool {
        let refused = refusals
        await waitForMutation()
        guard !isRetired else { return false }
        mutationBusy = true
        clearForBooking(since: refused)
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            let rule: RecordingRule = try await client.request("recordings/rules", method: "POST", body: body)
            let n = rule.scheduled ?? 0
            actionMessage = "\(rule.summary). \(n == 1 ? "1 recording" : "\(n) recordings") scheduled for now; more as the guide fills in."
            PigHaptic.play(.record)
            await loadRecordings()
            return true
        } catch {
            refuse(Self.actionText(PageWords.ruleAddFailed, error))
            return false
        }
    }

    /// A3 (build 48): one rule change at a time (the sheet's buttons are off meanwhile); the old
    /// message goes first, and a failure is kept in actionError, which the sheet shows. True when it worked.
    @discardableResult
    package func setRule(_ rule: RecordingRule, enabled: Bool) async -> Bool {
        guard !mutationBusy else { return false }
        mutationBusy = true
        actionError = nil
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            let _: RecordingRule = try await client.request("recordings/rules/\(rule.id)", method: "PUT", body: RuleEnabledBody(enabled: enabled))
            await loadRecordings()
            await reloadRules()
            return true
        } catch {
            actionError = Self.actionText(PageWords.ruleChangeFailed, error)
            return false
        }
    }

    /// #278 (audit D4/S1): Settings › Sport's "Record every game" changes, through this one owner of the rules. It
    /// waits for any change in flight (never dropped; that page shows the row busy meanwhile), then makes one change,
    /// chosen by `choose` from the rules as they are once its turn comes (nil: nothing is sent). No banner and no
    /// haptic: that page says what happened itself, so the request's error is thrown to it. The lists are reloaded
    /// either way, so Scheduled shows the change at once. -> whether a request was sent.
    @discardableResult
    package func changeRule(_ choose: () -> RuleChange?) async throws -> Bool {
        try await changeRuleAnswering(choose).sent
    }

    /// The same, with the rule the POST or PUT answered (Codex fix check: Record on goes by it).
    package func changeRuleAnswering(_ choose: () -> RuleChange?) async throws -> RuleAnswered {
        await waitForMutation()
        guard let change = choose() else { return RuleAnswered(sent: false) }
        typealias Answer = RuleAnswered.Rule
        var answered: Answer?
        mutationBusy = true
        defer { mutationBusy = false }
        var failure: Error?
        do {
            switch change {
            case .enable(let id):
                let put: Answer = try await client.request("recordings/rules/\(id)", method: "PUT", body: RuleEnabledBody(enabled: true))
                answered = put
            case .add(let body):
                let post: Answer = try await client.request("recordings/rules", method: "POST", body: body)
                answered = post
                // Codex fix check: an add the server answers off (a taken-over rule, servers before 1098) is switched on
                // in the same change, before either list is read again; its answer is the PUT's.
                // Asked by name (no `espnId`), an answer with one is another rule (one team's): it is not switched on.
                if post.enabled == false, let id = post.id, body.espnId != nil || post.espnId == nil {
                    let put: Answer = try await client.request("recordings/rules/\(id)", method: "PUT", body: RuleEnabledBody(enabled: true))
                    answered = put
                }
            case .delete(let id):
                let _: Answer = try await client.request("recordings/rules/\(id)", method: "DELETE")
            }
        } catch { failure = error }
        await loadRecordings()
        await reloadRules()
        if let failure { throw failure }
        return RuleAnswered(sent: true, rule: answered)
    }

    /// #234: "Record when it's listed": the game's `game` rule; its id, or nil (actionError says why).
    package func addGameRule(_ game: SportsGame, before: Int? = nil, after: Int? = nil) async -> Int? {
        let refused = refusals
        // #618: a change in flight is waited for; a removal of this game's rule begun meanwhile then goes first too.
        repeat {
            await waitForMutation()
            guard await finishRuleRemoval(of: game.id) else {
                refuse(PageWords.recordWhenListedFailed)
                return nil
            }
            guard !isRetired else { return nil }
        } while mutationBusy
        mutationBusy = true
        clearForBooking(since: refused)
        defer { mutationBusy = false }
        do {
            let body = RuleBody(kind: "game", match: game.title, preBufferMin: before, postBufferMin: after, gameId: game.id)
            let rule: RecordingRule = try await client.request("recordings/rules", method: "POST", body: body)
            // 1.4.2 (server 1045): a rule Record re-armed may schedule its listing at once
            actionMessage = (rule.scheduled ?? 0) > 0 ? nil : "It will record once it's in the TV guide."
            PigHaptic.play(.record)
            return rule.id
        } catch {
            refuse(Self.actionText(PageWords.recordWhenListedFailed, error))
            return nil
        }
    }

    /// #540 (Codex R2, medium): this game's rule being removed here (its Undo open, or the DELETE on its way) goes first, or
    /// that DELETE would take the rule Record is about to set. False when no answer came to it: it may yet take effect.
    private func finishRuleRemoval(of game: String) async -> Bool {
        let store = recordingStore
        guard !sessionRefused, !isRetired else { return false } // #513: nothing is in flight to answer
        for rule in store.rules where rule.kind == "game" && rule.gameId == game {
            let key = PendingRemoval.key(.rule, rule.id)
            if store.uncertainRemovals[key] != nil { return false }
            guard store.pendingRemovals.contains(key), store.tombstones[key] == nil else { continue }
            let outcome: RemovalOutcome? = await withCheckedContinuation { done in
                removalWaiters[key, default: []].append(done)
                if undoHosts[key]?.pendingUndo?.key == key { committedForRecord.insert(key) }
                undoHosts[key]?.commitPendingUndo(key: key) // else it is already on its way, and answers the waiter
            }
            if case .unknown = outcome { return false }
        }
        return true
    }

    /// #234: a rule known only by its id (a card's `recordWhenListed`). `game`: its game. One already deleted elsewhere (404)
    /// is done, unless another rule records the game now (#540, Codex R2): that is said.
    @discardableResult
    package func deleteRule(id: Int, game: String? = nil) async -> Bool {
        struct Deleted: Decodable { let cancelled: Int? }
        guard !mutationBusy else { return false }
        mutationBusy = true
        actionError = nil
        actionMessage = nil
        defer { mutationBusy = false }
        do {
            do {
                let _: Deleted = try await client.request("recordings/rules/\(id)", method: "DELETE")
            } catch PigTVError.http(404) {
                // Rules that cannot be read leave what is set now unknown: gone is gone (#682: nothing to say).
                if await readRules() != .failed, let game, recordingStore.rules.contains(where: { $0.recordsGame == game }) {
                    actionError = PageWords.recordSetAgain
                    return false
                }
            }
            await loadRecordings()
            return true
        } catch {
            actionError = Self.actionText(PageWords.followChangeFailed, error)
            return false
        }
    }

    #if DEBUG
    /// #280 (`PIGTV_UI_TEST_RECORDINGS_STATE`): Recordings and Scheduled in one of their states: `loading` (no answer
    /// yet, the rules neither), `empty` (an answer with nothing recorded or scheduled, and no rules), `no-recordings` (nothing recorded, the fixture's schedules kept), `failed` (the first
    /// load failed), `stale` (the fixture's lists, the last refresh failed 25 minutes after they came), `empty-stale` (an
    /// answer with nothing in it, the last refresh failed 25 minutes after it came).
    package func setRecordingsFixtureState(_ state: String, retryAfter interval: Duration) {
        switch state {
        case "loading":
            recordings = []
            schedules = []
            recordingStore.rules = []
            recordingStore.loaded = false
            recordingStore.rulesLoaded = false
        case "empty":
            recordings = []
            schedules = []
            recordingStore.rules = []
        case "no-recordings":
            // #311: nothing recorded, but the fixture's schedules stay (the Coming up strip has something to show)
            // but for a missed or failed one, which has a card of its own (#416)
            recordings = []
            schedules.removeAll { ["missed", "failed"].contains($0.status) }
        case "failed":
            recordings = []
            schedules = []
            recordingStore.loaded = false
            recordingsError = "fixture"
            recordingStore.schedule = RefreshSchedule(after: interval)
        case "stale":
            recordingStore.updatedAt = Date().addingTimeInterval(-25 * 60)
            recordingsError = "fixture"
        case "empty-stale":
            recordings = []
            schedules = []
            recordingStore.rules = []
            recordingStore.updatedAt = Date().addingTimeInterval(-25 * 60)
            recordingsError = "fixture"
        default: break
        }
    }
    #endif
}

extension RecordingsData: RecordingRuleOwner {
    package func settlePendingRemoval(_ key: String) { presenter?.commitPendingUndo(key: key) }

    package func removeRuleWithUndo(_ rule: RecordingRule, message: String, presenter: AppPresenter) -> Bool {
        let key = PendingRemoval.key(.rule, rule.id)
        guard !recordingStore.pendingRemovals.contains(key), recordingStore.uncertainRemovals[key] == nil else { return false }
        removeWithUndo(.rule, id: rule.id, message: message, presenter: presenter)
        return true
    }
}
