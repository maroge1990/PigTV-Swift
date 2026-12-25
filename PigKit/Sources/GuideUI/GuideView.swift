import Combine
import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import RecordingsUI
import SportCore
import SportUI

/// D-44 (Apple 107): what the long-press menu is open on, and where (window coordinates).
struct GuideMenuTarget {
    let channel: GuideChannel
    let programme: GuideProgramme?
    let subject: ProgrammeMenuSubject
    let anchor: CGRect
}


// Focus identity for every focusable element on the guide screen. Grid cells
// use the channel identity plus a programme start; -1 marks the placeholder
// cell of a channel without EPG data; nil marks the channel tile.
private struct GuideFocus: Hashable {
    let channel: String
    let start: Double?
}

/// maroge1990/PigTV#360 (G1): what changes on every press in the grid, held where GuideView.body does not observe it.
/// GuideView holds it and never reads `focus` in its body, so a focus move or a sideways scroll re-evaluates nothing of
/// the page. Only the Apple TV's panel reads `focus` (`GuideFocusedPanel`).
@MainActor @Observable private final class GuideMoment {
    /// The UIKit grid's focus (it reports it, through `report`). Only the panel may read it: a body that does is
    /// re-evaluated by every focus move.
    private(set) var focus: GuideFocus?
    /// The last one reported, for comparing: the grid may report while SwiftUI updates it, and reading `focus` there would
    /// make the whole grid follow the focus.
    @ObservationIgnored private var reported: GuideFocus?
    /// The committed half-hour the grid shows (not observed: read when it is needed).
    @ObservationIgnored var viewport = GuideNavigation.rounded(Date())
    /// maroge1990/PigTV#393: the time the grid shows at its left edge, as the grid reports it (`shownChanged`): the
    /// committed viewport once the grid is there, short of it while a move waits for data that is slow or failed. The day
    /// chips read this, never `viewport`, which loading keeps reading.
    @ObservationIgnored var shown = GuideNavigation.rounded(Date())
    /// When the Guide was last on screen (#642).
    @ObservationIgnored var seen = Date()
    /// 1.11.1 (item 11): the live left edge of touch's day buttons while the grid scrolls (not the committed viewport: that is written
    /// only by the commit path). Cleared by the commit.
    @ObservationIgnored var stripEdge: Date?

    func report(_ value: GuideFocus?) {
        guard value != reported else { return }
        reported = value
        focus = value
    }
}

/// #360 (G5): the Guide's clock, ticked every 30 s while it is on screen. GuideView holds it without observing it, so a
/// tick re-evaluates only what draws the time: the grid's update (`GuideClockReader`, then only the cells whose drawing
/// changed), the focus strip and the iPhone's On now list.
@MainActor @Observable private final class GuideClock {
    var now = Date()
}

/// Reads the clock for `content`, so its tick re-evaluates `content` alone.
private struct GuideClockReader<Content: View>: View {
    let clock: GuideClock
    @ViewBuilder let content: (Date) -> Content
    var body: some View { content(clock.now) }
}

/// Build 31: the inputs of GuideView's filtered rows.
private struct GuideRowsInput: Equatable {
    /// Guides this large are filtered off the main actor.
    static let offMainThreshold = 3000
    var count: Int
    var first: String?
    var last: String?
    var loadedAt: Date?
    var fromCache: Bool
    var filter: String
    var search: String
    var favourites: [String]
    /// The shown categories' ids and (C-AB) the hidden ones', which All leaves out.
    var categories: [String]
    var hidden: [String]
    // Build 33: channel identity/count alone does not change when a forward
    // extension merges more programmes into existing rows, so this is what
    // tells the memoisation below to recompute `rows` for that.
    var programmesVersion: Int
}

