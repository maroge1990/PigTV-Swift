import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

// 1.17.0 (BRIEF-1.17.0, Mocks 12-18): Recordings › Recorded on the Apple TV and the iPad. The header ("Recordings" and
// the section strip Recorded / Scheduled N / Recurring N, the filter pill at the right), then Continue watching (partly
// watched, newest first, the fourth card peeking) and the library: a grid of Sport-home cards (#460: the hub's card, three
// across), one per
// recording, event (a game's or weekend's parts) or series (a programme's episodes on one channel). A press plays by its
// context (`RecordedRules.press`); a hold opens the centred menu (Mock 17); a group opens its panel at the right (Mocks
// 13, 15); the filter is a right panel too (Mock 16). Select several (Mock 18) deletes at once with one Undo. What each
// part says and does is `RecordedRules`. The iPhone's (`phone`) is this page in one column: RecordedPhone.swift.
// 1.18.0 (BRIEF-1.18.0, Mocks 20-22): Scheduled N and Recurring N show their sections in the page's place
// (`RecordingsScheduledSection`, `RecordingsRecurringSection`); the filter and Downloads are Recorded's alone.

/// The page's sizes from its size. #460 (Board H, H1; Mark): the Sport hub's card (`SportHomeLayout` for the same room:
/// its width, height and the device's card family), three library columns with more rows peeking below, and Continue
/// watching three cards and a peek of the fourth.
nonisolated struct RecordedLayout: Equatable, Sendable {
    let width: CGFloat
    /// #460: the page's height (the room under the iPad's content top, as the hub's), for the hub's card height.
    var height: CGFloat = 0
    /// #460 (Codex R1, medium): the window is the whole screen (`SportWindow.fillsScreen`). Full screen: three across at
    /// the hub's size. A narrower iPad window (Split View, Slide Over) falls back as the hub does: fewer cards across, each
    /// at least its family's `minimumWidth`, so team names stay readable (Continue watching too).
    var fillsScreen = true
    /// The iPhone's one column of full-width cards (`SportHomeLayout.phone`).
    var phone = false

    #if os(tvOS)
    /// Nothing of its own: the page sits inside the 80 pt safe area, as every other page (it started at 160).
    static let margin: CGFloat = 0
    static let top: CGFloat = 0
    #else
    /// #460: by the window, as the hub's (a 13-inch in portrait keeps its 24).
    var margin: CGFloat { CGFloat(phone ? SportPhoneHomeMetrics.margin : window.margin) }
    private var window: PadMetrics { PadMetrics(width: Double(width), height: Double(height) + PadMetrics.contentTop) }
    /// 1.20.0 (#441): nothing of its own. The page sits inside the top safe area, so `PadMetrics.contentTop` (100, from
    /// the screen's top) added here came below the status bar and tab bar inset too and started the strip near y 216; the
    /// host's `padTabRootTop` now puts the strip at y 100 in window points, as on Sport, TV Guide and Settings.
    static let top: CGFloat = 0
    #endif
    /// #460: the hub's gap between cards (was 40 on the Apple TV), so three hub cards fit across.
    static let gap = CGFloat(SportHomeLayout.gap)
    /// Between two rows of the library, and between its sections.
    var rowGap: CGFloat { phone ? CGFloat(SportPhoneHomeMetrics.gap) : Self.gap }
    var sectionGap: CGFloat { phone ? CGFloat(SportPhoneHomeMetrics.sectionGap) : PigSpacing.section }
    /// #460: how much of Continue watching's fourth card shows at the right edge (a share of a card).
    static let continuePeek: CGFloat = 0.3

    #if os(tvOS)
    var margin: CGFloat { Self.margin }
    #endif
    var content: CGFloat { max(0, width - 2 * margin) }
    /// Three across; in a narrow window the hub's fitting count (`SportHomeLayout.perRow`: 2 or 1).
    var columns: Int { hub.perRow }
    /// The card family's device: the iPad's by its window (the page starts `PadMetrics.contentTop` below its top).
    var device: SportLiveGridRules.Device {
        #if os(tvOS)
        .tv
        #else
        SportLiveGridRules.padDevice(width: window.width, height: window.height)
        #endif
    }
    var portrait: Bool {
        #if os(tvOS)
        false
        #else
        height > width
        #endif
    }
    /// The Sport hub's layout for this room: its card is the Recordings card.
    var hub: SportHomeLayout {
        if phone { return SportHomeLayout.phone(width: Double(content)) }
        return SportHomeLayout.make(width: Double(content), height: Double(height), portrait: portrait, device: device,
                             fillsScreen: fillsScreen)
    }
    var cardWidth: CGFloat { CGFloat(hub.cardWidth) }
    var cardHeight: CGFloat { CGFloat(hub.cardHeight) }
    var metrics: SportHomeCardMetrics { SportHomeCardMetrics(width: cardWidth, height: cardHeight, fixed: hub.family) }
    /// Continue watching: three whole cards and `continuePeek` of the next, at the hub's card height and family; in a
    /// narrow window as many whole cards (2, else 1) as keep the family's `minimumWidth`, still with the peek.
    var continueWhole: Int {
        for whole in stride(from: RecordedRules.continueWhole, to: 1, by: -1)
        where Self.peekWidth(content: content, whole: whole) >= continueLeast {
            return whole
        }
        return 1
    }
    /// The family's least card width in a narrow window (none full screen), never wider than the content.
    private var continueLeast: CGFloat {
        min(content, CGFloat(fillsScreen ? 0 : hub.family?.minimumWidth ?? 0))
    }
    /// #460 (Codex fix check, medium): one card never goes below the family's minimum for the peek's sake: the peek
    /// shrinks or goes (a card as wide as the content at the least).
    var continueWidth: CGFloat { max(Self.peekWidth(content: content, whole: continueWhole), continueLeast) }
    /// `whole` cards, their gaps and `continuePeek` of one more across `content`.
    static func peekWidth(content: CGFloat, whole: Int) -> CGFloat {
        let count = CGFloat(whole)
        return max(0, ((content - gap * count) / (count + continuePeek)).rounded(.down))
    }
    var continueHeight: CGFloat { cardHeight }
    var continueMetrics: SportHomeCardMetrics {
        SportHomeCardMetrics(width: continueWidth, height: continueHeight, fixed: hub.family)
    }
    var panelWidth: CGFloat {
        #if os(tvOS)
        760
        #else
        max(320, width * 0.45)
        #endif
    }
}

/// What a card or panel header shows, read from the recording and the Sport data loaded.
struct RecordedLook {
    var competition: String?
    var day: String?
    var sides: [RecordingSides.Side] = []
    var followedSides: Set<Int> = []
    var title: String
    var subtitle: String?
    var logo: String?
    var league: String?
    var followed = false
    var isSport = false
    /// The two teams' colours (the iPhone's sheets draw them; the iPad's and the Apple TV's headers the competition's).
    var fill: SportCardTint.Fill = .league
}

/// A play choice asked (Mock 14).
struct RecordedChoiceRequest: Identifiable {
    let id = UUID()
    let recording: Recording
    let live: Bool
    let position: Double
    let look: RecordedLook
    let meta: String
}

/// A hold menu asked (Mock 17).
struct RecordedHoldRequest: Identifiable {
    let id = UUID()
    var tile: RecordedRules.Tile
    let rows: [RecordedRules.Hold]
    let look: RecordedLook
    let meta: String
    /// iPad: the download row for one finished recording ("Download", "Remove download"), nil elsewhere.
    var download: String? = nil
    /// Select several from here chooses this tile (a Continue watching card: its library tile).
    var selectTile: RecordedRules.Tile? = nil
    /// Codex R1 (high): Delete of something still recording asks first: the card shows the question.
    var confirming = false
    /// The parts the question lists (a group made from titles: each name, channel and day).
    var partLines: [String] = []
}

/// The right panel up: a group's parts, or the filter (a row's options when `row` is set).
enum RecordedPanel: Equatable {
    case group(String)
    case filter(RecordedRules.Row?)
}

