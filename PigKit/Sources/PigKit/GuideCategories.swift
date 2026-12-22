import Combine
import SwiftUI

// TV Guide categories (spec of 12 Dec 2026, C1–C10; server C-AB `guideCategories`): each account orders the provider's
// categories and hides some from its Guide, on every device signed in to it. The Apple TV shows and hides (Select) and
// moves (hold Select, D14) on Settings › TV Guide › Categories; the Guide's Category button opens a list card of the shown
// ones, whose "Edit categories…" opens that page. No hint or guiding text on either (C9): state shows by switch, dimming,
// ring and lift.

/// The account's categories as Settings shows them: pure rules (`GuideCategoriesTests`).
nonisolated enum GuideCategoryList {
    /// Shown ones first in their order, then the hidden ones (C-AB `?all=1` sends them so; kept here too).
    static func arranged(_ all: [Category]) -> [Category] {
        all.filter { !$0.hidden } + all.filter(\.hidden)
    }

    /// Select on a row: a shown one is hidden and goes to the top of the hidden ones; a hidden one is shown and goes to
    /// the end of the shown ones (the nearest place each side, so the row moves as little as it can).
    static func toggled(_ all: [Category], id: String) -> [Category] {
        let list = arranged(all)
        guard let index = list.firstIndex(where: { $0.id == id }) else { return list }
        var row = list[index]
        var rest = list
        rest.remove(at: index)
        row.hidden.toggle()
        let shown = rest.filter { !$0.hidden }, hidden = rest.filter(\.hidden)
        return shown + [row] + hidden
    }

    /// The shown ones in `order` (ids, from a D14 move); ids it does not name keep their place after it; hidden ones after.
    static func reordered(_ all: [Category], shownOrder order: [String]) -> [Category] {
        let list = arranged(all)
        let shown = list.filter { !$0.hidden }
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let named = order.compactMap { byID[$0] }
        let rest = shown.filter { !order.contains($0.id) }
        return named + rest + list.filter(\.hidden)
    }

    /// The PUT body: every category in its order, and the hidden ones.
    static func body(_ all: [Category]) -> GuideCategoriesBody {
        let list = arranged(all)
        return GuideCategoriesBody(order: list.map(GuideCategoriesBody.Ref.init),
                                   hidden: list.filter(\.hidden).map(GuideCategoriesBody.Ref.init))
    }

    /// The Guide's stored filter (`pigtv.guide.filter`) once the account's shown categories are known: All when it names a
    /// category that is not shown (hidden on this device or another, or gone), or Sport when no shown category is sport.
    /// Unchanged before the categories have loaded (`loaded` false), and for All and Favourites.
    static func filter(_ filter: String, shown: [Category], loaded: Bool) -> String {
        guard loaded, filter != "all", filter != "favourites" else { return filter }
        if filter == GuideChips.sport { return shown.contains(where: \.sport) ? filter : "all" }
        return shown.contains { $0.id == filter } ? filter : "all"
    }
}

/// `PUT /api/me/guide-categories` (C-AB): the whole list, last write wins.
nonisolated struct GuideCategoriesBody: Encodable, Equatable, Sendable {
    nonisolated struct Ref: Encodable, Equatable, Sendable {
        let sourceId: Int
        let id: String
        init(_ category: Category) { sourceId = category.sourceId; id = category.rawID }
    }
    let order: [Ref]
    let hidden: [Ref]
}

