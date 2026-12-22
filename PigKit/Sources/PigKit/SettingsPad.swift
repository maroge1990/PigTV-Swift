import SwiftUI

// 1.11.0 R9 (iPad): Settings' right side is the live page, edited in place. A deeper step (a sport's page, Add a sport,
// a sport's Follow search) replaces the right side, with "‹ <where it goes back to>" above it (rose, 14 pt semibold,
// as 1.8.0 A5's "‹ Sport"); the tab bar stays on every step (nothing is pushed). The menu rows each carry a value line.
// The Apple TV and the iPhone keep their own Settings.

/// What the menu's value lines are made from (pure, `SettingsPadTests`).
nonisolated struct SettingsMenuFacts {
    var sportFollows: SportFollows?
    var guideShown = 0
    var guideLoaded = false
    var user: String?
    var server = ""
    var appearance = "system"
    /// The Labs switches that are on (their keys).
    var labsOn: Set<String> = []
    var appBuild = ""
    var serverInfo: ServerInfo?
    /// The iPhone's menu (its About row says what is under the menu instead of the versions).
    var compact = false
}

/// One row of the menu: the page's name and the value line under it (nil: not read yet; the line keeps its place).
nonisolated struct SettingsMenuRow: Equatable {
    let page: SettingsPage
    let value: String?
}

nonisolated extension SettingsMenu {
    /// The value line under a menu row.
    static func value(_ page: SettingsPage, _ facts: SettingsMenuFacts) -> String? {
        switch page {
        case .sport: sportSummary(facts.sportFollows)
        case .tvGuide: guideSummary(facts.guideShown, loaded: facts.guideLoaded)
        case .account: accountSummary(user: facts.user, server: facts.server)
        case .appearance: appearanceSummary(facts.appearance)
        case .labs: labsSummary(Labs.toggles) { facts.labsOn.contains($0) }
        case .diagnostics: "Top Shelf"
        case .about: facts.compact ? "App and server versions" : aboutSummary(appBuild: facts.appBuild, server: facts.serverInfo)
        }
    }

    /// R9: the menu's rows with their value lines, in the menu's order.
    static func rows(_ pages: [SettingsPage], _ facts: SettingsMenuFacts) -> [SettingsMenuRow] {
        pages.map { SettingsMenuRow(page: $0, value: value($0, facts)) }
    }
}

/// R9: a step one or more levels down from a Settings page on the iPad, drawn in place of the right side.
nonisolated enum SettingsPadStep: Hashable, Sendable {
    /// A followed sport's page (its leagues and its teams or people).
    case sport(String)
    case addSport
    /// A sport's "Follow a team…" search.
    case follow(String)

    /// The step's name: its heading, and the back link's words on the step above it.
    var title: String {
        switch self {
        case .sport(let sport): sport
        case .addSport: "Add a sport"
        case .follow(let sport): sport
        }
    }
}

extension SettingsPadStep {
    /// Settings › Sport's row as a step (Score delay has none: the iPad edits it in place).
    @MainActor init?(_ route: SportSettingsRoute) {
        switch route {
        case .sport(let sport): self = .sport(sport)
        case .addSport: self = .addSport
        case .scoreDelay: return nil
        }
    }
}

