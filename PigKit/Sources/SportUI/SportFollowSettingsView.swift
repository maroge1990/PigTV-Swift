import SwiftUI
import Combine
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// Settings › Sport (#200, C-U, D-41): the account's sports, leagues and teams, the spoiler-free switch, league suggestions
// and "Record every game", as the web's "Your sport" panel. tvOS first: surface rows like Labs, each sport a detail page
// (`detailCover`); on iPad and iPhone a Form section whose rows push their pages. #317: that Form is always in edit mode
// (the reorder handles always show), where a NavigationLink does not open, so its rows are buttons that set a
// `SportSettingsRoute`, which the page outside the Form pushes.

// MARK: Questions

/// Asks one SportQuestion at a time as an alert on the screen that owns it, and hands the answer back to the model.
@MainActor
final package class SportQuestionPresenter: ObservableObject {
    @Published private(set) package var current: SportQuestion?
    private var continuation: CheckedContinuation<Bool, Never>?

    /// The screen that shows the questions has closed: one asked from now on answers itself, as when it is dismissed.
    package var closed = false {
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
    @ObservedObject var presenter: SportQuestionPresenter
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

nonisolated extension SportFollowLogic {
    /// A followed sport's page has nothing left to show: the follows are read and the sport is not among them.
    static func pageGone(_ sport: String, follows: SportFollows?) -> Bool {
        guard let follows else { return false }
        return follows.entry(sport) == nil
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

/// Settings › Sport (D-44 batch 6, R5-SetSport-*), only with the server's `sportFollows` flag. Round 53
/// (`SettingsSportOrder`): "Scores" first (Hide scores, then Score delay: a row with its value that opens its own page),
/// then your sport in the account's order (numbered on the TV; each with its leagues and its followed teams or people,
/// their logos where the loaded Sport data has them, else monograms, a ★ after each on the iPhone only), the league suggestions and Add a
/// sport. On the TV a sport opens its page as a cover; on iOS it is pushed.
/// A page one level down from Settings › Sport: a cover on the TV, pushed on iOS (by the page, outside its Form).
package enum SportSettingsRoute: Identifiable, Hashable {
    case sport(String)
    case addSport
    case scoreDelay
    package var id: Self { self }
}

package struct SportSettingsSection: View {
    @ObservedObject package var model: SportFollowSettingsModel
    /// The signed-in user's name, for "(set by …)" on a rule someone else made.
    package let me: String?
    /// The loaded Sport front page's follows, for their cached logos (C-R `follows[].logo`).
    package var frontFollows: [SportFront.Follow] = []
    /// Owned by the page, which pushes Score delay's page on iOS.
    @ObservedObject package var delay: ScoreDelaySetting
    /// The page open one level down (the page owns it: on iOS it pushes it from outside the Form).
    @Binding package var route: SportSettingsRoute?

    #if os(iOS)
    /// The page a route opens (iPhone, iPad). 1.12.0 (Codex R2 #1): static, so the caller passes the cached follows.
    @ViewBuilder
    package static func destination(_ route: SportSettingsRoute, model: SportFollowSettingsModel, delay: ScoreDelaySetting,
                            me: String?, frontFollows: [SportFront.Follow]) -> some View {
        switch route {
        case .sport(let sport): SportFollowScreen(model: model, sport: sport, me: me, frontFollows: frontFollows)
        case .addSport: SportAddSportScreen(model: model) { _ in }
        case .scoreDelay: SportScoreDelayScreen(delay: delay)
        }
    }
    #endif

    #if os(tvOS)
    /// The sport whose page opens once Add a sport has closed.
    @State private var afterClose = PendingUntil<String>()
    /// Build 2 D10/D14 (M4 option A): the sport being moved (hold Select), nil when none.
    @State private var reorder: SportReorder?
    /// The order just dropped, shown until its save answers, so the rows do not jump back while it is sent.
    @State private var savingOrder: [String]?
    /// The focused sport row: kept on the lifted one while it moves.
    @FocusState private var focusedSport: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif

    package var body: some View {
        content
            #if os(tvOS)
            .detailCover(item: $route, onDismiss: {
                // #49 (#280): the new sport's page, to choose its leagues, once Add a sport has gone (it waited 600 ms).
                if let added = afterClose.take() { route = .sport(added) }
            }) { route in
                switch route {
                case .sport(let sport): SportFollowScreen(model: model, sport: sport, me: me, frontFollows: frontFollows)
                case .scoreDelay: SportScoreDelayScreen(delay: delay)
                case .addSport: SportAddSportScreen(model: model) { added in
                    if let added, !model.isOneLeague(added) { afterClose.request(added) }
                    self.route = nil
                }
                }
            }
            #endif
            .task { await model.load() }
            .task { await delay.load() }
            // The offline fixtures apply theirs after the page has appeared.
            .onReceive(model.$follows) { _ in if model.isFixture { delay.useFixture() } }
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            statusLines
            if let follows = model.follows {
                ForEach(SettingsSportOrder.parts(empty: model.state.showsEmpty, suggestions: !model.offline && !model.suggestions.isEmpty,
                                                 canAdd: !model.unfollowedSports.isEmpty, scoreDelay: delay.shown), id: \.self) { part in
                    switch part {
                    case .hideScores:
                        // Round 53 (R53TvSettingsSport): "Scores" first, Hide scores then Score delay; no page title
                        // (the selected menu row already says Sport).
                        heading("Scores", id: "settings.sport.heading.scores")
                        spoilerRow(follows.spoilerFree).focusSection().disabled(reorder != nil)
                    case .yourSport:
                        yourSportsHeading.padding(.top, PigSpacing.xs)
                        // D10/D14: while a sport moves, the rows show the move's order and renumber live.
                        ForEach(Array(shownSports(follows).enumerated()), id: \.element.sport) { index, entry in
                            sportRow(entry, number: index + 1)
                        }
                    case .empty:
                        // #280 (E1): Add a sport is its one action.
                        PigEmptyState(title: PageWords.noSportsTitle, text: PageWords.noSportsText,
                                      action: model.canEdit ? PigStateAction(label: PageWords.addSport, systemImage: "plus") { route = .addSport } : nil,
                                      identifier: "settings.sport.empty")
                    // While a sport moves, only it takes focus (Up and Down move it, not the focus).
                    case .suggestions:
                        ForEach(model.suggestions) { SportSuggestionRow(model: model, suggestion: $0) }.disabled(reorder != nil)
                    case .addSport: addSportRow.disabled(reorder != nil)
                    case .scoreDelay: scoreDelayLink.disabled(reorder != nil)
                    }
                }
            } else { loadingOrFailed }
        }
        // D14: the other rows slide past the moving sport (0.3 s); none under Reduce Motion.
        .animation(reduceMotion ? nil : PigMotion.reorder, value: reorder?.order)
        .onChange(of: focusedSport) { _, now in
            if let moving = reorder?.moving, now != moving { focusedSport = moving }
        }
        .onDisappear { reorder = nil }
        #else
        Section { statusLines }
        if let follows = model.follows {
            // Round 53: the scores first (Hide scores, Score delay), then your sport.
            Section {
                spoilerRow(follows.spoilerFree)
                // R9 (iPad): Score delay is edited here, in place; the iPhone opens its page.
                if delay.shown { if PadIdiom.isPad { SportScoreDelayRow(delay: delay) } else { scoreDelayLink } }
            }
            Section {
                // #317 (Mark, 14 Nov 2026): each sport always shows its reorder handle; the drop is saved at once.
                ForEach(follows.sports, id: \.sport) { entry in sportRow(entry) }
                    .onMove(perform: model.canEdit ? { from, to in Task { await model.moveSports(from: from, to: to) } } : nil)
                if model.state.showsEmpty {
                    // #280 (E1): its one action is the Add a sport row just below (a pushed page in this list).
                    PigEmptyState(title: PageWords.noSportsTitle, text: PageWords.noSportsText, identifier: "settings.sport.empty")
                        .listRowBackground(Color.clear)
                }
            } header: { yourSportsHeading }
            if !model.offline, !model.suggestions.isEmpty {
                Section { ForEach(model.suggestions) { SportSuggestionRow(model: model, suggestion: $0) } }
            }
            if !model.unfollowedSports.isEmpty { Section { addSportRow } }
        } else {
            Section { loadingOrFailed }
        }
        #endif
    }

    /// #280: Score delay one level down: the row says its value and opens its page.
    @ViewBuilder
    private var scoreDelayLink: some View {
        let value = delay.preferences.map { ScoreDelay.text($0.scoreDelaySeconds) }
        #if os(tvOS)
        // Round 53: the row says its value (the shared ScoreDelaySetting the Settings summary reads) and opens its page.
        SportSurfaceRow(title: "Score delay", detail: nil, value: value) { route = .scoreDelay }
            .accessibilityIdentifier("settings.sport.delay")
        #else
        Button { route = .scoreDelay } label: {
            HStack {
                Text("Score delay").foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text(value ?? "").pigFigures().foregroundStyle(.secondary)
                PushChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.pigRaised)
        .accessibilityIdentifier("settings.sport.delay")
        #endif
    }

    @ViewBuilder
    private var statusLines: some View {
        if !model.message.isEmpty {
            SportStatusLine(text: model.message).accessibilityIdentifier("settings.sport.message")
        }
        if !delay.message.isEmpty {
            SportStatusLine(text: delay.message).accessibilityIdentifier("settings.sport.delay.message")
        }
        if model.follows != nil, model.offline {
            // #280 (R1): this device's last copy stays, with the slim notice.
            PigStaleNotice(since: nil, retry: { await model.load() }, identifier: "settings.sport.offline")
        }
    }

    /// #280: before the first answer, the page's shape; with neither an answer nor a copy, the error (nothing polls this
    /// page, so its own 20 s retry is the only one).
    @ViewBuilder
    private var loadingOrFailed: some View {
        if let failure = model.state.failure {
            PigErrorState(failure: failure, retry: { await model.load() }, identifier: "settings.sport.failed")
                #if os(iOS)
                .listRowBackground(Color.clear)
                #endif
        } else {
            SettingsSportPlaceholder()
                #if os(iOS)
                .listRowBackground(Color.clear)
                #endif
        }
    }

    private var yourSportsHeading: some View {
        // #317 (Mark, 14 Nov 2026): no "in your order"; the numbers (TV) and handles (iOS) show the order.
        heading("Your sport", id: "settings.sport.heading.yourSport")
    }

    private func heading(_ title: String, id: String) -> some View {
        Text(title).font(SettingsSportType.heading).foregroundStyle(Color.pigText)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
            .textCase(nil)
    }

    private func spoilerRow(_ on: Bool) -> some View {
        #if os(tvOS)
        Button { Task { await model.setSpoilerFree(!on) } } label: {
            HStack(spacing: PigSpacing.m) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text("Hide scores").font(SettingsSportType.tileTitle)
                    Text("On every device").font(SettingsSportType.tileDetail)
                        .foregroundStyle(Color.pigSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                PigSwitch(on: on)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: .infinity, minHeight: SettingsSportMetrics.tileHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .disabled(!model.canEdit)
        .settingsFirstFocus()
        .accessibilityIdentifier("settings.sport.spoilerFree")
        .accessibilityValue(on ? "On" : "Off")
        #else
        Toggle(isOn: Binding(get: { on }, set: { value in Task { await model.setSpoilerFree(value) } })) {
            Text("Hide scores")
        }
        .tint(Color.pigAccent)
        .listRowBackground(Color.pigRaised)
        .disabled(!model.canEdit)
        .accessibilityIdentifier("settings.sport.spoilerFree")
        #endif
    }

    /// `number`: the sport's place in the account's order (rule 48), drawn before its name on the TV.
    private func sportRow(_ entry: SportFollows.Entry, number: Int = 0) -> some View {
        let leagues = entry.leagues.map(model.label).joined(separator: " · ")
        let names = SettingsSportLogos.names(entry, follows: frontFollows)
        #if os(tvOS)
        // Round 53 (R53TvSettingsSport): the number, the sport over its leagues, then its followed names (no ★ since 1.12.0).
        // Build 2 D10/D14: hold Select to lift it, Up/Down to move it, Select to drop it (saved), Menu to put it back.
        let lifted = reorder?.moving == entry.sport
        return Button { press(entry.sport) } label: {
            HStack(spacing: PigSpacing.m) {
                Text("\(number)").font(SettingsSportType.tileTitle).pigFigures().foregroundStyle(Color.pigSecondary)
                    .frame(width: SettingsSportMetrics.numberWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(entry.sport).font(SettingsSportType.tileTitle).foregroundStyle(Color.pigText).lineLimit(1)
                    if !leagues.isEmpty {
                        Text(leagues).font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                FollowedNames(names: names, client: model.client)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: SettingsSportMetrics.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .focused($focusedSport, equals: entry.sport)
        // The hold lifts the sport; the Button keeps the plain press (open its page, or while moving, the drop).
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in lift(entry.sport) })
        .disabled(reorder != nil && !lifted)
        .modifier(SportReorderLift(lit: lifted))
        .zIndex(lifted ? 1 : 0)
        .onMoveCommand(perform: lifted ? { direction in step(direction) } : nil)
        // Menu while moving puts the sport back and stays in Settings.
        .onExitCommand(perform: lifted ? { cancelMove() } : nil)
        // The displayed number is read too ("1, Football, …").
        .accessibilityLabel(["\(number)", entry.sport, leagues].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(FollowedNames.spoken(names))
        .accessibilityIdentifier("settings.sport.row.\(entry.sport)")
        #else
        // #317: the reorder handle sits where the chevron was (edit mode); a tap anywhere else opens the sport.
        return Button { route = .sport(entry.sport) } label: {
            HStack(spacing: PigSpacing.m) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(entry.sport).font(.headline).foregroundStyle(Color.primary)
                    Text(leagues).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                FollowedNames(names: names, client: model.client)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.pigRaised)
        .accessibilityIdentifier("settings.sport.row.\(entry.sport)")
        #endif
    }

    #if os(tvOS)
    /// The sports in the order shown: the move's while a sport is lifted, the dropped order while it saves, else the account's.
    private func shownSports(_ follows: SportFollows) -> [SportFollows.Entry] {
        guard let order = reorder?.order ?? savingOrder else { return follows.sports }
        return SportFollowLogic.orderSports(follows, order).sports
    }

    /// The hold on a sport: it lifts (one at a time, and only while changes can be saved).
    private func lift(_ sport: String) {
        guard reorder == nil, model.canEdit, let follows = model.follows else { return }
        let order = shownSports(follows).map(\.sport)
        var next = SportReorder(order: order)
        guard let index = order.firstIndex(of: sport), next.begin(index) else { return }
        reorder = next
        focusedSport = sport
    }

    /// Select on a sport: its page, or while one is lifted, the drop (the hold's own release is not the drop).
    private func press(_ sport: String) {
        guard var current = reorder else { route = .sport(sport); return }
        switch current.press() {
        case .release:
            reorder = current
        case .drop(let save):
            reorder = nil
            guard let save else { return }
            savingOrder = save
            Task {
                await model.setSportOrder(save)
                if savingOrder == save { savingOrder = nil }
            }
        }
    }

    /// Up or Down while a sport is lifted: it moves one place (not past either end).
    private func step(_ direction: MoveCommandDirection) {
        guard var current = reorder else { return }
        switch direction {
        case .up: current.move(.up)
        case .down: current.move(.down)
        default: return
        }
        reorder = current
    }

    /// Menu while a sport is lifted: it goes back to where it was; nothing is saved.
    private func cancelMove() {
        guard var current = reorder else { return }
        current.cancel()
        reorder = nil
    }
    #endif

    private var addSportRow: some View {
        #if os(tvOS)
        return Button { route = .addSport } label: {
            Label("Add a sport", systemImage: "plus").font(SettingsSportType.tileTitle)
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .disabled(!model.canEdit)
        .accessibilityIdentifier("settings.sport.add")
        #else
        return Button { route = .addSport } label: {
            HStack {
                SettingsPlainLabel(title: "Add a sport", systemImage: "plus").foregroundStyle(Color.pigAccentText)
                Spacer(minLength: 8)
                PushChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.pigRaised)
        .disabled(!model.canEdit)
        .accessibilityIdentifier("settings.sport.add")
        #endif
    }

    package init(
        model: SportFollowSettingsModel,
        me: String?,
        frontFollows: [SportFront.Follow] = [],
        delay: ScoreDelaySetting,
        route: Binding<SportSettingsRoute?>
    ) {
        _model = ObservedObject(wrappedValue: model)
        self.me = me
        self.frontFollows = frontFollows
        _delay = ObservedObject(wrappedValue: delay)
        _route = route
    }
}

/// Score delay: −10, the delay, +10 (C-O; only where the server keeps it). #280: one level down from Settings › Sport.
struct SportScoreDelayRow: View {
    @ObservedObject var delay: ScoreDelaySetting
    /// The iPhone's: the row's own words, no fill behind the two presses (`iphone-design/9-settings/A2`).
    var plain = false

    var body: some View {
        let seconds = delay.preferences?.scoreDelaySeconds
        let less = Button { Task { await delay.step(-ScoreDelay.step) } } label: {
            Text("−10").font(SettingsSportType.stepper).pigFigures()
                #if os(tvOS)
                .padding(.horizontal, PigSpacing.m)
                #endif
        }
        .disabled(seconds == nil || seconds == ScoreDelay.range.lowerBound || delay.saving)
        .accessibilityLabel("Ten seconds less")
        .accessibilityIdentifier("settings.sport.delay.less")
        let more = Button { Task { await delay.step(ScoreDelay.step) } } label: {
            Text("+10").font(SettingsSportType.stepper).pigFigures()
                #if os(tvOS)
                .padding(.horizontal, PigSpacing.m)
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
                less.frame(minWidth: plain ? 52 : 44, minHeight: plain ? 44 : 36).contentShape(Rectangle())
                value
                more.frame(minWidth: plain ? 52 : 44, minHeight: plain ? 44 : 36).contentShape(Rectangle())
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
    @ObservedObject var delay: ScoreDelaySetting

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

/// Settings › Sport's order (round 53, R53TvSettingsSport): "Scores" first (Hide scores, then Score delay, a row with
/// its value that opens its page), then what you follow (or E1), then suggestions and Add a sport. Pure.
nonisolated enum SettingsSportOrder: Hashable, Sendable {
    case hideScores, yourSport, empty, suggestions, addSport, scoreDelay

    static func parts(empty: Bool, suggestions: Bool, canAdd: Bool, scoreDelay: Bool) -> [SettingsSportOrder] {
        var parts: [SettingsSportOrder] = [.hideScores]
        if scoreDelay { parts.append(.scoreDelay) }
        parts.append(.yourSport)
        if empty { parts.append(.empty) } else {
            if suggestions { parts.append(.suggestions) }
            if canAdd { parts.append(.addSport) }
        }
        return parts
    }
}

/// The followed teams or people beside a sport: up to two, each with its cached logo or a monogram, then "+n".
/// S4 (round 53, TV-TABS-DECISIONS §4): a followed name is on the follow tint (a ★ after it on the iPhone only since
/// 1.12.0, `SportTeamRow.overviewShowsStar`); the name itself is in the text colour (no rose text) and there is no outline.
private struct FollowedNames: View {
    let names: [SettingsSportLogos.Name]
    let client: APIClient

    /// What VoiceOver (and the UI tests) read for the names: the star's meaning, then the names.
    static func spoken(_ names: [SettingsSportLogos.Name]) -> String {
        names.isEmpty ? "" : "Following " + names.map(\.name).joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: SettingsSportMetrics.badge * 0.4) {
            ForEach(names.prefix(2), id: \.name) { name in
                HStack(spacing: SettingsSportMetrics.badge * 0.25) {
                    SportBadge(name: name.name, logo: name.logo, league: "", client: client, size: SettingsSportMetrics.badge)
                        .accessibilityHidden(true)
                    // 1.12.0 (Codex R2 #12, Q5b C): the ★ on the iPhone only; none on the Apple TV or the iPad.
                    (Text(name.name).foregroundStyle(Color.pigText)
                        + Text(SportTeamRow.overviewShowsStar(isPad: PadIdiom.isPad) ? " ★" : "").foregroundStyle(Color.pigAccent))
                        .font(SettingsSportType.follow).lineLimit(1)
                }
                .padding(.leading, SettingsSportMetrics.badge * 0.15).padding(.trailing, SettingsSportMetrics.badge * 0.35)
                .padding(.vertical, SettingsSportMetrics.badge * 0.15)
                .background(Color.pigAccent.opacity(SportSkeletonMetrics.followTint), in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name.name), following")
            }
            if names.count > 2 {
                Text("+\(names.count - 2)").font(SettingsSportType.follow).pigFigures().foregroundStyle(Color.pigSecondary)
            }
        }
        .fixedSize()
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

/// "NRL has Brisbane Broncos games too (the first Tue 4 Nov)." with Add / No thanks.
private struct SportSuggestionRow: View {
    @ObservedObject var model: SportFollowSettingsModel
    let suggestion: SportSuggestions.Suggestion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let text = Text(SportFollowLogic.suggestionText(suggestion))
        let buttons = Group {
            Button("Add \(suggestion.label)") { Task { await model.accept(suggestion) } }
                .accessibilityIdentifier("settings.sport.suggestion.add.\(suggestion.league)")
            Button("No thanks") { Task { await model.decline(suggestion) } }
                .accessibilityIdentifier("settings.sport.suggestion.decline.\(suggestion.league)")
        }
        .disabled(!model.canEdit)
        #if os(tvOS)
        HStack(spacing: PigSpacing.l) {
            text.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            buttons
        }
        .font(.system(size: PigType.body))
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
        .background(Color.guideCell(scheme), in: RoundedRectangle(cornerRadius: PigRadius.compact))
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.sport.suggestion")
        #else
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            text
            HStack(spacing: PigSpacing.l) { buttons.settingsPadButton() }.buttonStyle(.borderless)
        }
        .listRowBackground(Color.pigRaised)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.sport.suggestion")
        #endif
    }
}

// MARK: One sport

/// A followed sport: Stop following, its leagues (unless the catalogue has one), and its teams or people. Its order is
/// set in Settings › Sport: dragged on iPhone and iPad, held and moved on the Apple TV's numbered rows (build 2 D10/D14).
/// No Move up / Move down on this page (#317).
package struct SportFollowScreen: View {
    @ObservedObject package var model: SportFollowSettingsModel
    /// #278: the recording rules' store (Scheduled's too), so a rule changed or removed there redraws the switches.
    private let ruleStore: RecordingsStore
    package let sport: String
    package let me: String?

    package init(model: SportFollowSettingsModel, sport: String, me: String?, frontFollows: [SportFront.Follow] = []) {
        self.model = model
        self.ruleStore = model.ruleStore
        self.sport = sport
        self.me = me
        self.frontFollows = frontFollows
    }
    @StateObject private var questions = SportQuestionPresenter()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    /// Follow a team…'s search (a cover on the TV, pushed on iOS from outside the Form, which is in edit mode).
    @State private var searching = false
    /// 1.12.0 (item 12): the team whose Unfollow is being asked (hold Select), and the one whose hold just opened it.
    @State private var unfollowing: String?
    @State private var held: String?
    /// The followed teams' cached logos (the sport list has them; none: the monogram disc).
    package var frontFollows: [SportFront.Follow] = []
    #if os(iOS)
    /// R9 (iPad): this page is a step beside the Settings menu; it opens the search as a step and finishes by going back.
    @Environment(\.settingsSteps) private var steps
    #endif

    package var body: some View {
        page
            .sportQuestions(questions)
            .onAppear {
                model.message = ""
                // Codex r2: it went while a step above it was shown (its Follow search): Back closes it as well.
                if SportFollowLogic.pageGone(sport, follows: model.follows) { close() }
            }
            // Stopped following here or on another device: nothing left to show.
            .onChange(of: SportFollowLogic.pageGone(sport, follows: model.follows)) { _, gone in if gone { close() } }
    }

    /// Back to Settings › Sport: the iPad's step goes back, a pushed page or a cover is dismissed.
    private func close() {
        #if os(iOS)
        if let steps { steps.close(); return }
        #endif
        dismiss()
    }

    private func openSearch() {
        #if os(iOS)
        if let steps { steps.open(.follow(sport)); return }
        #endif
        searching = true
    }

    @ViewBuilder
    private var page: some View {
        #if os(tvOS)
        DetailPage(title: sport) {
            VStack(alignment: .leading, spacing: PigSpacing.l) { content }
                .frame(maxWidth: 1300, alignment: .leading)
                .padding(.horizontal, PigSpacing.section)
        }
        .accessibilityIdentifier("settings.sport.screen")
        .detailCover(isPresented: $searching) { SportNameSearchScreen(model: model, sport: sport) }
        #else
        Form { content }
            .environment(\.editMode, .constant(.active)) // #317: the leagues always show their reorder handles
            .navigationDestination(isPresented: $searching) { SportNameSearchScreen(model: model, sport: sport).settingsPushedPage() }
            .navigationTitle(sport)
            .accessibilityIdentifier("settings.sport.screen")
        #endif
    }

    @ViewBuilder
    private var content: some View {
        if let entry = model.entry(sport) {
            if !model.message.isEmpty {
                SportStatusLine(text: model.message).accessibilityIdentifier("settings.sport.message")
            }
            if model.offline {
                SportStatusLine(text: "Can't reach the server: showing your last copy.")
            }
            Section { stopAction }
            if !model.isOneLeague(sport) { leagues(entry) }
            names(entry)
        }
    }

    @ViewBuilder
    private var stopAction: some View {
        #if os(tvOS)
        let stop = Button(role: .destructive) {
            Task { if await model.removeSport(sport, ask: questions.ask) { close() } }
        } label: { Label("Stop following \(sport)", systemImage: "xmark.circle") }
            .disabled(!model.canEdit)
            .accessibilityIdentifier("settings.sport.stop")
        DetailActions { stop }
        #else
        // R9 (iPad): words only, in the text colour (red only for live and Recording).
        Button(role: PadIdiom.isPad ? nil : .destructive) {
            Task { if await model.removeSport(sport, ask: questions.ask) { close() } }
        } label: { SettingsPlainLabel(title: "Stop following \(sport)", systemImage: "xmark.circle") }
            .settingsPadButton(width: nil)
            .disabled(!model.canEdit)
            .accessibilityIdentifier("settings.sport.stop")
        #endif
    }

    @ViewBuilder
    private func leagues(_ entry: SportFollows.Entry) -> some View {
        Section {
            // Like the sports: each league shows its reorder handle (iPhone, iPad); the drop is saved at once.
            ForEach(entry.leagues, id: \.self) { league in
                SportItemRow {
                    Text(model.label(league))
                } actions: {
                    SportRowAction(title: "Remove", systemImage: "minus.circle", id: "settings.sport.league.\(league).remove") {
                        Task { await model.removeLeague(sport, league, ask: questions.ask) }
                    }
                    .disabled(!model.canEdit)
                }
            }
            #if os(iOS)
            .onMove(perform: model.canEdit ? { from, to in Task { await model.moveLeagues(sport, from: from, to: to) } } : nil)
            #endif
        } header: { header("Leagues") }
        let groups = unfollowedLeagues(entry)
        if !groups.isEmpty {
            Section {
                ForEach(groups) { group in
                    if let heading = group.heading {
                        Text(heading).font(DetailType.rowDetail).foregroundStyle(.secondary)
                    }
                    #if os(tvOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: PigSpacing.l, alignment: .leading)], alignment: .leading, spacing: PigSpacing.l) {
                        ForEach(group.leagues, id: \.league) { league in addLeagueButton(league) }
                    }
                    .focusSection()
                    #else
                    ForEach(group.leagues, id: \.league) { league in addLeagueButton(league) }
                    #endif
                }
            } header: { header("Add a league") }
        }
    }

    private func addLeagueButton(_ league: SportCatalog.League) -> some View {
        Button { Task { await model.addLeague(sport, league.league) } } label: {
            #if os(tvOS)
            Label(league.label, systemImage: "plus")
            #else
            SettingsPlainLabel(title: league.label, systemImage: "plus")
            #endif
        }
        .disabled(!model.canEdit)
        .accessibilityIdentifier("settings.sport.addLeague.\(league.league)")
    }

    /// The catalogue's leagues of this sport not followed, under their headings in its order.
    private struct LeagueGroup: Identifiable {
        let heading: String?
        var leagues: [SportCatalog.League]
        var id: String { heading ?? "" }
    }

    private func unfollowedLeagues(_ entry: SportFollows.Entry) -> [LeagueGroup] {
        var out: [LeagueGroup] = []
        for league in model.catalog.sport(sport)?.leagues ?? [] where !entry.leagues.contains(league.league) {
            if let i = out.firstIndex(where: { $0.heading == league.heading }) { out[i].leagues.append(league) }
            else { out.append(LeagueGroup(heading: league.heading, leagues: [league])) }
        }
        return out
    }

    @ViewBuilder
    private func names(_ entry: SportFollows.Entry) -> some View {
        let people = model.followsPeople(entry)
        let records = !people && model.rulesAvailable
        Section {
            if entry.teams.isEmpty {
                SportStatusLine(text: "None yet: they are highlighted in every league above they play in.")
            }
            ForEach(SettingsSportLogos.names(entry, follows: frontFollows), id: \.name) { team in
                let name = team.name
                let rule = model.rowRule(sport, name)
                let row = SportTeamRow(
                    name: name, records: records, on: rule?.isOn == true, canEdit: model.canEdit,
                    busy: model.ruleIsBusy(sport, name),
                    by: rule?.createdByName.flatMap { $0 != me ? " (set by \($0))" : nil } ?? "")
                teamRow(row, logo: team.logo)
            }
            followButton(entry, people: people)
        } header: { header(SportFollowLogic.namesHeading(sport, people: people)) }
    }

    /// 1.12.0 (item 12, Q5 A + Q5b C): the row is the switch. Disc, name, then the rose recording mark; Select (tap) flips
    /// "record every game", hold Select (touch and hold, swipe, menu) asks to Unfollow. No buttons on the row, no star.
    @ViewBuilder
    private func teamRow(_ row: SportTeamRow, logo: String?) -> some View {
        let name = row.name
        let content = SportTeamRowLabel(row: row, logo: logo, client: model.client)
        let flip = { if case .setRecording(let on) = row.select { Task { await model.setRecording(sport, name, on: on, ask: questions.ask) } } }
        let unfollow = { Task { await model.unfollow(sport, name, ask: questions.ask) } }
        let asking = Binding(get: { unfollowing == name }, set: { if !$0 { unfollowing = nil; held = nil } })
        #if os(tvOS)
        Button {
            // The release of the hold that opened Unfollow is not a press of the switch.
            if held == name { held = nil; return }
            flip()
        } label: {
            content.font(DetailType.rowTitle)
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PigSurfaceButtonStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in
            if row.canUnfollow { held = name; unfollowing = name }
        })
        .confirmationDialog("Unfollow \(name)?", isPresented: asking, titleVisibility: .visible) {
            Button(SportTeamRow.unfollowActionName) { _ = unfollow() }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(row.records ? .isToggle : [])
        .accessibilityIdentifier("settings.sport.name.\(name).record")
        .modifier(TeamRowValue(value: row.accessibilityValue))
        .accessibilityAction(named: SportTeamRow.unfollowActionName) { if row.canUnfollow { unfollowing = name } }
        #else
        if SportTeamRow.isSwitch(isPad: PadIdiom.isPad) {
            // iPad: tap flips the mark; touch and hold (menu) or a swipe is Unfollow. The Form is in edit mode, so the
            // row is a plain button.
            Button(action: flip) { content }
                .buttonStyle(.plain)
                .contextMenu {
                    if row.canUnfollow { Button(SportTeamRow.unfollowActionName) { _ = unfollow() } }
                }
                .swipeActions(edge: .trailing) {
                    if row.canUnfollow { Button(SportTeamRow.unfollowActionName) { _ = unfollow() } }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel)
                .accessibilityAddTraits(row.records ? .isToggle : [])
                .accessibilityIdentifier("settings.sport.name.\(name).record")
                .modifier(TeamRowValue(value: row.accessibilityValue))
                .accessibilityAction(named: SportTeamRow.unfollowActionName) { if row.canUnfollow { _ = unfollow() } }
        } else {
            phoneTeamRow(row)
        }
        #endif
    }

    #if os(iOS)
    /// Codex R1 #9: Q5b C is the Apple TV's and the iPad's; the iPhone keeps its row from before 1.12.0: the name with its
    /// star and Unfollow, then the Record every game toggle under it.
    @ViewBuilder
    private func phoneTeamRow(_ row: SportTeamRow) -> some View {
        let name = row.name
        SportItemRow {
            Label { Text(name) } icon: { Image(systemName: "star.fill").foregroundStyle(Color.pigAccent) }
        } actions: {
            SportRowAction(title: "Unfollow", systemImage: "minus.circle", id: "settings.sport.name.\(name).unfollow") {
                Task { await model.unfollow(sport, name, ask: questions.ask) }
            }
            .disabled(!model.canEdit)
        }
        if row.records {
            Toggle("Record every game\(row.by)", isOn: Binding(get: { row.on }, set: { value in
                Task { await model.setRecording(sport, name, on: value, ask: questions.ask) }
            }))
            .disabled(!model.canEdit || model.ruleIsBusy(sport, name))
            .accessibilityIdentifier("settings.sport.name.\(name).record")
        }
    }
    #endif

    @ViewBuilder
    private func followButton(_ entry: SportFollows.Entry, people: Bool) -> some View {
        let title = SportFollowLogic.followTitle(sport, people: people)
        let full = entry.teams.count >= SportFollowLogic.maxNames
        #if os(tvOS)
        Button { searching = true } label: { Label(title, systemImage: "magnifyingglass") }
            .disabled(!model.canEdit || full)
            .accessibilityIdentifier("settings.sport.follow")
        #else
        Button { openSearch() } label: {
            HStack {
                SettingsPlainLabel(title: title, systemImage: "magnifyingglass").foregroundStyle(Color.pigAccentText)
                Spacer(minLength: 8)
                PushChevron()
            }
            .contentShape(Rectangle())
        }
            .buttonStyle(.plain)
            .disabled(!model.canEdit || full)
            .accessibilityIdentifier("settings.sport.follow")
        #endif
        if full { SportStatusLine(text: "At most \(SportFollowLogic.maxNames) in one sport.") }
    }

    @ViewBuilder
    private func header(_ title: String) -> some View {
        #if os(tvOS)
        PigSectionHeader(title: title)
        #else
        Text(title)
        #endif
    }
}

// MARK: Add a sport

/// The catalogue's sports not followed yet; choosing one follows it (with its first league) and closes the list.
package struct SportAddSportScreen: View {
    @ObservedObject package var model: SportFollowSettingsModel
    /// The sport just followed (nil: none).
    package let done: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    /// R9 (iPad): a step beside the Settings menu; a sport added goes back to Settings › Sport.
    @Environment(\.settingsSteps) private var steps
    #endif

    package var body: some View {
        #if os(tvOS)
        DetailPage(title: "Add a sport") {
            VStack(alignment: .leading, spacing: PigSpacing.m) { list }
                .frame(maxWidth: 1100, alignment: .leading)
                .padding(.horizontal, PigSpacing.section)
        }
        #else
        Form { Section { list } }.navigationTitle("Add a sport")
        #endif
    }

    @ViewBuilder
    private var list: some View {
        if !model.message.isEmpty { SportStatusLine(text: model.message) }
        ForEach(model.unfollowedSports, id: \.sport) { sport in
            let leagues = sport.leagues.map(\.label).joined(separator: ", ")
            #if os(tvOS)
            SportSurfaceRow(title: sport.sport, detail: leagues, value: nil) { choose(sport.sport) }
                .disabled(!model.canEdit)
                .accessibilityIdentifier("settings.sport.addSport.\(sport.sport)")
            #else
            Button { choose(sport.sport) } label: {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(sport.sport).foregroundStyle(Color.pigText)
                    Text(leagues).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .disabled(!model.canEdit)
            .accessibilityIdentifier("settings.sport.addSport.\(sport.sport)")
            #endif
        }
    }

    private func choose(_ sport: String) {
        Task {
            let added = await model.addSport(sport)
            #if os(tvOS)
            done(added ? sport : nil)
            #else
            if added { if let steps { steps.close() } else { dismiss() } }
            done(added ? sport : nil)
            #endif
        }
    }

    package init(model: SportFollowSettingsModel, done: @escaping (String?) -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.done = done
    }
}

// MARK: Follow a team or person

/// A search over the names the sport's followed leagues offer (deduped, any case, not followed already, up to 30).
package struct SportNameSearchScreen: View {
    @ObservedObject package var model: SportFollowSettingsModel
    package let sport: String
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    /// R9 (iPad): a step beside the Settings menu; a name followed goes back to the sport's page.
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
        _model = ObservedObject(wrappedValue: model)
        self.sport = sport
    }
}

// MARK: Rows

/// A Settings row on tvOS: a surface button with a title, a one-line detail and a value, like the Labs switches.
private struct SportSurfaceRow: View {
    let title: String
    let detail: String?
    let value: String?
    var chevron = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: PigSpacing.l) {
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(title)
                    if let detail, !detail.isEmpty {
                        Text(detail).font(.system(size: PigType.secondary)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if let value { Text(value).foregroundStyle(.secondary).pigFigures() }
                if chevron { Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true) }
            }
            #if os(tvOS)
            .font(.system(size: PigType.body))
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            #endif
            .contentShape(Rectangle())
        }
        #if os(tvOS)
        .buttonStyle(PigSurfaceButtonStyle())
        #endif
    }
}

/// A league or a followed name with its actions: on tvOS a cell with a row of buttons (one focus section), on iOS a Form
/// row with borderless icon buttons.
private struct SportItemRow<Title: View, Actions: View>: View {
    @ViewBuilder var title: Title
    @ViewBuilder var actions: Actions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        #if os(tvOS)
        HStack(spacing: PigSpacing.m) {
            title.font(DetailType.rowTitle).lineLimit(1)
            Spacer(minLength: 12)
            actions.font(DetailType.button)
        }
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
        .background(Color.guideCell(scheme), in: RoundedRectangle(cornerRadius: PigRadius.compact))
        .focusSection()
        #else
        HStack(spacing: PigSpacing.l) {
            title.lineLimit(1)
            Spacer(minLength: 8)
            actions
        }
        .buttonStyle(.borderless)
        #endif
    }
}

/// One action in a SportItemRow: its words on tvOS, its icon (with the words for VoiceOver) on iOS.
private struct SportRowAction: View {
    let title: String
    let systemImage: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            #if os(tvOS)
            Text(title)
            #else
            // R9 (iPad): words only, one width for every row's action.
            if PadIdiom.isPad { Text(title) } else { Image(systemName: systemImage) }
            #endif
        }
        #if os(iOS)
        .settingsPadButton(width: SettingsPadButtons.rowAction)
        #endif
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// 1.12.0 (item 12): a team row's content: disc, name, then the rose recording mark (filled = on, ring = off; none where
/// rules do not apply). 1.13.0: shared by Settings › Sport's sport pages and Settings › Recording.
struct SportTeamRowLabel: View {
    let row: SportTeamRow
    let logo: String?
    let client: APIClient

    var body: some View {
        HStack(spacing: PigSpacing.m) {
            SportBadge(name: row.name, logo: logo, league: "", client: client, size: SettingsSportMetrics.badge)
                .accessibilityHidden(true)
            Text(row.name).lineLimit(1)
            if let mark = row.mark {
                PigRecordingMark(state: mark == .filled ? .recorded : .willRecord)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }
}

/// The row's On / Off value, only where the row is a switch.
struct TeamRowValue: ViewModifier {
    let value: String?
    @ViewBuilder func body(content: Content) -> some View {
        if let value { content.accessibilityValue(value) } else { content }
    }
}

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

#if os(iOS)
/// The chevron of a row that pushes a page (a button row, since its Form is in edit mode: #317).
private struct PushChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
#endif
