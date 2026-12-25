import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// 1.19.0 (#433, FIXES item 16): one filter pill and menu for both Sport list pop-ups, All live games (sport, order) and
// Coming up (sport, league, team). Before, All live games drew `SportHomeListPills` (1.14.0: plain words, no ✓) and
// Upcoming its own `filterMenu` (1.15.0: ✓ on the chosen value, a raised capsule on the iPad), so the iPad showed two
// different drop-downs. The pill: the chosen value (or its "All …") and a chevron, a raised capsule on the iPad; the
// menu: the "All …" first when the filter has one, then each choice, ✓ on the chosen one (S11). Recordings' filter keeps
// its own panel (`RecordedFilterPanel`, not a drop-down: it does not fit this pill).
// #451 (1.21.0, Mark): tvOS ignored 1.20.1's style on the system Menu, so the TV pill's words were unreadable. On the Apple
// TV the pill is now a plain button in the S5 pill style that opens the app's own choice pop-up (the Recordings pop-ups'
// rows, ✓ on the chosen one); the iPad keeps its Menu. Both say the filter's name at rest ("Sport", "League", "Team") and
// the value once one is chosen ("NFL").

/// The pill's words and the menu's rows. Pure; tested (`SportListFilterTests`).
nonisolated enum SportListFilter {
    /// #451 (1.21.0): which filter a pill is: its name (the pill's words at rest, the pop-up's title) and its "All …" (the
    /// list's first row, which clears it; none for the order, which always has a value).
    enum Kind: String, CaseIterable, Sendable {
        case sport, league, team, order

        var name: String {
            switch self {
            case .sport: "Sport"
            case .league: "League"
            case .team: "Team"
            case .order: "Sort"
            }
        }

        var all: String? {
            switch self {
            case .sport: "All sports"
            case .league: "All leagues"
            case .team: "All teams"
            case .order: nil
            }
        }
    }

    /// #451 (1.21.0): how a platform presents the filter: the TV a button and the app's choice pop-up (tvOS draws a
    /// Menu's label in its own grey whatever its style), the iPhone the same (every list of choices is a sheet there), the
    /// iPad the system Menu.
    enum Presentation: Equatable, Sendable {
        case menu
        case buttonAndPopUp
    }

    static func presentation(tv: Bool, phone: Bool = false) -> Presentation { tv || phone ? .buttonAndPopUp : .menu }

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

    /// A choice made in the pop-up, applied after it has gone: nil (its "All …") when a refresh meanwhile took it away.
    static func applied(_ picked: Option, choices: [String]) -> String? { picked.value.flatMap { choices.contains($0) ? $0 : nil } }

    /// The pill's words, the same on the TV and the iPad: the chosen value, else the filter's name (#451, 1.21.0: before,
    /// its "All …").
    static func label(_ kind: Kind, value: String?) -> String { value ?? kind.name }

    /// PigTV#672: the Apple TV pill's one width, whatever is chosen, so a long value never takes room from the pills beside
    /// it (its own words are cut instead). Wide enough for "American football" and for nearly every league and team; the
    /// three and the scope switch fit side by side in the card.
    static func tvWidth(_ kind: Kind) -> CGFloat {
        switch kind {
        case .sport, .order: 290
        case .league: 370
        case .team: 400
        }
    }
}

/// One filter: the pill and its choices (`SportListFilter`): on the iPad the system Menu, on the Apple TV (#451,
/// `SportListFilterChoiceCard`) and the iPhone (`PigSheetChoices`) a button that opens the choices.
struct SportListFilterPill: View {
    let kind: SportListFilter.Kind
    let choices: [String]
    let value: String?
    let identifier: String
    let set: (String?) -> Void
    /// The choice pop-up is up.
    @State private var choosing = false
    /// The row chosen in it, applied once it has gone: new words could swap the header's layout (`ViewThatFits`) and take
    /// the pill, and the cover it presents, away while it is up.
    @State private var picked: SportListFilter.Option?
    /// The choices as they are now: the pop-up's close runs with the pill as it was when it opened, and a choice can come or
    /// go while it is up (#579).
    @State private var latest: [String] = []

    private var options: [SportListFilter.Option] {
        SportListFilter.options(all: kind.all, choices: choices, value: value)
    }

    private var words: some View {
        HStack(spacing: PigSpacing.xs) {
            Text(SportListFilter.label(kind, value: value)).lineLimit(1)
            #if os(tvOS)
            Spacer(minLength: 0)
            #endif
            Image(systemName: "chevron.down").imageScale(.small)
        }
        .font(.system(size: SportUpcomingMetrics.pill, weight: .semibold))
        #if os(tvOS)
        .frame(width: SportListFilter.tvWidth(kind) - 2 * SportUpcomingMetrics.pillInset)
        #endif
    }

    var body: some View {
        pill.onChange(of: choices, initial: true) { _, now in latest = now }
    }

