import Combine
import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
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
/// GuideView keeps this in `@State` (a reference: SwiftUI does not subscribe to it there), so a focus move or a sideways
/// scroll re-evaluates nothing of the page. Only the focus strip observes `focus` (`GuideFocusedStrip`), and the header
/// draws the viewport's day from GuideView's own `shownDay`, which changes only when the day does.
@MainActor private final class GuideMoment: ObservableObject {
    /// The UIKit grid's focus (it reports it; nothing here assigns it).
    @Published var focus: GuideFocus?
    /// The committed half-hour the grid shows (not published: read when it is needed, the header's day apart).
    var viewport = GuideNavigation.rounded(Date())
    /// maroge1990/PigTV#393: the time the grid shows at its left edge, as the grid reports it (`shownChanged`): the
    /// committed viewport once the grid is there, short of it while a move waits for data that is slow or failed. The day
    /// chips and the header's day read this, never `viewport`, which loads and Earlier/Later keep reading.
    var shown = GuideNavigation.rounded(Date())
    /// 1.11.1 (item 11): the iPad strip's live left edge while the grid scrolls (not the committed viewport: that is written
    /// only by the commit path). Cleared by the commit.
    var stripEdge: Date?
}

/// #360 (G5): the Guide's clock, ticked every 30 s while it is on screen. GuideView holds it without observing it, so a
/// tick re-evaluates only what draws the time: the grid's update (`GuideClockReader`, then only the cells whose drawing
/// changed), the focus strip and the iPhone's On now list.
@MainActor private final class GuideClock: ObservableObject {
    @Published var now = Date()
}

/// Reads the clock for `content`, so its tick re-evaluates `content` alone.
private struct GuideClockReader<Content: View>: View {
    @ObservedObject var clock: GuideClock
    @ViewBuilder let content: (Date) -> Content
    var body: some View { content(clock.now) }
}

private struct FilterStripMetrics: Equatable {
    var offset: CGFloat = 0
    var viewportWidth: CGFloat = 0
    var contentWidth: CGFloat = 0

    private var maximumOffset: CGFloat { max(0, contentWidth - viewportWidth) }
    private var overflows: Bool { maximumOffset > 1 }
    var fadesLeading: Bool { overflows && offset > 1 }
    var fadesTrailing: Bool { overflows && offset < maximumOffset - 1 }
}