struct RecordedPage<Other: View>: View {
    let model: BrowseModel
    let presenter: AppPresenter
    /// The recordings shown (the shelf, without those being removed).
    let shelf: [Recording]
    /// #416: the missed and failed ones, drawn in the library while no filter narrows it.
    let attention: [AttentionItem]
    /// Content (the library), or the state's own view (loading, failed, empty) under the header.
    let hasContent: Bool
    /// A recording with nothing to play yet: its page (the TV) or card (the iPad).
    let openDetails: (Recording) -> Void
    let play: (RecordingPlay) -> Void
    var showsDownloads = false
    var openDownloads: () -> Void = {}
    /// The iPhone's one column.
    let phone: Bool
    @ViewBuilder let other: () -> Other

    @ObservedObject private var navigation: RecordingsNavigation
    /// The Sport data the cards and the filter read (Codex R1: loaded here too, so the iPad has it without Sport first).
    @ObservedObject private var sport: SportFrontModel
    @State private var panel: RecordedPanel?
    @State private var choice: RecordedChoiceRequest?
    @State private var hold: RecordedHoldRequest?
    @State private var problem: AttentionRequest?
    @State private var after = PigPopUpDeferredChoice<@MainActor () -> Void>()
    @State private var selecting = false
    @State private var selection = RecordedRules.Selection()
    /// Codex fix check (high): Delete N that takes a group made from titles lists each recording first.
    @State private var reviewing: [Recording] = []
    @State private var askingReview = false
    @State private var gate = RecordedRules.HoldGate()
    @State private var watchPress: UUID?
    /// #619: each recording's game, teams and card, kept between draws.
    @State private var matches = RecordedPageMatches()
    /// Mac gate (1.18.1): the last library card focused (a pop-up holds focus while its Delete runs), and the card to
    /// focus once the Undo toast, which takes focus, has gone.
    @State private var lastCard: String?
    @State private var afterToast: FocusAfterToast.Saved?
    #if os(tvOS)
    @FocusState private var focus: String?
    #else
    /// The iPhone: the panel its sheet shows (kept while the sheet goes down), and all of Continue watching.
    @State private var sheetPanel: RecordedPanel?
    @State private var showsAllContinuing = false
    #endif

    init(model: BrowseModel, presenter: AppPresenter, shelf: [Recording], attention: [AttentionItem] = [], hasContent: Bool,
         openDetails: @escaping (Recording) -> Void, play: @escaping (RecordingPlay) -> Void,
         showsDownloads: Bool = false, openDownloads: @escaping () -> Void = {},
         phone: Bool = false,
         @ViewBuilder other: @escaping () -> Other) {
        self.model = model
        self.presenter = presenter
        self.shelf = shelf
        self.attention = attention
        self.hasContent = hasContent
        self.openDetails = openDetails
        self.play = play
        self.showsDownloads = showsDownloads
        self.openDownloads = openDownloads
        self.phone = phone
        self.other = other
        _navigation = ObservedObject(wrappedValue: model.recordingsNavigation)
        _sport = ObservedObject(wrappedValue: model.sportFront)
    }

    // MARK: What the page reads

    private var front: SportFront? { sport.front }

    /// What the Sport data says of each recording listed, from `matches` (#619: this runs at every draw).
    private func factsTable() -> [Int: RecordedRules.Facts] {
        let front = front, labels = sport.labels
        matches.use(front: front, labels: labels)
        let failed = attention.compactMap { item -> Recording? in
            if case .recording(let value) = item { return value }
            return nil
        }
        let listed = shelf + failed
        matches.recordings.keep(listed)
        matches.looks.keep(listed)
        return Dictionary(listed.map { ($0.id, match($0).facts) }, uniquingKeysWith: { _, last in last })
    }

    private func match(_ item: Recording) -> RecordedMatch {
        let front = front, labels = sport.labels, names = matches.recordings.names
        return matches.recordings.value(item) { RecordedMatch.make($0, front: front, labels: labels, names: names) }
    }

    private func progress(_ item: Recording) -> RecordingProgress { model.progress(for: item) }

    /// 1.18.0: the section the strip has chosen.
    private var section: RecordedRules.Section { navigation.section }

    /// Scheduled N: every booking Scheduled lists (recording now, to come, waiting, and a game waiting for its channel),
    /// none waiting on its Undo (nor one of a rule whose Stop waits on its Undo).
    private var bookings: [ScheduledRecording] {
        let store = model.recordingStore
        let hidden = store.pendingRemovals
        return ScheduledRules.withoutStoppedRules(
            ScheduledRows.upcoming(model.schedules, hidden: hidden,
                                   pending: PendingGames.rows(store.rules, schedules: model.schedules, hidden: hidden, now: Date())),
            hidden: hidden)
    }

    /// Recurring N: the rules Recurring lists.
    private var recurringCount: Int {
        ScheduledRules.recurringCount(model.recordingStore.rules, hidden: model.recordingStore.pendingRemovals)
    }

    private func choose(_ next: RecordedRules.Section) {
        guard next != section else { return }
        panel = nil
        cancelSelecting()
        navigation.section = next
    }

    private func look(_ item: Recording) -> RecordedLook {
        let match = match(item)
        var look = matches.looks.value(item) { self.look($0, match: match) }
        look.day = item.started.map { RecordingsTV.date(of: $0, now: Date()) } // Today becomes Yesterday: never kept
        return look
    }

    private func look(_ item: Recording, match: RecordedMatch) -> RecordedLook {
        let card = SportHomeRules.catchUpCard(item, front: front, labels: sport.labels)
        let game = match.game, facts = match.facts
        let follows = front?.follows.map(\.name) ?? []
        var look = RecordedLook(title: item.title)
        look.isSport = facts.isSport
        look.followed = facts.followed
        look.league = game?.league ?? card.league // #460: the recording's own league once the game has gone
        if facts.isSport {
            look.competition = card.competition ?? facts.league
            look.sides = card.sides
            look.fill = card.fill
            look.title = card.title
            look.subtitle = card.subtitle
            look.logo = game?.cachedCompetitionLogo
            look.followedSides = Set(card.sides.indices.filter { index in
                follows.contains { RecordingTeams.same(card.sides[index].name, $0) || RecordingTeams.same($0, card.sides[index].name) }
            })
        } else {
            look.competition = item.channel_name
            look.subtitle = nil
        }
        return look
    }

    private func groupLook(_ tile: RecordedRules.Tile) -> RecordedLook {
        var look = look(tile.lead)
        if tile.kind == .event {
            look.title = look.sides.count == 2 ? look.title : RecordedRules.title(tile)
        }
        look.subtitle = RecordedRules.partsWords(tile)
        return look
    }

    // MARK: Body

