import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// Settings › Sport (#200, C-U, D-41): Score delay, and a sport's names (an older server's Add favourite). The page itself
// is `SettingsSportHomeView.swift` on every device.

// MARK: Questions

/// Asks one SportQuestion at a time as an alert on the screen that owns it, and hands the answer back to the model.
@MainActor @Observable
final package class SportQuestionPresenter {
    private(set) package var current: SportQuestion?
    @ObservationIgnored private var continuation: CheckedContinuation<Bool, Never>?

    /// The screen that shows the questions has closed: one asked from now on answers itself, as when it is dismissed.
    @ObservationIgnored package var closed = false {
        didSet { if closed { dismiss() } }
    }

    package func ask(_ question: SportQuestion) async -> Bool {
        if closed { return question.dismissAnswer }
        if let current { answer(current.dismissAnswer) }
        return await withCheckedContinuation { c in
            continuation = c
            current = question
        }
    }

    /// Answers the question shown (once; later calls do nothing).
    package func answer(_ value: Bool) {
        let c = continuation
        continuation = nil
        current = nil
        c?.resume(returning: value)
    }

    /// The alert went away without a choice (Menu, or its screen closed).
    package func dismiss() {
        if let current { answer(current.dismissAnswer) }
    }

    package init() {}
}

private struct SportQuestionAlert: ViewModifier {
    let presenter: SportQuestionPresenter
    func body(content: Content) -> some View {
        let q = presenter.current
        content
            .alert(q?.title ?? "", isPresented: Binding(get: { presenter.current != nil },
                                                        set: { if !$0 { presenter.dismiss() } }), presenting: q) { q in
                let roles = q.roles(isPad: PadIdiom.isPad)
                Button(q.confirm, role: roles.confirm.button) { presenter.answer(true) }
                    .accessibilityIdentifier("settings.sport.question.confirm")
                Button(q.cancel, role: roles.cancel.button) { presenter.answer(false) }
                    .accessibilityIdentifier("settings.sport.question.cancel")
            } message: { q in
                if let message = q.message { Text(message) }
            }
            .onDisappear { presenter.dismiss() }
    }
}

/// A question's button role: its destructive choice, the safe Cancel, or a plain one.
nonisolated enum SportQuestionRole: Equatable, Sendable {
    case destructive, cancel, plain

    var button: ButtonRole? {
        switch self {
        case .destructive: .destructive
        case .cancel: .cancel
        case .plain: nil
        }
    }
}

nonisolated extension SportQuestion {
    /// The confirm and cancel buttons' roles. The safe choice keeps the cancel role (the alert's default). Codex r1: on the
    /// iPad nothing is red (red only for live and Recording), so the destructive choice (Stop following, Remove) is plain
    /// there; the Apple TV and the iPhone keep it destructive.
    func roles(isPad: Bool) -> (confirm: SportQuestionRole, cancel: SportQuestionRole) {
        let risky: SportQuestionRole = isPad ? .plain : .destructive
        return confirmIsDestructive ? (risky, .cancel) : (.cancel, risky)
    }
}

extension View {
    /// Shows a SportQuestionPresenter's questions as alerts (Settings › Sport, and Search's Unfollow: 1.3.1).
    package func sportQuestions(_ presenter: SportQuestionPresenter) -> some View { modifier(SportQuestionAlert(presenter: presenter)) }
}

// MARK: Settings section

/// A page one level down from Settings › Sport: a cover on the TV.
package enum SportSettingsRoute: Identifiable, Hashable {
    case sport(String)
    case scoreDelay
    package var id: Self { self }
}

/// Score delay: −10, the delay, +10 (C-O; only where the server keeps it). #280: one level down from Settings › Sport.
struct SportScoreDelayRow: View {
    let delay: ScoreDelaySetting
    /// The iPhone's: the row's own words, no fill behind the two presses (`iphone-design/9-settings/A2`).
    var plain = false