/// Settings › TV Guide › Categories: the account's categories (`library/categories?all=1`), changed at once and saved in
/// the order made (each save the whole list). A failed save puts back the list the server last confirmed, then reads it.
@MainActor
final package class GuideCategoriesModel: ObservableObject {
    /// Every category, shown ones first; nil until the first answer.
    @Published private(set) package var categories: [Category]?
    /// The page's read failed (the list may be out of date: it is not edited).
    @Published private(set) package var failed: PageFailure?
    /// The list was read since the page opened, so an edit never sends an older list over another device's change
    /// (Codex round 2 on 1.2.0).
    @Published private(set) package var fresh = false
    package let client: APIClient
    /// Every category (shown first, then hidden) after every change, at once (`confirmed` false) and again with the
    /// server's answer (`confirmed` true): the Guide's list and its All follow; its stored filter falls back to All only on
    /// a confirmed list (Codex round 1 on 1.2.0).
    package var onChanged: (([Category], _ confirmed: Bool) -> Void)?
    private var saving: Task<Void, Never>?
    private var latest: GuideCategoriesBody?
    /// The list the server last confirmed (read, saved, or the app's own read), put back when a save fails.
    private var confirmed: [Category]?
    /// Moves on every change made here, so a read that started before one never lands after it (Codex round 1 on 1.2.0).
    private var generation = 0
    /// The page's own read is under way (`refresh`).
    private var refreshing = false

    package init(client: APIClient) { self.client = client }

    /// The page opened: read the list again before it can be edited.
    package func refresh() async {
        #if DEBUG
        if isFixture { return }
        #endif
        // Not editable from the start until this page's own read is in; a save under way is waited for first (a read
        // meanwhile would be dropped), and its answer does not lift the gate.
        fresh = false
        refreshing = true
        defer { refreshing = false }
        await saving?.value
        // The error stays up while its retry reads (it runs the retry; its going would cancel the read).
        await load(forRefresh: true)
    }

    /// Reads the list; true when its answer was taken (no change made meanwhile). While the page reads again
    /// (`refresh`), only that read lifts the edit gate (a failed save's recovery read only shows its list).
    @discardableResult
    package func load(forRefresh: Bool = false) async -> Bool {
        #if DEBUG
        if isFixture { return false }
        #endif
        let started = generation
        do {
            let all: [Category] = try await client.request("library/categories", query: [URLQueryItem(name: "all", value: "1")])
            // A change made meanwhile wins (it saves the whole list), even one already saved.
            guard latest == nil, generation == started else { return false }
            let arranged = GuideCategoryList.arranged(all)
            confirmed = arranged
            categories = arranged
            // While the page reads again, only its own read clears the error and lifts the edit gate (a failed save's
            // recovery read only shows its list: clearing the error would cancel the error view's retry).
            if forRefresh || !refreshing { failed = nil; fresh = true }
            return true
        } catch {
            guard !UserMessage.isCancellation(error) else { return false }
            failed = PageWords.guideCategoriesFailed
            fresh = false
            return false
        }
    }

    /// The list the app already read (shown and hidden), so the page draws at once; its own read then refreshes it.
    package func seed(_ all: [Category]) {
        guard categories == nil, latest == nil else { return }
        let arranged = GuideCategoryList.arranged(all)
        confirmed = arranged
        categories = arranged
    }

    /// Select on a row: shown ↔ hidden.
    package func toggle(_ id: String) {
        guard let categories else { return }
        apply(GuideCategoryList.toggled(categories, id: id))
    }

    /// A D14 drop: the shown ones in this order.
    package func setShownOrder(_ order: [String]) {
        guard let categories else { return }
        apply(GuideCategoryList.reordered(categories, shownOrder: order))
    }

    #if DEBUG
    /// Offline fixtures (UI tests): a list without a server.
    package func useFixture(_ all: [Category]) {
        let arranged = GuideCategoryList.arranged(all)
        confirmed = arranged
        categories = arranged
        failed = nil
        fresh = true
    }
    package var isFixture = false
    #endif

    private func apply(_ next: [Category]) {
        generation += 1
        categories = next
        let body = GuideCategoryList.body(next)
        latest = body
        #if DEBUG
        if isFixture { confirmed = next; onChanged?(next, true); return }
        #endif
        onChanged?(next, false)
        let previous = saving
        saving = Task { [weak self, client] in
            await previous?.value
            guard let self, self.latest == body else { return } // a newer change saves the whole list itself
            do {
                let answer: [Category] = try await client.request("me/guide-categories", method: "PUT", body: body)
                let arranged = GuideCategoryList.arranged(answer)
                self.confirmed = arranged
                guard self.latest == body else { return }
                self.categories = arranged
                if !self.refreshing { self.fresh = true } // the server's own answer; a page reading again waits for its read
                self.failed = nil
                self.onChanged?(arranged, true)
                self.latest = nil
                self.saving = nil
            } catch {
                guard self.latest == body else { return }
                // Not saved: the list the server last confirmed, then the account's list as the server has it now.
                self.latest = nil
                self.saving = nil
                if let confirmed = self.confirmed {
                    self.categories = confirmed
                    self.onChanged?(confirmed, true)
                }
                // Only an answer the read took is confirmed (a change made during it stays unsaved: Codex round 2).
                if await self.load(), let all = self.categories { self.onChanged?(all, true) }
            }
        }
    }
}