    var body: some View {
        let table = factsTable()
        let facts: (Recording) -> RecordedRules.Facts = { table[$0.id] ?? .none }
        let tiles = RecordedRules.tiles(shelf, facts: facts)
        let _ = matches.cards.keep(tiles)
        let filter = RecordedRules.normalized(navigation.recordedFilter, tiles: tiles, facts: facts, progress: progress)
        let library = RecordedRules.filtered(tiles, filter, facts: facts, progress: progress)
        let entries = LibraryEntry.merged(library, attention: filter.isActive ? [] : attention, sort: filter.sort)
        let continuing = filter.isActive || selecting ? [] : RecordedRules.continueWatching(shelf, progress: progress)
        // In two steps: one chain with every pop-up is past what the compiler can type-check.
        let content = GeometryReader { proxy in
            #if os(iOS)
            let fills = SportWindow.fillsScreen(width: Double(proxy.size.width)) // #460 Codex R1: a narrow window
            #else
            let fills = true
            #endif
            let layout = RecordedLayout(width: proxy.size.width, height: proxy.size.height, fillsScreen: fills, phone: phone)
            ZStack(alignment: .trailing) {
                page(layout: layout, tiles: tiles, library: library, entries: entries, continuing: continuing, filter: filter, facts: facts)
                    .opacity(sidePanel == nil ? 1 : 0.45)
                    #if os(tvOS)
                    .disabled(sidePanel != nil)
                    #else
                    .allowsHitTesting(sidePanel == nil)
                    #endif
                if let panel = sidePanel {
                    #if os(iOS)
                    Color.clear.contentShape(Rectangle()).onTapGesture { closePanel() }.accessibilityHidden(true)
                    #endif
                    panelView(panel, tiles: tiles, library: library, filter: filter, facts: facts)
                        .frame(width: layout.panelWidth)
                        .padding(.vertical, PigSpacing.l)
                        .padding(.trailing, layout.margin)
                        .padding(.top, RecordedLayout.top)
                        .pigSlide(from: .trailing)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .pigAnimation(value: panel)
        .onChange(of: entries.map(\.id)) { old, new in libraryChanged(old, new, library: library) }
        #if os(tvOS)
        .onChange(of: focus) { _, now in if let now, now.hasPrefix("l:") { lastCard = now } }
        .onChange(of: presenter.lastUndoEnd) { _, end in
            // Mac gate (1.18.1, Codex check of 660): `FocusAfterToast`.
            guard let end, let saved = afterToast, saved.toast == end.id else { return }
            afterToast = nil
            guard let target = FocusAfterToast.target(saved, toast: end.id, undone: end.undone, hadFocus: end.hadFocus,
                                                      shown: entries.map { "l:" + $0.id }) else { return }
            Task { focus = target }
        }
        #endif
        .onChange(of: hasContent) { _, has in if !has { selecting = false; selection = .init(); panel = nil } }
        #if os(iOS)
        let shown = popUps(content)
            .onChange(of: panel) { _, now in if let now { sheetPanel = now } }
            .pigPopUp(isPresented: Binding(get: { Self.panelsAreSheets && panel != nil }, set: { if !$0 { panel = nil } }),
                      afterClose: runAfter) {
                if let open = panel ?? sheetPanel {
                    PigPopUpSheet(fit: .ownScroll, close: { panel = nil }) {
                        panelView(open, tiles: tiles, library: library, filter: filter, facts: facts)
                    }
                }
            }
        #else
        let shown = popUps(content)
        #endif
        return shown
            .onDisappear { watchPress = nil }
            // Codex R1 (medium): a closed panel's part, or any newer press, drops a position lookup still on its way.
            .onChange(of: panel) { watchPress = nil }
            // Codex R1 (medium): the Sport data the cards and filter read, when nothing has loaded it yet (the iPad opened
            // straight on Recordings).
            .task {
                if model.sportEnabled, sport.front == nil { await sport.load() }
            }
        #if DEBUG
            .overlay(alignment: .topLeading) {
                // 1.18.0 UI tests (Codex validation): what the fixture was asked to cancel ("95", else "none"), never shown.
                if model.isFixture {
                    Text(model.recordingStore.fixtureCancels.isEmpty ? "none" : model.recordingStore.fixtureCancels.map(String.init).joined(separator: ","))
                        .font(.system(size: PigType.caption)).opacity(0.01).allowsHitTesting(false)
                        .accessibilityIdentifier("fixture.cancels")
                }
            }
        #endif
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("recorded")
    }

    /// The page's pop-ups: which recording to play, a hold's choices, and a missed or failed one's.
    private func popUps(_ content: some View) -> some View {
        content
            .pigPopUp(item: $choice, afterClose: runAfter) { asked in
                RecordedChoiceCard(request: asked, client: model.client, pick: { pick($0, asked) }, close: { choice = nil })
                    .pigPopUpPresentation(width: .narrow)
            }
            .pigPopUp(item: $hold, afterClose: runAfter) { asked in
                RecordedHoldCard(request: asked, client: model.client, pick: { holdPicked($0, asked) },
                                 download: { downloadPicked(asked) }, close: { hold = nil })
                    .pigPopUpPresentation(width: .narrow)
            }
            .pigPopUp(item: $problem, afterClose: runAfter) { asked in
                AttentionOptionsCard(request: asked, client: model.client, delete: {
                    let model = model, presenter = presenter
                    after.choose { ScheduledRows.delete(asked.item, model: model, presenter: presenter) }
                    problem = nil
                }, close: { problem = nil })
                    .pigPopUpPresentation(width: .narrow)
            }
            .closesForOutsidePlay {
                problem = nil
                choice = nil
                hold = nil
                #if os(iOS)
                if Self.panelsAreSheets { panel = nil }
                #endif
            }
    }

    /// What a change of the library leaves chosen, open and focused.
    private func libraryChanged(_ old: [String], _ new: [String], library: [RecordedRules.Tile]) {
        selection.keep(library) // Codex R2 (high): only what is on screen stays chosen
        if case .group(let id) = panel, !new.contains(id) { panel = nil }
        #if os(tvOS)
        // Default (brief): after a removal focus goes to the next card, else the previous one.
        if let focused = focus ?? lastCard, focused.hasPrefix("l:") {
            let id = String(focused.dropFirst(2))
            let removed = Set(old).subtracting(new)
            if removed.contains(id) {
                let target = RecordedRules.focusAfterRemoval(order: old, removed: removed, focused: id)
                // Codex check of 661: saved with no neighbour too (Undo brings it back), and the first removal under a
                // toast keeps its record (a later change of the library cannot replace it).
                if let toast = presenter.pendingUndo?.id, afterToast?.toast != toast {
                    afterToast = .init(toast: toast, removed: focused, target: target.map { "l:" + $0 },
                                       order: old.map { "l:" + $0 })
                }
                if let target { Task { focus = "l:" + target } }
            }
        }
        #endif
    }

    /// A group's parts and the filter come up from the bottom on the iPhone; elsewhere they are a panel at the right.
    private static var panelsAreSheets: Bool {
        #if os(iOS)
        PigPopUpShape.device == .sheet
        #else
        false
        #endif
    }

    private var sidePanel: RecordedPanel? { Self.panelsAreSheets ? nil : panel }

    private func runAfter() {
        guard let action = after.take() else { return }
        action()
    }

    // MARK: The page

    private func page(layout: RecordedLayout, tiles: [RecordedRules.Tile], library: [RecordedRules.Tile],
                      entries: [LibraryEntry], continuing: [Recording], filter: RecordedRules.Filter,
                      facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            topOfPage(library: library, filter: filter)
            if model.actionError != nil || model.actionMessage != nil {
                Text(model.actionError ?? model.actionMessage ?? "").font(.system(size: RecordedText.meta))
                    .foregroundStyle(Color.pigSecondary).lineLimit(2)
            }
            if section == .scheduled {
                // 1.18.0 (Mock 20): the bookings by date; a press opens the booking's options (Mock 21).
                RecordingsScheduledSection(model: model, presenter: presenter, sport: sport, bookings: bookings, phone: phone)
            } else if section == .recurring {
                // 1.18.0 (Mock 22): the rules by group; a press opens "Stop recording …".
                RecordingsRecurringSection(model: model, presenter: presenter, sport: sport, phone: phone)
            } else if hasContent {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: layout.sectionGap) {
                        if !continuing.isEmpty {
                            continueSection(continuing, tiles: tiles, layout: layout, facts: facts)
                        }
                        librarySection(library, entries: entries, filter: filter, layout: layout, facts: facts)
                    }
                    .padding(.bottom, PigSpacing.l)
                    .padding(.vertical, PigSpacing.s)
                }
                .recordingsUnderHeader(phone: phone)
                #if os(iOS)
                .refreshable { await model.loadRecordings(); await model.reloadRules() }
                #endif
            } else {
                #if os(iOS)
                // With nothing on the server a download is still on this iPhone (the iPad's link is in its header).
                if phone && showsDownloads { downloadsLink }
                #endif
                ScrollView(.vertical) { other() }
            }
        }
        .padding(.horizontal, layout.margin)
        .padding(.top, RecordedLayout.top)
        #if os(tvOS)
        .onExitCommand(perform: selecting ? { cancelSelecting() } : nil)
        #endif
    }

    @ViewBuilder
    private func topOfPage(library: [RecordedRules.Tile], filter: RecordedRules.Filter) -> some View {
        #if os(iOS)
        if phone && !selecting {
            RecordedSectionSwitch(section: section, scheduled: bookings.count, recurring: recurringCount, choose: choose)
        } else {
            header(library: library, filter: filter)
        }
        #else
        header(library: library, filter: filter)
        #endif
    }