    var body: some View {
        let seconds = delay.preferences?.scoreDelaySeconds
        let less = Button { Task { await delay.step(-ScoreDelay.step) } } label: {
            Text("−10").font(SettingsSportType.stepper).pigFigures()
                #if os(tvOS)
                .padding(.horizontal, PigSpacing.m)
                #else
                .frame(minWidth: plain ? 52 : PigTouch.minTarget, minHeight: PigTouch.minTarget).contentShape(Rectangle())
                #endif
        }
        .disabled(seconds == nil || seconds == ScoreDelay.range.lowerBound || delay.saving)
        .accessibilityLabel("Ten seconds less")
        .accessibilityIdentifier("settings.sport.delay.less")
        let more = Button { Task { await delay.step(ScoreDelay.step) } } label: {
            Text("+10").font(SettingsSportType.stepper).pigFigures()
                #if os(tvOS)
                .padding(.horizontal, PigSpacing.m)
                #else
                .frame(minWidth: plain ? 52 : PigTouch.minTarget, minHeight: PigTouch.minTarget).contentShape(Rectangle())
                #endif
        }
        .disabled(seconds == nil || seconds == ScoreDelay.range.upperBound || delay.saving)
        .accessibilityLabel("Ten seconds more")
        .accessibilityIdentifier("settings.sport.delay.more")
        let value = Text(seconds.map(ScoreDelay.text) ?? "—").font(SettingsSportType.delay).pigFigures()
            .frame(minWidth: SettingsSportMetrics.delayWidth)
            .accessibilityLabel("Score delay \(seconds.map { "\($0) seconds" } ?? "unknown")")
            .accessibilityIdentifier("settings.sport.delay.value")
        #if os(tvOS)
        return HStack(spacing: PigSpacing.s) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Score delay").font(SettingsSportType.tileTitle)
            }
            Spacer(minLength: 8)
            // #279: two real buttons, 56 pt or more with their own surface on the raised tile.
            less.buttonStyle(PigSurfaceButtonStyle(restingFill: .pigSurface))
            value
            more.buttonStyle(PigSurfaceButtonStyle(restingFill: .pigSurface))
        }
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
        .frame(maxWidth: .infinity, minHeight: SettingsSportMetrics.tileHeight, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .focusSection()
        #else
        return HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Score delay")
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                less
                value
                more
            }
            .buttonStyle(.borderless)
            .background(plain ? Color.clear : Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
        }
        .listRowBackground(Color.pigRaised)
        #endif
    }
}

/// #280: Score delay's own page, one level down from Settings › Sport.
struct SportScoreDelayScreen: View {
    let delay: ScoreDelaySetting

    var body: some View {
        #if os(tvOS)
        DetailPage(title: "Score delay") {
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                if !delay.message.isEmpty { SportStatusLine(text: delay.message) }
                SportScoreDelayRow(delay: delay)
            }
            .frame(maxWidth: 1100, alignment: .leading)
            .padding(.horizontal, PigSpacing.section)
        }
        #else
        Form {
            Section {
                SportScoreDelayRow(delay: delay)
            } footer: {
                if !delay.message.isEmpty { Text(delay.message) }
            }
        }
        .scrollContentBackground(.hidden)
        .pigPageBackdrop()
        .navigationTitle("Score delay")
        #endif
    }
}

#if os(tvOS)
/// Build 2 D14 (M4 option A): a sport lifted to move: a rose ring, a deeper shadow and scale 1.03 (no scale under
/// Reduce Motion). Not a focus look: the row is focused as well, and keeps the shared focus treatment. Also the lift of
/// Settings › TV Guide › Categories.
package struct SportReorderLift: ViewModifier {
    /// The row is lifted (lit) to move.
    package let lit: Bool
    /// #462 (1.21.0): the lift draws its own rose ring; off where the focus ring is already the lifted one's only ring
    /// (Settings › Sport's tiles: `SettingsSportHomeMetrics.tileLiftRing`).
    package var ring: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private static let ringWidth: CGFloat = 4
    private static let scale: CGFloat = 1.03
    private static let shadowRadius: CGFloat = 17
    private static let shadowY: CGFloat = 18

    package func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
                    .inset(by: -PigFocus.ringOutset)
                    .strokeBorder(Color.pigAccent, lineWidth: lit && ring ? Self.ringWidth : 0)
                    .opacity(lit && ring ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .shadow(color: lit ? Color.pigShadow.opacity(scheme == .dark ? 0.6 : 0.28) : .clear,
                    radius: lit ? Self.shadowRadius : 0, y: lit ? Self.shadowY : 0)
            .scaleEffect(lit && !reduceMotion ? Self.scale : 1)
            .pigAnimation(value: lit, moves: true)
    }

    package init(lit: Bool, ring: Bool = true) {
        self.lit = lit
        self.ring = ring
    }
}
#endif