#if os(tvOS)
nonisolated package enum GuideCategoryMetrics {
    /// C8: the band's two halves, 872 wide and 140 high, 16 apart.
    package static let halfWidth: CGFloat = 872
    package static let bandHeight: CGFloat = 140
    package static let gap: CGFloat = 16
    /// The Category row (872 × 62) over the day chips (206 × 62).
    package static let rowHeight: CGFloat = 62
    package static let chipWidth: CGFloat = 206
    /// The list card: x 80–720 (640 wide), about 870 high, the hero radius (the board drew 28; the brand scale has 32); rows 64 high.
    package static let cardWidth: CGFloat = 640
    package static let cardHeight: CGFloat = 870
    package static let cardRadius = PigRadius.hero
    /// The card's top-left on the screen (x 80, y 140: the Guide content's corner under the tab bar).
    package static let cardOrigin = CGPoint(x: 80, y: 140)
    package static let listRow: CGFloat = 64
    /// Settings › TV Guide › Categories: rows 64 high, 10 apart.
    package static let settingsRow: CGFloat = 64
    package static let settingsGap: CGFloat = 10
    package static let numberWidth: CGFloat = 44
    /// C10: the details panel's artwork slot.
    package static let art = CGSize(width: 206, height: 116)
    package static let artRadius = PigRadius.compact
}

/// C8: the Category row leading the band: the chosen name (26 heavy) and a chevron; no "Category" word.
struct GuideCategoryButton: View {
    let title: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: PigSpacing.m) {
                Text(title).font(.system(size: PigType.cardTitle, weight: .heavy)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: PigSpacing.s)
                Image(systemName: "chevron.down").font(.system(size: PigType.secondary, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(width: GuideCategoryMetrics.halfWidth, height: GuideCategoryMetrics.rowHeight, alignment: .leading)
        }
        .buttonStyle(GuideCategoryButtonStyle())
        .accessibilityLabel(title)
        .accessibilityIdentifier("guide.category")
    }
}

/// The Category row's look: the surface at rest (radius 18), the shared focus treatment.
private struct GuideCategoryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.pigText)
            .pigTarget()
            .background(focused ? PigFocus.fill : Color.pigSurface,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
    }
}