    @ViewBuilder
    private func continueSection(_ items: [Recording], tiles: [RecordedRules.Tile], layout: RecordedLayout,
                                 facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        #if os(iOS)
        if phone {
            continueColumn(items, tiles: tiles, layout: layout, facts: facts)
        } else {
            continueRow(items, tiles: tiles, layout: layout, facts: facts)
        }
        #else
        continueRow(items, tiles: tiles, layout: layout, facts: facts)
        #endif
    }

    @ViewBuilder
    private func librarySection(_ library: [RecordedRules.Tile], entries: [LibraryEntry], filter: RecordedRules.Filter, layout: RecordedLayout,
                                facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        #if os(iOS)
        if phone {
            libraryColumn(entries, filter: filter, layout: layout, facts: facts)
        } else {
            libraryGrid(library, entries: entries, filter: filter, layout: layout, facts: facts)
        }
        #else
        libraryGrid(library, entries: entries, filter: filter, layout: layout, facts: facts)
        #endif
    }

    #if os(iOS)
    // MARK: The iPhone's one column

    private func continueColumn(_ items: [Recording], tiles: [RecordedRules.Tile], layout: RecordedLayout,
                                facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        let shown = showsAllContinuing ? items : Array(items.prefix(RecordedPhoneMetrics.continueShown))
        return VStack(alignment: .leading, spacing: layout.rowGap) {
            RecordedPhoneHeading(title: "Continue watching", count: items.count)
            ForEach(shown) { item in
                let tile = RecordedRules.Tile(id: RecordedRules.tileID(.single, key: String(item.id)), kind: .single, parts: [item])
                cardButton(tile, id: "c:" + tile.id, look: look(item), metrics: layout.metrics, facts: facts,
                           selectTile: RecordedRules.tile(containing: item.id, in: tiles))
            }
            if items.count > RecordedPhoneMetrics.continueShown {
                Button(showsAllContinuing ? "Show fewer" : "See all \(items.count)") { showsAllContinuing.toggle() }
                    .buttonStyle(RecordedPhoneButtonStyle())
                    .accessibilityIdentifier("recorded.continue.all")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.continue")
    }

    private func libraryColumn(_ entries: [LibraryEntry], filter: RecordedRules.Filter, layout: RecordedLayout,
                               facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        VStack(alignment: .leading, spacing: layout.rowGap) {
            HStack(spacing: PigSpacing.m) {
                RecordedPhoneHeading(title: "Library")
                Spacer(minLength: 0)
                if !selecting {
                    if showsDownloads { downloadsLink }
                    filterButton(filter)
                }
            }
            if entries.isEmpty {
                nothingMatches
            } else {
                LazyVStack(alignment: .leading, spacing: layout.rowGap) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .tile(let tile):
                            cardButton(tile, id: "l:" + tile.id, look: tile.isGroup ? groupLook(tile) : look(tile.lead),
                                       metrics: layout.metrics, facts: facts)
                        case .attention(let item):
                            attentionButton(item, id: "l:" + entry.id, metrics: layout.metrics, facts: facts)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.library")
    }
    #endif

    // MARK: Header (item 1)

    @ViewBuilder
    private func header(library: [RecordedRules.Tile], filter: RecordedRules.Filter) -> some View {
        HStack(alignment: .center, spacing: PigSpacing.l) {
            #if os(tvOS)
            Text(selecting ? RecordedRules.selectedHeading(selection.count) : RecordedRules.pageTitle)
                .font(.system(size: PigType.pageTitle, weight: .bold)).lineLimit(1).fixedSize()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(selecting ? "recorded.selected" : "page.header.title")
            #else
            if selecting {
                Text(RecordedRules.selectedHeading(selection.count))
                    .font(.system(size: PigPadType.heading, weight: .bold)).lineLimit(1).fixedSize()
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("recorded.selected")
            }
            #endif
            if !selecting {
                let counts = (scheduled: bookings.count, recurring: recurringCount)
                HStack(spacing: PigRootHeaderMetrics.pillSpacing) {
                    ForEach(RecordedRules.Section.allCases) { item in
                        // 1.18.0 (item 5): each pill shows its section on this page.
                        RecordedPill(title: RecordedRules.sectionTitle(item, scheduled: counts.scheduled, recurring: counts.recurring),
                                     selected: item == section) {
                            choose(item)
                        }
                        .accessibilityIdentifier("recordings.section.\(item.rawValue)")
                        .accessibilityAddTraits(item == section ? .isSelected : [])
                    }
                }
                #if os(tvOS)
                .focusSection()
                #endif
            }
            Spacer(minLength: 0)
            #if os(iOS)
            if showsDownloads && !selecting && section == .recorded {
                downloadsLink
            }
            #endif
            if selecting {
                RecordedPill(title: "Cancel", selected: false) { cancelSelecting() }
                    .accessibilityIdentifier("recorded.select.cancel")
                RecordedPill(title: RecordedRules.deleteTitle(selection.count), selected: false, danger: true) {
                    deleteSelected(library)
                }
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("recorded.select.delete")
                .confirmationDialog(RecordedRules.reviewTitle(reviewing.count), isPresented: $askingReview, titleVisibility: .visible) {
                    Button(RecordedRules.deleteTitle(reviewing.count), role: .destructive) { confirmReview(library) }
                        .accessibilityIdentifier("recorded.select.review.delete")
                } message: {
                    Text(reviewing.map { RecordedRules.partLine(name: $0.title, channel: $0.channel_name,
                                                                day: $0.started.map { RecordingsTV.date(of: $0, now: Date()) }) }
                        .joined(separator: RecordedRules.messageLineBreak))
                }
            } else if hasContent && section == .recorded {
                filterButton(filter)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
    }

    private func filterButton(_ filter: RecordedRules.Filter) -> some View {
        RecordedPill(title: RecordedRules.filterPill(filter), selected: filter.isActive) { panel = .filter(nil) }
            .accessibilityIdentifier("recorded.filter")
    }

    #if os(iOS)
    private var downloadsLink: some View {
        Button(action: openDownloads) {
            Text("Downloads ›").font(.system(size: phone ? RecordedPhoneMetrics.switchWords : CGFloat(PadMetrics.linkSize), weight: .semibold))
                .foregroundStyle(Color.pigAccentText)
                .frame(minHeight: phone ? RecordedPhoneMetrics.button : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("recordings.downloads")
    }
    #endif

    private var nothingMatches: some View {
        Text("Nothing matches").font(.system(size: RecordedText.title)).foregroundStyle(Color.pigSecondary)
            .padding(.vertical, PigSpacing.l)
            .accessibilityIdentifier("recorded.library.empty")
    }

    // MARK: Continue watching (item 2)

    private func continueRow(_ items: [Recording], tiles: [RecordedRules.Tile], layout: RecordedLayout,
                             facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text("Continue watching").font(.system(size: RecordedText.heading, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: RecordedLayout.gap) {
                    ForEach(items) { item in
                        let tile = RecordedRules.Tile(id: RecordedRules.tileID(.single, key: String(item.id)), kind: .single, parts: [item])
                        cardButton(tile, id: "c:" + tile.id, look: look(item),
                                   metrics: layout.continueMetrics, facts: facts,
                                   selectTile: RecordedRules.tile(containing: item.id, in: tiles))
                    }
                }
                .padding(.vertical, PigSpacing.s)
            }
            .scrollClipDisabled()
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.continue")
    }

    // MARK: Library (item 2)

    private func libraryGrid(_ library: [RecordedRules.Tile], entries: [LibraryEntry], filter: RecordedRules.Filter, layout: RecordedLayout,
                             facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: PigSpacing.m) {
                Text("Library").font(.system(size: RecordedText.heading, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(RecordedRules.countsLine(library, filter: filter)).font(.system(size: RecordedText.meta))
                    .foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                    .accessibilityIdentifier("recorded.counts")
            }
            if entries.isEmpty {
                nothingMatches
            } else {
                let metrics = layout.metrics
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.cardWidth), spacing: RecordedLayout.gap, alignment: .top),
                                         count: layout.columns),
                          alignment: .leading, spacing: RecordedLayout.gap) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .tile(let tile):
                            cardButton(tile, id: "l:" + tile.id, look: tile.isGroup ? groupLook(tile) : look(tile.lead),
                                       metrics: metrics, facts: facts)
                        case .attention(let item):
                            attentionButton(item, id: "l:" + entry.id, metrics: metrics, facts: facts)
                        }
                    }
                }
                #if os(tvOS)
                .focusSection()
                #endif
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.library")
    }

    private func cardButton(_ tile: RecordedRules.Tile, id: String, look: RecordedLook, metrics: SportHomeCardMetrics,
                            facts: @escaping (Recording) -> RecordedRules.Facts,
                            selectTile: RecordedRules.Tile? = nil) -> some View {
        let state = RecordedRules.state(tile, progress: progress)
        let selected: Bool? = selecting ? selection.contains(tile) : nil
        let lead = facts(tile.lead)
        // #460 (Board H, H1): the Sport hub's card, from the recording's own league and colours.
        let front = front, labels = sport.labels
        let card = matches.cards.value(tile) { tile in
            RecordedRules.hubCard(tile, state: state, isSport: lead.isSport, followed: lead.followed, front: front,
                                  labels: labels, progress: progress)
        }
        return Button {
            guard gate.pressed(at: Date()) else { return }
            if selecting { selection.toggle(tile) } else { press(tile, look: look) }
        } label: {
            RecordedCard(card: card, client: model.client, metrics: metrics, selected: selected)
        }
        .buttonStyle(SportGameTileStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in
            guard !selecting else { return }
            gate.held(at: Date())
            openHold(tile, look: look, selectTile: selectTile)
        })
        #if os(tvOS)
        .focused($focus, equals: id)
        #endif
        .accessibilityLabel(RecordedCard.words(tile: tile, look: look, state: state, selected: selected))
        .accessibilityAddTraits(selected == true ? .isSelected : [])
        .accessibilityIdentifier("recorded.card.\(id)")
    }

    // MARK: Missed and failed (#416)

    private func attentionLook(_ item: AttentionItem) -> RecordedLook {
        switch item {
        case .recording(let value):
            var look = look(value)
            if look.logo == nil, !look.isSport { look.logo = value.image ?? value.channel_logo }
            return look
        case .schedule(let value):
            let front = front, labels = sport.labels, known = matches.bookings.known
            var look = matches.bookings.value(value) { BookingLook.make($0, front: front, labels: labels, known: known) }
                .header(title: value.title)
            if look.competition == nil { look.competition = value.channel_name }
            if look.logo == nil { look.logo = value.image }
            return look
        }
    }

    private func attentionButton(_ item: AttentionItem, id: String, metrics: SportHomeCardMetrics,
                                 facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        let look = attentionLook(item)
        let day = item.date.map { RecordingsTV.date(of: $0, now: Date()) }
        return Button {
            watchPress = nil
            let time = item.date.map { $0.formatted(date: .omitted, time: .shortened) }
            problem = AttentionRequest(item: item, look: look,
                                       meta: [look.competition ?? item.channel, day, time].compactMap { $0 }.joined(separator: " · "))
        } label: {
            AttentionCard(item: item, look: look, client: model.client, metrics: metrics)
        }
        .buttonStyle(SportGameTileStyle())
        // Select several deletes recordings; there is nothing here to choose.
        .disabled(selecting)
        .opacity(selecting ? 0.45 : 1)
        #if os(tvOS)
        .focused($focus, equals: id)
        #endif
        .accessibilityLabel(AttentionCard.words(item, look: look, day: day))
        .accessibilityIdentifier("recorded.card.\(id)")
    }

    // MARK: Press (item 3)

    private func press(_ tile: RecordedRules.Tile, look: RecordedLook) {
        watchPress = nil // Codex R1 (medium): any newer press wins over a lookup still on its way
        switch RecordedRules.press(tile, progress: progress) {
        case .panel: panel = .group(tile.id)
        case .details: openDetails(tile.lead)
        case .live:
            choice = RecordedChoiceRequest(recording: tile.lead, live: true, position: 0, look: look, meta: meta(tile.lead, look: look, part: nil))
        case .watch: watch(tile.lead, look: look, part: nil)
        }
    }

    /// Asks the server where this login is (`watchStart`): not started or watched plays from the start; partly watched
    /// opens the play choice. A newer press, a delete or leaving the page drops the answer.
    private func watch(_ item: Recording, look: RecordedLook, part: (index: Int, count: Int)?) {
        let press = UUID()
        watchPress = press
        let deletes = model.deletesBegun(for: item.id)
        Task {
            let start = await model.watchStart(item)
            guard watchPress == press, model.deletesBegun(for: item.id) == deletes, !model.isBeingRemoved(item),
                  model.recordings.contains(where: { $0.id == item.id }) else { return }
            watchPress = nil
            switch start {
            case .fromStart: play(RecordingPlay(recording: item, fromBeginning: true))
            case .ask(let position):
                choice = RecordedChoiceRequest(recording: item, live: false, position: position, look: look,
                                               meta: meta(item, look: look, part: part))
            }
        }
    }

    private func meta(_ item: Recording, look: RecordedLook, part: (index: Int, count: Int)?) -> String {
        RecordedRules.choiceMeta(competition: look.isSport ? look.competition : nil, channel: item.channel_name, day: look.day, part: part)
    }

    private func pick(_ picked: RecordedRules.Choice, _ asked: RecordedChoiceRequest) {
        let item = asked.recording
        let playing: RecordingPlay
        switch picked {
        case .resume: playing = RecordingPlay(recording: item, resumeAt: asked.position)
        case .startAgain: playing = RecordingPlay(recording: item, fromBeginning: true)
        case .watchFromStart: playing = RecordingPlay(recording: item, fromStart: true)
        case .watchFromLive: playing = RecordingPlay(recording: item, fromLive: true)
        }
        let play = play
        after.choose { play(playing) }
        choice = nil
    }

    // MARK: Hold menu (item 6)

    private func openHold(_ tile: RecordedRules.Tile, look: RecordedLook, selectTile: RecordedRules.Tile?) {
        watchPress = nil
        var request = RecordedHoldRequest(tile: tile, rows: RecordedRules.holdRows(tile, progress: progress), look: look,
                                          meta: tile.isGroup ? RecordedRules.partsWords(tile) : meta(tile.lead, look: look, part: nil))
        request.selectTile = selectTile ?? tile
        #if os(iOS)
        if !tile.isGroup, RecordingDownloadRules.canDownload(tile.lead) {
            let current = RecordingDownloads.shared.item(tile.lead, client: model.client)
            request.download = current?.state == .done ? RecordedRules.removeDownload
                : RecordingsPad.downloadTitle(current?.state, progress: RecordingDownloadsText.progress(current))
        }
        #endif
        hold = request
    }

    private func holdPicked(_ row: RecordedRules.Hold, _ asked: RecordedHoldRequest) {
        let tile = asked.tile
        let model = model, presenter = presenter, play = play
        switch row {
        case .startAgain:
            let item = tile.lead
            let playing = item.canWatchFromStart ? RecordingPlay(recording: item, fromStart: true)
                : RecordingPlay(recording: item, fromBeginning: true)
            after.choose { play(playing) }
        case .watched, .unwatched:
            let target = row == .watched
            let parts = tile.parts.filter { $0.status == "completed" }
            after.choose { Task { await model.setWatched(parts, to: target) } }
        case .delete:
            // Codex R1 (high): something still recording asks first (its capture stops and is erased): the card
            // turns into the question; Stop and delete answers it.
            // Asked of the recording as it is now: it may have started again while the menu was open.
            let tile = RecordedRules.current(asked.tile, in: model.recordings)
            if RecordedRules.deleteAsks(tile, shown: asked.tile, confirming: asked.confirming) {
                var confirm = asked
                confirm.tile = tile
                confirm.confirming = true
                if tile.isGroup { // Codex fix check (high): listed whether or not a part is recording
                    let names = RecordedRules.partNames(tile)
                    confirm.partLines = tile.parts.enumerated().map { index, part in
                        RecordedRules.partLine(name: names.indices.contains(index) ? names[index] : part.title, channel: part.channel_name,
                                               day: part.started.map { RecordingsTV.date(of: $0, now: Date()) })
                            + (part.status == "recording" ? " · Recording now" : "")
                    }
                }
                hold = confirm
                return
            }
            // A finished recording: no confirmation, deleted at once with Undo (UI.undoable, 10 s).
            let parts = tile.parts
            let confirmed = asked.confirming ? RecordedRules.liveIDs(asked.tile) : []
            after.choose {
                if parts.count == 1 { model.deleteWithUndo(parts[0], presenter: presenter) } // live: its question was answered
                else { model.deleteSeveralWithUndo(parts, presenter: presenter, confirmedLive: confirmed) }
            }
        case .selectSeveral:
            // Codex R1 (high): a Continue watching card chooses its whole library tile, as the library shows it.
            let chosen = asked.selectTile ?? tile
            after.choose {
                selection = .init()
                selection.toggle(chosen)
                selecting = true
                panel = nil
            }
        }
        hold = nil
    }

    private func downloadPicked(_ asked: RecordedHoldRequest) {
        #if os(iOS)
        let item = asked.tile.lead
        let client = model.client, presenter = presenter
        let downloads = RecordingDownloads.shared
        after.choose {
            let current = downloads.item(item, client: client)
            switch current?.state {
            case nil, .failed: downloads.download(item, client: client)
            case .preparing, .downloading: if let current { downloads.remove(current) }
            // 1.17.0 (Q4): removed at once, with Undo.
            case .done: if let current { downloads.removeWithUndo(current, presenter: presenter) }
            }
        }
        #endif
        hold = nil
    }

    // MARK: Select several (item 7)

    private func cancelSelecting() {
        selecting = false
        selection = .init()
    }

    private func deleteSelected(_ library: [RecordedRules.Tile]) {
        // Codex R2 (high): only what is chosen and still on screen (and not recording) is deleted.
        let ids = Set(selection.deletable(in: library))
        let items = model.recordings.filter { ids.contains($0.id) }
        guard !items.isEmpty else { cancelSelecting(); return }
        if selection.needsReview(in: library) {
            reviewing = items
            askingReview = true
            return
        }
        sendDelete(items)
    }

    /// Codex fix check 2 (high): what the question listed is still what is chosen and on screen, or the list is
    /// rebuilt and asked again (a refresh hid one meanwhile).
    private func confirmReview(_ library: [RecordedRules.Tile]) {
        let now = selection.deletable(in: library)
        guard RecordedRules.reviewHolds(reviewed: reviewing.map(\.id), now: now) else {
            let ids = Set(now)
            reviewing = model.recordings.filter { ids.contains($0.id) }
            if reviewing.isEmpty { cancelSelecting(); return }
            Task { @MainActor in askingReview = true }
            return
        }
        sendDelete(reviewing)
    }

    private func sendDelete(_ items: [Recording]) {
        selecting = false
        selection = .init()
        reviewing = []
        model.deleteSeveralWithUndo(items, presenter: presenter)
    }

    // MARK: Panels (items 4, 5)

    private func closePanel() {
        // A filter row's options go back to the rows; anything else closes.
        if case .filter(.some)? = panel { panel = .filter(nil) } else { panel = nil }
    }

    @ViewBuilder
    private func panelView(_ panel: RecordedPanel, tiles: [RecordedRules.Tile], library: [RecordedRules.Tile],
                           filter: RecordedRules.Filter, facts: @escaping (Recording) -> RecordedRules.Facts) -> some View {
        switch panel {
        case .group(let id):
            if let tile = tiles.first(where: { $0.id == id }) {
                let look = groupLook(tile)
                RecordedGroupPanel(tile: tile, look: look, meta: groupMeta(tile, look: look),
                                   names: RecordedRules.partNames(tile), progress: progress, client: model.client,
                                   press: { index in
                                       guard Self.panelsAreSheets else { return pressPart(tile, index: index, look: look) }
                                       // The sheet goes first: what the part opens never stacks on it.
                                       after.choose { pressPart(tile, index: index, look: look) }
                                       self.panel = nil
                                   },
                                   close: { self.panel = nil })
            }
        case .filter(let row):
            RecordedFilterPanel(row: row, tiles: tiles, filter: filter, matches: library.count, facts: facts, progress: progress,
                                set: { navigation.recordedFilter = $0 },
                                open: { self.panel = .filter($0) },
                                close: closePanel)
        }
    }

    private func groupMeta(_ tile: RecordedRules.Tile, look: RecordedLook) -> String {
        switch tile.kind {
        case .series:
            // Mock 15: channel · N episodes (the rows carry no season).
            return [tile.lead.channel_name, RecordedRules.partsWords(tile)].compactMap { $0 }.joined(separator: " · ")
        case .event, .single:
            return [look.competition, look.day, RecordedRules.partsWords(tile)].compactMap { $0 }.joined(separator: " · ")
        }
    }

    /// A part pressed in the panel: as a card of its own (part-watched opens the play choice, "2 of 5" in its meta).
    private func pressPart(_ tile: RecordedRules.Tile, index: Int, look: RecordedLook) {
        let item = tile.parts[index]
        let part = (index: index, count: tile.parts.count)
        watchPress = nil
        switch RecordedRules.press(item, progress: progress(item)) {
        case .details: openDetails(item)
        case .live:
            choice = RecordedChoiceRequest(recording: item, live: true, position: 0, look: look, meta: meta(item, look: look, part: part))
        case .watch: watch(item, look: look, part: part)
        case .panel: break
        }
    }
}

/// A header pill: the TV's root pill, the iPad's touch pill. `danger`: Delete N's red words.
struct RecordedPill: View {
    let title: String
    let selected: Bool
    var danger = false
    let action: () -> Void

    var body: some View {
        let words = Text(title).foregroundStyle(danger ? Color.pigDangerText : selected ? Color.pigAccentText : Color.pigText)
        #if os(tvOS)
        Button(action: action) { words }.buttonStyle(PigRootPillStyle(selected: selected))
        #else
        Button(action: action) { words }.buttonStyle(RecordPadPillStyle(selected: selected))
        #endif
    }
}

/// A library or Continue watching card. #460 (Board H, H1; Mark): the Sport hub's card itself (`SportHomeCard`, from
/// `RecordedRules.hubCard`): the competition top left, the length (a group's parts, or the red dot and "Recording"
/// while it records) top right, the sides or the event, the team tints and line art, the pink bar on the foot. A
/// watched card keeps its full colour with a full bar (it was dimmed to 60 %). Select several: the tint and the tick.
struct RecordedCard: View {
    let card: RecordedRules.HubCard
    let client: APIClient
    let metrics: SportHomeCardMetrics
    /// Select several: chosen (tint and tick) or not; nil when not selecting.
    let selected: Bool?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        // The tick takes the top right while choosing (a recording now is never chosen, so only a length goes).
        SportHomeCard(left: card.left, corner: selected == nil ? card.corner : .length(nil), content: content,
                      league: card.league, client: client, metrics: metrics, fill: card.fill, art: card.art,
                      progress: card.progress,
                      badgeFallback: card.isSport ? SportBadgeFallback(competitionLogo: card.logo, sport: card.art) : nil)
            .overlay {
                // #344 / S7 (Mac gate, 1.18.1): chosen is a tint, never an outline (the tick says it too).
                if selected == true {
                    shape.fill(Color.pigSelection).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let selected {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: metrics.liveName))
                        .foregroundStyle(selected ? Color.pigAccent : Color.pigSecondary)
                        .padding(metrics.padding * 0.5)
                        .accessibilityHidden(true)
                }
            }
    }

