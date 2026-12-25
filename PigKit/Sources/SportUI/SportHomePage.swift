import Combine
import SwiftUI
import UIKit
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore

// 1.14.0 (SPEC-sport-home.md; Mock 4, Mock 5 B): the Apple TV and iPad Sport home. Three columns, Catch up, Live now and
// Coming up, three cards each, one screen with no scrolling; an iPad in portrait stacks them (each section's cards in a
// row). A heading reads "Live now 15"; 1.19.0 (#432, A2/B2) the full-width button under each lane opens its full list:
// Catch up's "All recordings" the Recordings tab, "All live games" the All live games pop-up, "All coming up" the
// Upcoming pop-up (1.15.0, Mock 6: `SportUpcomingCard`). Four cards a lane on a 13-inch iPad in landscape. No banners, no "Live and
// starting soon" row, no sport chips (the iPhone's is this page in one column, `SportHomePhone`). A card is one target:
// press acts by its context (`SportGamePress`; a recording plays as Recordings does), hold opens its menu
// (`SportCardMenu`; a recording's Start again, Watched, Delete). Apple TV: focus first lands on the first live game.

/// The page's geometry, pure (SportHomeRulesTests).
nonisolated package struct SportHomeLayout: Equatable, Sendable {
    /// Stacked sections (an iPad in portrait) or three columns.
    package let stacked: Bool
    package let cardWidth: Double
    package let cardHeight: Double
    package let gap: Double
    package let headingHeight: Double
    /// #432 (B2): cards in a lane (columns: down; portrait: across): 4 on a 13-inch iPad in landscape, else 3.
    package var rows: Int = SportHomeRules.perColumn
    /// #448 (1.20.1, Board E2): the device's one card family (`SportLiveGridRules.home`); nil: sizes from the card.
    package var family: SportLiveGridRules.Sizes? = nil
    /// #448 (Codex R1, medium): the cards are at their least height (`minimumCardHeight`) and the lanes need more room
    /// than the window has (a short iPad multitasking window): the page scrolls.
    package var scrolls = false
    /// #448 (Codex R2, medium): cards across a stacked section: 3, fewer in a narrow window (each card keeps
    /// `SportLiveGridRules.Sizes.minimumWidth`).
    package var perRow: Int = SportHomeRules.perColumn
    /// The iPhone's one long page (`SportHomeLayout.phone`): its own order, type and gaps.
    package var phone = false

    /// Between a section's heading, cards and button.
    package var rowGap: Double { phone ? gap : Self.cardGap }
    /// Between stacked sections.
    package var sectionGap: Double { phone ? SportPhoneHomeMetrics.sectionGap : Self.cardGap }

    /// #448 (Codex R1, medium): a card is never shorter than its family's `minimumHeight` (both side rows whole), nor
    /// than 120 pt with sizes derived from the card.
    package static func minimumCardHeight(_ family: SportLiveGridRules.Sizes?) -> Double {
        max(120, family?.minimumHeight ?? 0)
    }

    #if os(tvOS)
    package static let margin: Double = 80
    package static let gap: Double = 24
    package static let cardGap: Double = 18
    package static let headingHeight: Double = 56
    package static let bottom: Double = 0
    /// #432 (A2): a lane's full-width button, the pack's 66 (cards 261 -> about 236 to make the room).
    package static let button: Double = 66
    /// A2: the Apple TV keeps three rows.
    package static let allowsFourRows = false
    #else
    package static let gap: Double = 16
    package static let cardGap: Double = 16
    package static let headingHeight: Double = 44
    package static let bottom: Double = 24
    /// #432 (B2): the iPad's 44-high card-cornered bar.
    package static let button: Double = 44
    package static let allowsFourRows = true
    #endif
    /// A failed refresh's slim notice above the columns.
    package static let notice: CGFloat = 44

    /// `width`/`height`: the room the columns have (under the tab bar, inside the margins); `portrait`: an iPad upright.
    /// #432: each lane ends with its button (a gap above it), so the cards are shorter by the button and one gap.
    /// #448 (1.20.1): `device` picks the card family's fixed set (`SportLiveGridRules.home`); nil keeps the derived sizes.
    /// `fillsScreen` (#448, Codex fix check): the window is the whole screen: today's columns on every iPad (a mini in
    /// portrait too); only a narrower window (split view, Stage Manager) puts fewer across or stacks the lanes.
    package static func make(width: Double, height: Double, portrait: Bool,
                     device: SportLiveGridRules.Device? = nil, fillsScreen: Bool = true) -> SportHomeLayout {
        let family = device.map(SportLiveGridRules.home)
        let least = minimumCardHeight(family)
        // #448 (Codex R2, medium): a card keeps a usable team name (`minimumWidth`); the sizes never follow the width.
        // Codex fix check: only in a window narrower than the screen.
        let leastWidth = fillsScreen ? 0 : family?.minimumWidth ?? 0
        let laneCard = ((width - 2 * gap) / 3).rounded(.down)
        // A landscape window too narrow for three lanes side by side stacks them, as portrait does.
        if portrait || laneCard < leastWidth {
            // In a narrow window fewer cards go across (3, 2, 1), each section's cards in as many lines as they need.
            let across = SportLiveGridRules.fittingColumns(width: width, gap: gap, minimum: leastWidth,
                                                           most: SportHomeRules.perColumn)
            let count = Double(across)
            let lines = Double((SportHomeRules.perColumn + across - 1) / across)
            let cardWidth = ((width - (count - 1) * gap) / count).rounded(.down)
            let sections = Double(SportHomeRules.Column.allCases.count)
            // Codex 1.14.0 R2 (medium): each section's heading-to-cards gap too, not only the gaps between sections.
            // #432: and each section's button with the gap above it.
            let section = headingHeight + cardGap + cardGap + button
            let cardHeight = ((height - bottom - sections * section - (sections - 1) * cardGap
                               - sections * (lines - 1) * cardGap) / (sections * lines)).rounded(.down)
            return SportHomeLayout(stacked: true, cardWidth: cardWidth, cardHeight: max(least, cardHeight), gap: gap,
                                   headingHeight: headingHeight, family: family, scrolls: cardHeight < least,
                                   perRow: across)
        }
        let cardWidth = laneCard
        // A lane: heading, gap, `rows` cards with gaps between, gap, button, the bottom margin.
        func cardHeight(_ rows: Int) -> Double {
            let count = Double(rows)
            return ((height - headingHeight - bottom - button - (count + 1) * cardGap) / count).rounded(.down)
        }
        // #448 (Codex R1): four rows only when their cards keep the family's least height.
        let rows = cardHeight(4) >= least ? SportHomeRules.rows(fourRowCardHeight: cardHeight(4), allowsFour: allowsFourRows)
            : SportHomeRules.perColumn
        let fitted = cardHeight(rows)
        return SportHomeLayout(stacked: false, cardWidth: cardWidth, cardHeight: max(least, fitted), gap: gap,
                               headingHeight: headingHeight, rows: rows, family: family, scrolls: fitted < least)
    }

    /// #448 (E2): the lane's card at the device's one fixed set (Live now, Coming up and Catch up alike).
    package var metrics: SportHomeCardMetrics {
        SportHomeCardMetrics(width: CGFloat(cardWidth), height: CGFloat(cardHeight), fixed: family)
    }

    /// #426: a lane `span` cards wide (its button is as wide); in portrait a section is the full width.
    package func laneWidth(span: Int) -> Double { Double(span) * cardWidth + Double(max(0, span - 1)) * gap }

    /// #426: cards in one row of a lane: the lane's span in columns, three across in portrait (#448 Codex R2: fewer in
    /// a narrow window, `perRow`).
    package func across(span: Int) -> Int { stacked ? perRow : span }

    package init(
        stacked: Bool,
        cardWidth: Double,
        cardHeight: Double,
        gap: Double,
        headingHeight: Double,
        rows: Int = SportHomeRules.perColumn,
        family: SportLiveGridRules.Sizes? = nil,
        scrolls: Bool = false,
        perRow: Int = SportHomeRules.perColumn,
        phone: Bool = false
    ) {
        self.stacked = stacked
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.gap = gap
        self.headingHeight = headingHeight
        self.rows = rows
        self.family = family
        self.scrolls = scrolls
        self.perRow = perRow
        self.phone = phone
    }
}