/// R9: what the iPad's right side shows: the chosen page, or the deepest step opened from it with a back link. Pure.
nonisolated struct SettingsPadDetail: Equatable, Sendable {
    enum Shown: Equatable, Sendable {
        case page(SettingsPage)
        /// A step, and the words of its back link ("Sport", or the step it returns to).
        case step(SettingsPadStep, back: String)
        case nothing
    }

    /// Which opening of a step this is: a step closed and opened again (even the same sport) is a new one.
    struct StepID: Hashable, Sendable { fileprivate let value: Int }

    private struct Opened: Equatable, Sendable {
        let id: StepID
        let step: SettingsPadStep
    }

    private(set) var page: SettingsPage?
    /// The steps open, deepest last, each with the token it was opened under.
    private var opened: [Opened] = []
    private var lastID = 0

    init(page: SettingsPage? = nil) { self.page = page }

    var steps: [SettingsPadStep] { opened.map(\.step) }

    /// The token of the step shown (nil: the page itself, or nothing).
    var currentID: StepID? { page == nil ? nil : opened.last?.id }

    var shown: Shown {
        guard let page else { return .nothing }
        guard let step = opened.last?.step else { return .page(page) }
        return .step(step, back: opened.count > 1 ? opened[opened.count - 2].step.title : page.title)
    }

    /// A menu row: its page, from its top (any step closes).
    mutating func choose(_ page: SettingsPage) {
        self.page = page
        opened = []
    }

    /// A row of the page opens a deeper step in place of the right side (the same step again does nothing).
    mutating func open(_ step: SettingsPadStep) {
        guard page != nil, opened.last?.step != step else { return }
        lastID += 1
        opened.append(Opened(id: StepID(value: lastID), step: step))
    }

    /// The back link: the step shown goes, whichever it is.
    mutating func back() {
        if !opened.isEmpty { opened.removeLast() }
    }

    /// Codex r1: a step finishing (a sport no longer followed, a sport added, a name followed) closes only itself, and
    /// only while it is the one shown. A slow save that completes after its step was left (and another opened, even the
    /// same step again) changes nothing, and closing the same step twice goes back once.
    mutating func close(_ id: StepID) {
        guard opened.last?.id == id else { return }
        opened.removeLast()
    }
}

/// #434 (1.19.0): a Settings › Sport pop-up on the iPad (Choose competitions, Add favourite, the team). The Apple TV frames
/// its card's content at 960 (`settingsPopUpCard`); the iPad's did nothing, so the competitions' full-width switch rows
/// were not bound to the `PadCard`'s inner width and sat outside its edge. The content is bound to the card's width less
/// its padding, and the switch rows are inset inside that. Pure.
nonisolated package enum SettingsPadPopUp {
    package static let card = PadCardWidth.medium
    /// How far a switch row sits inside the content's edges.
    package static let rowInset: Double = 4

    /// The content's width: the card on a screen `screen` wide (`PadCardWidth.fitted`), less its padding each side.
    package static func contentWidth(screen: Double) -> Double {
        max(0, card.fitted(screen: screen) - 2 * Double(PadCardMetrics.padding))
    }

    /// The widest the content gets (the card at its full width): what the view binds it to.
    package static var maxContentWidth: Double { max(0, card.points - 2 * Double(PadCardMetrics.padding)) }

    /// A switch row's width: the content's, less its inset each side.
    package static func rowWidth(screen: Double) -> Double { max(0, contentWidth(screen: screen) - 2 * rowInset) }
}

/// R9: Settings › TV Guide on the iPad: the categories in two columns. The left column takes the first half (one more when
/// odd), the right the rest, each top to bottom, so the order reads down the left and then down the right. Pure.
nonisolated package enum GuideCategoryColumns {
    package static func split<T>(_ items: [T]) -> (left: [T], right: [T]) {
        let half = (items.count + 1) / 2
        return (Array(items.prefix(half)), Array(items.dropFirst(half)))
    }

    /// A drag of the shown category `moving` onto the shown category `target`: it takes the target's place (the others
    /// close up). Hidden ones are not in `order` and never move.
    package static func moved(_ order: [String], moving: String, onto target: String) -> [String] {
        guard moving != target, let from = order.firstIndex(of: moving), let to = order.firstIndex(of: target) else { return order }
        var next = order
        next.remove(at: from)
        next.insert(moving, at: to)
        return next
    }
}

/// Codex r1: one ≡ drag in Settings › TV Guide on the iPad: the category it carries and the order previewed while it moves.
/// Only a drag this editor started moves or saves anything, and its end (a drop elsewhere, a cancel) clears the preview,
/// so no stale order is left on screen or saved by a later drop. Pure.
nonisolated package struct GuideCategoryDrag: Equatable, Sendable {
    /// The category this editor's drag carries (nil: none under way).
    private(set) package var item: String?
    /// The shown categories' order while it moves (nil: the account's order is drawn).
    private(set) package var order: [String]?

    /// The ≡ of the shown category `id` is lifted; `shown` is the shown categories' order.
    mutating package func begin(_ id: String, shown: [String]) {
        item = id
        order = shown
    }

    /// The drag passes over the shown category `target`: the dragged one takes its place.
    mutating package func entered(_ target: String, shown: [String]) {
        guard let item else { return }
        order = GuideCategoryColumns.moved(order ?? shown, moving: item, onto: target)
    }

    /// Whether a drop here is this editor's drag under way (any other drop is refused).
    package var accepts: Bool { item != nil }

    /// The drop: the order to save (nil: unchanged, or not this editor's drag). The drag is over either way.
    mutating package func drop(shown: [String]) -> [String]? {
        defer { self = Self() }
        guard item != nil, let order, order != shown else { return nil }
        return order
    }

    /// The drag of `id` ended without a drop here (released outside the editor, or cancelled): the preview goes.
    mutating package func end(_ id: String) {
        guard item == id else { return }
        self = Self()
    }

    package init(item: String? = nil, order: [String]? = nil) {
        self.item = item
        self.order = order
    }
}