    private var content: SportHomeCard.Content {
        guard card.sides.count == 2 else {
            return .event(title: card.title, subtitle: card.subtitle, logo: card.logo, followed: card.followed)
        }
        return .sides(card.sides.indices.map { index in
            SportHomeCard.Side(name: card.sides[index].name, logo: card.sides[index].cachedLogo,
                               followed: card.followedSides.contains(index))
        })
    }

    /// VoiceOver: what the card shows, in reading order.
    static func words(tile: RecordedRules.Tile, look: RecordedLook, state: RecordedRules.WatchState, selected: Bool?) -> String {
        var parts = [look.sides.count == 2 ? "\(look.sides[0].name) v \(look.sides[1].name)" : look.title]
        if let competition = look.competition { parts.append(competition) }
        if tile.isGroup { parts.append(RecordedRules.partsWords(tile)) }
        if tile.isRecording { parts.append(RecordedRules.recordingWord) } else if let day = look.day { parts.append(day) }
        switch state {
        case .unwatched: parts.append(RecordedRules.unwatchedWord)
        case .watched: parts.append("Watched")
        case .inProgress, .recording: break
        }
        if let selected { parts.append(selected ? "Selected" : "Not selected") }
        return parts.joined(separator: ", ")
    }
}

struct RecordedBar: View {
    let fraction: Double
    let height: CGFloat
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pigFillSecondary)
                Capsule().fill(Color.pigAccent).frame(width: proxy.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A pop-up's or panel's header (Mocks 13-17): the event's tint, the title, the meta line, the two badges or the logo.
struct RecordedHeader: View {
    let look: RecordedLook
    let meta: String
    let client: APIClient
    var art: Recording? = nil
    @Environment(\.pigPopUpInSheet) private var inSheet

    var body: some View {
        #if os(iOS)
        if inSheet { sheet } else { card }
        #else
        card
        #endif
    }

    private var name: String { look.sides.count == 2 ? "\(look.sides[0].name) v \(look.sides[1].name)" : look.title }

    #if os(iOS)
    private var sheet: some View {
        SportSheetHeading(title: name, detail: meta, followed: look.followed, league: look.league, fill: look.fill) {
            let badge = SportSheetHeadingMetrics.badge
            if let art {
                RecordingArt(item: art, teams: nil, client: client, badge: badge * 0.7)
                    .frame(width: badge * 1.9, height: badge * 1.07)
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
            } else if look.sides.count == 2 {
                ForEach(0..<2, id: \.self) { index in
                    SportBadge(name: look.sides[index].name, logo: look.sides[index].cachedLogo, league: look.league ?? "",
                               client: client, size: badge)
                }
            } else if let logo = look.logo {
                SportCompetitionLogo(logo: logo, client: client, height: badge, maxWidth: badge * 2)
            }
        }
    }
    #endif

    private var card: some View {
        HStack(spacing: PigSpacing.m) {
            if let art {
                RecordingArt(item: art, teams: nil, client: client, badge: RecordedHeaderMetrics.badge)
                    .frame(width: RecordedHeaderMetrics.badge * 2.4, height: RecordedHeaderMetrics.badge * 1.35)
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
            } else if look.sides.count == 2 {
                HStack(spacing: PigSpacing.xs) {
                    ForEach(0..<2, id: \.self) { index in
                        SportBadge(name: look.sides[index].name, logo: look.sides[index].cachedLogo, league: look.league ?? "",
                                   client: client, size: RecordedHeaderMetrics.badge)
                    }
                }
            } else if let logo = look.logo {
                SportCompetitionLogo(logo: logo, client: client, height: RecordedHeaderMetrics.badge,
                                     maxWidth: RecordedHeaderMetrics.badge * 2.5)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(name)
                        .font(.system(size: RecordedText.heading, weight: .heavy)).lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    SportFollowStar(followed: look.followed)
                }
                if !meta.isEmpty {
                    Text(meta).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(RecordedHeaderMetrics.padding)
        .background {
            SportHomeCardSurface(league: look.league, followed: look.followed)
        }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }
}

/// The play choice (Mock 14): the header, then Resume (its position at the right, focused) and Start again; while it
/// records, Watch from start (focused) and Watch from live. No Cancel: Back or a tap outside closes it.
struct RecordedChoiceCard: View {
    let request: RecordedChoiceRequest
    let client: APIClient
    let pick: (RecordedRules.Choice) -> Void
    let close: () -> Void
    @FocusState private var focused: RecordedRules.Choice?
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        let rows = RecordedRules.choices(live: request.live)
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            VStack(spacing: PigSpacing.s) {
                ForEach(rows, id: \.self) { row in
                    Button { pick(row) } label: {
                        HStack {
                            Text(row.title)
                            Spacer(minLength: PigSpacing.l)
                            if row == .resume { Text(RecordingActions.resumeClock(request.position)).pigFigures() }
                        }
                        .lineLimit(1)
                    }
                    .buttonStyle(RecordedRowStyle())
                    .focused($focused, equals: row)
                    .accessibilityLabel(row == .resume ? "Resume from \(RecordingActions.resumeClock(request.position))" : row.title)
                    .accessibilityIdentifier("recorded.choice.\(row.rawValue)")
                }
            }
        }
        .recordedPopUp()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, rows.first)
        .onAppear { focused = rows.first }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.choice")
    }
}