/// #448 (Codex fix check): whether the app's window is the whole screen's width. Only a narrower window (split view,
/// Stage Manager) puts fewer Sport cards across (`SportHomeLayout.make`, `SportLiveGridRules.pad`): every full-screen
/// iPad keeps today's columns, an iPad mini in portrait (744 pt, 208 pt pop-up cards) too.
package enum SportWindow {
    /// Pure: `window` is the screen's width (`screen`, in the same orientation) to within a point; no screen known: yes.
    nonisolated package static func fillsScreen(window: Double, screen: Double?) -> Bool {
        guard let screen, screen > 0 else { return true }
        return window >= screen - 1
    }

    #if os(iOS)
    /// The app's window `width` against its scene's screen now.
    @MainActor package static func fillsScreen(width: Double) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return fillsScreen(window: width, screen: scene.map { Double($0.screen.bounds.width) })
    }
    #endif
}

/// Which full list is up.
enum SportHomeList: String, Identifiable {
    case live, comingUp
    var id: String { rawValue }
}

/// One opening of a full list (Codex 1.14.0 fix check): its own identity, so a closing cover releases only the opening
/// it was shown for, never a new one of the same list (a Top Shelf link while it closes).
struct SportHomeListRequest: Identifiable, Equatable {
    let list: SportHomeList
    let generation: Int
    var id: String { "\(list.rawValue).\(generation)" }
}

/// #452 (Codex R1, high): a Coming up session's Record that failed late (its answer after the viewer moved on). Since
/// 1.20.1 its Record pop-up with the error opens over the list instead of closing it first, so it no longer went through
/// the opening's `closeThen` check: an answer that came after the viewer closed Upcoming and opened another Record card
/// closed that card and queued the error for the old game. Now it shows only while the opening that sent it is still the
/// list up and nothing is over it (the app presenter idle: nothing open, closing or waiting; no Choose quality); else it
/// is dropped (the session simply stays unmarked), never closing or replacing a newer pop-up.
enum SportUpcomingLateFailure {
    static func shows(opening: Int, current: SportHomeListRequest?, presenter: AppPresenter, sportPageUp: Bool) -> Bool {
        guard let current, current.list == .comingUp, current.generation == opening else { return false }
        return presenter.idle && !sportPageUp
    }
}

/// #452 (Codex R2, high): All live games closes by itself when a refresh leaves it with no game. With Record or Change
/// recording (or Choose quality) over it, closing the list closed that pop-up first, past its saving guard: edits not yet
/// saved were lost, or a failure in flight was hidden. Now the list stays up, empty, while anything is over it, and closes
/// once that has gone, if it is still empty then. Pure (PigPopUpHostTests).
nonisolated struct SportListAutoClose: Equatable, Sendable {
    /// A refresh emptied the list while a pop-up was over it: it closes once that one has gone.
    private(set) var waiting = false

    /// A refresh says the list closes: true to close it now (nothing over it); with a pop-up over it, false, and the list
    /// waits for that one to go.
    mutating func refreshCloses(covered: Bool) -> Bool {
        waiting = covered
        return !covered
    }

    /// What was over the list has gone: true to close it now (a refresh emptied it meanwhile and it is still empty).
    mutating func uncovered(stillEmpty: Bool) -> Bool {
        guard waiting else { return false }
        waiting = false
        return stillEmpty
    }

    /// The list closed, or another opening began: nothing waits.
    mutating func reset() { waiting = false }
}

/// #489: the later games are asked for after each `/front` answer.
private struct SportHomeLaterAsk: Hashable {
    let answered: Bool
    let at: Date?
}

/// #489: what the columns' pause is timed for: a new share-out, another shape or a new move starts it again.
private struct SportHomeHold: Hashable {
    let wanted: [SportHomeRules.Lane]
    let shape: SportHomeSteady.Shape
    let moved: Date?
}

/// #489: a lane's cards, all one size, in rows of `across` (`SportHomeRules.cell`). A layout, not nested stacks: a card
/// stays the same view when its lane goes from one across to two, so it keeps focus and slides to its new place.
struct SportLaneCards: Layout {
    let across: Int
    let gap: CGFloat
    let rowGap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first?.sizeThatFits(.unspecified) else { return .zero }
        let columns = CGFloat(min(max(1, across), subviews.count))
        let rows = CGFloat(SportHomeRules.cell(subviews.count - 1, across: across).row + 1)
        return CGSize(width: columns * card.width + (columns - 1) * gap, height: rows * card.height + (rows - 1) * rowGap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first?.sizeThatFits(.unspecified) else { return }
        for index in subviews.indices {
            let cell = SportHomeRules.cell(index, across: across)
            subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(cell.column) * (card.width + gap),
                                              y: bounds.minY + CGFloat(cell.row) * (card.height + rowGap)),
                                  proposal: ProposedViewSize(card))
        }
    }
}

/// #452 (Codex R2, high): hears whether the sport presenter has a page up (Choose quality), now and as it changes. A
/// modifier of its own, so a page that comes or goes redraws this and not the Sport home.
private struct SportPageWatch: ViewModifier {
    let presenter: SportPresenter?
    let changed: (Bool) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: presenter?.presented != nil, initial: true) { _, up in changed(up) }
    }
}

