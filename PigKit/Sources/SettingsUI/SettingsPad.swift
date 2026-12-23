import SwiftUI
import GuideUI
import PigBase
import PigState
import PlayerCore
import SportCore
import SportUI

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
    /// C-AD: this device's own alerts switch.
    var alertsOn = false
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
        case .notifications: facts.alertsOn ? "On" : "Off"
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

#if os(iOS)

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
#endif