/// The hold menu (Mock 17): the header, then Start again, Watched (Unwatched once watched), Delete (red words) and
/// Select several; the iPad adds the download row for one finished recording. Delete acts at once, with Undo.
struct RecordedHoldCard: View {
    let request: RecordedHoldRequest
    let client: APIClient
    let pick: (RecordedRules.Hold) -> Void
    let download: () -> Void
    let close: () -> Void
    @FocusState private var focused: String?
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            if request.confirming {
                // Codex R1 (high): stopping a recording in progress cannot be put back, so it asks, naming the capture.
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(RecordedRules.confirmTitle(request.tile)).font(.system(size: RecordedText.title, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(RecordedRules.confirmMessage(request.tile)).font(.system(size: RecordedText.meta))
                        .foregroundStyle(Color.pigSecondary).fixedSize(horizontal: false, vertical: true)
                    // Codex R2 (high): a group made from titles lists each part, so nothing goes unseen.
                    ForEach(request.partLines, id: \.self) { line in
                        Text(line).font(.system(size: RecordedText.meta)).pigFigures().lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                Button { pick(.delete) } label: {
                    Text(RecordedRules.confirmButton(request.tile)).foregroundStyle(Color.pigDangerText).lineLimit(1)
                }
                .buttonStyle(RecordedRowStyle())
                .focused($focused, equals: "confirm")
                .accessibilityIdentifier("recorded.hold.stopAndDelete")
            } else {
                rows
            }
        }
        .recordedPopUp()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, request.confirming ? "confirm" : request.rows.first?.rawValue)
        .onAppear { focused = request.confirming ? "confirm" : request.rows.first?.rawValue }
        .onChange(of: request.confirming) { _, now in if now { focused = "confirm" } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.hold")
    }

    private var rows: some View {
        VStack(spacing: PigSpacing.s) {
            ForEach(request.rows) { row in
                if row == .selectSeveral, let title = request.download {
                    downloadRow(title)
                }
                Button { pick(row) } label: {
                    Text(row.title).foregroundStyle(row == .delete ? Color.pigDangerText : Color.pigText).lineLimit(1)
                }
                .buttonStyle(RecordedRowStyle())
                .focused($focused, equals: row.rawValue)
                .accessibilityIdentifier("recorded.hold.\(row.rawValue)")
            }
        }
    }

    private func downloadRow(_ title: String) -> some View {
        Button(action: download) { Text(title).lineLimit(1) }
            .buttonStyle(RecordedRowStyle())
            .focused($focused, equals: "download")
            .accessibilityIdentifier("recorded.hold.download")
    }
}

/// An event's or series' panel at the right (Mocks 13, 15): the header (an event's tint and badges, a series' art),
/// then one row per part: its name and length; watched dimmed, part-watched with its bar and "38 min of 1 h 30 min",
/// not started the pink "Unwatched", recording the red dot. A press plays it (part-watched: the play choice).
struct RecordedGroupPanel: View {
    let tile: RecordedRules.Tile
    let look: RecordedLook
    let meta: String
    let names: [String]
    let progress: (Recording) -> RecordingProgress
    let client: APIClient
    let press: (Int) -> Void
    let close: () -> Void
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: look, meta: meta, client: client, art: tile.kind == .series ? tile.lead : nil)
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: PigSpacing.s) {
                    ForEach(Array(tile.parts.enumerated()), id: \.element.id) { index, part in
                        row(index, part)
                    }
                }
                .padding(.vertical, PigSpacing.xs)
                .padding(.horizontal, RecordedPanelMetrics.partRoom)
            }
            .padding(.horizontal, -RecordedPanelMetrics.partRoom)
            .scrollIndicators(.hidden)
        }
        .recordedPanel()
        #if os(tvOS)
        .focusSection()
        .defaultFocus($focus, 0)
        .onExitCommand(perform: close)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == nil { focus = 0 }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.panel")
    }

    private func row(_ index: Int, _ part: Recording) -> some View {
        let state = RecordedRules.state(part, progress: progress(part))
        let name = names.indices.contains(index) ? names[index] : part.title
        let length = part.duration_sec.map(RecordedRules.duration)
        return Button { press(index) } label: {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(name).font(.system(size: RecordedText.row, weight: .bold)).lineLimit(1)
                    Spacer(minLength: PigSpacing.s)
                    switch state {
                    case .recording:
                        PigRecordingMark(state: .recording).accessibilityHidden(true)
                        Text(RecordedRules.recordingWord).foregroundStyle(Color.pigLiveText).fontWeight(.semibold)
                    case .unwatched:
                        Text(RecordedRules.unwatchedWord).foregroundStyle(Color.pigAccentText).fontWeight(.bold)
                    case .inProgress, .watched:
                        if let length { Text(length).foregroundStyle(Color.pigSecondary).pigFigures() }
                    }
                }
                .font(.system(size: RecordedText.meta))
                if state == .inProgress, let fraction = progress(part).fraction, let total = part.duration_sec {
                    Text(RecordedRules.progressWords(position: part.position_sec ?? 0, duration: total))
                        .font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).pigFigures()
                    RecordedBar(fraction: fraction, height: 4)
                }
            }
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(state == .watched ? 0.55 : 1)
        }
        .buttonStyle(SportGameTileStyle())
        #if os(tvOS)
        .focused($focus, equals: index)
        #endif
        .accessibilityLabel([name, length, state == .unwatched ? RecordedRules.unwatchedWord : state == .watched ? "Watched" : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("recorded.panel.part.\(index)")
    }
}