struct SportHomePage: View {
    let app: AppModel
    let browse: BrowseModel
    private let model: SportFrontModel
    private let hideScores: HideScoresModel
    @StateObject private var flow = SportRecordFlow()
    @State private var list: SportHomeListRequest?
    /// The list's filters (Mock 5 B: All sports, Following first).
    @State private var sport: String?
    @State private var order: SportHomeRules.Order = .followingFirst
    /// A game pressed in the list: pressed once the list has gone (never a second card over it).
    @State private var chosen: SportsGame?
    /// B2: Catch up's recording in progress whose Stop and delete is being confirmed.
    @State private var deleting: Recording?
    /// An action run once the list has gone (a play from it: the player replaces everything).
    /// #452 (1.20.1): a hold-menu action no longer waits here: its pop-up (Record, Choose quality) opens over the list,
    /// which stays; 1.19.0's return of the list afterwards (#429, `SportListReturn`) went with that.
    @State private var pendingMenu: (@MainActor () -> Void)?
    /// #429: the list tiles' press as their style saw it (a hold never also presses a tile).
    @State private var tilePress = SportListPress()
    /// The game the list's focus arrives on (a Top Shelf link to a game past the home's three cards).
    @State private var arrival: SportsGame.ID?
    /// Codex 1.14.0 R2 (medium): bumped by each opening, so a list already open (or closing) is a new presentation.
    @State private var generation = 0
    /// #489: the followed teams' games past the near window (C-AC), which fill Coming up when it is short.
    @State private var topUp = SportHomeTopUp()
    /// #489: the columns on screen hold while the page is in use (`SportHomeSteady`).
    @State private var steady = SportHomeSteady()
    /// The last focus move (Apple TV); on an iPad a card's touch is `cardPress`.
    @State private var moved: Date?
    /// Focus this page is moving itself (the first arrival, a card that has gone): not a use of the page.
    @State private var steered: String?
    @State private var cardPress = SportListPress()
    /// #489: the first columns wait until the recordings (and the later games, with none near) are known, or `settleTime`.
    @State private var settled = false
    private static let settleTime: Duration = .seconds(3)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// #452 (Codex R2, high): All live games emptied by a refresh while a pop-up is over it closes once that has gone.
    @State private var autoClose = SportListAutoClose()
    @Environment(\.sportPresenter) private var presenter
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if os(tvOS)
    @FocusState private var focus: String?
    /// Focus has come into the page since it appeared (the first arrival is steered to the first live game).
    @State private var arrived = false
    #endif

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        model = browse.sportFront
        hideScores = browse.hideScores
    }

    /// Scores hidden when the answer or the account's preference says so (#278), as every Sport page decides it.
    private var hidden: Bool { Self.scoresHidden(preference: hideScores.hidesSpoilers, front: model.front) }

    nonisolated static func scoresHidden(preference: Bool, front: SportFront?) -> Bool {
        SportSpoilers.hidden(preference: preference, answer: front?.spoilerFree, page: false)
    }

    /// Asks Upcoming (C-AC) for the later games when the near window leaves slots free (#489, `SportHomeTopUp`), after
    /// each `/front` answer. A cancelled ask leaves the answer to the next one.
    private func loadLater() async {
        guard let front = model.front else { return }
        guard let fetch = SportUpcomingLoader.fetch(for: browse.client) else {
            topUp.unavailable()
            return
        }
        guard topUp.due(near: SportHomeRules.comingUp(front).count, follows: front.follows, now: Date()),
              let answer = await SportUpcomingPaging.probeAnswer(SportHomeTopUp.query, fetch: fetch) else { return }
        topUp.hear(answer, follows: front.follows, now: Date())
    }

    /// #489: every column's content is known: the recordings have come (or failed), and with nothing in the near window
    /// so have the later games. Until then the placeholders stay, so the columns do not move a moment after they show.
    private var known: Bool {
        guard let front = model.front else { return false }
        let recordings = browse.isFixture || browse.recordingStore.loaded || browse.recordingsError != nil
        return recordings && (topUp.heard || !SportHomeRules.comingUp(front).isEmpty)
    }

    var body: some View {
        // What the full list's pop-up is drawn from: SwiftUI draws it with the page's values as this body last ran, so the
        // body follows them. Without it a Top Shelf link's list opened on its first game (`arrival` was still nil).
        let _ = (arrival, sport, order, generation, model.labels)
        TimelineView(.periodic(from: .now, by: 30)) { context in
            #if os(iOS)
            if SportFrontView.phone(width: sizeClass) {
                phonePage(now: context.date)
            } else {
                GeometryReader { proxy in
                    page(size: proxy.size, now: context.date)
                }
                .ignoresSafeArea()
            }
            #else
            GeometryReader { proxy in
                page(size: proxy.size, now: context.date)
            }
            #endif
        }
        #if os(tvOS)
        .pigTabRootTop("sport")
        #endif
        .whileVisible { await model.keepFresh(preferences: hideScores) }
        // #342: the splash lands once the first answer (or error) is in, never on the placeholders.
        .splashPageReady("Sport", when: model.state != .loading && (model.front == nil || settled || known))
        .task { await model.loadLabels(enabled: browse.sportFollowsEnabled) }
        // Catch up is this login's recordings: read when the page appears (the shared list, if not fresh).
        .task { await browse.loadRecordingsIfStale(quietly: true) }
        .onChange(of: hideScores.hidesSpoilers) { Task { await model.load() } }
        // #489: Coming up's later games, asked after each `/front` answer (only when due).
        .task(id: SportHomeLaterAsk(answered: model.front != nil, at: model.updatedAt)) { await loadLater() }
        .onChange(of: known, initial: true) { _, now in if now { settled = true } }
        .task(id: model.front != nil) {
            guard model.front != nil, !settled else { return }
            try? await Task.sleep(for: Self.settleTime)
            if !Task.isCancelled { settled = true }
        }
        .sportRecordFlow(flow, app: app)
        .stopAndDeleteQuestion($deleting) { recording in
            SportGamePress.recordingAction(.delete, gameId: recording.gameId ?? "", recordingId: recording.id, app: app,
                                           confirmedLive: true)
        }
        // #452 (1.20.1): the list stays under the pop-ups opened from it (Record, Choose quality): one level over it.
        .pigPopUp(item: $list, afterClose: afterListClosed, staysUnder: true) { shown in
            #if os(tvOS)
            overList(listCard(shown.list).pigPopUpPresentation(width: nil))
            #else
            listCard(shown.list)
            #endif
        }
        // #452 (1.20.1): a play started while the list is up (Choose quality's pick over it on the iPad) closes it: the
        // player replaces everything, and the list is not there under it afterwards.
        .onChange(of: app.pagesCovered) { _, covered in
            if covered, list != nil { list = nil }
        }
        .onChange(of: model.front) { _, front in
            // 1.15.0: Upcoming keeps itself in step (an emptied list says so; a gone row moves focus to its neighbour).
            guard let shown = list?.list, shown == .live, let front else { return }
            let all = listBase(shown, front: front)
            switch SportHomeRules.listAfterRefresh(sport: sport, available: SportHomeRules.sports(all, in: front), count: all.count) {
            case .keep: break
            case .allSports: sport = nil
            case .close:
                // #452 (Codex R2, high): not while Record, Change recording or Choose quality is over the list: closing
                // it would close that pop-up first, past its saving guard. The list stays up, empty, until that has gone.
                if autoClose.refreshCloses(covered: listCovered(sportPageUp: presenter?.presented != nil)) { list = nil }
            }
        }
        // #452 (Codex R2, high): the pop-up over the list has gone (the app presenter idle again: nothing open, closing or
        // queued; Choose quality closed): a list a refresh emptied meanwhile closes now. Apple TV: the list's cover is
        // kept until then too, so the pop-up its cover presents (`appPopUpsOver`, `sportPagesOver`) is never taken with it.
        .onChange(of: app.presenter.idle) { _, idle in
            if idle { listUncovered(sportPageUp: presenter?.presented != nil) }
        }
        .modifier(SportPageWatch(presenter: presenter) { up in
            if !up { listUncovered(sportPageUp: false) }
        })
        .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
            chosen = nil
            pendingMenu = nil
            autoClose.reset()
            list = nil
        }
    }

    /// #452 (Codex R2, high): a pop-up is over the full list: Record or Change recording (the app presenter not idle:
    /// opening, up, closing or queued), or Choose quality (`sportPageUp`, the sport presenter's).
    private func listCovered(sportPageUp: Bool) -> Bool {
        !app.presenter.idle || sportPageUp
    }

    /// #452 (Codex R2, high): nothing is over the list now: All live games, emptied by a refresh while something was,
    /// closes if it is still empty (a later refresh may have brought games back).
    private func listUncovered(sportPageUp: Bool) {
        guard !listCovered(sportPageUp: sportPageUp) else { return }
        let empty = list?.list == .live && (model.front.map { listBase(.live, front: $0).isEmpty } ?? false)
        if autoClose.uncovered(stillEmpty: empty) { list = nil }
    }

    // MARK: Layout

    @ViewBuilder
    private func page(size: CGSize, now: Date) -> some View {
        #if os(tvOS)
        // The system's safe area is the margin (80 pt a side, 60 below: Mock 4's x 75 and bottom 53).
        let inset = EdgeInsets(top: PigSpacing.xxs, leading: 0, bottom: 0, trailing: 0)
        let portrait = false
        let device = SportLiveGridRules.Device.tv
        #else
        let metrics = PadMetrics(width: size.width, height: size.height)
        let inset = EdgeInsets(top: CGFloat(PadMetrics.contentTop), leading: metrics.margin, bottom: 0, trailing: metrics.margin)
        let portrait = !metrics.landscape
        // #448 (E2): the 13-inch's or the 11-inch's card family, by the window (`PadMetrics.size`).
        let device = SportLiveGridRules.padDevice(width: Double(size.width), height: Double(size.height))
        // #448 (Codex fix check): fewer cards across only in a window narrower than the screen.
        let fills = SportWindow.fillsScreen(width: Double(size.width))
        #endif
        let stale = model.state.isStale
        let room = CGSize(width: size.width - inset.leading - inset.trailing,
                          height: size.height - inset.top - (stale ? SportHomeLayout.notice : 0))
        #if os(tvOS)
        let fills = true
        #endif
        let layout = SportHomeLayout.make(width: room.width, height: room.height, portrait: portrait, device: device,
                                          fillsScreen: fills)
        VStack(alignment: .leading, spacing: 0) { states(layout: layout, now: now) }
        .padding(inset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front")
    }

    #if os(iOS)
    /// The iPhone's: the page's header, then one column that scrolls.
    private func phonePage(now: Date) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            SportTabHeader(now: now)
            GeometryReader { proxy in
                let layout = SportHomeLayout.phone(width: Double(proxy.size.width) - 2 * SportPhoneHomeMetrics.margin)
                VStack(alignment: .leading, spacing: 0) { states(layout: layout, now: now) }
                    .padding(.horizontal, SportPhoneHomeMetrics.margin)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("sport.front")
            }
        }
    }
    #endif

    /// What the page shows for its state: the shapes while it loads, the error, or its sections.
    @ViewBuilder
    private func states(layout: SportHomeLayout, now: Date) -> some View {
        let stale = model.state.isStale
        switch model.state {
        case .loading:
            placeholder(layout)
        case .failed(let failure):
            PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.front.error", schedule: model.schedule)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty, .emptyStale, .content, .stale:
            if stale {
                PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.front.stale")
                    .frame(height: SportHomeLayout.notice, alignment: .center)
            }
            if model.front != nil, !settled, !known {
                placeholder(layout)
            } else if let front = model.front {
                // #448 (Codex R1, medium): cards at their least height in a short window: the page scrolls.
                if layout.scrolls {
                    ScrollView(.vertical) {
                        columns(front, layout: layout, now: now)
                            .padding(.bottom, layout.phone ? SportPhoneHomeMetrics.foot : 0)
                    }
                    .scrollIndicators(layout.phone ? .hidden : .automatic)
                } else {
                    columns(front, layout: layout, now: now)
                }
            }
        }
    }

    @ViewBuilder
    private func placeholder(_ layout: SportHomeLayout) -> some View {
        #if os(iOS)
        if layout.phone { SportPhoneHomePlaceholder(layout: layout) } else { SportHomePlaceholder(layout: layout) }
        #else
        SportHomePlaceholder(layout: layout)
        #endif
    }

    @ViewBuilder
    private func columns(_ front: SportFront, layout: SportHomeLayout, now: Date) -> some View {
        let catchUp = SportHomeRules.catchUp(browse.recordings) { browse.isBeingRemoved($0) }
        let live = SportHomeRules.live(front)
        let near = SportHomeRules.comingUp(front)
        let comingUp = topUp.comingUp(near: near, front: front)
        // #437 (Codex R2, high): a failed ask never hides the way into Upcoming.
        let unknown = comingUp.isEmpty && topUp.unsure
        // #489: no empty columns; the ones on screen hold while the page is in use.
        let wanted = layout.phone
            ? SportHomeRules.phoneLanes(catchUp: catchUp.count, live: live.count, comingUp: comingUp.count, unknown: unknown)
            : SportHomeRules.lanes(catchUp: catchUp.count, live: live.count, comingUp: comingUp.count,
                                   rows: layout.rows, stacked: layout.stacked, unknown: unknown)
        let shape = SportHomeSteady.Shape(rows: layout.rows, stacked: layout.stacked)
        if wanted.isEmpty {
            // Nothing in any column: one message, never three (with nothing followed, how to start).
            SportFollowEmpty(app: app, settings: browse.sportFollowsEnabled,
                             title: front.isEmpty ? PageWords.followTitle : PageWords.nothingOnTitle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { steady.release() }
        } else {
            let lanes = steady.lanes(wanted, shape: shape)
            let limit = { (column: SportHomeRules.Column) in lanes.first { $0.column == column }?.limit ?? 0 }
            let sections = ForEach(lanes, id: \.column) { lane in
                switch lane.column {
                case .catchUp:
                    section(lane, count: catchUp.count, layout: layout, front: front) {
                        laneCards(catchUp, lane: lane, layout: layout) { recording in
                            catchUpCard(recording, front: front, layout: layout)
                        }
                    }
                case .liveNow:
                    section(lane, count: live.count, layout: layout, front: front) {
                        laneCards(live, lane: lane, layout: layout) { game in
                            gameCard(game, kind: .live, front: front, layout: layout, now: now)
                        }
                    }
                case .comingUp:
                    section(lane, count: SportHomeTopUp.count(near: near.count, total: comingUp.count, limit: lane.limit),
                            layout: layout, front: front, unknown: unknown) {
                        laneCards(comingUp, lane: lane, layout: layout) { game in
                            gameCard(game, kind: .comingUp, front: front, layout: layout, now: now)
                        }
                    }
                }
            }
            Group {
                if layout.stacked {
                    VStack(alignment: .leading, spacing: CGFloat(layout.sectionGap)) { sections }
                } else {
                    HStack(alignment: .top, spacing: CGFloat(layout.gap)) { sections }
                }
            }
            .task(id: SportHomeHold(wanted: wanted, shape: shape, moved: lastMove)) { await settleColumns(wanted, shape: shape) }
            .onDisappear { steady.release() }
            #if os(tvOS)
            // #489: a card that has gone (its game went live, or ended) hands focus to where it went, or its neighbour.
            .onChange(of: drawn(lanes, catchUp: catchUp, live: live, comingUp: comingUp, unknown: unknown)) { old, new in
                if let target = SportHomeRules.focusAfter(focus, before: old, after: new) { steer(to: target) }
            }
            .defaultFocus($focus, SportHomeRules.firstFocus(catchUp: catchUp, live: live, comingUp: comingUp))
            // Codex 1.14.0 R2 (high): the tab bar hands focus to the nearest card below it; the first arrival goes on to
            // the first live game (SportHomeRules.arrivalFocus), as the spec's entry point says.
            .onChange(of: focus) { old, new in
                if old != nil, new != nil, new != steered { moved = Date() }
                if new == steered { steered = nil }
                guard !arrived, new != nil else { return }
                arrived = true
                if let target = SportHomeRules.arrivalFocus(from: old, to: new,
                                                            first: SportHomeRules.firstFocus(catchUp: catchUp, live: live, comingUp: comingUp)) {
                    steer(to: target)
                }
            }
            .onDisappear { arrived = false }
            #endif
            .onChange(of: model.reveal, initial: true) { _, value in
                reveal(value, live: live, comingUp: comingUp, limits: (limit(.liveNow), limit(.comingUp)))
            }
        }
    }

    /// A Top Shelf game link (`SportFrontModel.reveal`): focus goes to its card when the home shows it, else to the column.
    private func reveal(_ value: SportsGame.ID?, live: [SportsGame], comingUp: [SportsGame],
                        limits: (live: Int, comingUp: Int)) {
        guard let id = value else { return }
        switch SportHomeRules.revealTarget(id, live: live, comingUp: comingUp, liveLimit: limits.live,
                                           comingUpLimit: limits.comingUp) {
        case .card(let column)?:
            #if os(tvOS)
            // Codex 1.14.0 fix check: the link's card wins over the first-arrival steer to the first live game.
            arrived = true
            Task { focus = SportHomeRules.cardID(column, id) }
            #else
            _ = column
            #endif
        case .list(let column)?:
            sport = nil
            arrival = id
            openList(column == .liveNow ? .live : .comingUp)
        case nil:
            break
        }
        model.revealed()
    }

    /// #489: when the page was last used: the last focus move, or a card's touch.
    private var lastMove: Date? { [moved, cardPress.began, cardPress.ended].compactMap { $0 }.max() }

    /// #489: takes the columns wanted now, once nothing has moved for `SportHomeSteady.quiet` (at once when they are
    /// already on screen, or on the Apple TV while no card has focus).
    private func settleColumns(_ wanted: [SportHomeRules.Lane], shape: SportHomeSteady.Shape) async {
        guard steady.waits(wanted, shape: shape) else {
            steady.take(wanted, shape: shape)
            return
        }
        var wait = SportHomeSteady.wait(since: lastMove, now: Date())
        #if os(tvOS)
        if focus == nil { wait = 0 }
        #endif
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
        }
        withAnimation(reduceMotion ? nil : PigMotion.reorder) { steady.take(wanted, shape: shape) }
    }

    #if os(tvOS)
    private func steer(to target: String) {
        steered = target
        Task { focus = target }
    }

    /// The columns as drawn, for `SportHomeRules.focusAfter`.
    private func drawn(_ lanes: [SportHomeRules.Lane], catchUp: [Recording], live: [SportsGame], comingUp: [SportsGame],
                       unknown: Bool) -> [SportHomeRules.Drawn] {
        lanes.map { lane in
            let ids: [String]
            switch lane.column {
            case .catchUp: ids = SportHomeRules.shown(catchUp, limit: lane.limit).map { String($0.id) }
            case .liveNow: ids = SportHomeRules.shown(live, limit: lane.limit).map(\.id)
            case .comingUp: ids = SportHomeRules.shown(comingUp, limit: lane.limit).map(\.id)
            }
            return SportHomeRules.Drawn(column: lane.column, ids: ids,
                                        button: SportHomeRules.opens(lane.column, count: ids.count, unknown: unknown))
        }
    }
    #endif

    /// A lane's cards in rows: one a row in a column, two in a two-lane column (#426), three across in portrait. #489: one
    /// flat list placed by `SportLaneCards`, so a card keeps its identity (and focus) when its lane changes width.
    private func laneCards<Item: Identifiable, Card: View>(_ items: [Item], lane: SportHomeRules.Lane,
                                                           layout: SportHomeLayout,
                                                           @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        SportLaneCards(across: layout.across(span: lane.span), gap: CGFloat(layout.gap),
                       rowGap: CGFloat(layout.rowGap)) {
            ForEach(SportHomeRules.shown(items, limit: lane.limit)) { item in card(item) }
        }
    }

    private func section<Cards: View>(_ lane: SportHomeRules.Lane, count: Int, layout: SportHomeLayout,
                                      front: SportFront, unknown: Bool = false,
                                      @ViewBuilder cards: () -> Cards) -> some View {
        let column = lane.column
        let width = CGFloat(layout.laneWidth(span: lane.span))
        return VStack(alignment: .leading, spacing: CGFloat(layout.rowGap)) {
            heading(column, count: count, note: column == .liveNow && front.scoresUnavailable, phone: layout.phone)
                .frame(height: CGFloat(layout.headingHeight), alignment: .bottomLeading)
            if count == 0 {
                Text(unknown ? SportUpcomingPaging.incompleteWords : column.emptyWords).font(.system(size: layout.metrics.name)).foregroundStyle(Color.pigSecondary)
                    .frame(width: width, alignment: .topLeading)
                    .accessibilityIdentifier("sport.home.\(column.rawValue).empty")
            } else {
                cards()
            }
            // #432 (A2, B2): the lane's button under its cards, at the lane's width; a lane that has just
            // emptied has none (its words), except Coming up while its later games could not be read (#437 Codex R2).
            if SportHomeRules.opens(column, count: count, unknown: unknown) { laneButton(column, phone: layout.phone) }
        }
        .frame(width: layout.stacked ? nil : width, alignment: .topLeading)
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.home.\(column.rawValue)")
    }

    /// "Live now 15": the title and the count in grey. #432 (A2): no chevron and never a focus target; the lane's button
    /// opens the list (on the Apple TV focus goes cards -> button, one way into each list).
    private func heading(_ column: SportHomeRules.Column, count: Int, note: Bool, phone: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(column.title).font(phone ? SportHomeHeadingMetrics.phoneTitle : SportHomeHeadingMetrics.title)
            Text("\(count)").font(phone ? SportHomeHeadingMetrics.phoneCount : SportHomeHeadingMetrics.count).foregroundStyle(Color.pigSecondary).pigFigures()
            if note {
                Text(SportFrontBannerRules.noScoresTitle).font(SportHomeHeadingMetrics.note).foregroundStyle(Color.pigSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("sport.front.scoresUnavailable")
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color.pigText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(column.title), \(count)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("sport.home.heading.\(column.rawValue)")
    }

    /// #432 (A2, B2): "All recordings", "All live games", "All coming up": full lane width, the cards' corner.
    private func laneButton(_ column: SportHomeRules.Column, phone: Bool) -> some View {
        Button { open(column) } label: { Text(column.buttonTitle).lineLimit(1) }
            .buttonStyle(SportHomeLaneButtonStyle(height: CGFloat(SportHomeLayout.button), small: phone))
            #if os(tvOS)
            .focused($focus, equals: SportHomeRules.buttonID(column))
            #endif
            .accessibilityIdentifier(SportHomeRules.buttonID(column))
    }

    private func open(_ column: SportHomeRules.Column) {
        switch column {
        case .catchUp: app.requestedTab = "recordings"
        case .liveNow: sport = nil; order = .followingFirst; arrival = nil; openList(.live)
        case .comingUp: openUpcoming(at: nil)
        }
    }

    private func openUpcoming(at game: SportsGame.ID?) {
        sport = nil
        order = .followingFirst
        arrival = game
        openList(.comingUp)
    }

    // MARK: Cards

    private func mark(_ game: SportsGame) -> PigRecordingState? {
        SportHomeRules.mark(game, waiting: SportFutureRecord.waiting(game, answered: presenter?.futureAnswer(game)) != nil)
    }

    private func gameCard(_ game: SportsGame, kind: SportHomeGameCard.Kind, front: SportFront, layout: SportHomeLayout,
                          now: Date) -> some View {
        let column: SportHomeRules.Column = kind == .live ? .liveNow : .comingUp
        // #489: a later game from the season's schedule has nothing to record or watch yet (no listing): no mark, no menu,
        // and a press shows it in All coming up.
        let near = front.game(game.id).map { $0.nextRound != true } ?? false
        let planned = kind == .comingUp && !near ? topUp.planned(game.id) : nil
        let timed = planned?.timeValid ?? true
        let mark = planned == nil ? mark(game) : nil
        let top = SportHomeRules.topLine(game, labels: model.labels)
        let scores = kind == .live ? SportHomeRules.scores(game, in: front, hidden: hidden) : nil
        let status = kind == .live ? SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now)
            : { let when = SportHomeRules.when(game.start, timed: timed); return timed ? "\(when.day) \(when.time)" : when.day }()
        return Button {
            // The iPhone: letting go of a hold is never also a press (its hold menu is a sheet).
            if layout.phone, !cardPress.take(now: Date()) { return }
            if planned != nil { openUpcoming(at: game.id) } else { SportGamePress.select(game, app: app, presenter: presenter) }
        } label: {
            SportHomeGameCard(kind: kind, game: game, front: front, labels: model.labels, hidden: hidden, now: now,
                              client: browse.client, metrics: layout.metrics, mark: mark, timed: timed)
        }
        .buttonStyle(SportGameTileStyle(press: $cardPress))
        #if os(tvOS)
        .focused($focus, equals: SportHomeRules.cardID(column, game.id))
        #endif
        .pigHoldMenu(game.title, offers: { planned == nil && SportCardMenu.offers(flow: flow, game: game, presenter: presenter) }) {
            if planned == nil { SportCardMenu(flow: flow, game: game) }
        }
        .accessibilityLabel(SportHomeSpeech.game(game, competition: top.competition, status: status, scores: scores,
                                                 mark: mark, followed: game.followed == true))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    private func catchUpCard(_ recording: Recording, front: SportFront, layout: SportHomeLayout) -> some View {
        let card = SportHomeRules.catchUpCard(recording, front: front, labels: model.labels)
        // #448 item 3: the game's competition logo, else its league's from the front page's cards.
        let logo = recording.gameId.flatMap { front.game($0) }?.cachedCompetitionLogo
            ?? SportHomeRules.competitionLogo(league: card.league, in: front.games)
        let gameId = recording.gameId ?? ""
        return Button {
            if layout.phone, !cardPress.take(now: Date()) { return }
            // Item 11: one still being recorded asks Watch from start or Watch from live.
            SportGamePress.playRecording(.watch, gameId: gameId, recordingId: recording.id, exact: true, asksLive: true,
                                         app: app)
        } label: {
            SportHomeCatchUpCard(card: card, logo: logo, client: browse.client, metrics: layout.metrics,
                                 art: SportHomeRules.lineArt(league: card.league,
                                                             sport: card.sport ?? card.league.map { SportFrontLayout.sport(of: $0, in: front) },
                                                             compact: false))
        }
        .buttonStyle(SportGameTileStyle(press: $cardPress))
        #if os(tvOS)
        .focused($focus, equals: SportHomeRules.cardID(.catchUp, String(recording.id)))
        #endif
        .pigHoldMenu(card.sides.count == 2 ? "\(card.sides[0].name) v \(card.sides[1].name)" : card.title) {
            PigHoldButton("Start again") {
                SportGamePress.playRecording(.fromStart, gameId: gameId, recordingId: recording.id, exact: true, app: app)
            }
            .accessibilityIdentifier("menu.startAgain")
            PigHoldButton(RecordingActions.watchedLabel(watched: false)) {
                SportGamePress.recordingAction(.toggleWatched, gameId: gameId, recordingId: recording.id, app: app,
                                               watched: true)
            }
            .accessibilityIdentifier("menu.watched")
            PigHoldButton("Delete", role: .destructive) {
                SportGamePress.recordingAction(.delete, gameId: gameId, recordingId: recording.id, app: app,
                                               asksFirst: { deleting = $0 })
            }
            .accessibilityIdentifier("menu.delete")
        }
        .accessibilityLabel(SportHomeSpeech.catchUp(card))
        .accessibilityIdentifier("sport.home.recording.\(recording.id)")
    }

    // MARK: The full lists (Mock 5 B)

    private func listBase(_ shown: SportHomeList, front: SportFront) -> [SportsGame] {
        shown == .live ? SportFrontBannerRules.tvRow(front).live : SportHomeRules.comingUp(front)
    }

    private func listGames(_ shown: SportHomeList, front: SportFront) -> [SportsGame] {
        SportHomeRules.filtered(listBase(shown, front: front), sport: sport, order: order, in: front)
    }

    @ViewBuilder
    private func listCard(_ shown: SportHomeList) -> some View {
        if shown == .comingUp, let front = model.front {
            // 1.15.0 (Mock 6): Coming up opens Upcoming, its own list (Following / All events, the filters, the sessions
            // panel). A press that plays closes it first and acts once it has gone.
            // Codex 1.15.0 R1 (medium): an action belongs to the opening that started it: a late one (a Record answered
            // after this pop-up closed and another list opened) never closes the newer list or acts over it.
            // #452 (1.20.1): Record (a row's press before it airs, or the hold menu's Record and Choose quality) opens
            // over Upcoming, which stays where it was under it (before, #429 closed it and opened it again afterwards).
            let owner = generation
            let upcoming = SportUpcomingCard(app: app, browse: browse, front: front, frontAt: model.receivedAt, labels: model.labels, flow: flow,
                                             arriveAt: arrival,
                                             menuThen: { _, action in
                                                 guard list?.list == .comingUp, list?.generation == owner else { return }
                                                 action()
                                             },
                                             failureThen: { action in
                                                 // #452 (Codex R1, high): only this opening, with nothing over it.
                                                 guard SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: app.presenter,
                                                                                      sportPageUp: presenter?.presented != nil) else { return false }
                                                 action()
                                                 return true
                                             }) { action in
                guard list?.list == .comingUp, list?.generation == owner else { return }
                pendingMenu = action
                list = nil
            }
            #if os(tvOS)
            upcoming
            #else
            PadCard(width: .wide, chrome: PadIdiom.isPad, hug: false, close: { list = nil }) { upcoming }
            #endif
        } else if shown == .live, let front = model.front {
            // 1.20.0 (L2b): All live games is the home's Live now card at fixed sizes in an even 3-column grid
            // (`SportLiveGridRules`), the next row cut through its badges.
            let all = listBase(shown, front: front)
            let games = listGames(shown, front: front)
            let title = SportHomeRules.Column.liveNow.title
            let pills = SportHomeListPills(sports: SportHomeRules.sports(all, in: front), sport: $sport, order: $order)
            #if os(tvOS)
            let grid = SportLiveGridRules.tv(count: games.count)
            SportLiveGridTVCard(title: title, count: SportHomeRules.gamesCount(games.count), pills: pills, games: games,
                                now: front.now, grid: grid, arriveAt: arrival) { game in
                listTile(game, front: front, grid: grid)
            }
            #else
            // #454 (1.20.1, F1): the pop-up is the screen less 24 pt a side and draws its own card (`SportPadHomeList`);
            // its sizes are Board F's fixed numbers, chosen by the window's size (`SportLiveGridRules.pad`).
            if !PadIdiom.isPad {
                PigPopUpSheet(fit: .ownScroll, close: { list = nil }) {
                    SportPhoneLiveList(title: title, count: SportHomeRules.gamesCount(games.count), pills: pills, games: games,
                                       arriveAt: arrival, close: { list = nil }) { game in
                        listButton(game) {
                            SportPhoneListRow(live: game, front: front, hidden: hidden, now: Date(), mark: mark(game),
                                              last: game.id == games.last?.id, client: browse.client)
                        }
                    }
                }
            } else {
                GeometryReader { proxy in
                    let grid = SportLiveGridRules.pad(screenWidth: Double(proxy.size.width),
                                                      screenHeight: Double(proxy.size.height), count: games.count,
                                                      fillsScreen: SportWindow.fillsScreen(width: Double(proxy.size.width)))
                    PadCard(width: .wide, chrome: false, maxHeight: grid.popUpHeight, close: { list = nil }) {
                        SportPadHomeList(title: title, count: SportHomeRules.gamesCount(games.count), pills: pills, games: games,
                                         grid: grid, arriveAt: arrival) { game in
                            listTile(game, front: front, grid: grid)
                        }
                    }
                }
                .ignoresSafeArea(.container)
            }
            #endif
        }
    }

    private func listTile(_ game: SportsGame, front: SportFront, grid: SportLiveGridRules.Grid) -> some View {
        let mark = mark(game)
        let metrics = SportHomeCardMetrics(width: CGFloat(grid.columnWidth), height: CGFloat(grid.sizes.tileHeight),
                                           fixed: grid.sizes)
        let probe = SportLiveGridProbe.prefix(game.id)
        return listButton(game) {
            SportLiveGridTile(game: game, front: front, labels: model.labels, hidden: hidden, now: Date(),
                              client: browse.client, metrics: metrics, mark: mark, probe: probe)
        }
        .sportLiveGridProbes(probe)
    }

    /// A game in All live games, however it is drawn: its press, its hold menu.
    private func listButton(_ game: SportsGame, @ViewBuilder label: () -> some View) -> some View {
        // #429 (1.19.0): a hold never also presses the tile (`tilePress`); the menu opens over the list.
        Button {
            guard tilePress.take(now: Date()) else { return }
            // #452 (1.20.1): Record (a game whose airing has ended) opens over the list, which stays; a play closes it.
            if SportGamePress.opensPopUp(game, app: app) {
                SportGamePress.select(game, app: app, presenter: presenter)
                return
            }
            chosen = game
            list = nil
        } label: {
            label()
        }
        .buttonStyle(SportGameTileStyle(press: $tilePress))
        .pigHoldMenu(game.title, offers: { SportCardMenu.offers(flow: flow, game: game, presenter: presenter) }) {
            SportCardMenu(flow: flow, game: game)
        }
        // #452 (1.20.1): no gate: the menu's Record and Choose quality open their pop-ups over the list, which stays
        // (before, #429 closed it, ran the action and opened the list again on this tile afterwards).
        .environment(\.sportMenuGate, nil)
        .accessibilityIdentifier("sport.home.list.game.\(game.id)")
    }

    private func openList(_ shown: SportHomeList) {
        // Codex 1.15.0 R2 (medium): an action queued by the list closing now never runs over the newer one.
        pendingMenu = nil
        // #452 (Codex R2, high): an earlier opening's wait to close never closes this one.
        autoClose.reset()
        generation += 1
        list = SportHomeListRequest(list: shown, generation: generation)
    }

    private func afterListClosed() {
        // Codex fix check: a replacement list (a Top Shelf link while one is open) keeps its arrival.
        if list == nil { arrival = nil }
        if let action = pendingMenu {
            pendingMenu = nil
            // Codex 1.15.0 R2 (medium): a list shown meanwhile would cover what the action opens (an Undo): it is dropped.
            if list == nil { action() }
        }
        guard let game = chosen else { return }
        chosen = nil
        SportGamePress.select(game, app: app, presenter: presenter)
    }

    #if os(tvOS)
    /// #452 (1.20.1): on the Apple TV the list's cover presents the app's pop-ups (Record, Change recording) and the
    /// screen's Choose quality over itself while it is up (a cover cannot present over another from under it): they open
    /// over the list, which stays under their backdrop, and Menu on them goes back to the row that opened them.
    @ViewBuilder
    private func overList(_ card: some View) -> some View {
        let layered = card.appPopUpsOver(app.presenter, app: app, browse: browse)
        if let presenter {
            layered.sportPagesOver(presenter, app: app, browse: browse) { listPageDismissed(presenter) }
        } else {
            layered
        }
    }

    /// #452: Choose quality over the list has gone. A pick's play waits for the list to close too (the player replaces
    /// everything, and cannot present over the list's cover); Menu on it leaves the list up.
    private func listPageDismissed(_ presenter: SportPresenter) {
        guard presenter.actsAfterClose, list != nil else {
            presenter.dismissed()
            return
        }
        pendingMenu = { presenter.dismissed() }
        list = nil
    }
    #endif
}

