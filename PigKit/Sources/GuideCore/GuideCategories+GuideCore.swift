import Observation
import SwiftUI
import PigBase
import SportCore

// TV Guide categories (spec of 12 Dec 2026, C1–C10; server C-AB `guideCategories`): each account orders the provider's
// categories and hides some from its Guide, on every device signed in to it. The Apple TV shows and hides (Select) and
// moves (hold Select, D14) on Settings › TV Guide › Categories; the Guide's Category button opens a list card of the shown
// ones, whose "Edit categories…" opens that page. No hint or guiding text on either (C9): state shows by switch, dimming,
// ring and lift.

/// The account's categories as Settings shows them: pure rules (`GuideCategoriesTests`).
nonisolated package enum GuideCategoryList {
    /// Shown ones first in their order, then the hidden ones (C-AB `?all=1` sends them so; kept here too).
    package static func arranged(_ all: [PigBase.Category]) -> [PigBase.Category] {
        all.filter { !$0.hidden } + all.filter(\.hidden)
    }

    /// Select on a row: a shown one is hidden and goes to the top of the hidden ones; a hidden one is shown and goes to
    /// the end of the shown ones (the nearest place each side, so the row moves as little as it can).
    package static func toggled(_ all: [PigBase.Category], id: String) -> [PigBase.Category] {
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
    package static func reordered(_ all: [PigBase.Category], shownOrder order: [String]) -> [PigBase.Category] {
        let list = arranged(all)
        let shown = list.filter { !$0.hidden }
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let named = order.compactMap { byID[$0] }
        let rest = shown.filter { !order.contains($0.id) }
        return named + rest + list.filter(\.hidden)
    }

    /// The PUT body: every category in its order, and the hidden ones.
    package static func body(_ all: [PigBase.Category]) -> GuideCategoriesBody {
        let list = arranged(all)
        return GuideCategoriesBody(order: list.map(GuideCategoriesBody.Ref.init),
                                   hidden: list.filter(\.hidden).map(GuideCategoriesBody.Ref.init))
    }

    /// The Guide's stored filter (`pigtv.guide.filter`) once the account's shown categories are known: All when it names a
    /// category that is not shown (hidden on this device or another, or gone), or Sport when no shown category is sport.
    /// Unchanged before the categories have loaded (`loaded` false), and for All and Favourites.
    package static func filter(_ filter: String, shown: [PigBase.Category], loaded: Bool) -> String {
        guard loaded, filter != "all", filter != "favourites" else { return filter }
        if filter == GuideChips.sport { return shown.contains(where: \.sport) ? filter : "all" }
        return shown.contains { $0.id == filter } ? filter : "all"
    }
}

/// `PUT /api/me/guide-categories` (C-AB): the whole list, last write wins.
nonisolated package struct GuideCategoriesBody: Encodable, Equatable, Sendable {
    nonisolated package struct Ref: Encodable, Equatable, Sendable {
        package let sourceId: Int
        package let id: String
        package init(_ category: PigBase.Category) { sourceId = category.sourceId; id = category.rawID }
    }
    package let order: [Ref]
    package let hidden: [Ref]
}

/// Settings › TV Guide › Categories: the account's categories (`library/categories?all=1`), changed at once and saved in
/// the order made (each save the whole list). A failed save puts back the list the server last confirmed, then reads it.
@MainActor @Observable
final package class GuideCategoriesModel {
    /// Every category, shown ones first; nil until the first answer.
    private(set) package var categories: [PigBase.Category]?
    /// The page's read failed (the list may be out of date: it is not edited).
    private(set) package var failed: PageFailure?
    /// The list was read since the page opened, so an edit never sends an older list over another device's change
    /// (Codex round 2 on 1.2.0).
    private(set) package var fresh = false
    package let client: APIClient
    /// Every category (shown first, then hidden) after every change, at once (`confirmed` false) and again with the
    /// server's answer (`confirmed` true): the Guide's list and its All follow; its stored filter falls back to All only on
    /// a confirmed list (Codex round 1 on 1.2.0).
    @ObservationIgnored package var onChanged: (([PigBase.Category], _ confirmed: Bool) -> Void)?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var latest: GuideCategoriesBody?
    /// The list the server last confirmed (read, saved, or the app's own read), put back when a save fails.
    @ObservationIgnored private var confirmed: [PigBase.Category]?
    /// Moves on every change made here, so a read that started before one never lands after it (Codex round 1 on 1.2.0).
    @ObservationIgnored private var generation = 0
    /// The page's own read is under way (`refresh`).
    @ObservationIgnored private var refreshing = false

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
            let all: [PigBase.Category] = try await client.request("library/categories", query: [URLQueryItem(name: "all", value: "1")])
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
    package func seed(_ all: [PigBase.Category]) {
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
    package func useFixture(_ all: [PigBase.Category]) {
        let arranged = GuideCategoryList.arranged(all)
        confirmed = arranged
        categories = arranged
        failed = nil
        fresh = true
    }
    @ObservationIgnored package var isFixture = false
    #endif

    private func apply(_ next: [PigBase.Category]) {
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
                let answer: [PigBase.Category] = try await client.request("me/guide-categories", method: "PUT", body: body)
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