nonisolated enum RecordingsTopEdge {
    /// #670: how far above the list its top edge starts, inside the gap under the header, and how tall its fade is: a
    /// card the Apple TV brings to the list's top keeps its lift and ring clear of the fade. Touch draws no focus.
    #if os(tvOS)
    static let rise = PigSpacing.m
    static let fade = PigSpacing.xxs
    #else
    static let rise: CGFloat = 0
    static let fade = PigSpacing.s
    #endif
}

extension View {
    /// #670: a Recordings list ends under the page's header (`SportPageTopMask`): cards that scroll up no longer pass
    /// over it. At the sides and below it may still draw past its frame (a focused card grows; the continue rail; the
    /// tab bar). No fade on the iPhone, as its Sport page.
    func recordingsUnderHeader(phone: Bool) -> some View {
        scrollClipDisabled()
            .mask {
                SportPageTopMask(overdraw: SportPageTopMask.tvOverdraw, fade: !phone, fadeHeight: RecordingsTopEdge.fade)
                    .padding(.top, -RecordingsTopEdge.rise)
            }
    }
}

/// #669: the room the panels' lists keep on each side, so a focused row's lift and ring are never cut by the list's
/// scroll view. The list is widened by as much into the panel's own padding, so its rows stay in line with the title.
/// Touch draws no focus: none.
nonisolated enum RecordedPanelMetrics {
    #if os(tvOS)
    /// The widest a row can be: the panel less its own padding.
    static let rowWidth = RecordedLayout(width: 0).panelWidth - 2 * PigSpacing.l
    /// The filter's rows (`RecordedRowStyle`, `.control`).
    static let rowRoom = PigFocusLift.control.focusRoom(forWidth: rowWidth)
    /// A group's parts (`SportGameTileStyle`, `.tile`).
    static let partRoom = PigFocusLift.tile.focusRoom(forWidth: rowWidth)
    #else
    static let rowRoom: CGFloat = 0
    static let partRoom: CGFloat = 0
    #endif
}

