import SwiftUI
import Combine
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// Settings › Sport (#200, C-U, D-41): Score delay, a sport's names (an older server's Add favourite), and one sport's page
// with its leagues and teams. The page itself is `SettingsSportHomeView.swift` on every device.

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

/// A page one level down from Settings › Sport: a cover on the TV.
package enum SportSettingsRoute: Identifiable, Hashable {
    case sport(String)
    case addSport
    case scoreDelay
    package var id: Self { self }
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
        } label: { Text("Stop following \(sport)") }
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
            Text(league.label)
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
        Button { searching = true } label: { Text(title) }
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