extension SportGamePress {
    /// #452 (1.20.1): whether a game's press opens the Record pop-up (before it airs, or Record when it's listed) rather
    /// than playing: from a full list it then opens over the list, which stays. Watch and a finished game's recording
    /// close the list first (the player replaces everything).
    static func opensPopUp(_ game: SportsGame, app: AppModel) -> Bool {
        guard !game.terminal else { return false }
        return opensPopUp(SportCardRules.select(game, now: Date(), recordings: app.browse?.recordings ?? []))
    }

    /// Pure; tested (SportHoldMenuTests).
    nonisolated static func opensPopUp(_ choice: SportCardRules.Select) -> Bool {
        switch choice {
        case .record, .recordWhenListed: true
        case .watch, .playRecording, .playRecordingFromStart, .none: false
        }
    }
}

// Mock 5 B's pills (`SportHomeListPills`) are the shared Sport list filter's since 1.19.0 (#433): SportListFilter.swift.

#if os(iOS)
/// The iPad's All live games card: the header (title, count, pills), then the even 3-column grid of the home's Live
/// now cards at fixed sizes (1.20.0, L2b: `SportLiveGridRules.pad`). #454 (1.20.1, F1): the card is the screen less
/// 24 pt a side; a list longer than it runs under its bottom edge, the cut row the only scroll cue.
/// #429 (1.19.0 Codex R1, medium): `arriveAt`, the held row a hold-menu action's return (or a Top Shelf link) brings
/// the list back on, is scrolled into view once the reopened list has laid out (`SportListReturn.scrollTarget`).
struct SportPadHomeList<Tile: View>: View {
    let title: String
    let count: String
    let pills: SportHomeListPills
    let games: [SportsGame]
    let grid: SportLiveGridRules.Grid
    var arriveAt: SportsGame.ID? = nil
    @ViewBuilder let tile: (SportsGame) -> Tile