package struct GuideView: View {
    package let app: AppModel
    /// Not observed itself (audit R05): the Guide draws from the guide
    /// store, the favourites and the schedule marks, and from nothing else
    /// BrowseModel holds, so a recordings refresh or a busy flag elsewhere
    /// does not re-render it.
    package let model: BrowseModel
    private let guideStore: GuideStore
    private let library: LibraryStore
    private let marks: ScheduleMarks
    @AppStorage("pigtv.guide.filter") private var filter = "all"
    /// #360 (G1): the focus and the viewport, not observed here (`GuideMoment`).
    @State private var moment = GuideMoment()
    /// #360 (G5): the 30 s clock, not observed here (`GuideClock`).
    @State private var clock = GuideClock()
    private var viewport: Date { moment.viewport }
    // Filtered rows are cached: filtering hundreds of channels inside `body`
    // on every focus change or clock tick is what made scrolling stutter.
    @State private var rows: [GuideChannel] = []
    // Pending coalesced row refresh (R18): rapid category taps and background
    // guide paging each replace this, so only the last one filters 18 000
    // channels and diffs the grid.
    @State private var rowsRefresh: Task<Void, Never>?
    // Set by a category change; the next row refresh (whichever triggered it)
    // also resets the time window and scrolls to the top.
    @State private var filterResetPending = false
    @State private var scrollToTop = 0
    // tvOS: the UIKit grid (GuideGridView, A2.1) is the only grid since
    // build 27. Its focus is `moment.focus` (#360).
    @State private var gridRequest: GuideGridRequest?
    @State private var rowsVersion = 0
    @State private var rowsRevision = GuideGridRevision()
    /// Where the guide `rows` were filtered from begins: a large one is filtered a moment after it loads.
    @State private var rowsWindow = Date.distantPast
    @State private var gridReady = false
    @State private var lastRowsInput: GuideRowsInput?
    // Bumped when the player or a details cover closes (the UIKit grid
    // refocuses its last programme or tile).
    @State private var gridFocusRestore = 0
    @FocusState private var gridHasFocus: Bool
    // tvOS: the header's Now button, where Up from the grid's top row
    // lands (the grid hands focus over through `leaveUp`).
    @FocusState private var headerNowFocused: Bool
    /// C4: the Category button's list card is open over the Guide (it holds focus while it is).
    @State private var categoryListOpen = false
    /// Edit categories… was chosen: Settings opens once the card has gone.
    @State private var editCategoriesPending = false
    #if os(tvOS)
    /// C4: the Category button, where focus returns when its list card closes.
    @FocusState private var categoryButtonFocused: Bool
    #endif
    /// Round 53, F3 B (Codex round 1, M3): the day strip's slot of the committed viewport (its day, or its evening from
    /// 6 pm), so the strip's chosen chip and heading follow the viewport. The viewport itself is not observed (#360 G1);
    /// this changes only when the chosen chip can.
    @State private var stripSlot = GuideDayStrip.slot(of: Date())
    #if os(tvOS)
    /// D-44 (Apple 107): the long-press menu card, open beside a programme (touch and hold opens its card instead).
    @State private var menu: GuideMenuTarget?
    /// #257: the live event whose channels "Watch on…" lists.
    @State private var watchOn: SportEvent?
    /// 1.12.0 (Codex R1 #11 follow-up): the Watch on choice, checked at the press, played once its card has gone.
    @State private var watchOnChosen: (event: SportEvent, channel: SportEventChannel)?
    #endif
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    package init(app: AppModel, model: BrowseModel) {
        self.app = app
        self.model = model
        self.guideStore = model.guideStore
        self.library = model.library
        self.marks = model.marks
    }

    /// The iPhone sideways: the grid under its one band, no header and no tab bar.
    private var slim: Bool {
        #if os(iOS)
        verticalSizeClass == .compact
        #else
        false
        #endif
    }

    /// D-44 (Apple 106): the categories the chosen chip shows (nil: All or Favourites).
    private var filterCategories: [PigBase.Category]? { GuideChips.categories(for: filter, in: app.categories) }
    /// Favourite membership by identity (review F5): a list with the same
    /// count but different channels must still refresh the rows.
    private var favouriteKeys: [String] { model.favourites.map(\.identityKey) }

    package var body: some View {
        let _ = GuidePerf.bodyEvaluated() // #362: counted, never changed
        NavigationStack {
            GeometryReader { geometry in
                #if os(tvOS)
                standardPage(pageState)
                #else
                // 1.9.0 (SPEC-1.9.0): the iPad's own page (the band, the time header and the grid at fixed places).
                if PadIdiom.isPad {
                    padPage(pageState)
                } else {
                    phonePage(pageState, insets: geometry.safeAreaInsets)
                }
                #endif
            }
            #if os(tvOS)
            .overlay {
                if let menu {
                    // Review of 377: the card reads the clock, so the tick after its programme ends takes the RECORD items
                    // away (GuideView.body, which it used to take the time from, no longer runs at a tick). Never earlier
                    // than now: the clock can be up to a tick old when the card opens.
                    GuideClockReader(clock: clock) { tick in
                        let now = max(tick, Date())
                        let _ = Self.noteMenuItems(menu.subject, now: now)
                        ProgrammeMenuOverlay(subject: menu.subject, anchor: menu.anchor, now: now,
                                             actions: ProgrammeMenuActions { await runMenu($0, menu) }, close: closeMenu)
                    }
                }
            }
            #endif
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.clockTickForTesting)) { note in
                if let date = note.object as? Date { clock.now = date }
            }
            #endif
            #if os(tvOS)
            // #257: the channels carrying the live event, best first; choosing one plays it there (checked again at the
            // press). 1.12.0 Codex R1 #11 (S17): each reads as the shared Quality rows, quality over the channel's name.
            // Follow-up: a pop-up card of the ✓-list rows (two text views each), not a system dialog of joined strings;
            // the checked choice plays once the card has gone (a player cannot present over the closing card).
            // 1.12.0 Codex V1 (R1 #11): checked again once the card has gone, and tuned only inside its airing
            // (`AppModel.playWatchOn`): an airing that ends during the close plays nothing.
            .pigPopUp(item: $watchOn, afterClose: {
                guard let chosen = watchOnChosen else { return }
                watchOnChosen = nil
                app.playWatchOn(chosen.event, channel: chosen.channel)
            }) { event in
                GuideWatchOnCard(event: event, choices: WatchOn.choices(event, now: Date()), choose: { choice in
                    if let current = WatchOn.play(event, on: choice.channel, now: Date()) {
                        watchOnChosen = (current, choice.channel)
                    }
                    watchOn = nil
                }, close: { watchOn = nil })
                .pigPopUpPresentation(width: .narrow)
            }
            .closesForOutsidePlay {
                watchOnChosen = nil
                watchOn = nil
            }
            #else
            // The iPhone sideways: the grid gets the height; upright again to reach the other tabs.
            .toolbar(slim ? .hidden : .automatic, for: .tabBar)
            // No empty navigation bar above the header, as on every other tab (it put the Guide's header lower).
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .buttonStyle(GuideFilterStyle())
            // The app's page behind the guide (build 28): tvOS otherwise
            // shows its blurred system backdrop in dark mode.
            .pigTabRootBackdrop() // A19: the canvas is pinned behind the tabs on the TV
            .whileVisible {
                // #362: the speed probe records only while the Guide is on screen (measurement only).
                GuidePerf.guideVisible(true)
                defer { GuidePerf.guideVisible(false) }
                // Back on screen after a while: the clock is stale at once.
                clock.now = Date()
                #if os(tvOS)
                comeBack()
                moment.seen = Date()
                defer { moment.seen = Date() }
                #endif
                // C-AB: another device of the account may have shown, hidden or moved categories meanwhile.
                app.reloadCategoriesIfStale()
                fallBackIfHidden()
                if model.sportEnabled { await model.sport.loadIfStale() }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    clock.now = Date()
                    #if os(tvOS)
                    // The app was asleep with the Guide on screen; left awake, the grid stays where it is.
                    if Date().timeIntervalSince(moment.seen) >= 120 { comeBack(focusGrid: gridHasFocus) }
                    moment.seen = Date()
                    #endif
                    // Audit F6: the long-press menu's Watch on… reads these; at most ~5 minutes old while the Guide is up.
                    if model.sportEnabled { await model.sport.loadIfStale() }
                    #if os(tvOS)
                    // C-AB: a TV left on the Guide picks up another device's change within about a minute.
                    app.reloadCategoriesIfStale()
                    #endif
                }
            }
            .task {
                #if !os(tvOS)
                // The guide always opens at the current half-hour; restoring a
                // later browsing position stranded the grid hours ahead. The Apple TV's: `comeBack`.
                moveViewport(to: GuideNavigation.rounded(Date()))
                #endif
                // Shared with Home (build 28): whichever appears first loads.
                await model.loadInitialGuide()
                // Build 31: not on every appearance, only when stale.
                await model.loadFavouritesIfStale()
                await model.loadRecordingsIfStale()
                // #257: the long-press menu's Watch on… needs the sport events (the Sport tab may not have loaded them).
                if model.sportEnabled { await model.sport.loadIfStale() }
            }
            .onAppear {
                GuidePerf.screenAppeared(rowsShown: gridReady && !rows.isEmpty) // #362
                refreshRows()
                if !gridReady { NextFrame.run { gridReady = true } }
            }
            // Background paging adds 50 channels at a time; refresh at most a
            // few times a second rather than once per page.
            .onChange(of: model.guide.count) {
                // Throttle, not debounce: pages can arrive faster than the
                // interval, and the first page should appear at once.
                if rows.isEmpty { refreshRows() }
                else if rowsRefresh == nil { scheduleRowsRefresh(after: .milliseconds(400)) }
            }
            .onChange(of: favouriteKeys) { refreshRows() }
            // Apple 163: the categories can arrive after the rows (161 loads them in the background); C-AB: they change
            // with the account's choice (Settings › TV Guide › Categories, here or on another device).
            .onChange(of: app.categories) { fallBackIfHidden(); refreshRows() }
            .onChange(of: app.hiddenCategories) { refreshRows() }
            .onChange(of: app.categoriesLoaded) { fallBackIfHidden() }
            .onChange(of: app.categoriesSettled) { fallBackIfHidden() }
            // Every layout (16 Oct): this was on the iPad/tvOS grid only, so the
            // iPhone's On now list ignored a category change until the Guide
            // reappeared. Coalesced (R18); the grid returns to the top row and
            // the live baseline once taps settle.
            .onChange(of: filter) {
                moment.report(nil)
                filterResetPending = true
                scheduleRowsRefresh(after: .milliseconds(250))
            }
            // Build 33: a forward extension merged more programmes in place.
            .onChange(of: model.guideProgrammesVersion) {
                // #640: a jump's later pages, coalesced as the count's are; its first brings the day and is shown at once.
                if model.guidePaging, rowsWindow == model.window, !rows.isEmpty {
                    if rowsRefresh == nil { scheduleRowsRefresh(after: .milliseconds(400)) }
                } else { refreshRows() }
            }
            .onChange(of: !app.hasPlayback) { _, closed in
                if closed, usesGridView { gridFocusRestore += 1; claimGridFocus() }
            }
            #if os(tvOS)
            // 1.12.0 (item 8): the programme and channel cards (and the Record pop-up) are the presenter's covers, no longer
            // pages. One opened from the long-press menu presents as the menu goes, before focus is back in the grid, so on
            // its close UIKit had nothing to return to and focus fell to the tab bar: the grid takes it back, as after the
            // player.
            // #398 item 1: only once the presenter is idle (the close has finished and nothing queued opens next).
            .onChange(of: app.presenter.idle) { _, idle in
                if idle, usesGridView, !app.hasPlayback { gridFocusRestore += 1; claimGridFocus() }
            }
            #endif
            #if os(tvOS)
            .onPlayPauseCommand { backToNow() }
            #endif
            // #179; 1.12.0 (Codex R2 #8): Edit categories… waiting for the list card to close is dropped too.
            .closesForOutsidePlay { editCategoriesPending = false }
            // A tapped alert closes the category list, whichever page hosts it.
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in categoryListOpen = false }
        }
        // #342: without sport the splash lands here, once there are rows to show (or the page has settled on its empty or
        // error state), not on channels the saved chip filters to none while more pages load.
        .splashPageReady("TV Guide", when: PageState.guideSplashReady(pageState, rowsEmpty: rows.isEmpty, favouritesPending:
            filter == "favourites" && model.favourites.isEmpty && !library.favouritesAnswered))
    }

    #if os(tvOS)
    /// The Apple TV's page. No header row (build 2, D2); the band starts at y 140 under the tab bar.
    private func standardPage(_ state: PageState) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Group {
                // #280: the guide failed: the error alone (no strip or chips over nothing).
                if state.failure == nil {
                    staleNotice(state)
                    // C8: the band's two halves: the Category button over the day strip, and the focused programme's panel
                    // (the category line under the tab bar is gone, C4).
                    tvBand
                } else if state.failure == PageWords.favouritesFailed {
                    // #355: only the favourites failed: the band stays, so another category shows the channels.
                    tvBand
                }
            }
            // The menu card and the category list card hold focus while they are open.
            .disabled(menuShown || categoryListOpen)
            if let failure = state.failure { errorPage(failure) } else { gridView(state) }
        }
        // C4: the category list card at the content's top-left (x 80, y 140), the page behind under its scrim. A
        // cover, so focus and Menu stay in it (Codex round 1 on 1.2.0: the tab bar and the page's own actions
        // were reachable around an overlay). 1.12.0 (item 3): the pop-up's cover (`pigPopUp`), so it fades and grows.
        .pigPopUp(isPresented: $categoryListOpen, onDismiss: categoryListClosed) { categoryListCard }
        .pigTabRootTop("guide")
        .padding(.bottom, PigSpacing.s)
    }
    #endif

    /// #280 (R1): retried by the app's next freshness pass (its countdown), or now.
    private func errorPage(_ failure: PageFailure) -> some View {
        ScrollView {
            PigErrorState(failure: failure, retry: {
                if failure == PageWords.favouritesFailed { await model.loadFavourites() } else { await model.retryGuide() }
            }, identifier: "guide.error", schedule: guideStore.schedule)
                .pigStateFillsPage()
        }
    }

    /// #280: what the page shows: the model's state, or E1 when the chosen chip leaves no channels.
    private var pageState: PageState {
        // #342 (Codex sign-off of 325): the paging running now, not the retry cursor: paging stopped on a failure with no
        // rows for the chip is the stale empty state (with Try again), not blank content.
        // #355: the Favourites chip with no favourites because their request failed shows that failure, not "No favourites".
        PageState.guideChip(PageState.guideRows(model.guideState, rowsEmpty: rows.isEmpty, paging: model.guidePagingActive),
                            favouritesChip: filter == "favourites", favouritesEmpty: model.favourites.isEmpty,
                            favouritesFailed: library.favouritesError != nil)
    }

    /// #280 (R1): channels on screen whose refresh (or a later page) failed: they stay, with the slim notice.
    @ViewBuilder
    private func staleNotice(_ state: PageState) -> some View {
        if state.isStale {
            PigStaleNotice(since: state.staleSince, retry: { await model.retryGuide() }, identifier: "guide.stale")
                .padding(.horizontal, PigSpacing.l)
        } else if app.categoriesFailed, state.showsContent || state.showsEmpty {
            PigStaleNotice(since: nil, retry: { await app.retryCategories() }, identifier: "guide.categoriesFailed",
                           text: PageWords.categoriesFailed)
                .padding(.horizontal, PigSpacing.l)
        }
    }

    /// #280 (E1): no channels, no favourites, or none in the chosen category; the filters' one action shows them all.
    private var guideEmpty: some View {
        let words = PageWords.guideEmpty(filter: filter, channels: model.guide.count)
        return PigEmptyState(title: words.title, text: words.text,
                             action: words.showsAll ? PigStateAction(label: PageWords.showAllChannels) { filter = "all" } : nil,
                             identifier: "guide.empty")
    }

    // A4.4, D-44: the iPhone upright shows the "On now" list instead of the
    // grid; sideways (compact height) and the iPad keep the grid.
    private var usesOnNowList: Bool {
        #if os(iOS)
        GuideLayout.usesOnNowList(compactWidth: sizeClass == .compact, compactHeight: verticalSizeClass == .compact)
        #else
        false
        #endif
    }

    @ViewBuilder
    private func onNowList(_ state: PageState) -> some View {
        #if os(iOS)
        if state == .loading {
            OnNowPlaceholder()
        } else if state.showsEmpty {
            ScrollView { guideEmpty.pigStateFillsPage() }
        } else {
            GuideClockReader(clock: clock) { now in
            // #372: a channel list: divider channels (the grid's section headings) are not in it.
            // A hold acts on the programme the card showed, never one worked out again later (Codex, batch 4).
            OnNowList(rows: GuideHeading.playable(rows), model: model, clock: now, play: { play($0) },
                      details: { channel, programme in if let programme { open(channel, programme) } else { openChannel(channel) } },
                      openChannel: { openChannel($0) })
            }
        }
        #endif
    }

    // A2.1: the UIKit grid is the tvOS grid; since build 29 also the iPad's
    // (regular width). The SwiftUI grid was deleted.
    private var usesGridView: Bool { !usesOnNowList }

    // A2.1: the UIKit grid in place of the SwiftUI time header and rows. It
    // draws its own pinned time header. Now sits in the guide header next to
    // Earlier/Later (build 22), where Up from the grid's top row lands.
    /// `across`: a touch page's (the iPad's since 1.9.0): the time across, the channel cell opening the channel card, and
    /// touch and hold opening the programme card (G1, G2); no padding (the page places the grid). nil: the TV's.
    @ViewBuilder
    private func gridView(_ state: PageState, across: TimeInterval? = nil, footRoom: CGFloat = 0) -> some View {
        ZStack(alignment: .topLeading) {
            // Not in the first frame: the shell (header, chips) is built and
            // shown first, then the grid, so the first visit is several short
            // frames instead of one long stall.
            if gridReady {
                // #360 (G5): the clock's reader re-runs only this (the grid's update) at a tick, not GuideView.body.
                GuideClockReader(clock: clock) { now in
                GuideGridView(rows: rows, rowsVersion: rowsVersion, rowsRevision: rowsRevision, model: model, origin: model.window,
                    loadedDuration: model.guideLoadedUntil.timeIntervalSince(model.window), clock: now,
                    scheduled: model.scheduleStatuses, recording: model.recordingChannels,
                    request: gridRequest, resetToken: scrollToTop, focusRestoreToken: gridFocusRestore,
                    menuOpen: menuShown || categoryListOpen,
                    visibleDuration: across, footRoom: footRoom,
                    actions: GuideGridActions(
                        select: { channel, programme in
                            // G1: on now is watched, anything else opens its card (its page before 1.9.0).
                            switch GuideTapRule.tap(programme, now: Date()) {
                            case .watch: play(channel)
                            case .card: open(channel, programme)
                            }
                        },
                        play: { play($0) },
                        // #360 (G1): only the strip observes this; the body is not re-evaluated by a move.
                        focusChanged: { channel, start in
                            let value = GuideFocus(channel: channel, start: start)
                            moment.report(value)
                        },
                        viewportChanged: { setViewport($0) },
                        leaveUp: { headerNowFocused = true },
                        enterFromAbove: { claimGridFocus() },
                        menu: { channel, programme, anchor in
                            if across != nil {
                                // G1: touch and hold opens the programme's card (the channel cell's: the channel card).
                                if let programme { open(channel, programme) } else { openChannel(channel) }
                            } else {
                                #if os(tvOS)
                                openMenu(channel, programme, anchor: anchor)
                                #endif
                            }
                        },
                        openChannel: across == nil ? nil : { openChannel($0) },
                        // 1.11.1 (item 11): touch's day chips follow the grid while it scrolls (the TV passes nil).
                        edgeMoved: across != nil ? { padEdgeMoved($0) } : nil,
                        // #393: the chips follow what the grid shows, not the time it was asked for.
                        shownChanged: { gridShows($0) }))
                }
                    .focused($gridHasFocus)
                    // #280: kept (it is built once) but not drawn while its shape stands in for it.
                    .opacity(state == .loading ? 0 : 1)
            }
            switch state {
            case .loading:
                GuideGridPlaceholder()
            case .empty, .emptyStale:
                ScrollView { guideEmpty.pigStateFillsPage() }
            default:
                EmptyView()
            }
        }
    }

    #if os(tvOS)
    /// C8: the band under the tab bar, two equal halves 140 high: the Category button (C4) over the day strip's one-line
    /// chips (F3 B), and the focused programme's details panel (C10). One focus section, so Down from the tab bar lands on
    /// it and Up from the grid's top row comes back to Now.
    private var tvBand: some View {
        _ = stripSlot // M3: read here so a new slot redraws the strip (what the grid shows is read in the clock reader below)
        return GuideClockReader(clock: clock) { now in
            let chips = GuideDayStrip.chips(now: now)
            // #393: the grid's visible start, not the time a chip asked for (its data may be slow or fail).
            let chosen = GuideDayStrip.chosen(chips, viewport: max(moment.shown, now))
            HStack(alignment: .top, spacing: GuideCategoryMetrics.gap) {
                VStack(alignment: .leading, spacing: GuideCategoryMetrics.gap) {
                    GuideCategoryButton(title: categoryTitle) { setCategoryList(open: true) }
                        .focused($categoryButtonFocused)
                    GuideDayStripView(chips: chips, chosen: chosen,
                                      choose: { chip in
                                          goTo(chip.kind == .now ? Date() : chip.target, focusGrid: chip.kind == .now) // Now: to what is on now; a day keeps the chip
                                      }, nowFocus: $headerNowFocused)
                }
                .frame(width: GuideCategoryMetrics.halfWidth, height: GuideCategoryMetrics.bandHeight, alignment: .topLeading)
                GuideFocusedPanel(moment: moment, guideStore: guideStore, marks: marks, model: model, clock: clock)
            }
            .focusSection()
        }
    }

    /// C4: the Category button's title: the chosen row's name ("All" for All).
    private var categoryTitle: String {
        GuideChips.make(categories: app.categories).first { GuideChips.isSelected($0, filter: filter, in: app.categories) }?.title
            ?? "All"
    }

    /// C4: the list card, in its cover over the Guide.
    private var categoryListCard: some View {
        let chips = GuideChips.make(categories: app.categories)
        return ZStack(alignment: .topLeading) {
            Color.clear
            GuideCategoryListCard(chips: chips,
                                  chosen: chips.first { GuideChips.isSelected($0, filter: filter, in: app.categories) }?.id,
                                  choose: { id in
                                      filter = id
                                      setCategoryList(open: false)
                                  },
                                  // C5: straight to Settings › TV Guide › Categories (no page on the Guide's stack), once
                                  // the card has gone; only where the server keeps the account's categories.
                                  edit: model.guideCategoriesEnabled ? {
                                      editCategoriesPending = true
                                      setCategoryList(open: false)
                                  } : nil,
                                  close: { setCategoryList(open: false) })
                // 1.12.0 (item 3): it grows about its own centre, where it sits.
                .pigPopUpCard(width: .narrow)
                .padding(.leading, GuideCategoryMetrics.cardOrigin.x).padding(.top, GuideCategoryMetrics.cardOrigin.y)
        }
        .ignoresSafeArea()
        // 1.12.0 (item 1): the one pop-up backdrop (S16: the Guide blurred 6 pt under the 15 % scrim), not a clear one.
        .pigPopUpBackground()
    }

    /// The card comes and goes at once (no slide).
    private func setCategoryList(open: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { categoryListOpen = open }
    }

    /// The card has gone: to Settings for Edit categories…, else focus back on the Category button.
    private func categoryListClosed() {
        if editCategoriesPending {
            editCategoriesPending = false
            app.openSettings(.tvGuide)
        } else {
            Task { @MainActor in await Task.yield(); categoryButtonFocused = true }
        }
    }

    /// F3 B: Play/Pause returns to Now.
    private func backToNow() {
        goTo(GuideDayStrip.playPauseTarget(now: Date()))
    }
    #endif

    #if os(iOS)
    // MARK: The iPhone's page (its design spec, sections 3 and 4)

    /// Upright a card for each channel; sideways the grid. The category list comes up over either.
    private func phonePage(_ state: PageState, insets: EdgeInsets) -> some View {
        Group {
            if slim { phoneSideways(state, insets: insets) } else { phoneUpright(state) }
        }
        .pigPopUp(isPresented: $categoryListOpen, afterClose: padCategoryListClosed) {
            PigSheetChoices(title: GuidePhoneWords.category, choices: phoneCategories, identifier: "guide.filter",
                            more: model.guideCategoriesEnabled ? .init(GuidePhoneWords.editCategories) {
                                editCategoriesPending = true
                                categoryListOpen = false
                            } : nil) { choice in
                filter = choice.id
                categoryListOpen = false
            }
            .pigPopUpPresentation(width: .narrow)
        }
        // Turned upright and back, the grid opens at now again (the list is always now).
        .onChange(of: slim) { _, sideways in
            if !sideways {
                gridRequest = nil
                setViewport(GuideNavigation.rounded(Date()))
            }
        }
    }

    private var phoneCategories: [PigSheetChoices.Choice] {
        GuideChips.make(categories: app.categories).map {
            PigSheetChoices.Choice(id: $0.id, title: GuidePhoneWords.category(id: $0.id, title: $0.title),
                                   chosen: GuideChips.isSelected($0, filter: filter, in: app.categories))
        }
    }

    private var phoneCategoryTitle: String { phoneCategories.first { $0.chosen }?.title ?? GuidePhoneWords.all }

    private func phoneUpright(_ state: PageState) -> some View {
        // Turned upright from another day: its programmes are never listed as on now while today's load.
        let list = GuidePhoneList.shows(window: model.window, rows: rowsWindow, now: Date(), stale: state.isStale)
        return VStack(alignment: .leading, spacing: PigSpacing.s) {
            GuideClockReader(clock: clock) { PigPageHeader(title: "TV Guide", subtitle: PigHeaderDate.text($0)) }
            if state.failure == nil || state.failure == PageWords.favouritesFailed {
                if state.failure == nil, list != .failed { staleNotice(state) }
                GuidePhoneCategoryButton(title: phoneCategoryTitle, size: GuidePhoneRowMetrics.title,
                                         height: GuidePhoneRowMetrics.category) { categoryListOpen = true }
                    .padding(.horizontal, GuidePhoneRowMetrics.margin)
            }
            if let failure = state.failure {
                errorPage(failure)
            } else {
                switch list {
                case .channels: onNowList(state)
                case .loading: OnNowPlaceholder()
                case .failed: errorPage(PageWords.guideFailed)
                }
            }
        }
        .pigTabRootTop("guide")
    }

    private func phoneSideways(_ state: PageState, insets: EdgeInsets) -> some View {
        GeometryReader { proxy in
            let layout = GuidePhoneLayout.make(width: proxy.size.width, height: proxy.size.height,
                                               leading: insets.leading, trailing: insets.trailing)
            ZStack(alignment: .topLeading) {
                if state.failure == nil || state.failure == PageWords.favouritesFailed {
                    phoneBand(layout).offset(x: layout.leading, y: GuidePhoneLayout.bandTop)
                }
                Group {
                    if let failure = state.failure {
                        errorPage(failure)
                    } else {
                        gridView(state, across: layout.visibleDuration, footRoom: insets.bottom)
                            .overlay(alignment: .trailing) {
                                LinearGradient(colors: [Color.pigCanvas.opacity(0), Color.pigCanvas], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: layout.trailing)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                    }
                }
                .frame(width: layout.gridWidth, height: layout.gridHeight, alignment: .topLeading)
                .offset(x: layout.leading, y: GuidePhoneLayout.gridTop)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .overlay(alignment: .bottom) { staleNotice(state).padding(.bottom, max(insets.bottom, PigSpacing.s)) }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.sideways")
    }

    private func phoneBand(_ layout: GuidePhoneLayout) -> some View {
        _ = stripSlot // read here so a new slot redraws the band, as the iPad's
        return GuideClockReader(clock: clock) { now in
            let chips = GuidePadDays.chips(now: now)
            GuidePhoneBand(layout: layout, category: phoneCategoryTitle, chips: chips,
                           lit: GuidePadDays.lit(chips, visibleStart: GuidePadDays.visibleStart(edge: moment.stripEdge, committed: moment.shown), now: now),
                           openCategories: { categoryListOpen = true },
                           choose: { chip in goTo(GuidePadDays.target(chip, now: Date()), focusGrid: false) })
        }
    }

    // MARK: The iPad's page (1.9.0, SPEC-1.9.0)

    /// A3 and G1–G4: no header row and no details panel. The pig on the tab line; the one-line band at y 80 (the Category
    /// button, then four day chips); the grid's time header at y 140 and its rows from y 168, panning freely through time
    /// and channels. No Earlier, Later or Search: the chips and the pan move the grid, Search is a tab.
    private func padPage(_ state: PageState) -> some View {
        GeometryReader { proxy in
            let layout = GuidePadLayout.make(width: proxy.size.width, height: proxy.size.height)
            let margin = CGFloat(layout.metrics.margin)
            ZStack(alignment: .topLeading) {
                if state.failure == nil || state.failure == PageWords.favouritesFailed {
                    padBand(layout)
                        .disabled(categoryListOpen)
                        .offset(x: margin, y: CGFloat(GuidePadLayout.bandTop))
                }
                Group {
                    if let failure = state.failure {
                        errorPage(failure)
                    } else if usesOnNowList {
                        // An iPad window as narrow as a phone (Slide Over, a split): the iPhone's On now list.
                        onNowList(state)
                    } else {
                        gridView(state, across: layout.visibleDuration)
                    }
                }
                .frame(width: CGFloat(layout.metrics.contentWidth), height: CGFloat(layout.gridHeight), alignment: .topLeading)
                .offset(x: margin, y: CGFloat(GuidePadLayout.timeTop))
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .overlay(alignment: .bottom) { staleNotice(state).padding(.bottom, margin) }
            // G3: the list card under the Category button, over the dimmed page. A pop-up, so a tap anywhere outside it
            // closes it and nothing else on the page is reached meanwhile. 1.11.1 (item 13): in the pop-up host, over
            // the blurred page.
            .pigPopUp(isPresented: $categoryListOpen, afterClose: padCategoryListClosed) { padCategoryList }
        }
        // The page lays itself out in the window's points (A3: the tab bar floats over its top), as the Sport home.
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) { SportPadPig() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.pad")
    }

    /// G4: the band's chips follow what the grid shows (#393: its reported left edge, not the committed viewport; its slot,
    /// read here so a new one redraws the band) and the clock.
    private func padBand(_ layout: GuidePadLayout) -> some View {
        _ = stripSlot
        return GuideClockReader(clock: clock) { now in
            let chips = GuidePadDays.chips(now: now)
            GuidePadBand(layout: layout, category: padCategoryTitle, chips: chips,
                         lit: GuidePadDays.lit(chips, visibleStart: GuidePadDays.visibleStart(edge: moment.stripEdge, committed: moment.shown), now: now),
                         openCategories: { padSetCategoryList(open: true) },
                         choose: { chip in goTo(GuidePadDays.target(chip, now: Date()), focusGrid: false) })
        }
    }

    /// The Category button's title: the chosen row's name ("All" for All).
    private var padCategoryTitle: String {
        GuideChips.make(categories: app.categories).first { GuideChips.isSelected($0, filter: filter, in: app.categories) }?.title
            ?? "All"
    }

    /// G3: the list card, in its cover over the Guide.
    private var padCategoryList: some View {
        let chips = GuideChips.make(categories: app.categories)
        return GeometryReader { proxy in
            GuidePadCategoryList(layout: GuidePadLayout.make(width: proxy.size.width, height: proxy.size.height),
                                 chips: chips,
                                 chosen: chips.first { GuideChips.isSelected($0, filter: filter, in: app.categories) }?.id,
                                 choose: { id in
                                     filter = id
                                     padSetCategoryList(open: false)
                                 },
                                 // Straight to Settings › TV Guide › Categories once the card has gone; only where the
                                 // server keeps the account's categories.
                                 edit: model.guideCategoriesEnabled ? {
                                     editCategoriesPending = true
                                     padSetCategoryList(open: false)
                                 } : nil,
                                 close: { padSetCategoryList(open: false) })
        }
        .ignoresSafeArea()
    }

    /// The list comes and goes with no slide (1.11.1, item 13: the pop-up host's fade and grow, as every pop-up).
    private func padSetCategoryList(open: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { categoryListOpen = open }
    }

    /// The list has gone: Edit categories… opens Settings › TV Guide › Categories.
    private func padCategoryListClosed() {
        guard editCategoriesPending else { return }
        editCategoriesPending = false
        app.openSettings(.tvGuide)
    }
    #endif

    // Start a channel and hand the player the current row order for channel up/down (#372: without the section headings).
    private func play(_ channel: GuideChannel) {
        app.zapList = model.playableChannels(rows)
        app.beginPlayback(asChannel(channel), origin: "guide")
    }
    private func asChannel(_ channel: GuideChannel) -> Channel {
        Channel(rawID: channel.rawID, sourceId: channel.sourceId, name: channel.name,
            logo: model.logo(for: channel), category: channel.category, now: nil, next: nil, stableId: channel.stableId,
            number: model.number(for: channel), measured: channel.measured?.known)
    }
    private func scheduleRowsRefresh(after delay: Duration) {
        // Work under way (a row build) is cancelled here: its inputs are forgotten, so the refresh below builds them
        // again even when nothing else changed (Codex round 2 on 1.2.0: a fallback to All left the old rows).
        if rowsRefresh != nil { lastRowsInput = nil }
        rowsRefresh?.cancel()
        rowsRefresh = Task { @MainActor in
            do { try await Task.sleep(for: delay) } catch { return }
            refreshRows()
        }
    }
    /// Build 31: what the rows depend on. Appearing again with the same
    /// inputs does not refilter (it used to on every tab switch).
    private var rowsInput: GuideRowsInput {
        GuideRowsInput(count: model.guide.count, first: model.guide.first?.id, last: model.guide.last?.id,
                       loadedAt: model.guideLoadedAt, fromCache: model.fromCache, filter: filter, search: "",
                       favourites: model.favourites.map { "\($0.identityKey)|\($0.id)" }, categories: app.categories.map(\.id),
                       hidden: app.hiddenCategories.map(\.id),
                       programmesVersion: model.guideProgrammesVersion)
    }

    /// C-AB: a stored filter naming a category the account no longer shows (hidden here or on another device, or gone)
    /// falls back to All once the categories are known.
    private func fallBackIfHidden() {
        // Only on a list the server confirmed: a hide it refuses must not leave the Guide on All.
        let next = GuideCategoryList.filter(filter, shown: app.categories, loaded: app.categoriesLoaded && app.categoriesSettled)
        if next != filter { filter = next }
    }

    private func refreshRows(force: Bool = false) {
        if filterResetPending {
            filterResetPending = false
            moveViewport(to: GuideNavigation.rounded(Date()))
            scrollToTop += 1
        }
        let input = rowsInput
        // The same inputs leave a filtering already under way for them running (Codex round 1 on 1.2.0: a hide changes
        // two observed lists, and the second call cancelled the first's work on a large guide).
        guard force || input != lastRowsInput else { return }
        rowsRefresh?.cancel()
        rowsRefresh = nil
        lastRowsInput = input
        // Favourites match on the stable identity, and a cross-listed channel
        // is shown once in the Favourites filter (server 0097 semantics).
        let guide = model.guide
        let window = model.window
        let revision = GuideGridRevision(programmes: model.guideProgrammesVersion, loadedAt: model.guideLoadedAt)
        let categories = filterCategories
        // D-44 (Apple 110): Search is its own page now; the rows are no longer filtered by channel name.
        let search = ""
        let onlyFavourites = filter == "favourites"
        let favourites = ChannelSet(model.favourites)
        // C-AB: All leaves the account's hidden categories out (Favourites and a chosen category do not).
        let hidden = app.hiddenCategories
        // Small guides (and the very first rows) are filtered at once; a large
        // guide is filtered off the main actor and published when done, unless
        // newer inputs arrived meanwhile.
        if rows.isEmpty || guide.count < GuideRowsInput.offMainThreshold {
            rows = GuideRowFilter.rows(from: guide, categories: categories, search: search,
                                       onlyFavourites: onlyFavourites, favourites: favourites, hidden: hidden)
            rowsWindow = window
            rowsRevision = revision
            rowsVersion += 1
            return
        }
        rowsRefresh = Task { @MainActor in
            let filtered = await Task.detached(priority: .userInitiated) {
                GuideRowFilter.rows(from: guide, categories: categories, search: search,
                                    onlyFavourites: onlyFavourites, favourites: favourites, hidden: hidden)
            }.value
            guard !Task.isCancelled, lastRowsInput == input else { return }
            rowsRefresh = nil
            rows = filtered
            rowsWindow = window
            rowsRevision = revision
            rowsVersion += 1
            if rowsInput != input { scheduleRowsRefresh(after: .milliseconds(400)) } // a page that came meanwhile
        }
    }
    /// `focusGrid`: Now moves focus into the new guide's grid;
    /// Earlier/Later leave it on the header button so repeated presses work
    /// (Down then enters the grid where the focus engine chooses).
    private func goTo(_ date: Date, focusGrid: Bool = true) {
        // The UIKit grid owns its focus and position; it only needs the time.
        gridRequest = GuideGridRequest(viewport: GuideNavigation.rounded(date), focus: focusGrid)
        if focusGrid { claimGridFocus() }
        setViewport(GuideNavigation.rounded(date))
    }
    #if os(tvOS)
    /// #642: the Guide is on screen again (its tab, or the player closed over it). The grid keeps its place, so one left
    /// for long would show programmes from hours ago; the focus goes along (`refocusTarget`).
    private func comeBack(focusGrid: Bool = false) {
        var seen = moment.seen
        #if DEBUG
        if let hours = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GUIDE_AWAY"].flatMap(Double.init) { seen -= hours * 3600 }
        #endif
        // A day asked for whose programmes have not come counts as shown.
        let now = Date()
        let shown = moment.viewport == GuideNavigation.rounded(now) ? moment.shown : moment.viewport
        if GuideReturn.atNow(shown: shown, seen: seen, now: now) { goTo(Date(), focusGrid: focusGrid) }
    }
    #endif
    // Move the visible window; as it approaches the end of the loaded data,
    // extend it forward in the background (no reload, nothing blanks); only
    // a genuine jump outside the loaded range (a day chip) still reloads, and
    // keeps the grid visible while it does.
    private func setViewport(_ date: Date) {
        moveViewport(to: date)
        if GuideNavigation.needsExtension(viewport: viewport, loadedUntil: model.guideLoadedUntil) {
            Task { await model.extendGuideForward() }
        }
        // Codex review of 1.18.1 (high, #393): the day is asked for, not set: `window`, its loaded edge and the rows change
        // together when its first page arrives, so the grid (and the chip that follows it) never moves onto a day whose
        // programmes have not come. A day already asked for is not asked again.
        let asked = model.guideAskedWindow
        let from = asked ?? model.window
        let until = asked.map { $0.addingTimeInterval(GuideNavigation.loadedDuration) } ?? model.guideLoadedUntil
        if GuideNavigation.needsReload(viewport: viewport, loadedFrom: from, until: until) {
            let day = viewport.addingTimeInterval(-GuideNavigation.leadIn)
            Task { await model.loadGuide(keepVisible: true, day: day) }
        }
    }
    /// 1.11.1 (item 11): mid-scroll, the strip alone follows the left edge: only when its slot (so its lit chip) changes,
    /// and without the day loading or Earlier/Later checks (those wait for the committed viewport).
    private func padEdgeMoved(_ date: Date) {
        let slot = GuideDayStrip.slot(of: date)
        guard slot != stripSlot else { return }
        moment.stripEdge = date
        stripSlot = slot
    }
    /// #360 (G1): the viewport changes without re-evaluating the page; only a new slot redraws the day buttons.
    private func moveViewport(to date: Date) {
        moment.viewport = date
        moment.stripEdge = nil // 1.11.1 (item 11): what the grid shows takes the strip back
        // #393: the day buttons wait for the grid to say what it shows (`gridShows`); a time asked for is
        // not yet one shown. Without the grid (the On now list) nothing reports, so the viewport stands in.
        if !usesGridView { moment.shown = date }
        followShown()
    }
    /// #393: the grid reports the time at its left edge once it has moved (or stopped short of a time whose data has not
    /// arrived): the chosen chip follows this.
    private func gridShows(_ date: Date) {
        moment.shown = date
        followShown()
    }
    /// #393: the chosen chip's slot, from what the grid shows (touch's live edge mid-scroll).
    private func followShown() {
        #if os(tvOS)
        let slot = GuideDayStrip.slot(of: moment.shown)
        #else
        let slot = GuideDayStrip.slot(of: GuidePadDays.visibleStart(edge: moment.stripEdge, committed: moment.shown))
        #endif
        guard slot != stripSlot else { return }
        stripSlot = slot
        GuidePerf.dayChanged() // #362: the one body evaluation a move may cause (the day buttons)
    }
    /// Moves SwiftUI focus into the UIKit grid; the grid then focuses the
    /// cell it chose (its pending focus). UIKit's own focus requests are
    /// refused while a SwiftUI control holds focus. #49 (Apple 110): once,
    /// with no timed retries: the Guide's pages are pushed, not covers, so
    /// nothing is still dismissing when this runs.
    private func claimGridFocus() {
        // Touch (iPad) has no focus to move.
        #if os(tvOS)
        gridHasFocus = true
        #endif
    }
    // MARK: Cards

    /// Opens a programme's card, a pop-up (on the TV Menu closes it and focus is back on the programme).
    private func open(_ channel: GuideChannel, _ programme: GuideProgramme) {
        // A Watch from the card plays in the grid's order (channel up and down), as a Watch from the grid does.
        app.zapList = model.playableChannels(rows)
        app.presenter.present(.programmeCard(channel, programme, origin: "guide"))
    }

    /// Opens a channel's card: what is on it from now on, Watch live and Favourite.
    private func openChannel(_ channel: GuideChannel) {
        app.zapList = model.playableChannels(rows)
        app.presenter.present(.channelCard(channel, origin: "guide"))
    }

    // MARK: The long-press menu (D-44, Apple 107)

    #if DEBUG
    /// Tests: the Guide's clock ticks to the posted date (the notification's object), as its 30 s timer does.
    package static let clockTickForTesting = Notification.Name("au.markrogers.PigTV.guideClockTickForTesting")
    /// Tests: the items the open menu card was last drawn with.
    package static var menuItemsForTesting: [ProgrammeMenuItem]?
    #endif

    /// Whether a chosen `item` may run at `now`, against `subject` rebuilt at the moment of choosing. A RECORD item runs
    /// only while the programme has not ended AND the rebuilt menu still offers an enabled item of the same kind (its
    /// `id`: never its status words or title, so "Recording scheduled" turning into "Recording now" still runs Change
    /// recording, while Record this / Record every are refused once a cancellation is under way or the programme has
    /// been scheduled meanwhile; Codex sign-offs of 380 and 381). The others always run.
    package static func stillOffered(_ item: ProgrammeMenuItem, _ subject: ProgrammeMenuSubject, now: Date) -> Bool {
        guard item.isRecordSection else { return true }
        guard let programme = subject.programme, programme.end > now else { return false }
        return ProgrammeMenu.items(subject, now: now).contains { $0.id == item.id && $0.isAvailable }
    }

    /// What the viewer is told when a RECORD item is refused while its programme is still on: the words its own failure
    /// would use (shown in the card's error line), or the cancellation's when one is under way.
    package static func refusal(_ item: ProgrammeMenuItem, _ subject: ProgrammeMenuSubject) -> String? {
        if subject.cancelling { return PageWords.cancellingEarlierText }
        switch item {
        case .recordThis: return "The recording could not be scheduled."
        case .recordEvery: return "The rule could not be added."
        case .changeRecording: return RecordPlan.goneText // #363: its booking has gone
        default: return nil
        }
    }

    #if os(tvOS)
    /// The items the menu card is drawn with at `now` (kept for the tests in DEBUG).
    private static func noteMenuItems(_ subject: ProgrammeMenuSubject, now: Date) {
        #if DEBUG
        menuItemsForTesting = ProgrammeMenu.items(subject, now: now)
        #endif
    }
    #endif

    /// The menu card is open (the Apple TV's).
    private var menuShown: Bool {
        #if os(tvOS)
        menu != nil
        #else
        false
        #endif
    }

    #if os(tvOS)
    private func menuSubject(_ channel: GuideChannel, _ programme: GuideProgramme?) -> ProgrammeMenuSubject {
        ProgrammeMenuSubject(channelName: channel.name, programme: programme,
                             // 1.12.0 (Codex R1 #2): a schedule whose cancel this device holds by its open Undo offers
                             // Record this programme (`runMenu`, through `BrowseModel.record`), never Cancelling….
                             recordingStatus: programme.flatMap { model.changeableSchedule(channel: channel, programme: $0)?.statusWord },
                             canWatchFromStart: programme.flatMap { model.recordingInProgress(channel: channel, programme: $0) } != nil,
                             isFavourite: model.isFavourite(asChannel(channel)),
                             watchOnChannels: liveEvent(channel, programme).map { WatchOn.onAir($0, now: Date()).channels.count } ?? 0,
                             cancelling: programme.map { model.cancellingEarlier(gameId: nil, channel: channel,
                                                                                 start: $0.startTime, end: $0.endTime,
                                                                                 exceptHeld: true) } ?? false)
    }

    /// #257: the live sport event this programme is, when the server has sport events (several channels may carry it).
    private func liveEvent(_ channel: GuideChannel, _ programme: GuideProgramme?) -> SportEvent? {
        guard model.sportEnabled, let programme else { return nil }
        return WatchOn.event(in: model.sport.events, sourceId: channel.sourceId, rawID: channel.rawID,
                             stableId: channel.stableId, programme: programme, now: Date())
    }

    private func openMenu(_ channel: GuideChannel, _ programme: GuideProgramme?, anchor: CGRect) {
        withAnimation(PigMotion.standard) {
            menu = GuideMenuTarget(channel: channel, programme: programme, subject: menuSubject(channel, programme), anchor: anchor)
        }
    }

    /// Closes the card; focus goes back to the programme it was opened on (the grid takes focus again once its cells
    /// can: `menuOpen` false, then the restore token).
    private func closeMenu() {
        guard menu != nil else { return }
        withAnimation(PigMotion.standard) { menu = nil }
        gridFocusRestore += 1
        gridHasFocus = true
    }

    /// What a menu item does on the Guide: the card stays (with the error to show, if any), or it closes and then the
    /// item's next step runs.
    /// 1.12.0 (Codex V1, R2 #11): the card closes itself (`ProgrammeMenuOverlay`: on the TV the shared close plays first,
    /// the fade and shrink to 97 %), then the next step (a page, a pop-up) runs. Before, the Guide let the card go at once
    /// and it only faded out (an opacity removal) while the next step opened.
    private func runMenu(_ item: ProgrammeMenuItem, _ target: GuideMenuTarget) async -> ProgrammeMenuOutcome {
        let channel = target.channel
        // Review of 377 and the sign-offs of 380/381: a RECORD item is checked against the menu as it would be built now
        // (the TV card's subject is the one it opened with). After its programme's end it does nothing (the card is
        // redrawn at once without it); refused while still on, the card is redrawn with the current items and says why
        let now = max(clock.now, Date())
        let current = menuSubject(channel, target.programme)
        guard Self.stillOffered(item, current, now: now) else {
            clock.now = Date()
            guard let programme = target.programme, programme.end > now else { return .stays(error: nil) }
            if menu != nil { menu = GuideMenuTarget(channel: channel, programme: programme, subject: current, anchor: target.anchor) }
            return .stays(error: Self.refusal(item, current))
        }
        switch item {
        case .recordThis:
            guard let programme = target.programme else { return .stays(error: nil) }
            // 1.12.0 (Codex R1 #2): through the record pop-up's own press (`BrowseModel.record`): the scheduled list read
            // at the press, and this device's own cancel held by its open Undo committed (confirmed) before the write.
            let request = model.recordRequest(channel: channel, programme: programme)
            guard let airing = request.airings.first,
                  await model.record(request, airing: airing, before: nil, after: nil) else {
                return .stays(error: model.actionError ?? "The recording could not be scheduled.")
            }
            return .closes {}
        case .changeRecording, .moreOptions:
            // Apple 114: the record page as Change recording (its padding; Cancel recording there, with Undo).
            return .closes {
                if let programme = target.programme { app.presenter.present(.record(model.recordRequest(channel: channel, programme: programme))) }
            }
        case .recordEvery:
            guard let programme = target.programme else { return .stays(error: nil) }
            guard await model.addRule(RuleBody(kind: "series", match: programme.title, sourceId: channel.sourceId,
                                               channelId: channel.rawID, channelName: channel.name, newOnly: true,
                                               stableId: channel.stableId)) else {
                return .stays(error: model.actionError ?? "The rule could not be added.")
            }
            return .closes {}
        case .watchOn:
            let event = liveEvent(channel, target.programme)
            return .closes { watchOn = event }
        case .watchFromStart:
            return .closes {
                if let programme = target.programme, let recording = model.recordingInProgress(channel: channel, programme: programme) {
                    app.presenter.present(.recordingPlayer(recording))
                }
            }
        case .details:
            return .closes { if let programme = target.programme { open(channel, programme) } }
        case .schedule:
            return .closes { openChannel(channel) }
        case .favourite(_, let isFavourite):
            guard await model.setFavourite(asChannel(channel), !isFavourite) else { return .stays(error: "Favourites could not be changed.") }
            return .closes {}
        case .cancelling:
            return .stays(error: nil) // disabled: an earlier recording of this is being cancelled
        }
    }
    #endif

}

#if os(tvOS)
/// Round 53, F2 A: the focused programme's panel, observing the focus alone (as GuideFocusedStrip, #360 G1). Display
/// only: no button, never a focus stop.
private struct GuideFocusedPanel: View {
    let moment: GuideMoment
    let guideStore: GuideStore
    let marks: ScheduleMarks
    let model: BrowseModel
    let clock: GuideClock

    var body: some View {
        let channel = moment.focus.flatMap { model.guideChannel(id: $0.channel) }
        let programme = moment.focus?.start.flatMap { start in channel?.programmes.first { $0.startTime == start } }
        let current = programme == nil ? channel.flatMap { OnNowRow.make(programmes: $0.programmes, now: clock.now).current } : nil
        let shown = programme ?? current
        // M4: this airing's own schedule status, as the grid's cells read it.
        let status = channel.flatMap { c in shown.flatMap { marks.statusByKey[ScheduledRecording.key(channel: c.name, start: $0.startTime)] } }
        let text = GuideStripText.make(channel: channel?.name, number: channel.flatMap { model.number(for: $0) },
                                       programme: shown, status: status, now: clock.now)
        // C10: artwork and story: the programme's image, else the channel's logo on its tile.
        GuideFocusPanel(content: GuidePanelContent.make(channel: channel?.name, number: channel.flatMap { model.number(for: $0) },
                                                        programme: shown, mark: text.mark),
                        image: shown?.image, logo: channel.flatMap { model.logo(for: $0) }, client: model.client,
                        airing: [channel.map { "\($0.id)" }, shown.map { "\($0.startTime)" }].compactMap { $0 }.joined(separator: " "))
    }
}
#endif