nonisolated enum SettingsSportType {
    #if os(tvOS)
    static let heading: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let caption: Font = .system(size: PigType.caption)
    static let tileTitle: Font = .system(size: PigType.body, weight: .bold)
    static let tileDetail: Font = .system(size: PigType.caption)
    static let rowDetail: Font = .system(size: PigType.secondary)
    static let follow: Font = .system(size: PigType.caption, weight: .semibold)
    static let stepper: Font = .system(size: PigType.secondary, weight: .bold)
    static let delay: Font = .system(size: PigType.cardTitle, weight: .bold)
    #else
    static let heading: Font = .headline
    static let caption: Font = .footnote
    static let tileTitle: Font = .headline
    static let tileDetail: Font = .footnote
    static let rowDetail: Font = .footnote
    static let follow: Font = .footnote.weight(.semibold)
    static let stepper: Font = .subheadline
    static let delay: Font = .headline
    #endif
}

// MARK: Follow a team or person

/// A search over the names the sport's followed leagues offer (deduped, any case, not followed already, up to 30).
package struct SportNameSearchScreen: View {
    package let model: SportFollowSettingsModel
    package let sport: String
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    /// R9 (iPad): a step beside the Settings menu; a name followed goes back to Settings › Sport.
    @Environment(\.settingsSteps) private var steps
    #endif

    package var body: some View {
        #if os(tvOS)
        DetailPage(title: title) {
            VStack(alignment: .leading, spacing: PigSpacing.m) { content }
                .frame(maxWidth: 1100, alignment: .leading)
                .padding(.horizontal, PigSpacing.section)
        }
        .onAppear { model.message = "" }
        #else
        Form { content }
            .navigationTitle(title)
            .onAppear { model.message = "" }
        #endif
    }

    private var title: String {
        model.entry(sport).map { SportFollowLogic.followTitle(sport, people: model.followsPeople($0)) } ?? sport
    }

    @ViewBuilder
    private var content: some View {
        if let entry = model.entry(sport) {
            let offered = model.offered(entry)
            let people = model.followsPeople(entry)
            TextField(people ? "Search names" : "Search teams", text: $query)
                .pigField()
                .autocorrectionDisabled()
                .accessibilityIdentifier("settings.sport.search.field")
            if !model.message.isEmpty { SportStatusLine(text: model.message).accessibilityIdentifier("settings.sport.message") }
            if offered.isEmpty {
                SportStatusLine(text: "The list fills in once these leagues' fixtures have been read.")
                let typed = SportFollowLogic.clean(query)
                if !typed.isEmpty {
                    Button("Follow \(typed)") { choose(typed) }
                        .disabled(!model.canEdit)
                        .accessibilityIdentifier("settings.sport.search.typed")
                }
            } else {
                ForEach(SportFollowLogic.matches(query, offered: offered, following: entry.teams), id: \.self) { name in
                    Button { choose(name) } label: {
                        Text(name)
                            #if os(tvOS)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            #endif
                    }
                    .disabled(!model.canEdit)
                    .accessibilityIdentifier("settings.sport.search.result.\(name)")
                }
            }
        }
    }

    private func choose(_ name: String) {
        Task {
            guard await model.follow(sport, name) else { return }
            #if os(iOS)
            if let steps { steps.close(); return }
            #endif
            dismiss()
        }
    }

    package init(model: SportFollowSettingsModel, sport: String) {
        self.model = model
        self.sport = sport
    }
}

// MARK: Rows

/// A line of status text (what the last change did, the empty and offline states).
struct SportStatusLine: View {
    let text: String
    var body: some View {
        Text(text)
            #if os(tvOS)
            .font(.system(size: PigType.body))
            #else
            .font(.footnote)
            #endif
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
