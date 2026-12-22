import Foundation
import Combine
import GuideCore
import PigBase
import PigShared
import PlayerCore
import RecordingsCore
import SportCore

@MainActor
final package class BrowseModel: ObservableObject {
    // Audit R05: the published state lives in small stores (BrowseStores.swift)
    // so a screen observes only what it draws. This model publishes nothing
    // itself; its old properties forward to the stores.
    /// The guide's data, its one owner; the members below that name the guide forward to it.
    package let guideData: GuideData
    /// The recordings' data, its one owner; the members below that name recordings, schedules and rules forward to it.
    package let recordingsData: RecordingsData
    package let library = LibraryStore()

    package var favourites: [Channel] { get { library.favourites } set { library.favourites = newValue } }
    package var favouritesBusy: Bool { get { library.favouritesBusy } set { library.favouritesBusy = newValue } }
    package var favouritesError: String? { get { library.favouritesError } set { library.favouritesError = newValue } }
    /// The client, the offline fixture's flag and whether this session has ended: one object, read by every part.
    package let session: AccountSession
    package var isFixture: Bool { get { session.isFixture } set { session.isFixture = newValue } }
    package var client: APIClient { session.client }
    /// Signed out, or replaced by another server or account (`retirePrivateCaches`): for good.
    package var isRetired: Bool { session.isRetired }
    /// A2 (build 48): the Top Shelf generation this session publishes under.
    package let topShelfGeneration = TopShelfPublication.shared.current
    /// #362 (review of 373): false for the offline UI fixtures, whose synthetic line-up must never reach the shared Top
    /// Shelf snapshot or prune its cards: their exports then do nothing. True (publishing) everywhere else.
    package var publishesTopShelf = true

    package init(client: APIClient, accountID: Int? = nil, guideCacheDirectory: URL = GuideCacheStore.defaultDirectory) {
        session = AccountSession(client: client)
        guideData = GuideData(session: session, cache: GuideCacheStore(scope: CacheScope(address: client.address, accountID: accountID), directory: guideCacheDirectory))
        recordingsData = RecordingsData(session: session, guideChannel: { [guideData] in guideData.guideChannel(id: $0) })
        guideData.exportTopShelf = { [weak self] in self?.exportTopShelf() }
        // 1.4.2 (item 14): a schedule or rule made, changed or cancelled anywhere reloads the Sport front at once.
        client.recordingsChangedHandler = { [weak self] in self?.sportFront.recordingsChanged() }
    }

    // MARK: The guide (GuideCore/GuideData.swift)

    package var guideStore: GuideStore { guideData.guideStore }
    package var guide: [GuideChannel] { get { guideData.guide } set { guideData.guide = newValue } }
    package var guideBusy: Bool { get { guideData.guideBusy } set { guideData.guideBusy = newValue } }
    package var guideError: String? { get { guideData.guideError } set { guideData.guideError = newValue } }
    package var guideHasMore: Bool { get { guideData.guideHasMore } set { guideData.guideHasMore = newValue } }
    package var guidePaging: Bool { get { guideData.guidePaging } set { guideData.guidePaging = newValue } }
    package var guidePagingActive: Bool { guideData.guidePagingActive }
    package var window: Date { get { guideData.window } set { guideData.window = newValue } }
    package var guideTotal: Int { guideData.guideTotal }
    package var guideLoadedAt: Date? { guideData.guideLoadedAt }
    package var fromCache: Bool { guideData.fromCache }
    package var guideLoadedUntil: Date { guideData.guideLoadedUntil }
    package var guideEnded: Bool { guideData.guideEnded }
    package var guideProgrammesVersion: Int { guideData.guideProgrammesVersion }
    package var guideCacheVersion: String? { guideData.guideCacheVersion }
    package var guideIsPreview: Bool { guideData.guideIsPreview }
    package var guideAskedWindow: Date? { guideData.guideAskedWindow }
    package func loadGuide(reset: Bool = true, keepVisible: Bool = false, preview: Bool = false, swap: Bool = false, day: Date? = nil) async { await guideData.loadGuide(reset: reset, keepVisible: keepVisible, preview: preview, swap: swap, day: day) }
    #if DEBUG
    package static var extendMergeObserver: (@Sendable (_ onMainThread: Bool) -> Void)? { get { GuideData.extendMergeObserver } set { GuideData.extendMergeObserver = newValue } }
    nonisolated package static func noteExtendMerge() { GuideData.noteExtendMerge() }
    package static var guidePageRetryDelaysOverride: [TimeInterval]? { get { GuideData.guidePageRetryDelaysOverride } set { GuideData.guidePageRetryDelaysOverride = newValue } }
    #endif
    package func retryGuide() async { await guideData.retryGuide() }
    package func extendGuideForward() async { await guideData.extendGuideForward() }
    package func loadInitialGuide() async { await guideData.loadInitialGuide() }
    package func loadCachedGuide() async { await guideData.loadCachedGuide() }
    #if DEBUG
    package static var cacheReadGateForTesting: (@Sendable () -> Void)? { get { GuideData.cacheReadGateForTesting } set { GuideData.cacheReadGateForTesting = newValue } }
    #endif
    package func refreshGuideIfStale(maxAge: TimeInterval = 4 * 3600) async { await guideData.refreshGuideIfStale(maxAge: maxAge) }
    package func guideChannel(id: String) -> GuideChannel? { guideData.guideChannel(id: id) }
    package func programmes(for channel: Channel) -> [GuideProgramme] { guideData.programmes(for: channel) }
    package func asChannel(_ channel: GuideChannel) -> Channel { guideData.asChannel(channel) }
    package func playableChannels(_ rows: [GuideChannel]) -> [Channel] { guideData.playableChannels(rows) }
    package var guideHeadingIDs: Set<String> { guideData.guideHeadingIDs }
    package func isGuideHeading(id: String) -> Bool { guideData.isGuideHeading(id: id) }
    package func number(for channel: GuideChannel) -> Int? { guideData.number(for: channel) }
    package func isFlaky(_ channel: GuideChannel) -> Bool { guideData.isFlaky(channel) }
    package func quality(of channel: GuideChannel) -> SportQuality? { guideData.quality(of: channel) }
    package func guideQuality(of channel: GuideChannel) -> SportQuality? { guideData.guideQuality(of: channel) }
    package func measured(for channel: Channel) -> MeasuredQuality? { guideData.measured(for: channel) }
    package func logo(for channel: GuideChannel) -> String? { guideData.logo(for: channel) }
    package func logo(for channel: Channel) -> String? { guideData.logo(for: channel) }
    package var guideState: PageState { guideData.guideState }
    package func guideRow(id: String, identityKey: String) -> GuideChannel? { guideData.guideRow(id: id, identityKey: identityKey) }
    package var guideCategoriesEnabled: Bool { guideData.guideCategoriesEnabled }
    package var guideCategories: GuideCategoriesModel { guideData.guideCategories }
    #if DEBUG
    package func setGuideLoadedUntilForFixture(_ date: Date) { guideData.setGuideLoadedUntilForFixture(date) }
    package var fixtureHoldsGuide: Bool { guideData.fixtureHoldsGuide }
    package func setGuideFixtureState(_ state: String) { guideData.setGuideFixtureState(state, retryAfter: AppFreshness.interval) }
    #endif

    // MARK: The recordings (RecordingsCore/RecordingsData.swift)

    package var recordingStore: RecordingsStore { recordingsData.recordingStore }
    package var actions: ActionState { recordingsData.actions }
    package var marks: ScheduleMarks { recordingsData.marks }
    package var recordings: [Recording] { get { recordingsData.recordings } set { recordingsData.recordings = newValue } }
    package var schedules: [ScheduledRecording] { get { recordingsData.schedules } set { recordingsData.schedules = newValue } }
    package var recordingsBusy: Bool { get { recordingsData.recordingsBusy } set { recordingsData.recordingsBusy = newValue } }
    package var recordingsError: String? { get { recordingsData.recordingsError } set { recordingsData.recordingsError = newValue } }
    package var mutationBusy: Bool { get { recordingsData.mutationBusy } set { recordingsData.mutationBusy = newValue } }
    package var actionMessage: String? { get { recordingsData.actionMessage } set { recordingsData.actionMessage = newValue } }
    package var scheduleClash: String? { recordingsData.scheduleClash }
    package var scheduleAlready: String? { recordingsData.scheduleAlready }
    package var actionError: String? { get { recordingsData.actionError } set { recordingsData.actionError = newValue } }
    package var scheduledKeys: Set<String> { recordingsData.scheduledKeys }
    package var scheduleStatuses: [String: String] { recordingsData.scheduleStatuses }
    package var recordingChannels: Set<String> { recordingsData.recordingChannels }
    package var fixtureRecordDefaults: RecordPlan.PadDefaults? { get { recordingsData.fixtureRecordDefaults } set { recordingsData.fixtureRecordDefaults = newValue } }
    package func loadRecordDefaults() async -> RecordPlan.PadDefaults? { await recordingsData.loadRecordDefaults() }
    package static var appearMaxAge: TimeInterval { RecordingsData.appearMaxAge }
    package func deletesBegun(for id: Int) -> Int { recordingsData.deletesBegun(for: id) }
    package var recordingsPublishedAt: Date? { recordingsData.recordingsPublishedAt }
    package func startRecordingsLoadIfStale(maxAge: TimeInterval) -> Task<Void, Never>? { recordingsData.startRecordingsLoadIfStale(maxAge: maxAge) }
    package func loadRecordingsIfStale(maxAge: TimeInterval = appearMaxAge, quietly: Bool = false) async { await recordingsData.loadRecordingsIfStale(maxAge: maxAge, quietly: quietly) }
    package func freshRecordings(maxAge: TimeInterval, now: () -> Date = { Date() }) async -> [Recording]? { await recordingsData.freshRecordings(maxAge: maxAge, now: now) }
    package func loadRecordings(quietly: Bool = false) async { await recordingsData.loadRecordings(quietly: quietly) }
    package var recordingsLoadBegan: Date? { recordingsData.recordingsLoadBegan }
    package func loadRecordings(beganSince date: Date) -> Task<Void, Never>? { recordingsData.loadRecordings(beganSince: date) }
    package func loadRecordings(startedAfter write: Date) async { await recordingsData.loadRecordings(startedAfter: write) }
    package static func actionText(_ plain: String, _ error: Error) -> String? { RecordingsData.actionText(plain, error) }
    package func recordingsState(isEmpty: Bool, failure: PageFailure = PageWords.recordingsFailed) -> PageState { recordingsData.recordingsState(isEmpty: isEmpty, failure: failure) }
    package var recordingsNavigation: RecordingsNavigation { recordingsData.recordingsNavigation }
    package func isScheduled(_ event: SportEvent, on channel: SportEventChannel) -> Bool { recordingsData.isScheduled(event, on: channel) }
    package func schedule(channel: GuideChannel, programme: GuideProgramme, guideEnd: Double? = nil, before: Int?, after: Int?, gameId: String? = nil, context: (request: RecordRequest, airing: RecordRequest.Airing)? = nil, ownsSlot: Bool = false) async -> Bool { await recordingsData.schedule(channel: channel, programme: programme, guideEnd: guideEnd, before: before, after: after, gameId: gameId, context: context, ownsSlot: ownsSlot) }
    package func record(_ request: RecordRequest, airing: RecordRequest.Airing, before: Int?, after: Int?, keepsBooking: Bool = false) async -> Bool { await recordingsData.record(request, airing: airing, before: before, after: after, keepsBooking: keepsBooking) }
    package typealias ScheduleReadOutcome = RecordingsData.ScheduleReadOutcome
    @discardableResult package func readSchedulesNow() async -> Bool { await recordingsData.readSchedulesNow() }
    package func readSchedulesOnce() async -> ScheduleReadOutcome { await recordingsData.readSchedulesOnce() }
    package static var cancelNeedsUpdate: String { RecordingsData.cancelNeedsUpdate }
    package static var chooseNeedsUpdate: String { RecordingsData.chooseNeedsUpdate }
    package func cancel(_ item: ScheduledRecording) async { await recordingsData.cancel(item) }
    package static var cannotChangeText: String { RecordingsData.cannotChangeText }
    package func changeSchedule(_ item: ScheduledRecording, _ change: ScheduleChangeBody) async -> Bool { await recordingsData.changeSchedule(item, change) }
    package func moveSchedule(_ schedule: ScheduledRecording, to airing: RecordRequest.Airing, ownsSlot: Bool = false) async -> Bool { await recordingsData.moveSchedule(schedule, to: airing, ownsSlot: ownsSlot) }
    package func cancelCommitted(_ item: ScheduledRecording) async { await recordingsData.cancelCommitted(item) }
    package func waitForMutation() async { await recordingsData.waitForMutation() }
    package var removalLog: PendingRemovalLog { get { recordingsData.removalLog } set { recordingsData.removalLog = newValue } }
    package var presenter: AppPresenter? { get { recordingsData.presenter } set { recordingsData.presenter = newValue } }
    package var removalScope: String? { recordingsData.removalScope }
    package func cancellationInProgress(_ schedule: ScheduledRecording, exceptHeld: Bool = false) -> Bool { recordingsData.cancellationInProgress(schedule, exceptHeld: exceptHeld) }
    package func cancellingHere(_ schedule: ScheduledRecording, exceptHeld: Bool = false) -> Bool { recordingsData.cancellingHere(schedule, exceptHeld: exceptHeld) }
    package func heldHere(_ schedule: ScheduledRecording) -> Bool { recordingsData.heldHere(schedule) }
    package func heldCancel(_ request: RecordRequest, airing: RecordRequest.Airing) -> ScheduledRecording? { recordingsData.heldCancel(request, airing: airing) }
    package func cancellingEarlier(gameId: String?, channel: GuideChannel, start: Double, end: Double, onlyHere: Bool = false, slots: [RecordRequest.Airing] = [], exceptHeld: Bool = false) -> Bool { recordingsData.cancellingEarlier(gameId: gameId, channel: channel, start: start, end: end, onlyHere: onlyHere, slots: slots, exceptHeld: exceptHeld) }
    package func scheduleGuideEnd(_ schedule: ScheduledRecording, channel: GuideChannel? = nil, slots: [RecordRequest.Airing] = []) -> Double { recordingsData.scheduleGuideEnd(schedule, channel: channel, slots: slots) }
    nonisolated package static func sameChannel(_ schedule: ScheduledRecording, _ channel: GuideChannel) -> Bool { RecordingsData.sameChannel(schedule, channel) }
    package func cancellingEarlier(_ request: RecordRequest, airing: RecordRequest.Airing, exceptHeld: Bool = false) -> Bool { recordingsData.cancellingEarlier(request, airing: airing, exceptHeld: exceptHeld) }
    package func cancellingEarlier(_ request: RecordRequest) -> Bool { recordingsData.cancellingEarlier(request) }
    package func quickRecordWaits(_ request: RecordRequest) -> Bool { recordingsData.quickRecordWaits(request) }
    package var reconcileRetry: Duration { get { recordingsData.reconcileRetry } set { recordingsData.reconcileRetry = newValue } }
    package var reconcileTries: Int { get { recordingsData.reconcileTries } set { recordingsData.reconcileTries = newValue } }
    package var reconcileMaxRetry: Duration { get { recordingsData.reconcileMaxRetry } set { recordingsData.reconcileMaxRetry = newValue } }
    package func reconcileWait(before attempt: Int) -> Duration { recordingsData.reconcileWait(before: attempt) }
    package typealias ScheduleRead = RecordingsData.ScheduleRead
    package func replayPendingRemovals() { recordingsData.replayPendingRemovals() }
    package typealias RemovalOutcome = RecordingsData.RemovalOutcome
    package func deleteWithUndo(_ item: Recording, presenter: AppPresenter) { recordingsData.deleteWithUndo(item, presenter: presenter) }
    package func deleteSeveralWithUndo(_ items: [Recording], presenter: AppPresenter, confirmedLive: Bool = false) { recordingsData.deleteSeveralWithUndo(items, presenter: presenter, confirmedLive: confirmedLive) }
    package var signingOut: Bool { recordingsData.signingOut }
    package func markSigningOut() { recordingsData.markSigningOut() }
    package static var keptForReplay: (@MainActor () -> Void)? { get { RecordingsData.keptForReplay } set { RecordingsData.keptForReplay = newValue } }
    package typealias BatchRemoval = RecordingsData.BatchRemoval
    package func cancelWithUndo(_ item: ScheduledRecording, presenter: AppPresenter) { recordingsData.cancelWithUndo(item, presenter: presenter) }
    @discardableResult package func cancelWithUndo(_ item: ScheduledRecording, message: String, presenter: AppPresenter) -> Bool { recordingsData.cancelWithUndo(item, message: message, presenter: presenter) }
    package func deleteScheduleWithUndo(_ item: ScheduledRecording, presenter: AppPresenter) { recordingsData.deleteScheduleWithUndo(item, presenter: presenter) }
    package func removeRuleWithUndo(_ rule: RecordingRule, presenter: AppPresenter) { recordingsData.removeRuleWithUndo(rule, presenter: presenter) }
    package func chooseWhenFree(_ item: ScheduledRecording) async { await recordingsData.chooseWhenFree(item) }
    package static var chooseGone: String { RecordingsData.chooseGone }
    package static var chooseChanged: String { RecordingsData.chooseChanged }
    package func choose(_ item: ScheduledRecording) async { await recordingsData.choose(item) }
    package func deleteSchedule(_ item: ScheduledRecording) async { await recordingsData.deleteSchedule(item) }
    package func progress(for recording: Recording) -> RecordingProgress { recordingsData.progress(for: recording) }
    package func toggleWatched(_ item: Recording, to target: Bool? = nil) async { await recordingsData.toggleWatched(item, to: target) }
    package func watchStart(_ item: Recording) async -> RecordingActions.Start { await recordingsData.watchStart(item) }
    package var recordingRemovalKeys: Set<String> { recordingsData.recordingRemovalKeys }
    package func isBeingRemoved(_ recording: Recording) -> Bool { recordingsData.isBeingRemoved(recording) }
    package func delete(_ item: Recording) async { await recordingsData.delete(item) }
    package func loadRules() async throws -> [RecordingRule] { try await recordingsData.loadRules() }
    package func reloadRules() async { await recordingsData.reloadRules() }
    @discardableResult package func addRule(_ body: RuleBody) async -> Bool { await recordingsData.addRule(body) }
    @discardableResult package func setRule(_ rule: RecordingRule, enabled: Bool) async -> Bool { await recordingsData.setRule(rule, enabled: enabled) }
    @discardableResult package func changeRule(_ choose: () -> RuleChange?) async throws -> Bool { try await recordingsData.changeRule(choose) }
    package func changeRuleAnswering(_ choose: () -> RuleChange?) async throws -> RuleAnswered { try await recordingsData.changeRuleAnswering(choose) }
    package func addGameRule(_ game: SportsGame, before: Int? = nil, after: Int? = nil) async -> Int? { await recordingsData.addGameRule(game, before: before, after: after) }
    @discardableResult package func deleteRule(id: Int) async -> Bool { await recordingsData.deleteRule(id: id) }
    @discardableResult package func deleteRule(_ rule: RecordingRule) async -> Bool { await recordingsData.deleteRule(rule) }
    #if DEBUG
    package func setRecordingsFixtureState(_ state: String) { recordingsData.setRecordingsFixtureState(state, retryAfter: AppFreshness.interval) }
    #endif

    /// Sign-out or a server/account switch: delete this account's guide cache
    /// and drop any save still in flight.
    package func retirePrivateCaches() {
        // #357 (Codex sign-off of 359-364, high): retired for good, before its workers are cancelled, so a press-time read
        // or a late answer that returns afterwards sends nothing on this session's token.
        session.retire()
        guideData.retire()
        recordingsData.retire()
        // A2: and its Top Shelf publication: nothing it still exports is written.
        // #362 (review of 374): not for an offline fixture, which never published (its sign-out leaves the Top Shelf alone).
        if publishesTopShelf, topShelfGeneration == TopShelfPublication.shared.current { TopShelfPublication.shared.retire() }
    }

    // MARK: Loads that screens repeat on appear (build 31)
    //
    // Mark: "switching between the five tabs is slow … it seems to get stuck
    // loading the one you moved from". Every tab reloaded favourites,
    // recordings (and Home the history) each time it appeared, and every
    // load published several changes (busy, data, error, busy) that
    // re-rendered all five tabs, since they all observe this model. Now a
    // tab's appearance loads only what is older than `appearMaxAge`; unchanged
    // data, errors and flags are not re-published. Explicit Refresh/Retry
    // and the periodic refreshes still call the plain loads.

    private var favouritesLastLoad: Date?

    package func loadFavouritesIfStale(maxAge: TimeInterval = appearMaxAge) async {
        guard !(favouritesLastLoad.map { Date().timeIntervalSince($0) < maxAge } ?? false) else { return }
        await loadFavourites()
    }

    #if DEBUG
    /// Tests: when the favourites were last loaded, so a test can age them without waiting.
    package func setFavouritesLoaded(at date: Date) { favouritesLastLoad = date }
    #endif

    // MARK: Page states (#280)

    /// One retry clock (#280): the polling says when it asks next. Published only while that list has failed (it is the
    /// failed page's countdown), so a healthy page is not redrawn by it.
    package func notePolls(recordingsAfter recordings: Duration?, guideAfter guide: Duration?) {
        if let recordings, recordingsError != nil { recordingStore.schedule = RefreshSchedule(after: recordings) }
        if let guide, guideError != nil, self.guide.isEmpty { guideStore.schedule = RefreshSchedule(after: guide) }
    }

    package func loadFavourites() async {
        guard !favouritesBusy else { return }
        favouritesLastLoad = Date()
        favouritesBusy = true
        // Codex sign-off of #347: a failure stays until a request succeeds. Cleared as a retry started, the Guide's
        // Favourites chip fell back to "No favourites" (and lost its Try again) while it waited, and for good when the
        // retry was cancelled.
        defer { favouritesBusy = false }
        do {
            let loaded: [Channel] = try await client.request("library/favourites")
            if loaded != favourites { favourites = loaded }
            if favouritesError != nil { favouritesError = nil }
            if !library.favouritesAnswered { library.favouritesAnswered = true }
            exportTopShelf()
        }
        catch {
            guard !UserMessage.isCancellation(error) else { return } // cancelled: what was shown stays
            favouritesError = UserMessage.text(for: error)
            if !library.favouritesAnswered { library.favouritesAnswered = true }
        }
    }

    // MARK: Sport (C-I)

    /// Sport events (the Guide's "Watch on…").
    private(set) lazy package var sport = SportModel(client: client)
    package var sportEnabled: Bool { client.info?.features.sportsEvents == true }
    /// C-P (#21): the Formula 1 page, only with the server's `sportPages` flag.
    private(set) lazy package var f1Page = F1PageModel(client: client)
    package var sportPagesEnabled: Bool { client.info?.features.sportPages == true }
    /// C-Q (#21): the NFL page, only with the server's `sportPageNfl` flag.
    private(set) lazy package var nflPage = NFLPageModel(client: client)
    package var nflPageEnabled: Bool { client.info?.features.sportPageNfl == true }
    /// C-S (#21): the Cricket page, only with the server's `sportPageCricket` flag.
    private(set) lazy package var cricketPage = CricketPageModel(client: client)
    package var cricketPageEnabled: Bool { client.info?.features.sportPageCricket == true }
    /// C-T (#21, D-43): any team league's page, only for the leagues the server's `sportPageLeagues` lists.
    private(set) lazy package var leaguePages = LeaguePageModel(client: client)
    package var leaguePageLeagues: [String] { client.info?.features.sportPageLeagues?.items ?? [] }
    /// C-V (#197, D-43): the tennis, golf, UFC, IndyCar and NASCAR pages, only with the server's `sportPageEvents` flag.
    private(set) lazy package var eventPages = SportEventsPageModel(client: client)
    package var eventPagesEnabled: Bool { client.info?.features.sportPageEvents == true }
    /// C-R (#21, D-39): the Sport front page (the Sport tab).
    private(set) lazy package var sportFront = SportFrontModel(client: client)
    /// #232: the minute pass has asked for the account's Hide scores for the Top Shelf this session (`AppFreshness`).
    package var topShelfPreferencesAsked = false
    /// #214: the Sport tab's pushed sport pages (the tab bar returns it to the front page).
    private(set) lazy package var sportNavigation = SportNavigation()
    /// C-U (#200): Settings › Sport, only with the server's `sportFollows` flag. A spoiler-free change saved there makes
    /// the sport pages (whose preferences the F1 page model holds) ask for the choice again.
    private(set) lazy package var sportFollows: SportFollowSettingsModel = {
        let model = SportFollowSettingsModel(client: client)
        // #278: its "Record every game" switches read and change the one set of rules (Scheduled's).
        model.ruleOwner = self
        model.onSpoilerFreeChange = { [weak self] in
            guard let self else { return }
            let pages = self.f1Page
            pages.invalidatePreferences()
            // #232 (D-66): the saved Top Shelf drops its scores at once (the choice is unknown until it is read again, and
            // unknown hides); the next export, once the choice is read, writes what it allows.
            if self.publishesTopShelf { TopShelfExport.hideScores(generation: self.topShelfGeneration) }
            Task { [weak self] in
                await pages.revalidatePreferences()
                self?.exportTopShelf()
            }
        }
        return model
    }()
    package var sportFollowsEnabled: Bool { client.info?.features.sportFollows == true }

    /// The Channel the player needs for one of an event's channels: its
    /// guide row when loaded (logo fallback, stable identity), else the
    /// event's own fields.
    package func playable(_ channel: SportEventChannel) -> Channel {
        let row = guideRow(id: channel.id, identityKey: channel.identityKey)
        return Channel(rawID: channel.rawID, sourceId: channel.sourceId, name: channel.name, logo: logo(for: channel),
                       category: row?.category, now: nil, next: nil, stableId: channel.stableId ?? row?.stableId,
                       number: channel.number ?? row?.number, measured: channel.measured ?? row?.measured?.known,
                       serverQuality: channel.quality) // Codex R1 #8: the player's Quality list reads as Record's
    }

    /// The logo to draw for an event's channel (the event's, else the guide's).
    package func logo(for channel: SportEventChannel) -> String? {
        if let logo = channel.logo { return logo }
        return guideRow(id: channel.id, identityKey: channel.identityKey).flatMap { logo(for: $0) }
    }

    /// A guide row for recording an event on one of its channels: the event
    /// is the only programme, so `schedule` records exactly its times.
    package func recordingRow(_ event: SportEvent, on channel: SportEventChannel) -> GuideChannel {
        GuideChannel(rawID: channel.rawID, sourceId: channel.sourceId, name: channel.name, logo: logo(for: channel),
                     category: nil, programmes: [event.programme(on: channel)], stableId: channel.stableId, number: channel.number)
    }

    // Matched on the stable identity (server 0097): one favourite covers every
    // listing of a cross-listed channel, as it does on the server.
    package func isFavourite(_ channel: Channel) -> Bool {
        favourites.contains { $0.identityKey == channel.identityKey || $0.id == channel.id }
    }

    /// The same for a guide row (Q1 A, D-85: the guide's channel column marks favourites).
    package func isFavourite(_ channel: GuideChannel) -> Bool {
        favourites.contains { $0.identityKey == channel.identityKey || $0.id == channel.id }
    }

    // Used by the player's action row; the favourites list is reloaded so the
    // guide filter and the heart stay in agreement with the server.
    package func setFavourite(_ channel: Channel, _ value: Bool) async -> Bool {
        do {
            let result: ActionResult = try await client.request("favorites", method: value ? "POST" : "DELETE",
                body: FavouriteBody(sourceId: channel.sourceId, itemId: channel.rawID))
            guard result.success else { return false }
            await loadFavourites()
            return true
        } catch { return false }
    }
}

/// Settings › Sport changes the one set of rules through the session's model (#278); the recordings' data answers.
extension BrowseModel: RecordingRuleOwner {
    package func settlePendingRemoval(_ key: String) { recordingsData.settlePendingRemoval(key) }

    package func removeRuleWithUndo(_ rule: RecordingRule, message: String, presenter: AppPresenter) -> Bool {
        recordingsData.removeRuleWithUndo(rule, message: message, presenter: presenter)
    }
}
