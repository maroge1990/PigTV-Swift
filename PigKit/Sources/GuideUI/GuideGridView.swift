import SwiftUI
import GuideCore
import PigBase
import PigShared
import PigState
import SportCore
import SportUI

/// A request from GuideView's header (Now, Earlier/Later, Jump to…) to show
/// a time. A new `id` makes it apply again.
struct GuideGridRequest: Equatable {
    var id = UUID()
    var viewport: Date
    /// Now and Jump to… move focus into the grid; Earlier/Later leave it on
    /// their header button (build 22).
    var focus = true
}

import UIKit

// A2.1: the UIKit TV-guide grid (the only tvOS grid since build 27; the
// iPad's too since build 29, with free touch scrolling). One continuous, very
// wide collection view: rows are channels, programmes sit at their times,
// horizontal movement is real contentOffset scrolling, and the collection
// view's own focus engine moves between cells. The navigation rules (column
// reveal, Up/Down time anchor, Left back to live) are GuideGridMath's pure
// functions; this file only wires them to UIKit.
//
// Build 29, iPad (touch): the horizontal offset is not locked. A pan moves
// the grid freely under the finger (a normal UIScrollView pan with
// deceleration and, on the iPad, a directional lock), and there the gesture's end snaps to the
// nearest half hour (`GuideGridMath.snappedOffsetX`); the viewport is
// committed when scrolling stops. The channel column stays pinned and the
// time header follows, exactly as on the TV. Taps: a live programme plays,
// others open their card, the tile its channel's; touch and hold opens the
// programme's card. Focus claims are TV-only.

struct GuideGridActions {
    var select: (GuideChannel, GuideProgramme) -> Void
    var play: (GuideChannel) -> Void
    /// Focus moved to a channel (start nil = tile, -1 = placeholder).
    var focusChanged: (_ channelID: String, _ start: Double?) -> Void
    /// The grid's (half-hour) viewport changed.
    var viewportChanged: (Date) -> Void
    /// Up from the top row: GuideView focuses its header's Now button
    /// (otherwise the focus engine picks whatever lies above, e.g. Details).
    var leaveUp: () -> Void = {}
    /// #377: Down from the day strip, refused by the grid so focus goes to its entry cell (the pending focus):
    /// GuideView moves SwiftUI focus into the grid.
    var enterFromAbove: () -> Void = {}
    /// D-44 (Apple 107): a long press (Select held on the TV, touch and hold on the iPad) on a programme (nil: the
    /// channel tile), with its visible frame in window coordinates: GuideView opens the menu card beside it.
    var menu: (GuideChannel, GuideProgramme?, CGRect) -> Void = { _, _, _ in }
    /// 1.9.0 (iPad, G2): a tap on a channel cell opens the channel card; nil (the TV) plays the channel.
    var openChannel: ((GuideChannel) -> Void)? = nil
    /// 1.11.1 (item 11, touch): the half hour at the left edge changed while the grid is still scrolling, so the day chips
    /// can follow it. nil (the TV): the grid reports only when scrolling stops, and does no work per scroll.
    var edgeMoved: ((Date) -> Void)? = nil
    /// maroge1990/PigTV#393: the time the grid shows at its left edge once a move is made (`GuideGridMath.shownStart`):
    /// the committed viewport, or short of it while the loaded data does not reach it. The day chips follow this, not the
    /// viewport. Reported on a move, a clamp or new data, never per scroll frame.
    var shownChanged: ((Date) -> Void)? = nil
}

struct GuideGridView: UIViewControllerRepresentable {
    let rows: [GuideChannel]
    /// Bumped by GuideView whenever `rows` is recomputed.
    let rowsVersion: Int
    /// The guide `rows` were made from. A large guide is filtered off the main actor, so a page can come between the two:
    /// the model's own revision would keep the older rows' lists for the newer ones (#367). nil: the model's.
    var rowsRevision: GuideGridRevision? = nil
    let model: BrowseModel
    /// Start of the loaded day (BrowseModel.window).
    let origin: Date
    /// Build 33: how much is loaded (BrowseModel.guideLoadedUntil − origin).
    /// Grows as the guide extends forward; the grid only gets wider, never
    /// reloads or moves for this.
    let loadedDuration: TimeInterval
    let clock: Date
    /// Codex review of 465: schedule status by guide key (`BrowseModel.scheduleStatuses`).
    let scheduled: [String: String]
    let recording: Set<String>
    let request: GuideGridRequest?
    /// Bumped on a category change: back to the top row and the live baseline.
    let resetToken: Int
    /// Bumped when the player or a details cover closes: focus returns to
    /// the last focused programme or tile.
    var focusRestoreToken = 0
    /// D-44 (Apple 107): the menu card is open: no cell takes focus, so focus stays in the card.
    var menuOpen = false
    /// Touch: what the timeline shows across (`GuidePadLayout`, `GuidePhoneLayout`); nil keeps two hours.
    var visibleDuration: TimeInterval? = nil
    /// Room under the last row (the iPhone's grid runs behind the home indicator).
    var footRoom: CGFloat = 0
    let actions: GuideGridActions

    func makeUIViewController(context: Context) -> GuideGridViewController {
        GuideGridViewController()
    }

    func updateUIViewController(_ controller: GuideGridViewController, context: Context) {
        controller.update(from: self)
    }
}

