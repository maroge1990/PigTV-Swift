import SwiftUI
import PigBase

// D-44 (Apple 106): the TV Guide's chrome above the grid (R5-Guide-TV, -iPad): a slim focus strip that reads the focused
// programme, then one row of filter chips and the tools (Now, Earlier, Later, Search). The grid itself and its
// focus model are unchanged (GuideGridView).

/// One filter chip: its filter id (the stored `pigtv.guide.filter`) and title.
nonisolated package struct GuideChip: Equatable, Identifiable, Sendable {
    package let id: String
    package let title: String
}

nonisolated package enum GuideChips {
    /// Every category an admin marked as sport (C-H), as one chip.
    package static let sport = "sport"

    /// 1.2.0 (the Apple TV): every sport category is the Sport row. iPhone and iPad keep the earlier rule.
    #if os(tvOS)
    package static let groupsSport = true
    #else
    package static let groupsSport = false
    #endif

    /// All, Favourites, Sport (when the data has a sport category), then the other categories in the account's order. The
    /// Sport row stands for every sport category, so none of them is listed again (TV Guide categories, 12 Dec: the
    /// duplicate listing is gone).
    package static func make(categories: [PigBase.Category]) -> [GuideChip] {
        let sport = categories.filter(\.sport)
        var chips = [GuideChip(id: "all", title: "All"), GuideChip(id: "favourites", title: "Favourites")]
        if !sport.isEmpty { chips.append(GuideChip(id: Self.sport, title: "Sport")) }
        #if os(tvOS)
        return chips + categories.filter { !$0.sport }.map { GuideChip(id: $0.id, title: $0.name) }
        #else
        // iPhone and iPad as before 1.2.0: a lone sport category is the Sport chip; several stay listed after it.
        let listed = sport.count == 1 ? categories.filter { !$0.sport } : categories
        return chips + listed.map { GuideChip(id: $0.id, title: $0.name) }
        #endif
    }

    /// The categories a filter shows (nil: no category filter, as for All and Favourites).
    package static func categories(for filter: String, in categories: [PigBase.Category]) -> [PigBase.Category]? {
        // A stored filter naming one sport category (it has no row of its own) shows the Sport row's channels.
        if filter == sport || (groupsSport && categories.contains(where: { $0.sport && $0.id == filter })) {
            return categories.filter(\.sport)
        }
        return categories.first { $0.id == filter }.map { [$0] }
    }

    /// Whether `chip` is the selected one: a stored filter naming a sport category (no row of its own) selects Sport.
    package static func isSelected(_ chip: GuideChip, filter: String, in categories: [PigBase.Category]) -> Bool {
        if chip.id == filter { return true }
        let sport = categories.filter(\.sport)
        guard chip.id == Self.sport else { return false }
        return groupsSport ? sport.contains { $0.id == filter } : sport.count == 1 && sport[0].id == filter
    }
}