    var body: some View {
        // #454 (1.20.1, F1): the pop-up's own card at its fixed width, padding and corner; a list that scrolls runs under
        // its bottom edge (no padding there), one that fits keeps the padding and the card gets shorter.
        let shape = RoundedRectangle(cornerRadius: CGFloat(grid.popUpCorner), style: .continuous)
        VStack(alignment: .leading, spacing: CGFloat(SportLiveGridRules.padHeaderGap)) {
            HStack(alignment: .firstTextBaseline, spacing: PadMetrics.gap) {
                Text(title).font(.system(size: PigPadType.title, weight: .heavy)).accessibilityAddTraits(.isHeader)
                Text(count).font(.system(size: PigPadType.cardTitle)).foregroundStyle(Color.pigSecondary)
                Spacer(minLength: PadMetrics.gap)
                pills
            }
            .frame(height: CGFloat(SportLiveGridRules.padHeader))
            .accessibilityIdentifier("sport.list.heading")
            ScrollViewReader { proxy in
                ScrollView {
                    // As the Recordings Library: fixed, even columns with the Library's gap.
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(CGFloat(grid.columnWidth)), spacing: CGFloat(grid.gap),
                                                                 alignment: .top),
                                             count: grid.columns),
                              alignment: .leading, spacing: CGFloat(grid.gap)) {
                        ForEach(games) { game in
                            tile(game)
                                .frame(width: CGFloat(grid.columnWidth), height: CGFloat(grid.sizes.tileHeight))
                                .id(game.id)
                        }
                    }
                }
                .frame(height: CGFloat(grid.visibleHeight), alignment: .top)
                .accessibilityIdentifier("sport.list.scroll")
                .scrollIndicators(.hidden)
                .onAppear {
                    // After the reopened list's first layout, so a row below the fold is there to scroll to.
                    guard let target = SportListReturn.scrollTarget(arriveAt, in: games.map(\.id)) else { return }
                    Task { @MainActor in proxy.scrollTo(target, anchor: .center) }
                }
            }
        }
        .padding(.top, CGFloat(grid.popUpPadding))
        .padding(.horizontal, CGFloat(grid.popUpPadding))
        .padding(.bottom, grid.scrolls ? 0 : CGFloat(grid.popUpPadding))
        .frame(width: CGFloat(grid.popUpWidth), alignment: .topLeading)
        .background(Color.pigSurface, in: shape)
        .clipShape(shape)
    }
}
#endif

