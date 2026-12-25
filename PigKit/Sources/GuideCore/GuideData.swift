import Foundation
import PigBase
import SportCore

/// The TV Guide's data: its channels and programmes, how they are loaded, paged, extended and saved, and what the Guide and
/// the player ask of a row. Its one owner; `BrowseModel` makes it and forwards to it. The state screens observe is in
/// `GuideStore`; this object publishes nothing.
@MainActor
final package class GuideData {
    package let guideStore = GuideStore()
    package var guide: [GuideChannel] { get { guideStore.guide } set { guideStore.guide = newValue } }
    package var guideBusy: Bool { get { guideStore.guideBusy } set { guideStore.change(\.guideBusy, to: newValue) } }
    package var guideError: String? { get { guideStore.guideError } set { guideStore.change(\.guideError, to: newValue) } }
    package var guideHasMore: Bool { get { guideStore.guideHasMore } set { guideStore.change(\.guideHasMore, to: newValue) } }
    /// Later guide pages are being fetched now (not the retry cursor `guideHasMore`).
    package var guidePaging: Bool { get { guideStore.guidePaging } set { guideStore.change(\.guidePaging, to: newValue) } }
    /// What the Guide treats as "more channels coming": a page in flight or paging that is still running.
    package var guidePagingActive: Bool { guideBusy || guidePaging }
    package var window: Date { get { guideStore.window } set { guideStore.change(\.window, to: newValue) } }
    private(set) package var guideTotal: Int { get { guideStore.guideTotal } set { guideStore.change(\.guideTotal, to: newValue) } }
    private(set) package var guideLoadedAt: Date? { get { guideStore.guideLoadedAt } set { guideStore.change(\.guideLoadedAt, to: newValue) } }
    private(set) package var fromCache: Bool { get { guideStore.fromCache } set { guideStore.change(\.fromCache, to: newValue) } }
    private(set) package var guideLoadedUntil: Date { get { guideStore.guideLoadedUntil } set { guideStore.change(\.guideLoadedUntil, to: newValue) } }
    private(set) package var guideEnded: Bool { get { guideStore.guideEnded } set { guideStore.change(\.guideEnded, to: newValue) } }
    private(set) package var guideProgrammesVersion: Int { get { guideStore.guideProgrammesVersion } set { guideStore.guideProgrammesVersion = newValue } }
    private var initialGuideLoad: Task<Void, Never>?
    /// The client, the offline fixture's flag and whether this session has ended, as every part reads them.
    private let session: AccountSession
    private var client: APIClient { session.client }
    private var isRetired: Bool { session.isRetired }
    /// The Top Shelf's cards come from the guide: told when what they show may have changed (`BrowseModel`).
    package var exportTopShelf: @MainActor () -> Void = {}
    private var guideGeneration = UUID()
    // A1.1: the guide's paging cursor; nil before the first page and once the last has arrived.
    private var guideCursor: String?
    // Ids already appended to `guide` during the current load, kept up to date
    // incrementally instead of being rebuilt from `guide` on every page (that
    // rebuild made paging quadratic in the number of channels).
    private var loadedGuideIds = Set<String>()
    // The server's guide version (`library/guide/version`) tied to the data
    // currently held in `guide`/on disk. Captured once before a full load
    // starts and committed only when that load completes, so a change to the
    // guide mid-load is never masked by a stale "still fresh" version.
    private(set) package var guideCacheVersion: String?
    private var loadingVersion: String?
    private var guidePrefetch: Task<Void, Never>?
    // Set during a refresh: the visible guide is kept until the first new page
    // arrives, then replaced, so a background refresh never blanks the grid.
    private var replacePending = false
    /// #640: a jump's day comes in pages: the channels whose page is still to come stay at the foot of `guide`, with no
    /// programmes, so the Guide never has fewer channels than before (nor when a page fails).
    private var awaited: [GuideChannel] = []
    /// #360/#361 (C1): the rows on screen are the small first page (`fetchGuidePreview`), not a guide: the full guide's
    /// first page replaces them, and they are never saved, never commit a version and never set `guideLoadedUntil`.
    private(set) package var guideIsPreview = false
    /// #360 (G6, C2): a refresh that keeps the rows on screen (`loadGuide(swap: true)`) collects its pages here and swaps
    /// the whole new guide in once its last page has arrived (one change of `guide`); nil otherwise.
    private var stagedGuide: [GuideChannel]?
    private var stagedLoadedAt: Date?
    /// Review of 383-385 (high): the day a staged load asks for. `window`, `guideLoadedUntil`, the version, the total and
    /// the rows on screen stay the old guide's until its last page, and change together then; a staged load that fails
    /// leaves every one of them as it was, so the next freshness pass sees the old guide's real age and coverage.
    private var stagedWindow: Date?
    /// Codex review of 1.18.1 (high, #393): the day a jump outside the loaded data asks for (GuideView's reload, rows kept
    /// on screen). `window`, `guideLoadedUntil` and the rows change together when its first page arrives; until then, and
    /// if it fails, they stay the old day's, so the Guide never shows the asked day over the old day's rows.
    private(set) package var guideAskedWindow: Date?
    /// #639: today's programmes while the rows are a later day's: the player, its Record and its channel list ask what is on
    /// now whatever day the Guide shows. By the channel's stable identity; nil while the rows cover now.
    private struct Today {
        var programmes: [String: [GuideProgramme]]
        /// How far they reach.
        var until: Date
        /// The guide they came from (`guideVersion`), and when it was read.
        var version: String?
        var loadedAt: Date
        /// Every channel's: a jump during a launch leaves only those that had arrived.
        var whole: Bool
    }
    private var today: Today?
    /// Today being read again: what has come, so that a page that failed is asked for again alone.
    private struct TodayRead {
        let start = GuideNavigation.rounded(Date())
        let asked = Date()
        let version: String?
        var programmes: [String: [GuideProgramme]] = [:]
        var cursor: String?
    }
    private var todayRead: TodayRead?
    private var todayReading: UUID?
    /// A failed read is not asked for again on every pass.
    private var todayRetryAt = Date.distantPast
    /// The rows are every channel's (not the small page's, nor a load's that stopped part-way).
    private var rowsWhole = false
    /// The guide the rows came from; `guideCacheVersion` is set only once every row is here.
    private var rowsVersion: String?
    private var guideExtending = false
    // Private to this server and account (R14); retired on sign-out.
    private let guideCache: GuideCacheStore

    package init(session: AccountSession, cache: GuideCacheStore) {
        self.session = session
        guideCache = cache
    }

    /// Sign-out or a server/account switch: this account's saved guide is deleted and any save in flight dropped.
    package func retire() { guideCache.retire() }

    // Loads the first page immediately, then keeps paging in the background
    // until every channel is present. Filters and search then work locally,
    // and a full day of programme data per channel is already in memory.
    // `preview` (#360/#361, C1; the launch load): with nothing on screen, a small page first (`fetchGuidePreview`).
    // `swap` (#360 G6, C2; the stale-guide refresh and Try again on a guide on screen): the rows on screen stay until the
    // whole new guide has arrived, then it replaces them at once (never page 1's 500 rows first, then the rest).
    // `day` (a staged refresh): the window the new guide is for; it becomes `window` only when that guide is swapped in.
    package func loadGuide(reset: Bool = true, keepVisible: Bool = false, preview: Bool = false, swap: Bool = false,
                   day: Date? = nil) async {
        let sp = PigTVSignpost.begin("GuideLoad"); defer { PigTVSignpost.end("GuideLoad", sp) }
        let generation: UUID
        if reset {
            guidePrefetch?.cancel()
            guidePrefetch = nil
            guidePaging = false
            guideGeneration = UUID()
            // Review of 383-385 (medium): this load is claimed before its first await; an overlapping reset (a second
            // Try again) takes the generation from it, and this one stops after its version answer.
            generation = guideGeneration
            guideCursor = nil
            loadedGuideIds = []
            awaited = []
            replacePending = keepVisible && !guide.isEmpty
            stagedGuide = swap && replacePending ? [] : nil
            stagedLoadedAt = nil
            if !replacePending { guide = []; guideIsPreview = false }
            guideAskedWindow = nil
            if stagedGuide != nil {
                replacePending = false
                stagedWindow = day ?? window
            } else if replacePending, let day {
                // #393 (Codex, high): the rows on screen stay the old day's, and so do `window` and its loaded edge, until
                // the asked day's first page replaces them (`fetchGuidePage`).
                stagedWindow = nil
                guideAskedWindow = day
                guideTotal = 0
                guideEnded = false
            } else {
                stagedWindow = nil
                if let day { window = day }
                // Codex validation of 1.18.1 (medium): nothing on screen, but the day stays asked for until its first page
                // arrives, so a failed attempt's recovery (the launch's, Try again, a freshness pass) asks for it again.
                guideAskedWindow = day
                guideTotal = 0
                // Build 33: a fresh load/reload always starts a new one-day
                // window; any in-flight forward extension is stale (the
                // generation bump above makes its result a no-op if it lands).
                guideLoadedUntil = window.addingTimeInterval(GuideNavigation.loadedDuration)
                guideEnded = false
            }
            guideHasMore = false
            guideBusy = true
            // A1.1: captured once before the load starts and committed only on
            // completion, so a version change mid-load is never masked.
            let version = try? await client.guideVersion()
            guard generation == guideGeneration else { return }
            loadingVersion = version
        } else if guideBusy || guidePaging || !guideHasMore {
            return // a page in flight, or the paging already running, has this cursor
        } else {
            generation = guideGeneration
        }
        guideBusy = true
        // #280 (review of 205, H2): the last failure stays until an attempt succeeds (fetchGuidePage clears it), so a
        // retry never swaps the error, or the stale notice, for the loading placeholders while it waits for its answer.
        defer { if generation == guideGeneration { guideBusy = false } }
        // Not while a failure shows: a failing server is asked once per pass, as before (PageStatesTests).
        if reset, preview, guide.isEmpty, guideError == nil {
            await fetchGuidePreview(generation: generation)
            guard generation == guideGeneration else { return }
        }
        await fetchGuidePage(generation: generation)
        // #355: a retried page (`reset: false`) that succeeds with a cursor left resumes the paging too; before, only a
        // fresh load paged on, so the pages after a retried one were never fetched.
        guard generation == guideGeneration, guideHasMore, guideError == nil else { return }
        guidePaging = true
        guidePrefetch = Task { [weak self] in
            defer { if let self, generation == self.guideGeneration { self.guidePaging = false } }
            while !Task.isCancelled {
                guard let self, generation == self.guideGeneration,
                      self.guideHasMore, self.guideError == nil else { return }
                await self.fetchGuidePage(generation: generation)
            }
        }
    }

    /// #360/#361 (C1): the small first page (`GuideNavigation.previewChannels` channels, `previewDuration` from the
    /// window), shown at once while the full guide's first page (500 channels, 24 h) is fetched behind it and replaces it.
    /// Asked once, without the page retries: a failure only leaves the full load to show what it shows. It sets the rows
    /// and the channel total only: no cursor, no loaded time, no version, no save, no Top Shelf export, and
    /// `guideLoadedUntil` stays where the load put it, so moving right past its 6 hours reloads or extends nothing
    /// (`guideBusy` holds both off until the full page has landed); the rows beyond it simply fill in then.
    private func fetchGuidePreview(generation: UUID) async {
        let sp = PigTVSignpost.begin("GuidePage"); defer { PigTVSignpost.end("GuidePage", sp) }
        let start = window.timeIntervalSince1970 * 1000
        let query = [
            URLQueryItem(name: "start", value: String(Int64(start))),
            URLQueryItem(name: "end", value: String(Int64(start + GuideNavigation.previewDuration * 1000))),
            URLQueryItem(name: "limit", value: String(GuideNavigation.previewChannels))
        ]
        guard let answer = try? await client.sizedGuidePage(query: query),
              generation == guideGeneration, guide.isEmpty, !answer.page.channels.isEmpty else { return }
        guide = answer.page.channels
        guideTotal = answer.page.total
        guideIsPreview = true
        rowsWhole = false
        replacePending = true
        if guideError != nil { guideError = nil }
        GuidePerf.firstGuidePage(bytes: answer.bytes)
    }

    private func fetchGuidePage(generation: UUID) async {
        let sp = PigTVSignpost.begin("GuidePage"); defer { PigTVSignpost.end("GuidePage", sp) }
        // A1.1: cursor paging, 500 at a time.
        let isFirstPage = guideCursor == nil
        let start = (stagedWindow ?? guideAskedWindow ?? window).timeIntervalSince1970 * 1000
        var query = [
            URLQueryItem(name: "start", value: String(Int64(start))),
            URLQueryItem(name: "end", value: String(Int64(start + GuideNavigation.loadedDuration * 1000)))
        ]
        query.append(URLQueryItem(name: "limit", value: "500"))
        if let guideCursor { query.append(URLQueryItem(name: "cursor", value: guideCursor)) }
        do {
            let (page, bytes) = try await requestGuidePage(query, generation: generation)
            guard generation == guideGeneration else { return }
            if isFirstPage && guide.isEmpty { GuidePerf.firstGuidePage(bytes: bytes) }
            let staged = stagedGuide != nil
            if staged {
                // C2: collected off screen (in place, one copy of the array) against the same id set as an append.
                let additions = page.channels.filter { loadedGuideIds.insert($0.id).inserted }
                stagedGuide?.append(contentsOf: additions)
                if isFirstPage { stagedLoadedAt = Date() }
            } else if replacePending {
                replacePending = false
                // #393 (Codex, high): the asked day, its loaded edge and its rows, together.
                let jumped = guideAskedWindow != nil
                var known: [String: [GuideProgramme]] = [:]
                if let day = guideAskedWindow {
                    guideAskedWindow = nil
                    if day <= Date(), let today { known = today.programmes } // back on today: what is on now, meanwhile
                    keepToday(before: day)
                    window = day
                    guideLoadedUntil = day.addingTimeInterval(GuideNavigation.loadedDuration)
                }
                loadedGuideIds = Set(page.channels.map(\.id))
                awaited = jumped && !guideIsPreview && page.nextCursor != nil
                    ? guide.filter { !loadedGuideIds.contains($0.id) }.map { row in
                        isGuideHeading(id: row.id) ? row : row.withProgrammes(row.stableId.flatMap { _ in known[row.identityKey] } ?? [])
                    } : []
                guide = page.channels + awaited
                // Codex round 2 (high): a jump's rows are a new day's programmes even when the channels (count, ids) are
                // the same, so the Guide is told, in the same change as the day and its edge.
                if jumped && !guideIsPreview { guideProgrammesVersion += 1 }
                // C1: the rows replaced were the small page's: told as a programme change, since a guide of 50 channels
                // or fewer keeps its count and ids, and the Guide would keep drawing the small page's 6 hours.
                if guideIsPreview { guideIsPreview = false; guideProgrammesVersion += 1 }
            } else {
                // A single mutation of `guide` per page, against a persistent
                // id set, instead of rebuilding `Set(guide.map(\.id))` (and
                // re-filtering into a fresh array) on every page.
                let additions = page.channels.filter { loadedGuideIds.insert($0.id).inserted }
                if awaited.isEmpty {
                    // In place on the store: through the forwarding property it would
                    // copy the whole array for every page.
                    guideStore.guide.append(contentsOf: additions)
                } else {
                    let here = guide.dropLast(awaited.count) + additions
                    awaited = page.nextCursor == nil ? [] : awaited.filter { !loadedGuideIds.contains($0.id) }
                    guide = here + awaited
                    guideProgrammesVersion += 1 // often the same channels: told, as a jump's first page is
                }
            }
            if guideError != nil { guideError = nil }
            if !staged { guideAskedWindow = nil } // the asked day's first page is here
            if !staged { guideTotal = page.total; fromCache = false; rowsWhole = page.nextCursor == nil; rowsVersion = loadingVersion }
            guideCursor = page.nextCursor
            guideHasMore = page.nextCursor != nil
            if isFirstPage && !staged { guideLoadedAt = Date() }
            if !guideHasMore, let complete = stagedGuide {
                // C2: the swap. One change of `guide`; told as a programme change too, because the new guide usually has
                // the same channels (count, first and last id) and the Guide would otherwise keep its old rows.
                stagedGuide = nil
                // Review of 383-385 (high): the new day, its loaded edge, its total and its rows, together.
                if let day = stagedWindow {
                    keepToday(before: day)
                    window = day
                }
                stagedWindow = nil
                guideLoadedUntil = window.addingTimeInterval(GuideNavigation.loadedDuration)
                guideEnded = false
                guideTotal = page.total
                guide = complete
                rowsWhole = true
                rowsVersion = loadingVersion
                guideIsPreview = false
                fromCache = false
                guideLoadedAt = stagedLoadedAt ?? Date()
                stagedLoadedAt = nil
                guideProgrammesVersion += 1
            }
            if !guideHasMore {
                guideCacheVersion = loadingVersion
                saveCache()
                if today != nil, todayIsDue() { Task { await refreshToday() } }
            }
            // A4.1: the Top Shelf snapshot (first rows / favourites' now-next). C2: a swap exports once, at the swap (until
            // then the guide on screen is the one already exported).
            if (isFirstPage && !staged) || !guideHasMore { exportTopShelf() }
        } catch {
            // A cancelled request (the task that asked went away, URLError's own "cancelled" too) is not a failure.
            guard generation == guideGeneration, !UserMessage.isCancellation(error) else { return }
            guideError = UserMessage.text(for: error) ?? UserMessage.somethingFailed
            // C1: the small page never stands in for a guide whose load failed: the error shows on its own, as it did
            // before the small page existed (and nothing extends or keeps its 6 hours).
            if isFirstPage, replacePending, guideIsPreview {
                replacePending = false
                guideIsPreview = false
                guide = []
                guideTotal = 0
            }
        }
    }

    /// One guide page, retried with backoff (`GuideNavigation.guidePageRetryDelays`)
    /// before rethrowing — the same failed page each time (nothing about
    /// `query` changes between attempts), so a caller that gives up leaves
    /// its paging cursor exactly where a retry can resume it.
    private func requestGuidePage(_ query: [URLQueryItem], generation: UUID) async throws -> (page: GuidePage, bytes: Int) {
        var attempt = 0
        #if DEBUG
        let delays = Self.guidePageRetryDelaysOverride ?? GuideNavigation.guidePageRetryDelays
        #else
        let delays = GuideNavigation.guidePageRetryDelays
        #endif
        while true {
            do { return try await client.sizedGuidePage(query: query) }
            catch {
                guard generation == guideGeneration, !UserMessage.isCancellation(error) else { throw CancellationError() }
                guard attempt < delays.count else { throw error }
                let delay = delays[attempt]
                attempt += 1
                try? await Task.sleep(for: .seconds(delay))
                guard generation == guideGeneration else { throw CancellationError() }
            }
        }
    }

    #if DEBUG
    /// Tests (C3): told, as each forward extension's merge runs, whether it runs on the main thread.
    nonisolated(unsafe) package static var extendMergeObserver: (@Sendable (_ onMainThread: Bool) -> Void)?
    nonisolated package static func noteExtendMerge() { extendMergeObserver?(Thread.isMainThread) }

    // Test seam: shrinks (or removes) the retry backoff so tests can
    // exercise `requestGuidePage`'s retry behaviour without waiting ~20 s in
    // real time. Never read outside DEBUG builds.
    package static var guidePageRetryDelaysOverride: [TimeInterval]?
    #endif

    /// The guide error's and stale notice's "Try again": an empty guide (the very first page
    /// never arrived) starts over, a stopped paging resumes from `guideCursor` — wherever it
    /// stopped — instead of restarting the whole guide, and a refresh that failed with every
    /// channel on screen is asked again with those channels kept. #280 (H2): the failure stays
    /// on screen until the attempt succeeds (it was cleared first, so the page showed its
    /// loading shape, or a failed refresh's notice vanished without a request being made).
    package func retryGuide() async {
        #if DEBUG
        if fixtureHoldsGuide { return }
        #endif
        if let asked = guideAskedWindow {
            // #393 (Codex, high): a jump whose first page failed asks again for its day (the old day still on screen, or
            // nothing: a jump from the launch's small page, which its failure cleared).
            await loadGuide(reset: true, keepVisible: !guide.isEmpty, day: asked)
        } else if guide.isEmpty || !guideHasMore {
            // A refresh that failed before its first page asks again for the day it was for (review of 383-385).
            await loadGuide(reset: true, keepVisible: true, swap: true, day: stagedWindow)
        } else {
            await loadGuide(reset: false)
        }
    }

    /// Build 33 ("the guide hits a wall moving forward in time"): fetches the
    /// next `GuideNavigation.loadedDuration` slice — every channel, paged the
    /// same way as the initial load — and merges it into the existing rows
    /// (`GuideNavigation.mergeProgrammes`, deduped by start time) instead of
    /// replacing them, so scroll position, focus and the rows array are all
    /// untouched. Programmes far enough in the past are trimmed at the same
    /// time to keep memory bounded over a long session. Called by GuideView
    /// as the viewport approaches the loaded edge (`GuideNavigation.
    /// needsExtension`); guarded so only one extension runs at a time. Ends
    /// for good, with nothing left to retry, once a slice comes back with no
    /// programmes at all — the provider's guide has ended. A page failure is
    /// retried like the initial load; if it still fails, `guideLoadedUntil`
    /// is simply left where it was and the next viewport move tries again.
    package func extendGuideForward() async {
        // #393 (Codex, high): not while a jump's day is asked for (its rows replace these).
        guard !guideExtending, !guideEnded, !guideBusy, !guideHasMore, !guide.isEmpty, !guideIsPreview,
              guideAskedWindow == nil else { return }
        let sp = PigTVSignpost.begin("GuideExtend"); defer { PigTVSignpost.end("GuideExtend", sp) }
        guideExtending = true
        defer { guideExtending = false }
        let generation = guideGeneration
        let sliceStart = guideLoadedUntil
        let sliceEnd = sliceStart.addingTimeInterval(GuideNavigation.loadedDuration)
        let sliceQueryTimes = [
            URLQueryItem(name: "start", value: String(Int64(sliceStart.timeIntervalSince1970 * 1000))),
            URLQueryItem(name: "end", value: String(Int64(sliceEnd.timeIntervalSince1970 * 1000)))
        ]
        var merged: [String: [GuideProgramme]] = [:]
        var anyProgrammes = false
        var cursor: String?
        while true {
            var query = sliceQueryTimes
            query.append(URLQueryItem(name: "limit", value: "500"))
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page: GuidePage
            do { page = try await requestGuidePage(query, generation: generation).page }
            catch { return } // transient: guideLoadedUntil unchanged, retried on the next viewport move
            guard generation == guideGeneration else { return }
            for channel in page.channels where !channel.programmes.isEmpty {
                merged[channel.identityKey, default: []].append(contentsOf: channel.programmes)
                // A loaded row without an identity (an older server's, still on screen): by position, as before.
                if channel.stableId != nil, let there = guideChannel(id: channel.id), there.stableId == nil {
                    merged[channel.id, default: []].append(contentsOf: channel.programmes)
                }
                anyProgrammes = true
            }
            cursor = page.nextCursor
            if cursor == nil { break }
        }
        guard generation == guideGeneration else { return }
        guard anyProgrammes else { guideEnded = true; return }
        let keepFrom = Date().addingTimeInterval(-GuideNavigation.pastTrimMargin)
        // #360 (G7, C3): the merge and trim (every channel) run off the main actor on value copies; the result comes back
        // in one assignment. A reload or a refresh (a new generation) or a sign-out meanwhile wins: the result is dropped.
        let current = guide
        let slice = merged
        let updated = await Task.detached(priority: .userInitiated) {
            #if DEBUG
            GuideData.noteExtendMerge()
            #endif
            return GuideNavigation.extended(current, with: slice, keepFrom: keepFrom)
        }.value
        guard generation == guideGeneration, !isRetired else { return }
        guide = updated
        guideLoadedUntil = sliceEnd
        guideProgrammesVersion += 1
    }

    /// The first guide load, shared by whichever screen appears first (Home
    /// or the Guide): the cached guide when it still covers the present,
    /// then the network. A second caller waits for the same load.
    package func loadInitialGuide() async {
        #if DEBUG
        if fixtureHoldsGuide { return }
        #endif
        if let initialGuideLoad { await initialGuideLoad.value; return }
        guard guide.isEmpty else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            // Codex sign-off of 389 (medium): a guide load already running (Jump to… began first) owns the guide; the
            // launch neither reads the saved guide nor starts its own.
            guard !self.guideBusy else { return }
            // Codex validation of 1.18.1 (medium): a jump whose first page failed (from the launch's small page, now
            // cleared) still owns the day asked for: that day is loaded, never today's.
            if let asked = self.guideAskedWindow {
                await self.loadGuide(reset: true, day: asked)
                return
            }
            // Review of 387-388 (medium): a load started while the cached guide's version answer was awaited (Jump to…)
            // owns the guide: this launch's fallback reset must not take its generation (and refetch its first page).
            let generation = self.guideGeneration
            await self.loadCachedGuide()
            guard generation == self.guideGeneration else { return }
            if self.guide.isEmpty || self.fromCache {
                if !self.fromCache {
                    self.window = GuideNavigation.rounded(Date()).addingTimeInterval(-GuideNavigation.leadIn)
                }
                // #640: the saved guide stays whole until the new one is (a page that fails never leaves 500 channels).
                await self.loadGuide(reset: true, keepVisible: self.fromCache, preview: true, swap: self.fromCache)
            }
        }
        initialGuideLoad = task
        await task.value
        initialGuideLoad = nil
    }

    // Cached guide: used only while nothing is loaded, and only if it still
    // covers the present. The network load that follows replaces it, unless a
    // version check (below) shows that load is unnecessary.
    package func loadCachedGuide() async {
        guard guide.isEmpty, !guideBusy else { return }
        let generation = guideGeneration
        let store = guideCache
        #if DEBUG
        let gate = Self.cacheReadGateForTesting
        #endif
        let cached: GuideCache? = await Task.detached(priority: .userInitiated) {
            #if DEBUG
            gate?()
            #endif
            guard let data = store.load() else { return nil }
            return try? JSONDecoder().decode(GuideCache.self, from: data)
        }.value
        // Codex sign-off of 389 (medium): a load that started while the saved guide was read (Jump to…) owns the guide;
        // nothing of the saved guide is published (its day, its rows, its ids would mix with that load's pages).
        guard generation == guideGeneration, !guideBusy else { return }
        guard let cached, guide.isEmpty,
              cached.savedAt > Date().addingTimeInterval(-12 * 3600),
              cached.window <= Date(), cached.window.addingTimeInterval(GuideNavigation.loadedDuration) > Date().addingTimeInterval(4 * 3600) else { return }
        window = cached.window
        guide = cached.channels
        rowsWhole = true
        rowsVersion = cached.version
        guideTotal = cached.channels.count
        fromCache = true
        guideCacheVersion = cached.version
        loadedGuideIds = Set(cached.channels.map(\.id))
        guideLoadedUntil = cached.window.addingTimeInterval(GuideNavigation.loadedDuration)
        guideEnded = false
        exportTopShelf()
        _ = await tryMarkFreshByVersion()
    }

    #if DEBUG
    /// Tests: runs off the main actor just before the saved guide is read (a test holds the read there).
    nonisolated(unsafe) package static var cacheReadGateForTesting: (@Sendable () -> Void)?
    #endif

    private func saveCache() {
        // #639: a later day never takes the place of the saved guide, which the next launch opens on now.
        guard window <= Date() else { return }
        let snapshot = GuideCache(savedAt: Date(), window: window, channels: guide, version: guideCacheVersion)
        let store = guideCache
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) { store.save(data) }
        }
    }

    // A1.1: a cheap version check (`library/guide/version`) that avoids a
    // full guide download when nothing has changed and the loaded window
    // still covers the near future. Updates freshness state and returns true
    // when it did so; a failed fetch falls back to the normal reload.
    /// Review of 386 (medium): the answer counts only for the guide it was asked about. A load started while it was in flight
    /// (Jump to…, a reload) owns the guide now: the answer changes nothing (false; the caller revalidates too).
    private func tryMarkFreshByVersion(now: Date = Date()) async -> Bool {
        guard !guide.isEmpty else { return false }
        let generation = guideGeneration
        guard let serverVersion = try? await client.guideVersion(), generation == guideGeneration else { return false }
        guard GuideNavigation.guideStillCovers(cachedVersion: guideCacheVersion, serverVersion: serverVersion,
                                                window: window, now: now) else { return false }
        fromCache = false
        guideLoadedAt = now
        return true
    }

    /// How old the guide gets before a freshness pass asks about it.
    nonisolated package static let staleAfter: TimeInterval = 4 * 3600
    /// How long a read of today that failed waits (#639).
    package static var todayRetry: TimeInterval = 5 * 60

    // Refresh in place when the loaded day is getting stale.
    // Review of 383-385 (medium): a load still paging (a staged refresh on a slow connection) is joined, never restarted;
    // a staged refresh whose paging stopped on a failure resumes from its cursor (the same day and limit: the server's
    // cursor is an offset into that query), and is committed only when its last page arrives.
    package func refreshGuideIfStale(maxAge: TimeInterval = GuideData.staleAfter) async {
        await refreshShownGuide(maxAge: maxAge)
        // Not awaited: the pass has the recordings to read next. A later day whose load stopped part-way does not hold it up.
        if !guideBusy, !guidePaging, todayIsDue(maxAge: maxAge) { Task { await refreshToday() } }
    }

    private func refreshShownGuide(maxAge: TimeInterval) async {
        guard !guideBusy, !guidePaging else { return }
        if guideHasMore {
            await resumeStoppedGuide()
            return
        }
        let loaded = guideLoadedAt ?? .distantPast
        // A reload of rows that are not every channel's failed before its first page: due whatever their age.
        let cut = guideError != nil && !rowsWhole
        guard fromCache || cut || Date().timeIntervalSince(loaded) > maxAge else { return }
        // Codex round 2 (medium): a jump whose first page failed still owns the day asked for: the pass asks for that day
        // (the old day on screen is stale too), never today's, so Try again keeps its target.
        if let asked = guideAskedWindow, !guide.isEmpty {
            await loadGuide(reset: true, keepVisible: true, day: asked)
            return
        }
        // Review of 386 (medium): a load started while the version answer was awaited (Jump to…'s day) is newer than this
        // pass: its paging is never cancelled for the day this pass was about.
        let generation = guideGeneration
        if !cut, await tryMarkFreshByVersion() { return }
        guard generation == guideGeneration, !guideBusy, !guidePaging else { return }
        await loadGuide(reset: true, keepVisible: true, swap: true, day: shownDay)
    }

    /// The day a guide loaded again in place is for: the later day on screen (#643: it went to today under the viewer), else
    /// today's as it is now.
    private var shownDay: Date { window > Date() ? window : GuideNavigation.rounded(Date()).addingTimeInterval(-GuideNavigation.leadIn) }

    /// #640: a load that stopped part-way carries on from the page that failed. Its cursor is a place in one answer, so rows
    /// from a guide that has changed since, or from hours ago, are loaded again whole, behind the ones on screen.
    private func resumeStoppedGuide() async {
        let generation = guideGeneration
        let version = try? await client.guideVersion()
        guard generation == guideGeneration, !guideBusy, !guidePaging, guideHasMore else { return }
        let age = Date().timeIntervalSince(stagedLoadedAt ?? guideLoadedAt ?? .distantPast)
        if version == nil ? age < 3600 : version == loadingVersion && age < Self.staleAfter {
            await loadGuide(reset: false)
        } else {
            await loadGuide(reset: true, keepVisible: true, swap: true, day: shownDay)
        }
    }

    package func guideChannel(id: String) -> GuideChannel? {
        guideStore.channel(id: id)
    }
    /// The channel's programmes as the player needs them: what is on now, whatever day the Guide shows (#639).
    package func programmes(for channel: Channel) -> [GuideProgramme] {
        guideRow(id: channel.id, identityKey: channel.identityKey).map { programmesNow(on: $0, of: channel) }
            ?? channel.stableId.flatMap { _ in todays(channel.identityKey) } ?? []
    }
    /// #639: the row's own programmes, or today's while the rows are a later day's and the row is `channel`'s by stable id.
    /// Without one a channel is its place in the playlist, which may be another channel's in the later guide.
    package func programmesNow(on row: GuideChannel, of channel: Channel) -> [GuideProgramme] {
        guard channel.stableId != nil else { return window > Date() ? [] : row.programmes }
        return todays(channel.identityKey) ?? row.programmes
    }

    // MARK: Today, while the rows are a later day's (#639)

    private func todays(_ identity: String) -> [GuideProgramme]? {
        guard let today, window > Date() else { return nil }
        return today.programmes[identity]
    }

    /// `day`'s rows are about to replace the ones on screen. When it starts later than now, what those have is kept (from one
    /// later day to another, what was kept already stays); a day that covers now needs nothing kept.
    private func keepToday(before day: Date) {
        let now = Date()
        guard day > now else { today = nil; return }
        guard window <= now else { return }
        today = Today(programmes: Dictionary(guide.map { ($0.identityKey, $0.programmes) }, uniquingKeysWith: { $0.isEmpty ? $1 : $0 }),
                      until: guideLoadedUntil, version: rowsVersion, loadedAt: guideLoadedAt ?? .distantPast,
                      whole: rowsWhole)
    }

    /// Today's programmes are to be read again: not every channel's, soon at their end, older than a changed guide the later
    /// day came from, or as old as a guide on screen may get.
    private func todayIsDue(maxAge: TimeInterval = GuideData.staleAfter) -> Bool {
        let now = Date()
        guard window > now, !guide.isEmpty else { return false }
        guard let today else { return true }
        return !today.whole || today.until < now.addingTimeInterval(Self.staleAfter)
            || (today.loadedAt < guideLoadedAt ?? .distantPast && today.version != rowsVersion)
            || now.timeIntervalSince(today.loadedAt) > maxAge
    }

    /// Reads today's programmes beside the later day on screen, which stays as it is. A jump or a reload meanwhile takes over;
    /// a failure leaves what was known, and a later pass carries on from the page that failed.
    private func refreshToday() async {
        let generation = guideGeneration
        guard todayReading != generation, Date() >= todayRetryAt else { return }
        todayReading = generation
        defer { if todayReading == generation { todayReading = nil } }
        let version = try? await client.guideVersion()
        guard generation == guideGeneration, !isRetired else { return }
        if let known = today, known.whole, version != nil, known.version == version, known.until > Date().addingTimeInterval(Self.staleAfter) {
            today?.loadedAt = Date()
            return
        }
        // Only the same guide's, and asked for lately: a cursor is a place in that one answer.
        var read = todayRead.flatMap { version != nil && $0.version == version && $0.asked > Date().addingTimeInterval(-3600) ? $0 : nil } ?? TodayRead(version: version)
        todayRead = nil
        let end = read.start.addingTimeInterval(GuideNavigation.loadedDuration)
        repeat {
            var query = [URLQueryItem(name: "start", value: String(Int64(read.start.timeIntervalSince1970 * 1000))),
                         URLQueryItem(name: "end", value: String(Int64(end.timeIntervalSince1970 * 1000))),
                         URLQueryItem(name: "limit", value: "500")]
            if let cursor = read.cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page = try? await requestGuidePage(query, generation: generation).page
            guard !isRetired else { return }
            guard let page, generation == guideGeneration else {
                if read.cursor != nil { todayRead = read }
                if generation == guideGeneration { todayRetryAt = Date().addingTimeInterval(Self.todayRetry) }
                return
            }
            for row in page.channels where row.stableId != nil && read.programmes[row.identityKey]?.isEmpty ?? true {
                read.programmes[row.identityKey] = row.programmes
            }
            read.cursor = page.nextCursor
        } while read.cursor != nil
        today = Today(programmes: read.programmes, until: end, version: version, loadedAt: read.asked, whole: true)
    }

    package func asChannel(_ channel: GuideChannel) -> Channel {
        Channel(rawID: channel.rawID, sourceId: channel.sourceId, name: channel.name,
            logo: logo(for: channel), category: channel.category, now: nil, next: nil, stableId: channel.stableId,
            number: number(for: channel), measured: channel.measured?.known)
    }
    /// #372: the player's channels from guide rows (channel up and down, its list): the rows in their
    /// order, without the divider channels the Guide draws as section headings (rows of the loaded guide, by id).
    package func playableChannels(_ rows: [GuideChannel]) -> [Channel] {
        let headings = guideHeadingIDs
        return rows.filter { !headings.contains($0.id) }.map(asChannel)
    }

    /// #372: the loaded guide's divider channels (section headings), by id; found once per change of the guide.
    package var guideHeadingIDs: Set<String> { guideStore.headingIDs }

    package func isGuideHeading(id: String) -> Bool { guideHeadingIDs.contains(id) }
    /// #646: for a channel that is not a row of this guide: by its own identity (`ChannelSet`).
    package var guideHeadings: ChannelSet { guideStore.headingChannels }
    // C-A: the channel's number, a label only.
    package func number(for channel: GuideChannel) -> Int? { channel.number }
    // C-G: the guide marks a channel unreliable from its `health`.
    package func isFlaky(_ channel: GuideChannel) -> Bool { channel.health == "flaky" }
    // C-X (#265, Mark 9 Nov 2026): a channel's picture quality, with `channelQuality` (an older server, or a stale
    // cache, has none). The record page shows any label; the guide's channel column only the two that tell you
    // something (`guideQuality`): UHD, and SD as a warning. Plain HD is nearly every channel, so it shows nothing.
    package func quality(of channel: GuideChannel) -> SportQuality? {
        client.info?.features.channelQuality == true ? SportQuality(label: channel.quality) : nil
    }
    package func guideQuality(of channel: GuideChannel) -> SportQuality? {
        quality(of: channel).flatMap { $0 == .uhd || $0 == .sd ? $0 : nil }
    }
    /// D-67 (#265): a channel's measured quality: its own, else its guide row's; nil when the server has not measured it.
    package func measured(for channel: Channel) -> MeasuredQuality? {
        channel.measured?.known ?? guideRow(id: channel.id, identityKey: channel.identityKey)?.measured?.known
    }
    // The row's own logo, or nil when it has none.
    package func logo(for channel: GuideChannel) -> String? { logo(current: channel.logo) }
    package func logo(for channel: Channel) -> String? { logo(current: channel.logo) }
    private func logo(current: String?) -> String? {
        guard let current = current?.trimmingCharacters(in: .whitespacesAndNewlines), !current.isEmpty else { return nil }
        return current
    }

    // MARK: Page state (#280)

    /// What the TV Guide shows (and Search, which looks through it).
    package var guideState: PageState {
        PageState.guide(channels: guide.count, busy: guideBusy, paging: guideHasMore, failed: guideError != nil,
                        loadedAt: guideLoadedAt)
    }

    /// The guide's row for a channel: by id, else by stable identity (a
    /// playlist reorder changes the id but not the identity).
    /// #646: a channel's own identity decides when it has one: the row at its position may be another channel's by now (a row
    /// without an identity, an older server's, is taken as before).
    package func guideRow(id: String, identityKey: String) -> GuideChannel? {
        let there = guideChannel(id: id)
        if let there, identityKey == id || there.stableId == nil || there.identityKey == identityKey { return there }
        guard identityKey != id else { return nil }
        return guideStore.channel(identityKey: identityKey)
    }

    /// #646: a page's channel as the loaded guide has it now, and its programmes (its own when the guide has no row for it).
    package func guideRow(for channel: GuideChannel) -> GuideChannel? { guideRow(id: channel.id, identityKey: channel.identityKey) }
    package func programmes(of channel: GuideChannel) -> [GuideProgramme] { guideRow(for: channel)?.programmes ?? channel.programmes }
    /// #392: what a channel's card, its page and its Search row list: with a later day in the Guide, today's first (what is on
    /// now and the rest of today), then that day's. The days between are not loaded, so nothing may ask this list what
    /// follows a programme or whether one has gone: that is `programmes(of:near:)`.
    package func schedule(of channel: GuideChannel) -> [GuideProgramme] {
        let shown = programmes(of: channel)
        guard channel.stableId != nil, let today = todays(channel.identityKey) else { return shown }
        // One in both, or running into that day's first, is that day's. An entry days long that began before now is neither.
        let now = Date(), starts = Set(shown.map(\.startTime))
        let first = shown.map(\.start).filter { $0 > now }.min() ?? .distantFuture
        return GuideNavigation.ordered(today.filter { $0.start < window && $0.end <= first && !starts.contains($0.startTime) } + shown)
    }
    /// #392: the stretch of the loaded guide `programme` is in: today's kept list for one from before the later day shown.
    package func programmes(of channel: GuideChannel, near programme: GuideProgramme) -> [GuideProgramme] {
        keptToday(of: channel, at: programme) ?? programmes(of: channel)
    }
    /// Today's programmes when the Guide shows a later day that `programme` comes before and has no part in (nil otherwise).
    package func keptToday(of channel: GuideChannel, at programme: GuideProgramme) -> [GuideProgramme]? {
        let now = Date() // an entry days long that began before now is over every programme of today: only itself is that day's
        guard channel.stableId != nil, programme.start < window, let today = todays(channel.identityKey),
              !programmes(of: channel).contains(where: {
                  $0.startTime == programme.startTime || ($0.start > now && $0.startTime < programme.endTime && programme.startTime < $0.endTime)
              }) else { return nil }
        return today
    }
    package var todayLoadedAt: Date? { today?.loadedAt }

    /// C-AB (server 1025): Settings › TV Guide › Categories and the Guide list card's "Edit categories…".
    package var guideCategoriesEnabled: Bool { client.info?.features.guideCategories == true }
    /// C-AB: the account's categories as Settings › TV Guide › Categories edits them.
    private(set) lazy package var guideCategories = GuideCategoriesModel(client: client)

    #if DEBUG
    /// Fixture/test seam (build 33): the offline guide fixture pre-generates
    /// its own programme data past a single loaded day, with no server to
    /// extend it from — this tells the grid how far that data actually
    /// reaches, exactly what `extendGuideForward()` would otherwise set.
    package func setGuideLoadedUntilForFixture(_ date: Date) { guideLoadedUntil = date }

    /// #280: a guide fixture in one of its states makes no requests (else the empty fixture would try the network).
    private(set) package var fixtureHoldsGuide = false

    /// #280 (`PIGTV_UI_TEST_GUIDE_STATE`): the TV Guide (and Search) in one of its states for the simulator and UI tests:
    /// `loading` (no channels, and none come), `empty` (an answer with no channels), `failed` (the first load failed),
    /// `stale` (the fixture's channels, a refresh failed 25 minutes after they came).
    package func setGuideFixtureState(_ state: String, retryAfter interval: Duration) {
        fixtureHoldsGuide = true
        let past = Date().addingTimeInterval(-25 * 60)
        switch state {
        case "loading":
            guide = []
            guideLoadedAt = nil
            guideBusy = true
        case "empty":
            guide = []
            guideLoadedAt = past
        case "failed":
            guide = []
            guideLoadedAt = nil
            guideError = "fixture"
            guideStore.schedule = RefreshSchedule(after: interval)
        case "stale":
            guideLoadedAt = past
            guideError = "fixture"
        default: break
        }
    }
    #endif
}