/// The category strip's scroll position, for its edge fades.
private struct FilterStripTracking: ViewModifier {
    @Binding var metrics: FilterStripMetrics

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: FilterStripMetrics.self, of: { geometry in
            FilterStripMetrics(offset: max(0, geometry.contentOffset.x + geometry.contentInsets.leading),
                               viewportWidth: geometry.containerSize.width,
                               contentWidth: geometry.contentSize.width + geometry.contentInsets.leading + geometry.contentInsets.trailing)
        }) { _, metrics in
            self.metrics = metrics
        }
    }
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
    /// The viewport's day, the one part of it the page draws (the header's date): changes only when the day does.
    @State private var shownDay = Calendar.current.startOfDay(for: Date())
    /// #360 (G5): the 30 s clock, not observed here (`GuideClock`).
    @State private var clock = GuideClock()
    #if os(iOS)
    /// Jump to's Show guide (touch only since 1.12.0, Codex R1 #9): the time to show once the Guide is back on screen (the
    /// page has popped).
    @State private var pendingJump: Date?
    /// The tool that opened the Search page, where a pop puts focus back.
    private enum PageTool: Hashable { case search, jump }
    #else
    /// The tool that opened the Search page, where a pop puts focus back.
    private enum PageTool: Hashable { case search }
    #endif
    @FocusState private var pageToolFocus: PageTool?
    /// D-44 (#49, Apple 108): the pages pushed on the Guide's NavigationStack (programme details, …).
    @State private var path: [GuideRoute] = []
    /// #57: what Search opened from the server's answer, for a route the loaded guide cannot resolve (a programme beyond
    /// the loaded hours, a channel not paged in yet).
    @State private var searchFound = SearchFound()
    @State private var filterStripMetrics = FilterStripMetrics()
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
    /// D-44 (Apple 107): the long-press menu card, open beside a programme.
    @State private var menu: GuideMenuTarget?
    /// #257: the live event whose channels "Watch on…" lists.
    @State private var watchOn: SportEvent?
    /// 1.12.0 (Codex R1 #11 follow-up): the Watch on choice, checked at the press, played once its card has gone.
    @State private var watchOnChosen: (event: SportEvent, channel: SportEventChannel)?
    /// #219: what failed in the iPhone's On now menu (the system menu has closed, so it cannot show it).
    @State private var onNowError: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    package init(app: AppModel, model: BrowseModel) {
        self.app = app
        self.model = model
        self.guideStore = model.guideStore
        self.library = model.library
        self.marks = model.marks
    }

    /// iPhone in landscape (compact height): one slim bar replaces the header,
    /// the filters and the details row, and the tab bar hides.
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
        NavigationStack(path: $path) {
            GeometryReader { geometry in
                #if os(tvOS)
                // Never compact on the TV. The reader's first pass has zero
                // size, which read as compact and built the phone menu only to
                // throw it away (part of the first visit's stall).
                standardPage(pageState, compact: false)
                #else
                // 1.9.0 (SPEC-1.9.0): the iPad's own page (the band, the time header and the grid at fixed places).
                if PadIdiom.isPad {
                    padPage(pageState)
                } else {
                    phonePage(pageState, insets: geometry.safeAreaInsets)
                }
                #endif
            }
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
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.clockTickForTesting)) { note in
                if let date = note.object as? Date { clock.now = date }
            }
            #endif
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
            #if os(iOS)
            // Landscape iPhone: the grid gets the height (every control is in
            // the slim bar); rotate to portrait to reach the other tabs.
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
                // C-AB: another device of the account may have shown, hidden or moved categories meanwhile.
                app.reloadCategoriesIfStale()
                fallBackIfHidden()
                if model.sportEnabled { await model.sport.loadIfStale() }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    clock.now = Date()
                    // Audit F6: the long-press menu's Watch on… reads these; at most ~5 minutes old while the Guide is up.
                    if model.sportEnabled { await model.sport.loadIfStale() }
                    #if os(tvOS)
                    // C-AB: a TV left on the Guide picks up another device's change within about a minute.
                    app.reloadCategoriesIfStale()
                    #endif
                }
            }
            .task {
                // The guide always opens at the current half-hour; restoring a
                // later browsing position stranded the grid hours ahead.
                moveViewport(to: GuideNavigation.rounded(Date()))
                #if os(iOS)
                // D-66: unless Jump to on the app-level Search page sent the viewer here for another time (touch only).
                if let jump = app.presenter.guideJump {
                    app.presenter.guideJump = nil
                    goTo(jump)
                }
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
                moment.focus = nil
                filterResetPending = true
                scheduleRowsRefresh(after: .milliseconds(250))
            }
            // Build 33: a forward extension merged more programmes in place.
            .onChange(of: model.guideProgrammesVersion) { refreshRows() }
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
            #if os(iOS)
            // Jump to's Show guide (touch): once the page has popped and the Guide is back on screen, the grid moves there.
            .onAppear {
                guard let date = pendingJump else { return }
                pendingJump = nil
                goTo(date)
            }
            #endif
            .navigationDestination(for: GuideRoute.self) { route in destination(route) }
            #if os(tvOS)
            .onPlayPauseCommand { backToNow() }
            #endif
            // #179; 1.12.0 (Codex R2 #8): Edit categories… waiting for the list card to close is dropped too.
            .closesForOutsidePlay { path = []; closeMenuForOutsidePlay(); editCategoriesPending = false }
        }
        // #342: without sport the splash lands here, once there are rows to show (or the page has settled on its empty or
        // error state), not on channels the saved chip filters to none while more pages load.
        .splashPageReady("TV Guide", when: PageState.guideSplashReady(pageState, rowsEmpty: rows.isEmpty, favouritesPending:
            filter == "favourites" && model.favourites.isEmpty && !library.favouritesAnswered))
    }

    /// The page on the Apple TV and the iPhone (and the iPad before 1.9.0).
    @ViewBuilder
    private func standardPage(_ state: PageState, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: slim ? PigSpacing.xs : PigSpacing.s) {
            Group {
                if slim {
                    slimBar
                } else {
                    // Build 2 (D2): no header row on the Apple TV; the category line starts at y 140.
                    #if !os(tvOS)
                    header(compact: compact)
                    #endif
                    // #280: the guide failed: the header, then the error (no strip or chips over nothing).
                    if state.failure == nil {
                        staleNotice(state)
                        #if os(tvOS)
                        // C8: the band's two halves: the Category button over the day strip, and the focused
                        // programme's panel (the category line under the tab bar is gone, C4).
                        tvBand
                        #else
                        // D-44 (Apple 106): the slim focus strip, then the chips and the tools, above the grid.
                        if !compact { focusStrip.padding(.horizontal, PigSpacing.l) }
                        filters(compact: compact)
                        #endif
                    } else if state.failure == PageWords.favouritesFailed {
                        // #355: only the favourites failed: the chips stay, so another chip shows the channels.
                        #if os(tvOS)
                        tvBand
                        #else
                        filters(compact: compact)
                        #endif
                    }
                }
            }
            // The menu card and the category list card hold focus while they are open.
            .disabled(menu != nil || categoryListOpen)
            if slim { staleNotice(state) }
            if let failure = state.failure {
                // #280 (R1): retried by the app's next freshness pass (its countdown), or now.
                ScrollView {
                    PigErrorState(failure: failure, retry: {
                        if failure == PageWords.favouritesFailed { await model.loadFavourites() } else { await model.retryGuide() }
                    }, identifier: "guide.error",
                                  schedule: guideStore.schedule)
                        .pigStateFillsPage()
                }
            } else if usesOnNowList {
                // Build 29: the UIKit grid on iPad too (free touch
                // scrolling there); iPhone keeps the On now list.
                onNowList(state)
            } else {
                gridView(state)
            }
        }
        #if os(tvOS)
        // C4: the category list card at the content's top-left (x 80, y 140), the page behind under its scrim. A
        // cover, so focus and Menu stay in it (Codex round 1 on 1.2.0: the tab bar and the page's own actions
        // were reachable around an overlay). 1.12.0 (item 3): the pop-up's cover (`pigPopUp`), so it fades and grows.
        .pigPopUp(isPresented: $categoryListOpen, onDismiss: categoryListClosed) { categoryListCard }
        #endif
        // D2: on the Apple TV the content starts at y 140 under the tab bar. Elsewhere no top inset under the
        // header: it sits at the same corner on every tab (PigPageHeader).
        .pigTabRootTop("guide")
        .padding(.top, slim ? PigSpacing.xs : 0).padding(.bottom, slim ? PigSpacing.xs : PigSpacing.s)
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
                GuideGridView(rows: rows, rowsVersion: rowsVersion, model: model, origin: model.window,
                    loadedDuration: model.guideLoadedUntil.timeIntervalSince(model.window), clock: now,
                    scheduled: model.scheduleStatuses, recording: model.recordingChannels,
                    request: gridRequest, resetToken: scrollToTop, focusRestoreToken: gridFocusRestore,
                    menuOpen: menu != nil || categoryListOpen,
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
                            if moment.focus != value { moment.focus = value }
                        },
                        viewportChanged: { setViewport($0) },
                        leaveUp: { headerNowFocused = true },
                        enterFromAbove: { claimGridFocus() },
                        menu: { channel, programme, anchor in
                            if across != nil {
                                // G1: touch and hold opens the programme's card (the channel cell's: the channel card).
                                if let programme { open(channel, programme) } else { openChannel(channel) }
                            } else {
                                openMenu(channel, programme, anchor: anchor)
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
        .padding(.horizontal, Self.sideInset(touchPage: across != nil))
    }

    /// The Apple TV's safe area is already the page's 80 pt margin (every other page starts there); this added 24 to it.
    private static func sideInset(touchPage: Bool) -> CGFloat {
        #if os(tvOS)
        0
        #else
        touchPage ? 0 : PigSpacing.l
        #endif
    }

    /// The focus strip, which alone observes the focus (#360, G1).
    private var focusStrip: some View {
        GuideFocusedStrip(moment: moment, guideStore: guideStore, marks: marks, model: model, clock: clock,
                          details: { open($0, $1) }, more: { openMenu($0, $1, anchor: $2) })
    }

    #if !os(tvOS)
    private func header(compact: Bool) -> some View {
        // 18 Oct (test team): an iPhone in portrait fitted the regular header, so "Search" kept its text and
        // wrapped onto a second line. Compact widths always take the icon-only header.
        Group {
            if compact {
                phoneHeader
            } else {
                ViewThatFits(in: .horizontal) {
                    regularHeader
                    phoneHeader
                }
            }
        }
    }

    private var regularHeader: some View {
        // D-44 (Apple 106): the tools moved beside the chips (`tools`).
        PigPageHeader(title: "TV Guide",
                      subtitle: PigHeaderDate.text(shownDay))
    }
    #endif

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
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            GuideClockReader(clock: clock) { PigPageHeader(title: "TV Guide", subtitle: PigHeaderDate.text($0)) }
            if state.failure == nil || state.failure == PageWords.favouritesFailed {
                if state.failure == nil { staleNotice(state) }
                GuidePhoneCategoryButton(title: phoneCategoryTitle, size: GuidePhoneRowMetrics.title,
                                         height: GuidePhoneRowMetrics.category) { categoryListOpen = true }
                    .padding(.horizontal, GuidePhoneRowMetrics.margin)
            }
            if let failure = state.failure { errorPage(failure) } else { onNowList(state) }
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

    /// #280 (R1): retried by the app's next freshness pass (its countdown), or now.
    private func errorPage(_ failure: PageFailure) -> some View {
        ScrollView {
            PigErrorState(failure: failure, retry: {
                if failure == PageWords.favouritesFailed { await model.loadFavourites() } else { await model.retryGuide() }
            }, identifier: "guide.error", schedule: guideStore.schedule)
                .pigStateFillsPage()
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

    /// Now, Earlier, Later and Search at the end of the chip row (R5-Guide-TV). Up from the grid's top row
    /// lands on Now (`leaveUp`).
    @ViewBuilder
    private var tools: some View {
        Button { goTo(Date()) } label: { GuideToolLabel(title: "Now", systemImage: "location.fill") }
            .focused($headerNowFocused)
        Button { shift(-GuideNavigation.step) } label: { GuideToolLabel(title: "Earlier", systemImage: "chevron.left") }
        Button { shift(GuideNavigation.step) } label: { GuideToolLabel(title: "Later", systemImage: "chevron.right", trailingIcon: true) }
        Button { path.append(.search) } label: { GuideToolLabel(title: "Search", systemImage: "magnifyingglass") }
            .focused($pageToolFocus, equals: .search)
        #if os(iOS)
        // Codex R1 #9: touch keeps Jump to… (1.12.0 item 11 removed it from the Apple TV only).
        Button { path.append(.jump) } label: { GuideToolLabel(title: "Jump to…", systemImage: "calendar") }
            .focused($pageToolFocus, equals: .jump)
        #endif
    }

    /// Landscape phone: title, date, the category menu and icon-only controls
    /// in a single row.
    private var slimBar: some View {
        HStack(spacing: PigSpacing.s) {
            Text("TV Guide").font(.headline)
            Text(shownDay, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            filterMenu
            Group {
                if usesGridView {
                    Button("Now", systemImage: "location.fill") { goTo(Date()) }
                }
                if !usesOnNowList {
                    Button("Earlier", systemImage: "chevron.left") { shift(-GuideNavigation.step) }
                    Button("Later", systemImage: "chevron.right") { shift(GuideNavigation.step) }
                }
                Button("Search", systemImage: "magnifyingglass") { path.append(.search) }
                #if os(iOS)
                // Codex R1 #9: the landscape iPhone keeps Jump to… (the Apple TV has none, 1.12.0 item 11).
                if !usesOnNowList {
                    Button("Jump to…", systemImage: "calendar") { path.append(.jump) }
                }
                #endif
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            // #280: 44 pt to touch (brand 1.8 §16); `.small` drew them about 28 pt
            .controlSize(.large)
        }
        .padding(.horizontal, PigSpacing.l)
    }

    #if !os(tvOS)
    // Phone layout: icon-only controls so nothing wraps.
    private var phoneHeader: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            // The shared header (16 Oct); the controls go icon-only so nothing wraps.
            PigPageHeader(title: "TV Guide",
                          subtitle: PigHeaderDate.text(shownDay)) {
                // The On now list (A4.4) has no time axis to move.
                if !usesOnNowList {
                    Button("Earlier", systemImage: "chevron.left") { shift(-GuideNavigation.step) }
                    Button("Later", systemImage: "chevron.right") { shift(GuideNavigation.step) }
                }
                Button("Search", systemImage: "magnifyingglass") { path.append(.search) }
                #if os(iOS)
                if !usesOnNowList {
                    Button("Jump to…", systemImage: "calendar") { path.append(.jump) }
                }
                #endif
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
    }
    #endif

    // Filter chips: a strip clipped to the guide's own width with soft edges on
    // large screens; a compact menu on phones where a strip would be endless.
    @ViewBuilder
    private func filters(compact: Bool) -> some View {
        if compact {
            filterMenu.padding(.horizontal, PigSpacing.l)
        } else {
            HStack(spacing: PigSpacing.s) {
            ScrollView(.horizontal) {
                HStack(spacing: PigSpacing.s) {
                    ForEach(GuideChips.make(categories: app.categories)) { chip in
                        filterButton(chip)
                    }
                }.padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.s)
            }
            .scrollIndicators(.hidden)
            .clipped()
            .coordinateSpace(name: "categoryStrip")
            .modifier(FilterStripTracking(metrics: $filterStripMetrics))
            if usesGridView {
                HStack(spacing: PigSpacing.s) { tools }
                    .buttonStyle(GuideFilterStyle())
                    #if os(tvOS)
                    .focusSection()
                    #endif
            }
            }
            .padding(.horizontal, PigSpacing.s)
            .padding(.trailing, PigSpacing.s)
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Category", selection: $filter) {
                ForEach(GuideChips.make(categories: app.categories)) { chip in Text(chip.title).tag(chip.id) }
            }
        } label: {
            Label(filterTitle, systemImage: "line.3.horizontal.decrease.circle")
                .font(.subheadline).lineLimit(1)
        }
    }

    private var filterTitle: String {
        switch filter {
        case "all": return "All channels"
        case "favourites": return "Favourites"
        default: return GuideChips.make(categories: app.categories).first { GuideChips.isSelected($0, filter: filter, in: app.categories) }?.title ?? "All channels"
        }
    }

    private func filterButton(_ chip: GuideChip) -> some View {
        let selected = GuideChips.isSelected(chip, filter: filter, in: app.categories)
        let title = chip.title
        return Button { filter = chip.id } label: {
            // No selection checkmark: the pink tint already marks the current
            // category, and a chip that changed width on every tap relaid the
            // whole strip (and its edge fades) under rapid switching (R18).
            Text(title).font(GuideTypography.body).fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(GuideFilterStyle(selected: selected))
        .modifier(CategoryContentFade(width: filterStripMetrics.viewportWidth,
            leading: filterStripMetrics.fadesLeading, trailing: filterStripMetrics.fadesTrailing))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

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
        let categories = filterCategories
        // D-44 (Apple 110): Search is its own page now; the rows are no longer filtered by channel name.
        let search = ""
        let onlyFavourites = filter == "favourites"
        let keys = Set(model.favourites.map(\.identityKey) + model.favourites.map(\.id))
        // C-AB: All leaves the account's hidden categories out (Favourites and a chosen category do not).
        let hidden = app.hiddenCategories
        // Small guides (and the very first rows) are filtered at once; a large
        // guide is filtered off the main actor and published when done, unless
        // newer inputs arrived meanwhile.
        if rows.isEmpty || guide.count < GuideRowsInput.offMainThreshold {
            rows = GuideRowFilter.rows(from: guide, categories: categories, search: search,
                                       onlyFavourites: onlyFavourites, favouriteKeys: keys, hidden: hidden)
            rowsVersion += 1
            return
        }
        rowsRefresh = Task { @MainActor in
            let filtered = await Task.detached(priority: .userInitiated) {
                GuideRowFilter.rows(from: guide, categories: categories, search: search,
                                    onlyFavourites: onlyFavourites, favouriteKeys: keys, hidden: hidden)
            }.value
            guard !Task.isCancelled, lastRowsInput == input else { return }
            rowsRefresh = nil
            rows = filtered
            rowsVersion += 1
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
    /// #360 (G1): the viewport changes without re-evaluating the page; only a new day redraws the header's date.
    private func moveViewport(to date: Date) {
        moment.viewport = date
        moment.stripEdge = nil // 1.11.1 (item 11): what the grid shows takes the strip back
        // #393: the strip and the header's day wait for the grid to say what it shows (`gridShows`); a time asked for is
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
    /// #393: the chosen chip's slot and the header's day, from what the grid shows (the iPad's live edge mid-scroll).
    private func followShown() {
        #if os(tvOS)
        let slot = GuideDayStrip.slot(of: moment.shown)
        if slot != stripSlot { stripSlot = slot } // M3: the strip's chosen chip and heading follow the grid
        #else
        // 1.9.0 (G4): touch's lit day chip follows the grid the same way.
        let slot = GuideDayStrip.slot(of: GuidePadDays.visibleStart(edge: moment.stripEdge, committed: moment.shown))
        if slot != stripSlot { stripSlot = slot }
        #endif
        let day = Calendar.current.startOfDay(for: moment.shown)
        if day != shownDay {
            shownDay = day
            GuidePerf.dayChanged() // #362: the one body evaluation a move may cause (the header's date)
        }
    }
    private func shift(_ seconds: Double) { goTo(viewport.addingTimeInterval(seconds), focusGrid: false) }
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
    // MARK: Pages (D-44, #49)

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

    /// A page's Watch: back to the grid, then the player (it closes onto the grid).
    private func watchFromPage(_ channel: GuideChannel) {
        path = []
        play(channel)
    }

    @ViewBuilder
    private func destination(_ route: GuideRoute) -> some View {
        switch route {
        case .programme(let id, let start):
            if case let (channel, programme)? = searchFound.programme(id: id, start: start, in: model) {
                ProgrammeDetails(model: model, presenter: app.presenter, channel: channel, programme: programme,
                                 watch: { watchFromPage(channel) }, openSchedule: { openChannel(channel) },
                                 openProgramme: { open(channel, $0) }, pushedFrom: "TV Guide")
            } else {
                missingPage
            }
        case .channel(let id):
            if let channel = searchFound.channel(id: id, in: model) {
                ChannelPageView(model: model, presenter: app.presenter, channel: channel, watch: { watchFromPage(channel) },
                            openProgramme: { open(channel, $0) }, pushedFrom: "TV Guide")
            } else {
                missingPage
            }
        #if os(iOS)
        // Codex R1 #9: touch's Search page keeps Jump to beside it (`.jump`: opened from Jump to…, focus on the day).
        case .search:
            searchPage(jump: false)
        case .jump:
            searchPage(jump: true)
        #else
        case .search:
            GuideSearchPage(model: model,
                            openChannel: { channel in searchFound.keep(channel); openChannel(channel) },
                            openProgramme: { channel, programme in searchFound.keep(channel, programme); open(channel, programme) },
                            pushedFrom: "TV Guide",
                            actions: searchActions)
        #endif
        }
    }

    #if os(iOS)
    private func searchPage(jump: Bool) -> some View {
        // #393: Jump to opens on the day the grid shows, not on a time it was asked for and has not reached.
        GuideSearchPage(model: model, date: moment.shown, canJump: usesGridView, startWithJump: jump,
                        openChannel: { channel in searchFound.keep(channel); openChannel(channel) },
                        openProgramme: { channel, programme in searchFound.keep(channel, programme); open(channel, programme) },
                        showGuide: { date in pendingJump = date; path = [] }, pushedFrom: "TV Guide",
                        actions: searchActions)
    }
    #endif

    /// #57: Search's actions from the Guide: a Watch goes back to the grid first (the player closes onto it).
    private var searchActions: SearchActions {
        var actions = SearchActions.app(app, browse: model)
        actions.watchChannel = { watchFromPage($0) }
        actions.watchGame = { event in
            path = []
            app.playSportEvent(event, origin: "TV Guide")
        }
        return actions
    }

    /// A route whose channel or programme has left the loaded guide (a refresh moved on past it).
    private var missingPage: some View {
        DetailPage(pushedFrom: "TV Guide") {
            Text("This is no longer in the guide.").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
        }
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
    /// would use (shown in the card's error line, or the On now menu's alert), or the cancellation's when one is under way.
    package static func refusal(_ item: ProgrammeMenuItem, _ subject: ProgrammeMenuSubject) -> String? {
        if subject.cancelling { return PageWords.cancellingEarlierText }
        switch item {
        case .recordThis: return "The recording could not be scheduled."
        case .recordEvery: return "The rule could not be added."
        default: return nil
        }
    }

    /// The items the menu card is drawn with at `now` (kept for the tests in DEBUG).
    private static func noteMenuItems(_ subject: ProgrammeMenuSubject, now: Date) {
        #if DEBUG
        menuItemsForTesting = ProgrammeMenu.items(subject, now: now)
        #endif
    }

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
        if usesGridView {
            gridFocusRestore += 1
            #if os(tvOS)
            gridHasFocus = true
            #endif
        }
    }

    /// 1.12.0 (Codex V1, R2 #11): an outside play closes the menu. On the TV the menu hears it itself, plays the shared
    /// close and then lets go (`ProgrammeMenuOverlay`); the iPad lets it go at once, as before.
    private func closeMenuForOutsidePlay() {
        #if !os(tvOS)
        menu = nil
        #endif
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
        // (the On now menu's alert says it).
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
                                               channelId: channel.rawID, channelName: channel.name, newOnly: true)) else {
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

}

/// #360 (G1): the slim focus strip on its own view. It observes the focus (and the guide store and schedule marks it reads),
/// so a focus move redraws this strip alone: a title, a line of detail and a button, not GuideView's page.
private struct GuideFocusedStrip: View {
    @ObservedObject var moment: GuideMoment
    let guideStore: GuideStore
    let marks: ScheduleMarks
    let model: BrowseModel
    /// What the strip says about the tile (on now) and a programme's day moves with the clock.
    @ObservedObject var clock: GuideClock
    let details: (GuideChannel, GuideProgramme) -> Void
    let more: (GuideChannel, GuideProgramme, CGRect) -> Void
    /// iPad: where the strip's More button is (the card opens beside it).
    @State private var moreFrame: CGRect = .zero

    private var focusedChannel: GuideChannel? {
        guard let key = moment.focus else { return nil }
        return model.guideChannel(id: key.channel)
    }
    private var focusedProgramme: GuideProgramme? {
        guard let start = moment.focus?.start else { return nil }
        return focusedChannel?.programmes.first { $0.startTime == start }
    }

    /// What the strip says: the focused programme (or tile) from the loaded guide and the schedule marks.
    private var text: GuideStripText {
        let channel = focusedChannel
        let programme = focusedProgramme
        // M4: this airing's own schedule status, as the grid's cells read it.
        let status = channel.flatMap { c in programme.flatMap { marks.statusByKey[ScheduledRecording.key(channel: c.name, start: $0.startTime)] } }
        return GuideStripText.make(channel: channel?.name, number: channel.flatMap { model.number(for: $0) },
                                   programme: programme,
                                   current: programme == nil ? channel.flatMap { OnNowRow.make(programmes: $0.programmes, now: clock.now).current } : nil,
                                   status: status, now: clock.now)
    }

    var body: some View {
        GuideFocusStrip(text: text) {
            if model.guideHasMore && model.guideError == nil {
                ProgressView()
                Text("\(model.guide.count) of \(model.guideTotal) channels")
                    .font(GuideTypography.small).foregroundStyle(Color.pigSecondary).pigFigures()
            }
            if let programme = focusedProgramme, let channel = focusedChannel {
                Button("Details") { details(channel, programme) }
                .pigSecondaryButton()
                .accessibilityIdentifier("guide.strip.details")
                #if os(iOS)
                // D-44 (Apple 107): touch has no long press on the strip; its … opens the same menu.
                Button { more(channel, programme, moreFrame) } label: {
                    // Rule 27 (D-85): a 44 pt target (it was 28).
                    Image(systemName: "ellipsis").pigTouchTarget()
                }
                .accessibilityLabel("More for this programme")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { moreFrame = $0 }
                #endif
            }
        }
    }
}

#if os(tvOS)
/// Round 53, F2 A: the focused programme's panel, observing the focus alone (as GuideFocusedStrip, #360 G1). Display
/// only: no button, never a focus stop.
private struct GuideFocusedPanel: View {
    @ObservedObject var moment: GuideMoment
    let guideStore: GuideStore
    let marks: ScheduleMarks
    let model: BrowseModel
    @ObservedObject var clock: GuideClock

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

// Fade the rendered chips, not the scrolling/focus container. No coloured
// paint is laid over the page, and clipped chips remain focusable/scrollable.
private struct CategoryContentFade: ViewModifier {
    let width: CGFloat
    let leading: Bool
    let trailing: Bool
    @State private var origin: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("categoryStrip")).minX } action: { origin = $0 }
            .mask(alignment: .leading) {
                if width > 0 {
                    let edge = min(0.5, 36 / width)
                    LinearGradient(stops: [
                        .init(color: leading ? .clear : Color.pigMediaCanvas, location: 0),
                        .init(color: Color.pigMediaCanvas, location: edge),
                        .init(color: Color.pigMediaCanvas, location: 1 - edge),
                        .init(color: trailing ? .clear : Color.pigMediaCanvas, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width)
                    // The focus ring extends 4 pt outside the chip. Fade only
                    // horizontally; keep its top/bottom inside the mask.
                    .padding(.vertical, -PigFocus.clearance)
                    .offset(x: -origin)
                } else { Color.pigMediaCanvas.padding(.vertical, -PigFocus.clearance) }
            }
    }
}