nonisolated enum SportHomeHeadingMetrics {
    static let phoneTitle: Font = .system(size: CGFloat(SportPhoneHomeMetrics.title), weight: .bold)
    static let phoneCount: Font = .system(size: CGFloat(SportPhoneHomeMetrics.count))
    #if os(tvOS)
    static let title: Font = .system(size: PigType.sectionTitle, weight: .heavy)
    static let count: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let note: Font = .system(size: PigType.caption)
    static let pill: Font = .system(size: PigType.secondary, weight: .semibold)
    static let inset: CGFloat = PigSpacing.s
    #else
    static let title: Font = .system(size: PigPadType.title, weight: .heavy)
    static let count: Font = .system(size: PigPadType.cardTitle, weight: .semibold)
    static let note: Font = .system(size: PigPadType.small)
    static let pill: Font = .system(size: PigPadType.label, weight: .semibold)
    static let inset: CGFloat = 6
    #endif
}

/// #432 (Board A, A2; Board B, B2): a lane's full-width button under its cards, with the cards' corner radius (not a
/// pill). Apple TV (A2-btnfocus): translucent white at rest, the rose fill with dark words when focused, the shared lift
/// and ring (the primary action's colours, `PigPrimaryButtonStyle`); iPad: the translucent bar with the text colour.
struct SportHomeLaneButtonStyle: ButtonStyle {
    let height: CGFloat
    /// The iPhone's type.
    var small = false
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        #if os(tvOS)
        configuration.label
            .font(PigButtonType.tv)
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: max(height, PigButtonType.tvMinHeight))
            .foregroundStyle(PigPrimaryButtonStyle.label(focused: focused))
            .pigTarget()
            .background(PigPrimaryButtonStyle.fill(focused: focused), in: shape)
            .contentShape(shape)
            .pigFocus(focused, in: shape, lift: .control)
        #else
        configuration.label
            .font(.system(size: small ? CGFloat(SportPhoneHomeMetrics.button) : PigPadType.cardTitle, weight: .semibold))
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(PigSecondaryButtonStyle.touchWords)
            .background(PigSecondaryButtonStyle.restFill, in: shape)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}

