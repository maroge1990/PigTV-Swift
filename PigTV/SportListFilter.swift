import SwiftUI

// 1.19.0 (#433, FIXES item 16): one filter pill and menu for both Sport list pop-ups, All live games (sport, order) and
// Coming up (sport, league, team). Before, All live games drew `SportHomeListPills` (1.14.0: plain words, no ✓) and
// Upcoming its own `filterMenu` (1.15.0: ✓ on the chosen value, a raised capsule on the iPad), so the iPad showed two
// different drop-downs. The pill: the chosen value (or its "All …") and a chevron, a raised capsule on the iPad; the
// menu: the "All …" first when the filter has one, then each choice, ✓ on the chosen one (S11). Recordings' filter keeps
// its own panel (`RecordedFilterPanel`, not a drop-down: it does not fit this pill).

/// The pill's words and the menu's rows. Pure; tested (`SportListFilterTests`).
nonisolated enum SportListFilter {
    struct Option: Identifiable, Equatable, Sendable {
        let title: String
        /// nil: the filter's "All …".
        let value: String?
        /// S11: the ✓.
        let chosen: Bool
        var id: String { value.map { "value:\($0)" } ?? "all" }
    }

    /// The menu's rows: `all` ("All sports") first when the filter has one, then each choice; ✓ on `value` (on `all`
    /// when nothing is chosen).
    static func options(all: String?, choices: [String], value: String?) -> [Option] {
        var out: [Option] = []
        if let all { out.append(Option(title: all, value: nil, chosen: value == nil)) }
        var seen = Set<String>()
        for choice in choices where seen.insert(choice).inserted {
            out.append(Option(title: choice, value: choice, chosen: choice == value))
        }
        return out
    }

    /// The pill's words: the chosen value, else its "All …".
    static func label(all: String?, value: String?) -> String { value ?? all ?? "" }
}

/// One filter: the pill and its menu (`SportListFilter`).
struct SportListFilterPill: View {
    /// "All sports"; nil for a filter that always has a value (the order).
    let all: String?
    let choices: [String]
    let value: String?
    let identifier: String
    let set: (String?) -> Void

    var body: some View {
        Menu {
            ForEach(SportListFilter.options(all: all, choices: choices, value: value)) { option in
                Button { set(option.value) } label: {
                    if option.chosen { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                }
            }
        } label: {
            HStack(spacing: PigSpacing.xs) {
                Text(SportListFilter.label(all: all, value: value)).lineLimit(1)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.system(size: SportUpcomingMetrics.pill, weight: .semibold))
            #if !os(tvOS)
            .foregroundStyle(Color.pigText)
            .padding(.horizontal, SportUpcomingMetrics.pillInset)
            // #451 (1.20.1, G3): the two-way choice's height exactly, so the header's controls line up.
            .frame(height: SportUpcomingMetrics.pillHeight)
            .background(Color.pigRaised, in: Capsule())
            // #451 (1.20.1): the 40 pt pill answers a touch over 44 pt (`PigVerticalHitArea`, nothing drawn).
            .contentShape(PigVerticalHitArea(minHeight: PigTouch.minTarget))
            #endif
        }
        #if os(tvOS)
        // #451 (1.20.1, S5): before, the TV drew the bare system Menu label (dim grey words on nothing at rest).
        .menuStyle(.button)
        .buttonStyle(SportListFilterPillStyle())
        #endif
        .accessibilityIdentifier(identifier)
    }
}

/// #451 (1.20.1, FIXES item 17, S5): how the Apple TV filter pill looks. At rest translucent white 10 %
/// (`pigFillSecondary`) with white words; focused the rose (`pigAccent`) with dark words (`pigOnAccent`), the shared ring
/// (3 pt, 4 pt out) and a 1.05 lift (`.card`). Only focus draws a ring. The iPad keeps its raised capsule. Pure; tested.
nonisolated enum SportListFilterLook {
    enum Fill: String, Equatable, Sendable {
        case rest = "pigFillSecondary"
        case focus = "pigAccent"
    }

    enum Ink: String, Equatable, Sendable {
        case rest = "pigText"
        case focus = "pigOnAccent"
    }

    static func fill(focused: Bool) -> Fill { focused ? .focus : .rest }
    static func ink(focused: Bool) -> Ink { focused ? .focus : .rest }
    /// 1.05.
    static let lift: PigFocusLift = .card
}

extension SportListFilterLook.Fill {
    var color: Color {
        switch self {
        case .rest: Color.pigFillSecondary
        case .focus: Color.pigAccent
        }
    }
}

extension SportListFilterLook.Ink {
    var color: Color {
        switch self {
        case .rest: Color.pigText
        case .focus: Color.pigOnAccent
        }
    }
}

#if os(tvOS)
/// #451 (1.20.1, S5): the Apple TV filter pill (the Menu's label as a button): the choice's height, words and sides
/// (`SportUpcomingMetrics`), at least the focus minimum, the shared focus treatment (`SportListFilterLook`).
struct SportListFilterPillStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(SportListFilterLook.ink(focused: focused).color)
            .padding(.horizontal, SportUpcomingMetrics.pillInset)
            .frame(height: SportUpcomingMetrics.pillHeight)
            .pigTarget()
            .background(SportListFilterLook.fill(focused: focused).color, in: Capsule())
            .contentShape(Capsule())
            .pigFocus(focused, in: Capsule(), lift: SportListFilterLook.lift)
    }
}
#endif

/// Mock 5 B's pills on All live games: "All sports ⌄" (or the sport chosen) and "Following first ⌄" (or "Start time"),
/// drawn by the shared `SportListFilterPill` (#433).
struct SportHomeListPills: View {
    let sports: [String]
    @Binding var sport: String?
    @Binding var order: SportHomeRules.Order

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            SportListFilterPill(all: "All sports", choices: sports, value: sport, identifier: "sport.home.list.sport") {
                sport = $0
            }
            SportListFilterPill(all: nil, choices: SportHomeRules.Order.allCases.map(\.title), value: order.title,
                                identifier: "sport.home.list.order") { title in
                if let choice = SportHomeRules.Order.allCases.first(where: { $0.title == title }) { order = choice }
            }
        }
    }
}