/// The filter (Mock 16): a right panel "Filter recordings", "Library · N matches", the rows (Content type, Watch status,
/// Sport, League, Team when they have something to choose, Sort) with their value and ›, then Reset filters. A row opens
/// its options in the panel; a choice applies at once (no Show button) and goes back to the rows. Back or a tap outside
/// closes it, showing the results.
struct RecordedFilterPanel: View {
    let row: RecordedRules.Row?
    let tiles: [RecordedRules.Tile]
    let filter: RecordedRules.Filter
    let matches: Int
    let facts: (Recording) -> RecordedRules.Facts
    let progress: (Recording) -> RecordingProgress
    let set: (RecordedRules.Filter) -> Void
    let open: (RecordedRules.Row?) -> Void
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(row?.title ?? RecordedRules.filterTitle).font(.system(size: RecordedText.heading, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Text(RecordedRules.matchesLine(matches)).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary)
                    .pigFigures()
                    .accessibilityIdentifier("recorded.filter.matches")
            }
            ScrollView(.vertical) {
                VStack(spacing: PigSpacing.s) {
                    if let row { options(row) } else { rows }
                }
                .padding(.vertical, PigSpacing.xs)
                .padding(.horizontal, RecordedPanelMetrics.rowRoom)
            }
            .padding(.horizontal, -RecordedPanelMetrics.rowRoom)
            .scrollIndicators(.hidden)
        }
        .recordedPanel()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: close)
        .task(id: row) {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == nil { focus = first }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.filter.panel")
    }

    private var first: String? {
        if let row { return "o:" + (RecordedRules.options(row, tiles: tiles, filter, facts: facts, progress: progress)
            .first { RecordedRules.isChosen(row, $0, filter) }.map { $0 ?? "" } ?? "") }
        return "r:" + RecordedRules.Row.content.rawValue
    }

    @ViewBuilder
    private var rows: some View {
        ForEach(RecordedRules.rows(tiles: tiles, filter, facts: facts, progress: progress)) { item in
            Button { open(item) } label: {
                HStack(spacing: PigSpacing.s) {
                    Text(item.title)
                    Spacer(minLength: PigSpacing.m)
                    Text(RecordedRules.value(item, filter)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    Text("›").foregroundStyle(Color.pigSecondary)
                }
                .lineLimit(1)
            }
            .buttonStyle(RecordedRowStyle())
            .focused($focus, equals: "r:" + item.rawValue)
            .accessibilityLabel("\(item.title), \(RecordedRules.value(item, filter))")
            .accessibilityIdentifier("recorded.filter.row.\(item.rawValue)")
        }
        Button { set(RecordedRules.Filter()) } label: { Text(RecordedRules.resetFilters).foregroundStyle(Color.pigAccentText) }
            .buttonStyle(RecordedRowStyle())
            .disabled(filter == RecordedRules.Filter())
            .focused($focus, equals: "reset")
            .accessibilityIdentifier("recorded.filter.reset")
    }

    @ViewBuilder
    private func options(_ row: RecordedRules.Row) -> some View {
        ForEach(RecordedRules.options(row, tiles: tiles, filter, facts: facts, progress: progress), id: \.self) { value in
            let chosen = RecordedRules.isChosen(row, value, filter)
            Button {
                set(RecordedRules.choosing(row, value, filter, tiles: tiles, facts: facts, progress: progress))
                open(nil)
            } label: {
                HStack {
                    Text(RecordedRules.optionTitle(row, value))
                    Spacer(minLength: PigSpacing.m)
                    if chosen { Image(systemName: "checkmark").foregroundStyle(Color.pigAccentText) }
                }
                .lineLimit(1)
            }
            .buttonStyle(RecordedRowStyle())
            .focused($focus, equals: "o:" + (value ?? ""))
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("recorded.filter.option.\(value ?? "all")")
        }
    }
}