/// The page while its first answer comes: the card shapes of its three columns, or stacked on an upright iPad (it always
/// drew columns, so the page jumped when it loaded).
struct SportHomePlaceholder: View {
    let layout: SportHomeLayout

    var body: some View {
        PigLoadingPage(identifier: "sport.front.loading") {
            if layout.stacked {
                VStack(alignment: .leading, spacing: CGFloat(SportHomeLayout.cardGap)) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: CGFloat(SportHomeLayout.cardGap)) {
                            PigPlaceholderBar(width: CGFloat(layout.cardWidth) * 0.4)
                                .frame(height: CGFloat(layout.headingHeight), alignment: .bottomLeading)
                            HStack(spacing: CGFloat(layout.gap)) {
                                ForEach(0..<layout.perRow, id: \.self) { _ in
                                    PigPlaceholderBlock(width: CGFloat(layout.cardWidth), height: CGFloat(layout.cardHeight))
                                }
                            }
                        }
                    }
                }
            } else {
                columns
            }
        }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: CGFloat(layout.gap)) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: CGFloat(SportHomeLayout.cardGap)) {
                    PigPlaceholderBar(width: CGFloat(layout.cardWidth) * 0.4)
                        .frame(height: CGFloat(layout.headingHeight), alignment: .bottomLeading)
                    ForEach(0..<layout.rows, id: \.self) { _ in
                        PigPlaceholderBlock(width: CGFloat(layout.cardWidth), height: CGFloat(layout.cardHeight))
                    }
                    // #432: the lane's button.
                    PigPlaceholderBlock(width: CGFloat(layout.cardWidth), height: CGFloat(SportHomeLayout.button))
                }
            }
        }
    }
}