#if os(iOS)
/// R9: the iPad's step actions, given to the pages beside the menu (nil on the iPhone: its pages push and pop).
struct SettingsStepActions {
    let open: @MainActor (SettingsPadStep) -> Void
    /// Closes the step these actions were given to (Codex r1: only that step, only while it is shown, once; on a page,
    /// nothing).
    let close: @MainActor () -> Void
}

private struct SettingsStepActionsKey: EnvironmentKey {
    static let defaultValue: SettingsStepActions? = nil
}

extension EnvironmentValues {
    /// R9: set beside the iPad's Settings menu; a page's deeper rows open steps in place, and a step's finish goes back.
    var settingsSteps: SettingsStepActions? {
        get { self[SettingsStepActionsKey.self] }
        set { self[SettingsStepActionsKey.self] = newValue }
    }
}

/// R9: "‹ Sport" above a step: rose, 14 pt semibold (A5), on a 20 pt line, its touch target 44 pt (A6).
struct SettingsBackLink: View {
    let title: String
    let action: () -> Void

    static let line: CGFloat = 20

    var body: some View {
        let outset = (CGFloat(PadMetrics.minTarget) - Self.line) / 2
        Button(action: action) {
            Text("‹ \(title)").font(.system(size: CGFloat(PadMetrics.backSize), weight: .semibold))
                .foregroundStyle(Color.pigAccentText).lineLimit(1)
                .frame(minWidth: CGFloat(PadMetrics.minTarget), minHeight: Self.line, maxHeight: Self.line, alignment: .leading)
                .padding(.vertical, outset)
                .contentShape(Rectangle())
                .padding(.vertical, -outset)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(title)")
        .accessibilityIdentifier("settings.back")
    }
}

/// R9: a button's words, with its icon only off the iPad (no icons on the iPad's buttons).
package struct SettingsPlainLabel: View {
    package let title: String
    package let systemImage: String

    package var body: some View {
        if PadIdiom.isPad { Text(title) } else { Label(title, systemImage: systemImage) }
    }

    package init(title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }
}

extension View {
    /// R9: on the iPad, a Settings button of a group, text only and `width` wide; elsewhere as it was.
    @ViewBuilder
    func settingsPadButton(width: CGFloat? = SettingsPadButtons.pair) -> some View {
        if PadIdiom.isPad { buttonStyle(SettingsPadButtonStyle(width: width)) } else { self }
    }
}

/// R9: one width for the buttons of a group (text only, never an icon) on the iPad's Settings pages.
nonisolated package enum SettingsPadButtons {
    /// A row's own action (Remove, Unfollow).
    package static let rowAction: CGFloat = 104
    /// A pair of actions (Stay signed in / Sign out, Add / No thanks).
    package static let pair: CGFloat = 180
}

/// R9: a text-only button of the iPad's Settings pages: the text colour on the neutral fill, `width` wide (nil: its words'
/// width, for a button alone in its row).
struct SettingsPadButtonStyle: ButtonStyle {
    var width: CGFloat? = SettingsPadButtons.pair
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(primary ? Color.pigOnAccent : Color.pigText)
            .padding(.horizontal, width == nil ? PigSpacing.l : 0)
            .frame(width: width, height: CGFloat(PadMetrics.pill))
            .background(primary ? Color.pigAccent : PigSecondaryButtonStyle.restFill, in: Capsule())
            .frame(minHeight: CGFloat(PadMetrics.minTarget))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
    }
}
#endif