    @ViewBuilder private var pill: some View {
        #if os(tvOS)
        // #451 (1.21.0): a plain button (`SportListFilter.presentation(tv: true)`), so the S5 pill style draws it; the
        // cover gives the focus back to it when the pop-up closes.
        Button { choosing = true } label: { words }
            .buttonStyle(SportListFilterPillStyle())
            .accessibilityIdentifier(identifier)
            .pigPopUp(isPresented: $choosing, afterClose: { applyPicked() }) {
                SportListFilterChoiceCard(kind: kind, options: options, choose: { option in
                    picked = option
                    choosing = false
                }, close: { choosing = false })
                .pigPopUpPresentation(width: .narrow)
            }
        #else
        if SportListFilter.presentation(tv: false, phone: !PadIdiom.isPad) == .buttonAndPopUp {
            Button { choosing = true } label: { capsule }
                .pigPressable()
                .accessibilityIdentifier(identifier)
                .pigPopUp(isPresented: $choosing, afterClose: { applyPicked() }) {
                    let options = options
                    PigSheetChoices(title: kind.name,
                                    choices: options.map { PigSheetChoices.Choice(id: $0.id, title: $0.title, chosen: $0.chosen) },
                                    identifier: "sport.filter.option") { choice in
                        picked = options.first { $0.id == choice.id }
                        choosing = false
                    }
                    .pigPopUpPresentation(width: .narrow)
                }
        } else {
            menu
        }
        #endif
    }

    #if os(iOS)
    private var menu: some View {
        Menu {
            ForEach(options) { option in
                Button { set(option.value) } label: {
                    if option.chosen { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                }
            }
        } label: {
            capsule
        }
        .accessibilityIdentifier(identifier)
    }

    private var capsule: some View {
        words
            .foregroundStyle(Color.pigText)
            .padding(.horizontal, SportUpcomingMetrics.pillInset)
            // #451 (1.20.1, G3): the two-way choice's height exactly, so the header's controls line up.
            .frame(height: SportUpcomingMetrics.pillHeight)
            .background(Color.pigRaised, in: Capsule())
            // #451 (1.20.1): the 40 pt pill answers a touch over 44 pt (`PigVerticalHitArea`, nothing drawn).
            .contentShape(PigVerticalHitArea(minHeight: PigTouch.minTarget))
    }
    #endif

    private func applyPicked() {
        guard let option = picked else { return }
        picked = nil
        set(SportListFilter.applied(option, choices: latest))
    }
}

#if os(tvOS)
/// #451 (1.21.0): the Apple TV filter's choice pop-up, the Recordings pop-ups' list (`RecordedChoiceCard`,
/// `RecordedRowStyle`): the filter's name, then its "All …" and each choice, ✓ on the chosen one (S11), focus arriving on
/// it. Choosing closes it and applies the choice; Menu closes it as it was.
struct SportListFilterChoiceCard: View {
    let kind: SportListFilter.Kind
    let options: [SportListFilter.Option]
    let choose: (SportListFilter.Option) -> Void
    let close: () -> Void
    @FocusState private var focus: String?
    @Environment(\.pigPopUpCover) private var cover

    private var first: String? { (options.first(where: \.chosen) ?? options.first)?.id }

    var body: some View {
        let list = VStack(spacing: PigSpacing.s) {
            ForEach(options) { option in
                Button { choose(option) } label: {
                    HStack {
                        Text(option.title)
                        Spacer(minLength: PigSpacing.m)
                        if option.chosen { Image(systemName: "checkmark").foregroundStyle(Color.pigAccentText) }
                    }
                    .lineLimit(1)
                }
                .buttonStyle(RecordedRowStyle())
                .focused($focus, equals: option.id)
                .accessibilityAddTraits(option.chosen ? .isSelected : [])
                .accessibilityIdentifier("sport.filter.option.\(option.id)")
            }
        }
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            Text(kind.name).font(.system(size: RecordedText.heading, weight: .heavy)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            // A long list (a season's teams) scrolls inside the card.
            ViewThatFits(in: .vertical) {
                list
                ScrollView(.vertical) { list.padding(.vertical, PigSpacing.xs) }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
            }
            .focusSection()
        }
        .padding(RecordedHeaderMetrics.cardPadding)
        .frame(width: RecordedHeaderMetrics.cardWidth)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        .defaultFocus($focus, first)
        .onAppear { focus = first }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.filter.choices")
    }
}
#endif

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
/// #451 (1.20.1, S5; 1.21.0 on a plain button, no longer a Menu's label): the Apple TV filter pill: the choice's height,
/// words and sides (`SportUpcomingMetrics`), at least the focus minimum, the shared focus treatment (`SportListFilterLook`).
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

/// Mock 5 B's pills on All live games: "Sport ⌄" (or the sport chosen, #451) and "Following first ⌄" (or "Start time"),
/// drawn by the shared `SportListFilterPill` (#433).
struct SportHomeListPills: View {
    let sports: [String]
    @Binding var sport: String?
    @Binding var order: SportHomeRules.Order

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            SportListFilterPill(kind: .sport, choices: sports, value: sport, identifier: "sport.home.list.sport") {
                sport = $0
            }
            SportListFilterPill(kind: .order, choices: SportHomeRules.Order.allCases.map(\.title), value: order.title,
                                identifier: "sport.home.list.order") { title in
                if let choice = SportHomeRules.Order.allCases.first(where: { $0.title == title }) { order = choice }
            }
        }
    }
}