final class GuideGridViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let store = GuideGridStore()
    private lazy var layout = GuideGridLayout(store: store)
    private(set) var collectionView: GuideGridCollectionView!

    private var model: BrowseModel?
    private var actions: GuideGridActions?
    private var clock = Date()
    private var scheduled: [String: String] = [:]
    private var recording: Set<String> = []
    private var rowsVersion = Int.min
    private var rowsRevision: GuideGridRevision?
    private var requestID: UUID?
    private var resetToken = Int.min
    private var restoreToken = Int.min
    private var menuOpen = false

    // Navigation state.
    /// The committed (half-hour) viewport: where the grid is or is animating to.
    private var viewport = GuideGridMath.liveBaseline(now: Date())
    /// Up/Down keep this time column (GuideView's `anchor`).
    private var anchor = Date()
    /// #393: the left-edge time last reported (`shownChanged`), and a request (a day chip, Now, Jump to) the loaded data
    /// could not show yet: the grid waits at its clamp and moves on when the data reaches it. Any other move drops it.
    private var lastShown: Date?
    private var pendingJump: Date?
    #if !os(tvOS)
    /// 1.11.1 (item 11): the last half hour reported to the strip mid-scroll, and whether one was (so the commit re-reports
    /// a viewport that ends where it began).
    private var lastEdge: Date?
    private var edgeReported = false
    /// 1.11.1 (item 11): the grid is moving itself (a chip jump, Now, a reset), possibly over a deceleration still running:
    /// no live edge reports and no end-of-deceleration commit until a finger takes over (`scrollViewWillBeginDragging`).
    private var programmaticScroll = false
    #endif
    /// Focused item while focus is inside the grid.
    private var focused: IndexPath?
    /// Last focused channel/programme; survives reloads and focus leaving.
    private var focusIdentity: (channel: String, start: Double?)?
    /// Target of a redirected focus move (Left onto a hidden programme, a
    /// corrected Up/Down move, a restore after reload).
    private var pendingFocus: IndexPath?
    /// #377: a Down from the day strip handed to the entry cell.
    private var entryHandoff = GuideGridMath.EntryHandoff()
    /// Viewport the current focus move should end at (nil: keep).
    private var plannedViewport: Date?
    private var plannedRow: Int?
    private var lastWidth: CGFloat = 0
    private let animator = GuideGridScrollAnimator()
    private let timeHeader = GuideGridTimeHeader()

    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    /// Touch devices scroll freely; the TV moves by whole columns under focus.
    private var touchScrolling: Bool {
        #if os(tvOS)
        false
        #else
        true
        #endif
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Clear over the page's SwiftUI background (`pigPageBackdrop()` in GuideView: opaque canvas plus the
        // corner bloom), so the grid shows the same canvas as every other page. Build 32 had painted it the flat page
        // colour; the SwiftUI background behind it is opaque and fades with the page, so tab switches stay veil-free
        // (see PageBackdrop.swift).
        view.backgroundColor = .clear
        let collectionView = GuideGridCollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.clipsToBounds = true
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.showsVerticalScrollIndicator = false
        collectionView.remembersLastFocusedIndexPath = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "guide.grid"
        collectionView.accessibilityValue = ISO8601DateFormatter().string(from: viewport)
        collectionView.register(GuideGridTileCell.self, forCellWithReuseIdentifier: GuideGridTileCell.reuseID)
        collectionView.register(GuideGridProgrammeCell.self, forCellWithReuseIdentifier: GuideGridProgrammeCell.reuseID)
        collectionView.register(GuideGridHeadingCell.self, forCellWithReuseIdentifier: GuideGridHeadingCell.reuseID)
        if touchScrolling {
            collectionView.locksX = false
            // The iPhone's drags freely in every direction (its design spec, section 4).
            collectionView.isDirectionalLockEnabled = PadIdiom.isPad
            collectionView.showsVerticalScrollIndicator = true
        }
        view.addSubview(timeHeader)
        view.addSubview(collectionView)
        self.collectionView = collectionView
        animator.collectionView = collectionView
        animator.onFrame = { [weak self] in self?.animationFrame() }
        // Codex review of 1.18.1 (medium, #393): what the grid shows is told once a move has got there.
        animator.onFinish = { [weak self] in self?.reportShown() }
        // D-44 (Apple 107): the long-press menu is PigTV's card, not the system context menu: Select held on the TV,
        // touch and hold on the iPad. Recognising it cancels the press, so the cell is not also selected.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        #if os(tvOS)
        press.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        #endif
        press.minimumPressDuration = 0.5
        collectionView.addGestureRecognizer(press)
    }

    @objc private func longPressed(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let actions else { return }
        #if os(tvOS)
        guard let indexPath = focused else { return }
        #else
        guard let indexPath = collectionView.indexPathForItem(at: recognizer.location(in: collectionView)) else { return }
        #endif
        guard store.rows.indices.contains(indexPath.section), !store.isHeading(indexPath.section), // #372
              let attributes = collectionView.layoutAttributesForItem(at: indexPath) else { return }
        let visible = attributes.frame.intersection(collectionView.bounds)
        let frame = collectionView.convert(visible.isNull ? attributes.frame : visible, to: nil)
        actions.menu(store.rows[indexPath.section], indexPath.item == 0 ? nil : programme(indexPath), frame)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Time header on top; the rows scroll beneath it, never under it.
        let m = layout.metrics
        let bounds = view.bounds
        collectionView.frame = CGRect(x: 0, y: m.headerHeight, width: bounds.width,
                                      height: max(0, bounds.height - m.headerHeight))
        let edge = m.channelWidth + m.inset
        timeHeader.frame = CGRect(x: edge, y: 0, width: max(0, bounds.width - edge), height: m.headerHeight)
        guard bounds.width != lastWidth else { return }
        lastWidth = bounds.width
        layout.invalidateLayout()
        collectionView.layoutIfNeeded()
        rebuildTimeHeader()
        reconfigureVisible() // the now line's place in each cell follows the scale
        setOffset(for: viewport, animated: false)
    }

    private func rebuildTimeHeader() {
        timeHeader.configure(origin: layout.origin, duration: layout.loadedDuration, metrics: layout.metrics)
        timeHeader.showNow(clock, origin: layout.origin, metrics: layout.metrics)
        timeHeader.follow(offsetX: collectionView.contentOffset.x)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        timeHeader.follow(offsetX: scrollView.contentOffset.x)
        #if !os(tvOS)
        // 1.11.1 (item 11): report the left-edge half hour as it changes (a multiply and a round per scroll; the report
        // itself only when the half hour moves). Only where GuideView asked (the iPad); the commit below stays the only
        // heavy path (day loading, Earlier/Later).
        // Only a finger's scroll or its deceleration: a programmatic move (a chip jump) is committed by its own path.
        if GuidePadDays.allowsLiveEdge(dragging: scrollView.isDragging, decelerating: scrollView.isDecelerating,
                                       programmatic: programmaticScroll), let edgeMoved = actions?.edgeMoved {
            let edge = GuidePadDays.edgeStart(offsetX: scrollView.contentOffset.x, origin: layout.origin, metrics: layout.metrics)
            if edge != lastEdge { lastEdge = edge; edgeReported = true; edgeMoved(edge) }
        }
        #endif
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [collectionView] }

    // MARK: Updates from SwiftUI

    func update(from view: GuideGridView) {
        model = view.model
        actions = view.actions
        loadViewIfNeeded()
        var needsLayout = false
        let originChanged = layout.origin != view.origin
        // The iPhone's grid rests where it was let go, up to a quarter of an hour from the committed viewport: a new day of
        // data leaves it there.
        var rested: Date?
        if originChanged {
            #if os(iOS)
            if !PadIdiom.isPad, !store.rows.isEmpty, pendingJump == nil {
                let edge = GuideGridMath.viewport(forOffsetX: collectionView.contentOffset.x, origin: layout.origin, metrics: layout.metrics)
                if abs(edge.timeIntervalSince(viewport)) <= GuideNavigation.step / 2 + 1 { rested = edge }
            }
            #endif
            layout.origin = view.origin
            needsLayout = true
        }
        // Build 33: the loaded window growing forward (or, rarely, shrinking
        // back to a fresh day's worth on reset) — content width only, never
        // a reload of rows, scroll position or focus.
        let durationChanged = layout.loadedDuration != view.loadedDuration
        if durationChanged {
            layout.loadedDuration = view.loadedDuration
            needsLayout = true
        }
        if view.rowsVersion != rowsVersion {
            rowsVersion = view.rowsVersion
            rowsRevision = view.rowsRevision
            apply(rows: view.rows)
        }
        if let duration = view.visibleDuration, duration != layout.visibleDuration {
            // 1.9.0 (iPad): a turn of the iPad changes the time across; the next layout pass re-lays the grid at the new
            // scale and keeps the same time at its left edge (viewDidLayoutSubviews).
            layout.visibleDuration = duration
            lastWidth = 0
            self.view.setNeedsLayout()
        }
        if collectionView.contentInset.bottom != view.footRoom { collectionView.contentInset.bottom = view.footRoom }
        if view.clock != clock {
            clockChanged(to: view.clock)
            needsLayout = true
        }
        if view.scheduled != scheduled || view.recording != recording {
            scheduled = view.scheduled
            recording = view.recording
            reconfigureVisible()
        }
        if needsLayout { layout.invalidateLayout() }
        if originChanged {
            // A new day of data: keep showing the same time.
            collectionView.layoutIfNeeded()
            rebuildTimeHeader()
            setOffset(for: rested ?? viewport, animated: false)
        } else if durationChanged {
            // Wider content only: the time header's own width follows, but
            // scroll position and focus are left exactly where they were.
            collectionView.layoutIfNeeded()
            rebuildTimeHeader()
            // #393: unless a request is waiting at the clamp for this data: the grid moves on to it now.
            if pendingJump != nil { setOffset(for: viewport, animated: true) } else { reportShown() }
        }
        if view.resetToken != resetToken {
            let first = resetToken == Int.min
            resetToken = view.resetToken
            // First appearance or a category change: top row, live baseline.
            commit(GuideGridMath.liveBaseline(now: Date()))
            anchor = Date()
            animator.stop()
            beginUserJump()
            collectionView.layoutIfNeeded()
            collectionView.setX(clampedX(for: viewport))
            collectionView.contentOffset.y = 0
            reportShown()
            if !first { focusIdentity = nil }
        }
        if let request = view.request, request.id != requestID {
            requestID = request.id
            commit(GuideGridMath.snapped(request.viewport))
            anchor = max(request.viewport, Date())
            beginUserJump()
            setOffset(for: viewport, animated: true)
            // #393: beyond the loaded data the grid stops at its clamp and waits there for the data (a reload or a forward
            // extension); the chips keep to what it shows (`shownChanged`) until it gets there.
            pendingJump = GuideGridMath.pendingJump(viewport: viewport, shown: shownStart)
            // Now / Earlier / Later / Jump to: the programme under the new
            // anchor in the focused row (else the first visible row) becomes
            // the grid's preferred focus. Now and Jump to… move focus into
            // the grid (GuideView.claimGridFocus); Earlier/Later keep it on
            // their header button and claim nothing, so no stale target
            // is left behind.
            // #372 (Codex review of 404): the remembered row may have become a section heading while focus was away
            // (on the header): its nearest channel instead.
            let row = focusIdentity.flatMap { identity in store.rows.firstIndex { $0.id == identity.channel } }
                .flatMap { store.geometry.nearestChannel(to: $0, count: store.rows.count) }
                ?? firstVisibleRow()
            // #642: focus already here, or given back a moment ago (the player closed), goes along.
            if request.focus || focused != nil || pendingFocus != nil, !touchScrolling, let row {
                let next = target(in: row, at: anchor)
                // Already there: nothing would clear the claim, and the next press would come back to it.
                if next != focused || pendingFocus != nil { claimFocus(next) }
            }
        }
        if view.menuOpen != menuOpen {
            menuOpen = view.menuOpen
            // Cells stop (or start again) taking focus; the card takes it meanwhile.
            collectionView.setNeedsFocusUpdate()
        }
        if view.focusRestoreToken != restoreToken {
            let first = restoreToken == Int.min
            restoreToken = view.focusRestoreToken
            if !first, !touchScrolling { restoreFocus() }
        }
    }

    // MARK: Focus from outside the grid

    /// The first row wholly on screen; #372: a channel's, never a heading's (the next one down, else up).
    private func firstVisibleRow() -> Int? {
        guard !store.rows.isEmpty else { return nil }
        let row = store.geometry.firstRow(atOrBelow: collectionView.contentOffset.y, count: store.rows.count)
        return store.geometry.nearestChannel(to: row, count: store.rows.count)
    }

    /// The programme under `time` in `section` (the placeholder for a row
    /// without programmes, the tile when nothing is left to focus).
    private func target(in section: Int, at time: Date) -> IndexPath {
        let list = store.programmes(in: section)
        if list.isEmpty { return IndexPath(item: 1, section: section) }
        guard let programme = GuideGridMath.verticalTarget(in: list, anchor: time, now: Date()) else {
            return IndexPath(item: 0, section: section)
        }
        return store.indexPath(section: section, start: programme.startTime) ?? IndexPath(item: 0, section: section)
    }

    /// Where focus goes after new rows: the same programme or tile. #640: a row that had no programmes (its page was still
    /// to come) has them now: the one under the anchor, not the tile. #642: the grid has gone to another time since, with
    /// the programme off the screen: the one at the time it shows.
    func refocusTarget(in section: Int, start: Double?) -> IndexPath {
        guard let start else { return IndexPath(item: 0, section: section) }
        let same = store.indexPath(section: section, start: start)
        if same == nil, start < 0 { return target(in: section, at: anchor) }
        let began = Date(timeIntervalSince1970: start / 1000)
        let ended = same.map { store.programme(at: $0)?.end ?? .distantFuture } ?? began
        if start >= 0, ended <= viewport || began >= viewport.addingTimeInterval(layout.metrics.visibleDuration) {
            return target(in: section, at: max(viewport, Date()))
        }
        return same ?? IndexPath(item: 0, section: section)
    }

    /// After the player or a details cover closes: back to the last focused
    /// programme or tile (or, if that programme has finished meanwhile, to
    /// what is on now in its row).
    private func restoreFocus() {
        guard let identity = focusIdentity,
              let row = store.rows.firstIndex(where: { $0.id == identity.channel }),
              let section = store.geometry.nearestChannel(to: row, count: store.rows.count) else { return } // #372
        var target = refocusTarget(in: section, start: identity.start)
        if let programme = store.programme(at: target), programme.end <= Date() {
            target = self.target(in: section, at: Date())
        }
        claimFocus(target)
    }

    /// Makes `target` the grid's focus: the row is brought on screen and
    /// the cell becomes the preferred focus. Focus outside the grid (a header
    /// button, a closing cover) is moved in by GuideView through SwiftUI
    /// (`claimGridFocus`): UIKit's own focus requests are refused while a
    /// SwiftUI control holds focus.
    private func claimFocus(_ target: IndexPath) {
        let y = clampedY(collectionView.contentOffset.y, row: target.section)
        if y != collectionView.contentOffset.y {
            collectionView.contentOffset.y = y
            collectionView.layoutIfNeeded()
        }
        requestFocus(target)
    }

    /// The first fill shows the first few rows, then a few more, then the rest,
    /// each after a frame has been shown. Building every visible cell (each a
    /// SwiftUI-hosted view) in the same pass as the screen around it was most
    /// of the first visit's half-second stall. The rows themselves go in at
    /// once (inserting a thousand sections later cost more than the cells).
    private static let revealSteps = [3, 6]
    /// #360 (D1): appends of at least this many rows (a page) have their lists ordered off the main actor first.
    private static let primedAppend = 50
    private var fillGeneration = 0

    private var revision: GuideGridRevision {
        #if DEBUG
        if let revisionForTesting { return revisionForTesting }
        #endif
        return rowsRevision ?? GuideGridRevision(programmes: model?.guideProgrammesVersion ?? 0, loadedAt: model?.guideLoadedAt)
    }

    private func apply(rows: [GuideChannel]) {
        let revision = revision
        // A newer list supersedes a first fill still waiting for its frames.
        fillGeneration += 1
        let generation = fillGeneration
        if layout.revealedRows != .max {
            layout.revealedRows = .max
            layout.invalidateLayout()
        }
        // #360 (D1): a page of channels appended below: its programme lists are ordered off the main actor first, so
        // the insert's item counts find them ready (500 lists were 6.5 ms of the append on the MacBook simulator).
        if !store.rows.isEmpty, rows.count >= store.rows.count + Self.primedAppend,
           zip(store.rows, rows).allSatisfy({ $0.id == $1.id }) {
            let added = Array(rows[store.rows.count...])
            Task { [weak self] in
                let lists = await Task.detached(priority: .userInitiated) { GuideGridStore.orderedLists(for: added) }.value
                guard let self, generation == fillGeneration else { return }
                applyNow(rows: rows, revision: revision, via: "primed", primed: lists)
            }
            return
        }
        guard store.rows.isEmpty, rows.count > Self.revealSteps[0] else {
            applyNow(rows: rows, revision: revision)
            return
        }
        Task { [weak self] in
            // Ordering a thousand channels' programmes is the other half of a
            // reload; do it off the main actor and publish if still current.
            let lists = await Task.detached(priority: .userInitiated) { GuideGridStore.orderedLists(for: rows) }.value
            guard let self, generation == fillGeneration else { return }
            layout.revealedRows = Self.revealSteps[0]
            applyNow(rows: rows, revision: revision, via: "fill", primed: lists)
            reveal(step: 1, generation: generation)
        }
    }

    private func reveal(step: Int, generation: Int) {
        NextFrame.run { [weak self] in
            guard let self, generation == fillGeneration else { return }
            layout.revealedRows = step < Self.revealSteps.count ? Self.revealSteps[step] : .max
            layout.invalidateLayout()
            if step < Self.revealSteps.count { reveal(step: step + 1, generation: generation) }
        }
    }

    /// `primed`: the rows' lists ordered ahead; they go into the store with the rows and their revision, in one step.
    private func applyNow(rows: [GuideChannel], revision: GuideGridRevision, via: String = "direct",
                          primed: [String: [GuideProgramme]] = [:]) {
        // #362: measured (GuidePerf), never changed by the measurement.
        var measured = GuidePerf.applyBegan(rows: store.rows.count, via: via)
        var kind = "reload"
        defer {
            GuidePerf.applyEnded(measured, rows: rows.count, kind: kind)
            #if DEBUG
            lastApplyKindForTesting = kind
            #endif
        }
        let old = store.rows
        // #372: a row that becomes a section heading, or stops being one, changes its height and its items: never in
        // place (the paths below keep every existing row's shape), always the reload, which keeps the screen still.
        let headings = GuideGridStore.headings(of: rows)
        let sameHeadings = headings.rows.filter { $0 < old.count } == store.geometry.headings.filter { $0 < rows.count }
        // Background paging appends channels; keep the existing cells (and
        // focus) then. Anything else reloads and restores focus by identity.
        // Codex sign-off of 389 (high): rows inserted after the existing ones go in as a batch insert only if every existing
        // row gives the data source exactly what it did (`unchangedForDataSource`): a corrected row (starts A, B, C becoming
        // A, B, B is one item fewer) under a trailing insert made the batch declare only the insert while that section's
        // count changed, which UIKit rejects (an exception). Any change to an existing row takes the full reload below.
        // Without rows added, the same-shape correction keeps its in-place path (A4). #367: its shape is its items', as the
        // data source counts them, never the raw programmes': the same three with two starts alike are one item fewer.
        var lists = primed
        var recounted = IndexSet()
        var sameStarts = sameHeadings && !old.isEmpty && rows.count == old.count && zip(old, rows).allSatisfy { $0.id == $1.id }
        if sameStarts {
            for index in rows.indices where old[index].programmes != rows[index].programmes {
                let was = store.programmes(in: index)
                let items = lists[rows[index].id] ?? GuideGridStore.items(of: rows[index])
                lists[rows[index].id] = items // into the store with the rows: ordered once
                if was.first?.startTime != items.first?.startTime { sameStarts = false; break }
                if was.count != items.count { recounted.insert(index) }
            }
        }
        if !recounted.isEmpty { // a channel listed twice has one list: both rows changed
            let changed = Set(recounted.map { rows[$0].id })
            recounted = IndexSet(rows.indices.filter { changed.contains(rows[$0].id) })
        }
        let appendOnly = sameStarts ? recounted.isEmpty : sameHeadings && !old.isEmpty && rows.count > old.count
            && zip(old, rows).allSatisfy { GuideGridStore.unchangedForDataSource($0, $1) }
        // A4 (build 48): rows of the same shape whose content was corrected (a title, an end time):
        // their visible cells are reconfigured in place and the layout redone at once - the cells
        // (and focus) stay, but nothing waits for the next clock tick to show the correction.
        let corrected = IndexSet(old.indices.filter { $0 < rows.count && !Self.sameContent(old[$0], rows[$0]) })
        GuidePerf.applyStep(&measured, \.checkMs)
        if appendOnly {
            kind = rows.count > old.count ? "append" : "same"
            if rows.count > old.count {
                let insert = {
                    self.collectionView.performBatchUpdates {
                        self.store.setRows(rows, revision: revision, primed: primed, headings: headings)
                        self.collectionView.insertSections(IndexSet(old.count..<rows.count))
                    }
                }
                // #360 (D1): rows appended below the screen have nothing to animate, but an animated insert made UIKit ask
                // the layout for every item of every new row (about 25,000 for a page of 500 channels, 85 ms on the
                // MacBook simulator, inside a press). Without animation it asks for none of them. New rows that come
                // into view (focus at the last loaded rows) are inserted as before.
                if GuideGridMath.rowMinY(old.count, metrics: layout.metrics) >= collectionView.bounds.maxY {
                    UIView.performWithoutAnimation(insert)
                } else {
                    insert()
                }
            } else {
                store.setRows(rows, revision: revision, primed: lists, headings: headings)
            }
            GuidePerf.applyStep(&measured, \.updateMs)
            refresh(corrected)
            GuidePerf.applyStep(&measured, \.refreshMs)
            return
        }
        // Build 33: a forward extension (or its periodic past-trim) changed
        // some channels' programme counts in place — same channels, same
        // first programme, nothing added or removed from the row list
        // itself. UIKit requires `reloadSections` once a section's item
        // count changes, but only for the sections that actually did;
        // scroll position and every other row's focus/cells are untouched.
        if sameStarts {
            kind = "extend"
            let refocus = focused.map { recounted.contains($0.section) } ?? false
            // The new counts and their sections, told in one step (#367): never a layout between the two.
            collectionView.performBatchUpdates {
                store.setRows(rows, revision: revision, primed: lists, headings: headings)
                collectionView.reloadSections(recounted)
            }
            refresh(corrected.subtracting(recounted)) // A4: same count, corrected content
            if refocus, let identity = focusIdentity,
               let section = rows.firstIndex(where: { $0.id == identity.channel }) {
                requestFocus(refocusTarget(in: section, start: identity.start))
            }
            return
        }
        let hadFocus = focused != nil
        // #372: with headings before or after, the row on screen (the focused one, else the top one) keeps its place on
        // screen: a heading appearing or going above it (the small first page giving way to the whole guide, a channel
        // whose programmes arrived) would otherwise move every row under a still offset.
        let kept = store.geometry.hasHeadings || !headings.rows.isEmpty ? screenAnchor() : nil
        store.setRows(rows, revision: revision, primed: lists, headings: headings)
        focused = nil
        collectionView.reloadData()
        if let kept { keepOnScreen(kept) }
        GuidePerf.applyStep(&measured, \.updateMs)
        if hadFocus, let identity = focusIdentity,
           let row = rows.firstIndex(where: { $0.id == identity.channel }),
           let section = store.geometry.nearestChannel(to: row, count: rows.count) {
            // A channel that became a heading hands focus to the nearest channel, under the same time.
            let target = section == row
                ? refocusTarget(in: section, start: identity.start)
                : target(in: section, at: anchor)
            requestFocus(target)
        }
    }

    /// #372: the row a reload keeps in place (the focused row, else the one at the top) and its top's distance from the
    /// top of the screen.
    private func screenAnchor() -> (channel: String, offset: CGFloat)? {
        guard !store.rows.isEmpty else { return nil }
        let y = collectionView.contentOffset.y
        let row = focused?.section ?? store.geometry.row(at: y, count: store.rows.count)
        guard store.rows.indices.contains(row) else { return nil }
        return (store.rows[row].id, store.geometry.minY(row) - y)
    }

    private func keepOnScreen(_ anchor: (channel: String, offset: CGFloat)) {
        guard let row = store.rows.firstIndex(where: { $0.id == anchor.channel }) else { return }
        collectionView.layoutIfNeeded()
        let maximum = max(0, store.geometry.contentHeight(count: store.rows.count) - collectionView.bounds.height)
        let y = min(max(0, store.geometry.minY(row) - anchor.offset), maximum)
        if y != collectionView.contentOffset.y { collectionView.contentOffset.y = y }
    }

    /// A4: does a row draw the same as before (its programmes and the tile's own fields)?
    private static func sameContent(_ a: GuideChannel, _ b: GuideChannel) -> Bool {
        a.programmes == b.programmes && a.name == b.name && a.logo == b.logo && a.number == b.number && a.health == b.health && a.quality == b.quality
    }

    /// A4: the visible cells of `sections` show their rows' current data, and the layout (a changed
    /// end moves a frame) is redone now. Cells are reconfigured, not reloaded: focus stays.
    private func refresh(_ sections: IndexSet) {
        guard !sections.isEmpty else { return }
        for indexPath in collectionView.indexPathsForVisibleItems where sections.contains(indexPath.section) {
            guard let cell = collectionView.cellForItem(at: indexPath) else { continue }
            configure(cell, at: indexPath)
        }
        layout.invalidateLayout()
        collectionView.layoutIfNeeded()
    }

    #if DEBUG
    /// Tests: apply rows as the SwiftUI update does, under an explicit store revision.
    func applyForTesting(rows: [GuideChannel], revision: GuideGridRevision) { applyNow(rows: rows, revision: revision) }

    /// Tests: the clock ticks to `now`, as GuideView's update does; the layout and the cells' configurations are done at once.
    func setClockForTesting(_ now: Date) {
        clockChanged(to: now)
        layout.invalidateLayout()
        collectionView.layoutIfNeeded()
        collectionView.visibleCells.forEach { $0.layoutIfNeeded() } // a pending configuration update runs here
    }

    /// Tests: the store revision GuideView's update would carry (nil: the model's).
    var revisionForTesting: GuideGridRevision?

    /// Tests: a page's rows applied with their lists ordered ahead, as the append path does once they are ready.
    func applyPrimedForTesting(rows: [GuideChannel], lists: [String: [GuideProgramme]], revision: GuideGridRevision) {
        applyNow(rows: rows, revision: revision, via: "primed", primed: lists)
    }

    /// Tests: the path the latest apply took (append, same, extend, reload).
    private(set) var lastApplyKindForTesting = ""

    /// Tests: rows arrive as from GuideView's update (`rowsVersion` changed).
    func receiveRowsForTesting(_ rows: [GuideChannel]) { apply(rows: rows) }

    /// Tests: programme lists ordered on the main thread so far (the store's cache misses).
    var mainThreadOrdersForTesting: Int { store.mainThreadOrders }

    /// Tests: the rows in the grid's store.
    var rowCountForTesting: Int { store.rows.count }

    /// Tests: the cell focus is on its way to.
    var pendingFocusForTesting: IndexPath? { pendingFocus }

    /// Tests: what the grid tells GuideView when focus lands on `section`'s programme (the first) (as `didUpdateFocusIn` does).
    func reportFocusForTesting(section: Int, item: Int = 1) {
        guard store.rows.indices.contains(section) else { return }
        let id = store.rows[section].id
        let start = store.programme(at: IndexPath(item: item, section: section))?.startTime
        focusIdentity = (id, start)
        DispatchQueue.main.async { [weak self] in self?.actions?.focusChanged(id, start) }
    }

    /// Tests: what a long press on `section`'s programme on now (or next) does: GuideView opens its menu card.
    /// Answers that programme.
    @discardableResult
    func openMenuForTesting(section: Int) -> GuideProgramme? {
        guard store.rows.indices.contains(section) else { return nil }
        let programme = store.programmes(in: section).first { $0.end > Date() }
        actions?.menu(store.rows[section], programme, CGRect(x: 400, y: 400, width: 300, height: 80))
        return programme
    }

    /// Tests: what the visible programme cells show, and where.
    func visibleProgrammesForTesting() -> [(section: Int, item: Int, title: String?, frame: CGRect, cell: UICollectionViewCell)] {
        collectionView.indexPathsForVisibleItems.sorted().compactMap { indexPath in
            guard indexPath.item > 0, let cell = collectionView.cellForItem(at: indexPath) as? GuideGridProgrammeCell else { return nil }
            return (indexPath.section, indexPath.item, cell.info?.programme?.title, cell.frame, cell)
        }
    }
    #endif

    /// The Guide's clock ticked (every 30 s on screen): the now line moves (the caller redoes the layout) and the visible
    /// cells are given their info again; a cell redraws only if what it draws changed (`GuideGridProgrammeInfo`).
    private func clockChanged(to now: Date) {
        clock = now
        layout.now = now
        timeHeader.showNow(now, origin: layout.origin, metrics: layout.metrics)
        reconfigureVisible()
    }

    private func reconfigureVisible() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) else { continue }
            configure(cell, at: indexPath)
        }
    }

    // MARK: Scrolling

    private func clampedX(for viewport: Date) -> CGFloat {
        GuideGridMath.clampedOffsetX(GuideGridMath.offsetX(forViewport: viewport, origin: layout.origin, metrics: layout.metrics),
                                     duration: layout.loadedDuration, metrics: layout.metrics)
    }

    /// #393: the time the grid shows at its left edge for the committed viewport (short of it beyond the loaded data).
    private var shownStart: Date {
        GuideGridMath.shownStart(viewport: viewport, origin: layout.origin, duration: layout.loadedDuration, metrics: layout.metrics)
    }

    /// #393: tells GuideView what the grid now shows, only when that changed (a move, a clamp, new data; never per scroll
    /// frame). A waiting request ends once the grid shows it.
    private func reportShown() {
        // Codex review of 1.18.1 (medium): from where the grid is, never the destination of a move still running (its end
        // reports, `animator.onFinish`; a move replaced or stopped part way never does).
        guard !animator.isRunning else { return }
        let shown = GuideGridMath.shownAt(offsetX: collectionView.lockedX, viewport: viewport, origin: layout.origin,
                                          duration: layout.loadedDuration, metrics: layout.metrics)
        if pendingJump != nil { pendingJump = GuideGridMath.pendingJump(viewport: viewport, shown: shown) }
        guard actions?.shownChanged != nil, shown != lastShown else { return }
        lastShown = shown
        DispatchQueue.main.async { [weak self] in self?.actions?.shownChanged?(shown) }
    }

    private func commit(_ viewport: Date) {
        pendingJump = nil // #393: any new commit (a scroll, a focus move, a request, a reset) replaces a waiting one
        guard viewport != self.viewport else { return }
        self.viewport = viewport
        // Read by the UI tests to check which moves scroll the grid.
        collectionView.accessibilityValue = ISO8601DateFormatter().string(from: viewport)
        // #393: what the grid shows goes to GuideView ahead of the viewport, so the iPad's strip, handed back from its live
        // edge by the viewport, already has the new left edge (never a frame on the old one).
        reportShown()
        let reported = viewport
        DispatchQueue.main.async { [weak self] in self?.actions?.viewportChanged(reported) }
    }

    /// Moves the grid sideways to the committed viewport: 0.2 s
    /// ease-in-out, or at once with Reduce Motion. Only this moves the grid
    /// horizontally (GuideGridCollectionView ignores the focus engine's own
    /// horizontal scrolling); vertical scrolling stays the system's.
    /// 1.11.1 (item 11): a chip jump or category reset (the user's tap) over a scroll that may still be decelerating: the live
    /// edge is ignored and the interrupted scroll's end does not commit, until a finger takes over. Only where touch asked
    /// for live edges: the TV never does. Rotation, resize and day-origin changes (also `setOffset`) do not.
    private func beginUserJump() {
        #if !os(tvOS)
        guard GuidePadDays.suppressesLiveEdge(userJump: true, edgeEnabled: actions?.edgeMoved != nil) else { return }
        programmaticScroll = true; edgeReported = false; lastEdge = nil
        #endif
    }

    private func setOffset(for viewport: Date, animated: Bool) {
        let target = clampedX(for: viewport)
        if animated && !reduceMotion {
            animator.animate(to: target, duration: PigMotion.standardDuration)
        } else {
            animator.stop()
            collectionView.setX(target)
            collectionView.layoutIfNeeded()
        }
        reportShown()
    }

    /// Called on every animation frame (and once after a redirect): a pending
    /// focus target is focused once some of it is on screen, or when the
    /// animation has finished regardless.
    private func animationFrame() {
        guard let pending = pendingFocus else { return }
        guard pending.item == 0 || layout.visibleWidth(of: pending) >= 1 || !animator.isRunning else { return }
        collectionView.setNeedsFocusUpdate()
        collectionView.updateFocusIfNeeded()
    }

    private func requestFocus(_ indexPath: IndexPath) {
        pendingFocus = indexPath
        DispatchQueue.main.async { [weak self] in self?.animationFrame() }
    }

    #if os(tvOS)
    /// #377: where focus coming down from the day strip goes: the remembered programme while it is on screen
    /// (finished meanwhile: what is on now in its row, if that is on screen), else the on-screen programme nearest the
    /// anchor in the first visible row (the placeholder for a row without programmes). nil: nothing on screen to take
    /// it, so the tile takes it as usual.
    private func entryTarget() -> IndexPath? {
        let now = Date()
        if let identity = focusIdentity, identity.start != nil,
           let section = store.rows.firstIndex(where: { $0.id == identity.channel }),
           collectionView.cellForItem(at: IndexPath(item: 0, section: section)) != nil,
           let remembered = store.indexPath(section: section, start: identity.start) {
            if let programme = store.programme(at: remembered), programme.end <= now {
                // finished meanwhile: what is on now in its row, below
            } else if layout.drawnWidth(of: remembered) >= 1 {
                return remembered
            }
            if let entry = entryTarget(in: section, now: now) { return entry }
        }
        return firstVisibleRow().flatMap { entryTarget(in: $0, now: now) }
    }

    private func entryTarget(in section: Int, now: Date) -> IndexPath? {
        guard !store.isHeading(section) else { return nil }
        let list = store.programmes(in: section)
        if list.isEmpty {
            let placeholder = IndexPath(item: 1, section: section)
            return layout.drawnWidth(of: placeholder) >= 1 ? placeholder : nil
        }
        guard let programme = GuideGridMath.entryTarget(in: list, anchor: anchor, now: now, drawnWidth: { programme in
            store.indexPath(section: section, start: programme.startTime).map { layout.drawnWidth(of: $0) } ?? 0
        }) else { return nil }
        return store.indexPath(section: section, start: programme.startTime)
    }
    #endif

    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
        if let pendingFocus { return pendingFocus }
        guard let identity = focusIdentity,
              let section = store.rows.firstIndex(where: { $0.id == identity.channel }) else { return nil }
        return store.indexPath(section: section, start: identity.start)
    }

    // Touch: a new pan takes over from a header button's animation.
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if touchScrolling { animator.stop() }
        #if !os(tvOS)
        programmaticScroll = false
        #endif
    }

    // Touch: when a pan or its deceleration ends, the half hour at the left
    // edge becomes the viewport (header date, day loading, Earlier/Later).
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if touchScrolling && !decelerate { commitScrolledViewport() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if touchScrolling { commitScrolledViewport() }
    }

    private func commitScrolledViewport() {
        #if !os(tvOS)
        // 1.11.1 (item 11): an interrupted deceleration's end must not overwrite a chip jump's target.
        if programmaticScroll { return }
        #endif
        let x = collectionView.contentOffset.x
        collectionView.setX(x)
        let committed = GuideGridMath.snapped(GuideGridMath.viewport(forOffsetX: x, origin: layout.origin, metrics: layout.metrics))
        // The iPhone's grid rests where it was let go: short of the next half hour the viewport is the same, but the time at
        // the edge may be another day's. (The iPad rests on the half hour, and keeps what it last told.)
        if committed == viewport, !PadIdiom.isPad { reportShown() }
        #if !os(tvOS)
        // 1.11.1 (item 11): a scroll that ends where it began must still put the strip back on the committed viewport.
        if edgeReported {
            edgeReported = false
            lastEdge = nil
            if committed == viewport { DispatchQueue.main.async { [weak self] in self?.actions?.viewportChanged(committed) } }
        }
        #endif
        commit(committed)
    }

    // tvOS: focus-driven vertical scrolling. tvOS asks for the final offset
    // of every scroll the focus engine starts. The focused row is kept wholly
    // inside the grid; the horizontal part is the grid's own (locked).
    // Touch: a pan ends on the nearest half hour (on the iPhone where it was let go); vertical is left alone.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if touchScrolling {
            guard PadIdiom.isPad else { return }
            targetContentOffset.pointee.x = GuideGridMath.snappedOffsetX(targetContentOffset.pointee.x, origin: layout.origin,
                                                                        duration: layout.loadedDuration, metrics: layout.metrics)
            return
        }
        targetContentOffset.pointee.x = collectionView.lockedX
        if let row = plannedRow ?? focused?.section {
            targetContentOffset.pointee.y = clampedY(targetContentOffset.pointee.y, row: row)
        }
    }

    private func clampedY(_ y: CGFloat, row: Int) -> CGFloat {
        let geometry = store.geometry
        let height = collectionView.bounds.height
        // #372: a channel right under a section heading brings its heading on screen with it.
        let top = geometry.minY(row > 0 && geometry.isHeading(row - 1) ? row - 1 : row)
        let bottom = geometry.maxY(row) - height
        var result = min(max(y, bottom), top)
        let maximum = max(0, collectionView.contentSize.height - height)
        result = min(max(0, result), maximum)
        return result
    }

    // MARK: Focus

    private func programme(_ indexPath: IndexPath) -> GuideProgramme? { store.programme(at: indexPath) }

    /// The one item of `section` an Up/Down move may land on.
    private func verticalTarget(in section: Int, from: IndexPath) -> IndexPath {
        if from.item == 0 { return IndexPath(item: 0, section: section) }
        let list = store.programmes(in: section)
        if list.isEmpty { return IndexPath(item: 1, section: section) }
        guard let target = GuideGridMath.verticalTarget(in: list, anchor: anchor, now: Date()) else {
            return IndexPath(item: 0, section: section)
        }
        return store.indexPath(section: section, start: target.startTime) ?? IndexPath(item: 0, section: section)
    }

    func collectionView(_ collectionView: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        // #372: a section heading never takes focus: Up and Down pass over it to the next channel's row.
        if store.isHeading(indexPath.section) { return false }
        if menuOpen { return false }
        if indexPath == pendingFocus { return true }
        if indexPath.item > 0, !store.isPlaceholder(indexPath) {
            // Finished programmes stay visible (dimmed) but never take focus.
            guard let programme = programme(indexPath), programme.end > Date() else { return false }
        }
        // Within the focused row everything else is focusable; in other rows
        // only the Up/Down target, so the focus engine can only choose it.
        guard let focused, focused.section != indexPath.section else { return true }
        return verticalTarget(in: indexPath.section, from: focused) == indexPath
    }

    func collectionView(_ collectionView: UICollectionView,
                        shouldUpdateFocusIn context: UICollectionViewFocusUpdateContext) -> Bool {
        plannedViewport = nil
        plannedRow = context.nextFocusedIndexPath?.section
        guard let next = context.nextFocusedIndexPath else {
            // Leaving the grid upwards (only possible from the top row):
            // refuse the engine's choice and let GuideView move SwiftUI focus
            // to the header's Now button.
            if context.previouslyFocusedIndexPath != nil, context.focusHeading.contains(.up), let actions {
                DispatchQueue.main.async { actions.leaveUp() }
                return false
            }
            return true
        }
        if next == pendingFocus { return true }
        guard let previous = context.previouslyFocusedIndexPath else {
            #if os(tvOS)
            // #377: the day strip's Now chip sits above the channel column (since 468), so Down from the strip went to the
            // channel tile, and every Up/Down after that stayed in the tile column. Coming down from outside, focus goes
            // to the entry cell instead: refuse the engine's choice, make the entry the pending focus and let GuideView
            // move SwiftUI focus into the grid (as `leaveUp` does the other way). Nothing drawn to take it: UIKit's move
            // goes ahead (the tile). A handoff that has not reached the grid half a second later drops its pending focus,
            // and every Down from outside goes through until focus lands in the grid (`EntryHandoff`), so focus can never
            // be stuck on the strip. UIKit may ask more than once for one move: the same handoff is not made twice.
            if context.focusHeading.contains(.down), entryHandoff.mayRefuse, let entry = entryTarget(), entry != next,
               let actions {
                pendingFocus = entry
                if entryHandoff.begin(entry) {
                    DispatchQueue.main.async { actions.enterFromAbove() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self, self.entryHandoff.expire(entry, focusInGrid: self.focused != nil) else { return }
                        if self.pendingFocus == entry { self.pendingFocus = nil }
                    }
                }
                return false
            }
            #endif
            return true
        }
        let heading = context.focusHeading
        let now = Date()
        if heading.contains(.left) || heading.contains(.right) {
            guard next.section == previous.section else { return false }
            if heading.contains(.left), next.item == 0, previous.item > 0 {
                // Nothing further left is drawn: at the live baseline the
                // tile is right; ahead of it, step back or return to live.
                let start = programme(previous)?.startTime ?? -1
                switch GuideGridMath.leftStep(from: start, in: store.programmes(in: previous.section),
                                              viewport: viewport, now: now) {
                case .tile:
                    return true
                case let .move(destination, targetStart):
                    redirect(to: store.indexPath(section: previous.section, start: targetStart)
                                 ?? IndexPath(item: 0, section: previous.section),
                             viewport: destination)
                    return false
                }
            }
            if let programme = programme(next) {
                plannedViewport = GuideGridMath.horizontalTarget(for: programme, viewport: viewport, now: now)
            }
            return true
        }
        if heading.contains(.up) || heading.contains(.down) {
            let target = verticalTarget(in: next.section, from: previous)
            if next != target {
                redirect(to: target, viewport: nil)
                return false
            }
        }
        return true
    }

    private func redirect(to target: IndexPath, viewport destination: Date?) {
        if let destination {
            commit(destination)
            anchor = store.programme(at: target).map { GuideGridMath.anchor(for: $0, viewport: destination) } ?? Date()
        }
        requestFocus(target)
        if destination != nil { setOffset(for: viewport, animated: true) }
    }

    func collectionView(_ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
                        with coordinator: UIFocusAnimationCoordinator) {
        let previous = context.previouslyFocusedIndexPath
        focused = context.nextFocusedIndexPath
        // #362: a move within or into the grid begins; focus leaving it (filter bar, tab bar) drops the open move.
        if let next = context.nextFocusedIndexPath { GuidePerf.focusMoved(row: next.section) } else { GuidePerf.focusLeftGrid() }
        // The planned row is spent once focus lands; from here the scroll keeps `focused` in view. 18 Oct (test team:
        // a fast scroll pulled back to where it started): a fast swipe drops focus, scrolls on its own and lands focus
        // on a row on screen without asking shouldUpdateFocus, so a row planned before the swipe clamped the landing
        // scroll all the way back to it.
        plannedRow = nil
        if focused != nil { entryHandoff.landed() }
        guard let next = focused, store.rows.indices.contains(next.section) else {
            pendingFocus = nil
            return
        }
        if next == pendingFocus { pendingFocus = nil }
        let channel = store.rows[next.section]
        let programme = programme(next)
        let start: Double? = next.item == 0 ? nil : (programme?.startTime ?? -1)
        focusIdentity = (channel.id, start)
        let sideways = previous == nil || previous?.section == next.section
        let target = plannedViewport ?? viewport
        if sideways, let programme {
            anchor = GuideGridMath.anchor(for: programme, viewport: target)
        } else if let programme, plannedViewport == nil,
                  programme.end <= viewport || programme.start >= viewport.addingTimeInterval(layout.metrics.visibleDuration) {
            // Up/Down landed on a programme wholly off screen (the row has a
            // gap under the anchor): the one case a vertical move scrolls.
            plannedViewport = GuideGridMath.horizontalTarget(for: programme, viewport: viewport, now: Date())
        }
        // A sideways move by whole columns, planned in shouldUpdateFocus.
        if let planned = plannedViewport, planned != viewport {
            commit(planned)
            setOffset(for: planned, animated: true)
        }
        plannedViewport = nil
        let id = channel.id
        DispatchQueue.main.async { [weak self] in
            self?.actions?.focusChanged(id, start)
            GuidePerf.focusHandled() // #362: the move ends on the frame after GuideView has handled it
        }
    }

    // MARK: Selection and menus

    // #360 (G4): a tile's logo loads only while the tile is on screen (ChannelArtwork, ArtworkLifetime); one leaving the
    // screen before its logo arrived cancels that fetch.
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? GuideGridTileCell)?.setDisplayed(true)
    }

    // Review of 379: on a reload UIKit can end a reused cell's old display after its new one began (for the old item, or
    // for the same item while the cell stays on screen). So an end is decided once the pass is over: a tile that is still
    // one of the visible cells then keeps loading its logo.
    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard let tile = cell as? GuideGridTileCell else { return }
        DispatchQueue.main.async { [weak collectionView, weak tile] in
            guard let tile, let collectionView, !collectionView.visibleCells.contains(tile) else { return }
            tile.setDisplayed(false)
        }
    }

    // #372: a section heading is never pressed, played or opened (touch).
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        !store.isHeading(indexPath.section)
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        !store.isHeading(indexPath.section)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // Touch leaves a selection behind; nothing is drawn for it.
        collectionView.deselectItem(at: indexPath, animated: false)
        guard store.rows.indices.contains(indexPath.section), !store.isHeading(indexPath.section), let actions else { return }
        let channel = store.rows[indexPath.section]
        if let programme = programme(indexPath) {
            actions.select(channel, programme)
        } else if indexPath.item == 0, let openChannel = actions.openChannel {
            openChannel(channel) // 1.9.0 (iPad, G2): the channel cell opens the channel card
        } else {
            actions.play(channel)
        }
    }

    #if os(iOS)
    /// D-44 (Apple 106): touch has no focus, so the strip above the grid reads the programme last touched.
    func collectionView(_ collectionView: UICollectionView, didHighlightItemAt indexPath: IndexPath) {
        guard store.rows.indices.contains(indexPath.section), !store.isHeading(indexPath.section) else { return }
        let channel = store.rows[indexPath.section]
        let start: Double? = indexPath.item == 0 ? nil : (programme(indexPath)?.startTime ?? -1)
        focusIdentity = (channel.id, start)
        actions?.focusChanged(channel.id, start)
    }
    #endif

    // MARK: Data source

    func numberOfSections(in collectionView: UICollectionView) -> Int { store.rows.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        let began = GuidePerf.queryBegan(); defer { GuidePerf.countQueried(began) } // #360 (D1)
        return store.itemCount(in: section)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let id = store.isHeading(indexPath.section) ? GuideGridHeadingCell.reuseID
            : indexPath.item == 0 ? GuideGridTileCell.reuseID : GuideGridProgrammeCell.reuseID
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: id, for: indexPath)
        configure(cell, at: indexPath)
        return cell
    }

    private func configure(_ cell: UICollectionViewCell, at indexPath: IndexPath) {
        guard store.rows.indices.contains(indexPath.section) else { return }
        GuidePerf.rowsOnScreen() // #362: ends a pending first-screen measurement on the next frame
        if let heading = cell as? GuideGridHeadingCell {
            heading.label = store.headingLabel(indexPath.section)
            return
        }
        let channel = store.rows[indexPath.section]
        let logo = model?.logo(for: channel)
        if let tile = cell as? GuideGridTileCell {
            tile.channel = channel
            tile.client = model?.client
            tile.info = .init(channelID: channel.id, number: model?.number(for: channel).map { String($0) },
                              logo: logo, flaky: model?.isFlaky(channel) ?? false,
                              recording: recording.contains(channel.name), quality: model?.guideQuality(of: channel),
                              favourite: model?.isFavourite(channel) ?? false)
        } else if let cell = cell as? GuideGridProgrammeCell {
            let programme = programme(indexPath)
            let live = programme?.isLive(at: clock) ?? false
            cell.info = GuideGridProgrammeInfo(
                channelName: channel.name, programme: programme,
                caption: live && logo != nil ? channel.name : nil,
                scheduleStatus: programme.flatMap { scheduled[ScheduledRecording.key(channel: channel.name, start: $0.startTime)] },
                finished: programme.map { $0.end <= clock } ?? false,
                progress: programme.flatMap { GuideGridProgrammeInfo.progress(of: $0, at: clock) },
                nowInset: GuideGridMath.nowInset(start: programme?.start ?? layout.origin,
                                                 end: programme?.end ?? layout.origin.addingTimeInterval(layout.loadedDuration),
                                                 now: clock, metrics: layout.metrics)?.rounded())
        }
    }
}