/// C4: the list card over the Guide: All, Favourites, a divider, then the Sport row (when any category is marked sport)
/// and the account's shown categories in its order; "Edit categories…" pinned at the foot. Focus opens on the chosen row;
/// Up/Down move; Select chooses and closes; Menu closes with no change.
struct GuideCategoryListCard: View {
    let chips: [GuideChip]
    let chosen: String?
    let choose: (String) -> Void
    /// "Edit categories…": nil on a server without `guideCategories` (no editor to open).
    let edit: (() -> Void)?
    let close: () -> Void
    @FocusState private var focused: String?
    /// The pop-up's cover it is in (`pigPopUp`), if any (its Menu closes it).
    @Environment(\.pigPopUpCover) private var cover
    private static let editID = "\u{0}edit"

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 1.12.0 (Codex R2 #11): no scrim of its own. The page behind is under the one pop-up backdrop (S16, its
            // cover's `pigPopUpBackground`); the 55 % canvas scrim drawn here doubled it.
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                                if index == 2 {
                                    Divider().overlay(Color.pigBorder).padding(.horizontal, PigSpacing.l)
                                        .padding(.vertical, PigSpacing.xs)
                                }
                                row(chip)
                            }
                        }
                        .padding(.vertical, PigSpacing.m).padding(.horizontal, PigSpacing.s)
                    }
                    .scrollIndicators(.hidden)
                    // The soft bottom fade over the last rows (the list scrolls under it).
                    .mask {
                        VStack(spacing: 0) {
                            Color.primary
                            LinearGradient(colors: [Color.primary, .clear], startPoint: .top, endPoint: .bottom).frame(height: 64)
                        }
                    }
                    .onAppear {
                        let start = chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id
                        if let start { proxy.scrollTo(start, anchor: .center) }
                    }
                }
                if let edit {
                Divider().overlay(Color.pigBorder).padding(.horizontal, PigSpacing.l)
                Button(action: edit) {
                    HStack(spacing: PigSpacing.m) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(Color.pigSecondary)
                            .frame(width: 28).accessibilityHidden(true)
                        Text("Edit categories\u{2026}").font(.system(size: PigType.cardTitle, weight: .semibold))
                            .foregroundStyle(Color.pigSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, PigSpacing.l)
                    .frame(height: GuideCategoryMetrics.listRow)
                }
                .buttonStyle(GuideCategoryRowStyle(chosen: false))
                .focused($focused, equals: Self.editID)
                .accessibilityIdentifier("guide.categories.edit")
                .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.s)
                }
            }
            .frame(width: GuideCategoryMetrics.cardWidth, height: GuideCategoryMetrics.cardHeight)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: GuideCategoryMetrics.cardRadius, style: .continuous))
            .focusSection()
            .defaultFocus($focused, chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id)
            .onAppear {
                let start = chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id
                Task { @MainActor in await Task.yield(); focused = start }
            }
        }
        // 1.12.0 (Codex R1 #4 follow-up): in its cover Menu is the cover's: the close plays, then the request is set back.
        // Before, this handler set it back at once.
        .onExitCommand(perform: cover == nil ? close : nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.categories")
    }

    private func row(_ chip: GuideChip) -> some View {
        let isChosen = chip.id == chosen
        return Button { choose(chip.id) } label: {
            HStack(spacing: PigSpacing.m) {
                Image(systemName: "checkmark").font(.system(size: PigType.secondary, weight: .bold))
                    .foregroundStyle(Color.pigAccentText).opacity(isChosen ? 1 : 0)
                    .frame(width: 28).accessibilityHidden(true)
                Text(chip.title).font(.system(size: PigType.cardTitle, weight: isChosen ? .bold : .semibold))
                    .foregroundStyle(isChosen ? Color.pigAccentText : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(height: GuideCategoryMetrics.listRow)
        }
        .buttonStyle(GuideCategoryRowStyle(chosen: isChosen))
        .focused($focused, equals: chip.id)
        .id(chip.id)
        .accessibilityLabel(chip.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("guide.filter.\(chip.id)")
    }
}

/// A row of the list card: the chosen one on the rose tint (S11), focus the shared treatment.
private struct GuideCategoryRowStyle: ButtonStyle {
    let chosen: Bool
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .pigTarget()
            .background(focused ? PigFocus.fill : chosen ? Color.pigSelection : Color.clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
    }
}

/// Settings › TV Guide › Categories (C5, C6): the heading, then a row per category (number, name, switch). Select shows
/// or hides; hold Select lifts a shown row (D14: rose ring, shadow, 1.03), Up/Down moves it, Select drops and saves, Menu
/// puts it back. Hidden rows sit at the end, dimmed, without a number. No hint, count or footer (C9).
package struct GuideCategoriesSettingsPage: View {
    @ObservedObject package var model: GuideCategoriesModel
    @State private var reorder: SportReorder?
    @FocusState private var focusedRow: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GuideCategoryMetrics.settingsGap) {
                Text("Categories").font(.system(size: PigType.sectionTitle, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, PigSpacing.s)
                if let failed = model.failed, !model.fresh {
                    PigErrorState(failure: failed, retry: { await model.refresh() }, identifier: "settings.categories.error")
                } else if let categories = model.categories {
                    let rows = shown(categories)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, category in
                        row(category, number: category.hidden ? nil : index + 1)
                            .settingsFirstFocus(index == 0)
                    }
                    // Drawn at once from the app's list; edited once the page's own read is in.
                    .disabled(!model.fresh)
                } else {
                    ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, SettingsMetrics.pagePadding).padding(.bottom, PigSpacing.xl)
            .frame(maxWidth: SettingsMetrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        // D14: the other rows slide past the moving one (0.3 s); none under Reduce Motion.
        .animation(reduceMotion ? nil : PigMotion.reorder, value: reorder?.order)
        .animation(reduceMotion ? nil : PigMotion.reorder, value: model.categories?.map(\.id))
        .onChange(of: focusedRow) { _, now in
            if let moving = reorder?.moving, now != moving { focusedRow = moving }
        }
        .onDisappear { if reorder != nil { reorder = nil } }
        .task { await model.refresh() }
        .accessibilityIdentifier("settings.page")
    }

    /// The rows in the order shown: the move's while a row is lifted, else the account's.
    private func shown(_ categories: [Category]) -> [Category] {
        guard let order = reorder?.order else { return categories }
        return GuideCategoryList.reordered(categories, shownOrder: order)
    }

    private func row(_ category: Category, number: Int?) -> some View {
        let lifted = reorder?.moving == category.id
        return Button { press(category) } label: {
            HStack(spacing: PigSpacing.m) {
                Text(number.map { String($0) } ?? "").font(.system(size: PigType.cardTitle, weight: .semibold,
                                                                     design: .rounded))
                    .pigFigures().foregroundStyle(Color.pigSecondary)
                    .frame(width: GuideCategoryMetrics.numberWidth, alignment: .leading)
                Text(category.name).font(.system(size: PigType.cardTitle, weight: .semibold))
                    .foregroundStyle(category.hidden ? Color.pigSecondary : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: PigSpacing.m)
                PigSwitch(on: !category.hidden)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: GuideCategoryMetrics.settingsRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .focused($focusedRow, equals: category.id)
        // The hold lifts a shown row; the Button keeps the plain press (show or hide, or while moving, the drop).
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in lift(category) })
        .disabled(reorder != nil && !lifted)
        .modifier(SportReorderLift(lit: lifted))
        .zIndex(lifted ? 1 : 0)
        .onMoveCommand(perform: lifted ? { direction in step(direction) } : nil)
        .onExitCommand(perform: lifted ? { cancelMove() } : nil)
        .accessibilityLabel([number.map { String($0) }, category.name].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(category.hidden ? "Off" : "On")
        .accessibilityIdentifier("settings.categories.row.\(category.id)")
    }

    private func lift(_ category: Category) {
        guard reorder == nil, !category.hidden, let categories = model.categories else { return }
        let order = shown(categories).filter { !$0.hidden }.map(\.id)
        guard order.count > 1 else { return }
        var next = SportReorder(order: order)
        guard let index = order.firstIndex(of: category.id), next.begin(index) else { return }
        reorder = next
        focusedRow = category.id
    }

    private func press(_ category: Category) {
        guard var current = reorder else { model.toggle(category.id); return }
        switch current.press() {
        case .release:
            reorder = current
        case .drop(let save):
            // The order is applied before the move's state goes, so the rows never jump back.
            if let save { model.setShownOrder(save) }
            reorder = nil
        }
    }

    private func step(_ direction: MoveCommandDirection) {
        guard var current = reorder else { return }
        switch direction {
        case .up: current.move(.up)
        case .down: current.move(.down)
        default: return
        }
        reorder = current
    }

    private func cancelMove() {
        guard var current = reorder else { return }
        current.cancel()
        reorder = nil
    }

    package init(model: GuideCategoriesModel) {
        _model = ObservedObject(wrappedValue: model)
    }
}
#endif
