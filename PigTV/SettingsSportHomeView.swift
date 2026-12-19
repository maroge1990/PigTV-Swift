import SwiftUI
import Combine

// 1.16.0 (SPEC-sport-home.md Mocks 8-11): Settings › Sport on the Apple TV and the iPad, and its three pop-ups (the team,
// Choose competitions, Add favourite), each centred over the S16 backdrop (`pigPopUp`): no Done, Back (TV) or a tap
// outside (iPad) closes it, and on the TV focus goes back to the row or card that opened it. Every on/off is a switch
// (#405). Act, then Undo (Q4): Favourite off, Record all games off, a sport's last competition off and Add favourite's off
// act at once with the Undo toast; on the TV the pop-up closes first (the toast is under its cover), as Upcoming's cancel.
// What it says and decides is `SettingsSportHome`.

/// The pop-up open over Settings › Sport.
enum SettingsSportPopUp: Identifiable, Hashable {
    /// Codex R1 (H2): a favourite card's pop-up acts on its own team (`team`; nil: a name with no ESPN id).
    case team(sport: String, name: String, team: SportTeamID?)
    case competitions(String)
    case addFavourite
    /// Codex R1 (M6): an older server's "+ Add favourite" with two or more sports followed: which sport's names.
    case chooseSport
    var id: Self { self }
}

nonisolated enum SettingsSportHomeMetrics {
    #if os(tvOS)
    static let gridGap: CGFloat = 24
    static let cardPadding: CGFloat = 18
    static let cardSpacing: CGFloat = 18
    static let badge: CGFloat = 64
    /// #427: one line of the card's name and of its small grey line (23 pt text).
    static let nameLine: CGFloat = 29
    static let smallLine: CGFloat = 29
    static let textSpacing: CGFloat = 3
    static let ring: CGFloat = 22
    static let ringInset: CGFloat = 14
    static let popUpWidth: CGFloat = 960
    static let popUpSpacing: CGFloat = 18
    static let popUpBadge: CGFloat = 96
    static let resultBadge: CGFloat = 44
    static let rowSpacing: CGFloat = 10
    static let listHeight: CGFloat = 560
    static let mark: CGFloat = 22
    static let cardName: Font = .system(size: PigType.body, weight: .bold)
    static let cardLine: Font = .system(size: PigType.secondary)
    static let popUpTitle: Font = .system(size: PigType.sectionTitle, weight: .heavy)
    static let popUpSubtitle: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let addSport: Font = .system(size: PigType.caption, weight: .bold)
    static let small: Font = .system(size: PigType.caption)
    static let rowTitle: Font = .system(size: PigType.body, weight: .bold)
    #else
    static let gridGap: CGFloat = 12
    static let cardPadding: CGFloat = 10
    static let cardSpacing: CGFloat = 12
    static let badge: CGFloat = 40
    /// #427: one line of the card's name (15 pt) and of its small grey line (13 pt), at fixed sizes so the card's fixed
    /// height holds them.
    static let nameLine: CGFloat = 19
    static let smallLine: CGFloat = 17
    static let textSpacing: CGFloat = 2
    static let ring: CGFloat = 14
    static let ringInset: CGFloat = 8
    static let popUpWidth: CGFloat = 640
    static let popUpSpacing: CGFloat = 14
    static let popUpBadge: CGFloat = 56
    static let resultBadge: CGFloat = 28
    static let rowSpacing: CGFloat = 6
    static let listHeight: CGFloat = 420
    static let mark: CGFloat = 14
    static let cardName: Font = .system(size: PigPadType.table, weight: .bold)
    static let cardLine: Font = .system(size: PigPadType.meta)
    static let popUpTitle: Font = .system(size: PigPadType.heading, weight: .heavy)
    static let popUpSubtitle: Font = .system(size: PigPadType.table, weight: .semibold)
    static let addSport: Font = .subheadline.weight(.semibold)
    static let small: Font = .footnote
    static let rowTitle: Font = .body.weight(.semibold)
    #endif

    /// #422 (1.19.0): the focus room My favourites' grid keeps on each side: its cards lift as `.card`
    /// (`PigSurfaceButtonStyle`'s) and are narrower than a full-width row, so the ring and the lift of a card in the first
    /// or last column stay inside the page and are never cut by its scroll view. Touch draws no focus: none.
    #if os(tvOS)
    static let gridRoom: CGFloat = PigFocusLift.card.focusRoom(forWidth: 0)
    #else
    static let gridRoom: CGFloat = 0
    #endif

    /// #422 (audit): the room a pop-up's scrolling list (Choose competitions, Add favourite's results) keeps on each side
    /// and above and below its rows: full-width rows lift as `.card` capped at a wide row's growth, and the list's scroll
    /// view clips.
    #if os(tvOS)
    static let listRoom: CGFloat = PigFocusLift.card.focusRoom(forWidth: popUpWidth - 2 * PigSpacing.xl)
    #else
    static let listRoom: CGFloat = 0
    #endif

    /// The pop-up lists' rows' inset each side: the focus room on the TV; #434: on the iPad the switch rows sit inside
    /// the card's content edge (`SettingsPadPopUp.rowInset`).
    #if os(tvOS)
    static let listInset: CGFloat = listRoom
    #else
    static let listInset: CGFloat = CGFloat(SettingsPadPopUp.rowInset)
    #endif

    /// #427 (1.19.0): every My favourites card is one fixed height (it was a minimum, so a card with a badge, a two-line
    /// name or a second line grew), made of fixed slots: the badge's slot (kept with no badge) beside the name's two
    /// lines and the small grey line's space. Pure.
    static func fixedCardHeight(badge: CGFloat, padding: CGFloat, nameLine: CGFloat, smallLine: CGFloat,
                                spacing: CGFloat) -> CGFloat {
        2 * padding + max(badge, textHeight(nameLine: nameLine, smallLine: smallLine, spacing: spacing))
    }

    /// The card's text slots: the name's two lines, then the small line.
    static func textHeight(nameLine: CGFloat, smallLine: CGFloat, spacing: CGFloat) -> CGFloat {
        2 * nameLine + spacing + smallLine
    }

    static let cardText: CGFloat = textHeight(nameLine: nameLine, smallLine: smallLine, spacing: textSpacing)
    static let cardHeight: CGFloat = fixedCardHeight(badge: badge, padding: cardPadding, nameLine: nameLine,
                                                     smallLine: smallLine, spacing: textSpacing)
}

private typealias M = SettingsSportHomeMetrics

/// Q4: the Undo toasts Settings › Sport offers. Undo saves the follows back (the change itself was saved at once).
@MainActor
enum SettingsSportUndo {
    /// On the Apple TV the pop-up closes before an action that offers Undo (its toast is drawn under the pop-up's cover);
    /// on the iPad the toast shows over the pop-up, which stays.
    static func act(_ closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void, _ action: @escaping @MainActor () -> Void) {
        #if os(tvOS)
        closeThen(action)
        #else
        action()
        #endif
    }

    static func unfollowed(_ removed: SettingsSportHome.Removed, model: SportFollowSettingsModel, presenter: AppPresenter) {
        presenter.offerUndo(SettingsSportHome.unfollowed(removed.name), key: "follow:\(removed.sport)|\(removed.name)",
                            undone: { Task { await model.restore(removed) } }, commit: {})
    }

    static func stoppedFollowing(_ removed: SettingsSportHome.RemovedSport, model: SportFollowSettingsModel, presenter: AppPresenter) {
        presenter.offerUndo(SettingsSportHome.stoppedFollowing(removed.entry.sport), key: "sport:\(removed.entry.sport)",
                            undone: { Task { await model.restoreSport(removed) } }, commit: {})
    }

    /// Codex R1 (M4): Undo of Add favourite's off puts back exactly the name and ids that went (never a competition).
    static func unfavourited(_ removed: SettingsSportHome.Removed, model: SportFollowSettingsModel, presenter: AppPresenter) {
        let ids = removed.ids.map { "\($0.espnId)@\($0.league)" }.joined(separator: ",")
        presenter.offerUndo(SettingsSportHome.unfollowed(removed.name), key: "favourite:\(removed.sport)|\(removed.name)|\(ids)",
                            undone: { Task { await model.restore(removed) } }, commit: {})
    }
}

// MARK: The page (Mock 8)

/// Settings › Sport beside the menu (Apple TV, iPad). The page is always the model's: its follows, rules and score delay.
struct SettingsSportHomePage: View {
    let app: AppModel
    let browse: BrowseModel
    let title: String
    /// The iPad draws the page title (PigPageHeader); the Apple TV never (the selected menu row says Sport).
    let showsTitle: Bool
    /// The loaded Sport front page's follows (their cached logos) and games (Next recording's competition).
    let frontFollows: [SportFront.Follow]
    let frontGames: [SportsGame]
    @ObservedObject private var model: SportFollowSettingsModel
    @ObservedObject private var delay: ScoreDelaySetting
    @State private var popUp: SettingsSportPopUp?
    /// What runs once the pop-up has gone (an action that offers Undo).
    @State private var afterClose: (@MainActor () -> Void)?
    #if os(tvOS)
    @State private var route: SportSettingsRoute?
    /// Build 2 D10/D14 (kept): hold Select on a sport to move it, Up/Down, Select drops it (saved), Menu puts it back.
    @State private var reorder: SportReorder?
    @State private var savingOrder: [String]?
    @FocusState private var focusedSport: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #else
    /// R9 (iPad): Add a sport opens as a step in place of the page.
    @Environment(\.settingsSteps) private var steps
    #endif

    init(app: AppModel, browse: BrowseModel, title: String, showsTitle: Bool, frontFollows: [SportFront.Follow],
         frontGames: [SportsGame]) {
        self.app = app
        self.browse = browse
        self.title = title
        self.showsTitle = showsTitle
        self.frontFollows = frontFollows
        self.frontGames = frontGames
        let model = browse.sportFollows
        _model = ObservedObject(wrappedValue: model)
        _delay = ObservedObject(wrappedValue: model.scoreDelay)
    }

    var body: some View {
        #if os(tvOS)
        let drawsTitle = false
        #else
        let drawsTitle = showsTitle
        #endif
        SettingsPageBody(title: title, showsTitle: drawsTitle) { content }
            #if os(iOS)
            // #317: the sports always show their reorder handles (the drop is saved at once).
            .environment(\.editMode, .constant(.active))
            #endif
            #if os(tvOS)
            .detailCover(item: $route) { route in
                switch route {
                case .scoreDelay: SportScoreDelayScreen(delay: delay)
                case .addSport: SportAddSportScreen(model: model) { _ in self.route = nil }
                // Codex R1 (M6): on this page `.sport` is an older server's name picker for the sport (Add favourite).
                case .sport(let sport): SportNameSearchScreen(model: model, sport: sport)
                }
            }
            #endif
            .pigPopUp(item: $popUp, afterClose: runAfterClose) { shown in popUpCard(shown) }
            .task { await model.loadRecording() }
            .task { await delay.load() }
            .task { await browse.loadRecordingsIfStale(quietly: true) }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
                afterClose = nil
                popUp = nil
            }
            .onReceive(model.$follows) { follows in
                // The offline fixtures apply theirs after the page has appeared.
                if model.isFixture { delay.useFixture() }
                closeIfGone(follows)
            }
    }

    // MARK: Pop-ups

    @ViewBuilder
    private func popUpCard(_ shown: SettingsSportPopUp) -> some View {
        #if os(tvOS)
        popUpContent(shown).pigPopUpPresentation(width: nil)
        #else
        PadCard(width: .medium, close: { popUp = nil }) { popUpContent(shown) }
        #endif
    }

    @ViewBuilder
    private func popUpContent(_ shown: SettingsSportPopUp) -> some View {
        switch shown {
        case .team(let sport, let name, let team):
            let shown = card(sport, name, team)
            SettingsTeamPopUp(model: model, browse: browse, sport: sport, name: name, team: team, logo: shown?.logo,
                              title: shown?.title ?? name, games: frontGames, me: app.user?.username, presenter: app.presenter,
                              closeThen: closeThen)
        case .competitions(let sport):
            SettingsCompetitionsPopUp(model: model, sport: sport, me: app.user?.username, presenter: app.presenter,
                                      closeThen: closeThen)
        case .addFavourite:
            SettingsAddFavouritePopUp(model: model, presenter: app.presenter, closeThen: closeThen)
        case .chooseSport:
            SettingsChooseSportPopUp(sports: model.follows?.sports.map(\.sport) ?? []) { sport in
                closeThen { openNames(sport) }
            }
        }
    }

    /// Closes the pop-up, then runs `action` once it has gone (at once when it has gone already: a sport stopped by a
    /// press that only the save found was its last closes its pop-up as the sport goes).
    private func closeThen(_ action: @escaping @MainActor () -> Void) {
        guard popUp != nil else {
            action()
            return
        }
        afterClose = action
        popUp = nil
    }

    private func runAfterClose() {
        let action = afterClose
        afterClose = nil
        action?()
    }

    /// A pop-up whose team or sport is no longer followed (changed on another device, or by its own action) closes.
    private func closeIfGone(_ follows: SportFollows?) {
        guard let follows, let shown = popUp else { return }
        switch shown {
        case .team(let sport, let name, let team):
            guard let entry = follows.entry(sport), entry.teams.contains(where: { SportFollowLogic.same($0, name) }) else {
                popUp = nil
                return
            }
            if let team, !entry.ids(of: name).contains(team) { popUp = nil }
        case .competitions(let sport):
            if follows.entry(sport) == nil { popUp = nil }
        case .addFavourite, .chooseSport:
            break
        }
    }

    /// #431: the card a team pop-up was opened from, as My favourites draws it (its logo and display name).
    private func card(_ sport: String, _ name: String, _ team: SportTeamID?) -> SettingsSportHome.Favourite? {
        model.favourites(logos: frontFollows).first { $0.sport == sport && $0.name == name && $0.teamID == team }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            statusLines
            if let follows = model.follows {
                heading("Scores", id: "settings.sport.heading.scores")
                spoilerRow(follows.spoilerFree).disabled(reorder != nil)
                if delay.shown { scoreDelayRow.disabled(reorder != nil) }
                competitionsHeading.padding(.top, PigSpacing.s)
                ForEach(Array(shownSports(follows).enumerated()), id: \.element.sport) { index, entry in
                    sportRow(entry, number: index + 1)
                }
                if follows.sports.isEmpty { noSports }
                heading("My favourites", id: "settings.sport.heading.favourites").padding(.top, PigSpacing.s)
                favourites(follows).disabled(reorder != nil)
            } else {
                loadingOrFailed
            }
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
            Section {
                spoilerRow(follows.spoilerFree)
                // R9 (iPad): Score delay is edited here, in place.
                if delay.shown { SportScoreDelayRow(delay: delay) }
            } header: { heading("Scores", id: "settings.sport.heading.scores") }
            Section {
                ForEach(Array(follows.sports.enumerated()), id: \.element.sport) { index, entry in
                    sportRow(entry, number: index + 1)
                }
                .onMove(perform: model.canEdit ? { from, to in Task { await model.moveSports(from: from, to: to) } } : nil)
                if follows.sports.isEmpty { noSports.listRowBackground(Color.clear) }
            } header: { competitionsHeading }
            Section {
                favourites(follows)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } header: { heading("My favourites", id: "settings.sport.heading.favourites") }
        } else {
            Section { loadingOrFailed }
        }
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
            PigStaleNotice(since: nil, retry: { await model.load() }, identifier: "settings.sport.offline")
        }
    }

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

    /// Words only (the empty-states standard): "+ Add sport" in the heading above is the action.
    private var noSports: some View {
        Text(PageWords.noSportsTitle).font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary)
            .accessibilityIdentifier("settings.sport.empty")
    }

    private func heading(_ title: String, id: String) -> some View {
        Text(title).font(SettingsSportType.heading).foregroundStyle(Color.pigText)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
            .textCase(nil)
    }

    // MARK: Scores

    private func spoilerRow(_ on: Bool) -> some View {
        SettingsSwitchRow(title: "Hide scores", on: on, enabled: model.canEdit, id: "settings.sport.spoilerFree") {
            Task { await model.setSpoilerFree(!on) }
        }
        #if os(tvOS)
        .settingsFirstFocus()
        #endif
    }

    #if os(tvOS)
    /// Score delay: its value and ›, opening its own page (as before).
    private var scoreDelayRow: some View {
        let value = delay.preferences.map { ScoreDelay.text($0.scoreDelaySeconds) }
        return Button { route = .scoreDelay } label: {
            HStack(spacing: PigSpacing.l) {
                Text("Score delay").font(SettingsSportType.tileTitle).foregroundStyle(Color.pigText)
                Spacer()
                if let value { Text(value).font(SettingsSportType.tileTitle).foregroundStyle(Color.pigSecondary).pigFigures() }
                Image(systemName: "chevron.right").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score delay")
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("settings.sport.delay")
    }
    #endif

    // MARK: My competitions

    private var competitionsHeading: some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            heading(SettingsSportHome.mySports, id: "settings.sport.heading.competitions")
            Spacer(minLength: PigSpacing.m)
            addSportButton
        }
        .textCase(nil)
    }

    private var addSportButton: some View {
        Button(action: addSport) {
            Text("+ Add sport").font(M.addSport).foregroundStyle(Color.pigAccentText).lineLimit(1)
                #if os(tvOS)
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.xs)
                #else
                .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
                .background(Color.pigAccent.opacity(0.14), in: Capsule())
                .frame(minHeight: CGFloat(PadMetrics.minTarget))
                .contentShape(Rectangle())
                #endif
        }
        #if os(tvOS)
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        #else
        .buttonStyle(.plain)
        #endif
        .disabled(!model.canEdit || model.unfollowedSports.isEmpty)
        .accessibilityLabel("Add a sport")
        .accessibilityIdentifier("settings.sport.add")
    }

    private func addSport() {
        #if os(tvOS)
        route = .addSport
        #else
        steps?.open(.addSport)
        #endif
    }

    /// A followed sport: its name, then its competitions (secondary, truncated) and ›. A press opens Choose competitions.
    private func sportRow(_ entry: SportFollows.Entry, number: Int) -> some View {
        let text = SettingsSportHome.competitions(entry, catalog: model.catalog)
        #if os(tvOS)
        let lifted = reorder?.moving == entry.sport
        return Button { press(entry.sport) } label: {
            HStack(spacing: PigSpacing.l) {
                Text(entry.sport).font(SettingsSportType.tileTitle).foregroundStyle(Color.pigText).lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: PigSpacing.m)
                Text(text).font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.right").font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: SettingsSportMetrics.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .focused($focusedSport, equals: entry.sport)
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in lift(entry.sport) })
        .disabled(reorder != nil && !lifted)
        .modifier(SportReorderLift(lit: lifted))
        .zIndex(lifted ? 1 : 0)
        .onMoveCommand(perform: lifted ? { direction in step(direction) } : nil)
        .onExitCommand(perform: lifted ? { cancelMove() } : nil)
        .accessibilityLabel(SettingsSportHome.rowLabel(entry, number: number))
        .accessibilityValue(text)
        .accessibilityIdentifier("settings.sport.row.\(entry.sport)")
        #else
        return Button { popUp = .competitions(entry.sport) } label: {
            HStack(spacing: PigSpacing.m) {
                Text(entry.sport).font(.headline).foregroundStyle(Color.primary).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 8)
                Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.pigRaised)
        .accessibilityLabel(SettingsSportHome.rowLabel(entry, number: number))
        .accessibilityValue(text)
        .accessibilityIdentifier("settings.sport.row.\(entry.sport)")
        #endif
    }

    #if os(tvOS)
    private func shownSports(_ follows: SportFollows) -> [SportFollows.Entry] {
        guard let order = reorder?.order ?? savingOrder else { return follows.sports }
        return SportFollowLogic.orderSports(follows, order).sports
    }

    private func lift(_ sport: String) {
        guard reorder == nil, model.canEdit, let follows = model.follows else { return }
        let order = shownSports(follows).map(\.sport)
        var next = SportReorder(order: order)
        guard let index = order.firstIndex(of: sport), next.begin(index) else { return }
        reorder = next
        focusedSport = sport
    }

    /// Select on a sport: Choose competitions, or while one is lifted, the drop (the hold's own release is not the drop).
    private func press(_ sport: String) {
        guard var current = reorder else { popUp = .competitions(sport); return }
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
    #endif

    // MARK: My favourites

    @ViewBuilder
    private func favourites(_ follows: SportFollows) -> some View {
        let items = model.favourites(logos: frontFollows)
        let adds = SettingsSportHome.addFavourite(teamIds: model.hasTeamIds, follows: follows) != .none
        if items.isEmpty && !adds {
            Text("No favourites").font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary)
                .accessibilityIdentifier("settings.sport.favourites.none")
        } else {
            #if os(tvOS)
            // (first Mac run) rows of three, each a focus section across the page: Down from any card of a row reaches
            // the next row, also a shorter last one ("+ Add favourite" under Liverpool, the middle card)
            let cells = items.map { Optional($0) } + (adds ? [nil] : [])
            VStack(alignment: .leading, spacing: M.gridGap) {
                ForEach(Array(stride(from: 0, to: cells.count, by: 3)), id: \.self) { start in
                    HStack(spacing: M.gridGap) {
                        ForEach(start..<min(start + 3, cells.count), id: \.self) { i in
                            Group {
                                if let favourite = cells[i] { favouriteCard(favourite) } else { addFavouriteCard }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        ForEach(0..<(3 - min(3, cells.count - start)), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true)
                        }
                    }
                    .focusSection()
                }
            }
            // #422: the focused card's lift and ring stay inside the page (first and last column, last row).
            .padding(.horizontal, M.gridRoom).padding(.bottom, M.gridRoom)
            .focusSection()
            #else
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: M.gridGap), count: 3), alignment: .leading,
                      spacing: M.gridGap) {
                ForEach(items) { favouriteCard($0) }
                if adds { addFavouriteCard }
            }
            #endif
        }
    }

    private func favouriteCard(_ favourite: SettingsSportHome.Favourite) -> some View {
        Button { popUp = .team(sport: favourite.sport, name: favourite.name, team: favourite.teamID) } label: {
            // #427 (Board D renders): fixed slots in a fixed height: the badge's slot (kept with no badge), then the
            // name (up to two lines) over the small grey line's space.
            HStack(alignment: .center, spacing: M.cardSpacing) {
                ZStack {
                    if let logo = favourite.logo {
                        SportBadge(name: favourite.title, logo: logo, league: "", client: model.client, size: M.badge)
                    }
                }
                .frame(width: M.badge, height: M.badge)
                VStack(alignment: .leading, spacing: M.textSpacing) {
                    // #431: one display name per club (ESPN's short name when the follows carry it).
                    Text(favourite.title).font(M.cardName).foregroundStyle(Color.pigText).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    // #435: the sport, in the small grey font (and the competition when the name is two clubs).
                    Text(favourite.line).font(M.cardLine).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: M.cardText, maxHeight: M.cardText, alignment: .leading)
                .padding(.trailing, M.ring)
            }
            .padding(M.cardPadding)
            .frame(maxWidth: .infinity)
            .frame(height: M.cardHeight)
            .overlay(alignment: .topTrailing) {
                // Q1: the rose ring while Record all games is on.
                if favourite.records {
                    PigRecordingMark(state: .willRecord, size: M.ring).padding(M.ringInset).accessibilityHidden(true)
                }
            }
            #if os(iOS)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            #endif
            .contentShape(Rectangle())
        }
        #if os(tvOS)
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([favourite.title, favourite.competition, favourite.sport].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(favourite.records ? "Records every game" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(favourite.identifier)
    }

    private var addFavouriteCard: some View {
        Button(action: addFavourite) {
            Text("+ Add favourite").font(M.cardName).foregroundStyle(Color.pigText)
                .frame(maxWidth: .infinity)
                .frame(height: M.cardHeight)
                #if os(iOS)
                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                #endif
                .contentShape(Rectangle())
        }
        #if os(tvOS)
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        #else
        .buttonStyle(.plain)
        #endif
        .disabled(!model.canEdit)
        .accessibilityLabel("Add favourite")
        .accessibilityIdentifier("settings.sport.favourite.add")
    }

    /// Codex R1 (M6): the search across sports with the server's `sportTeamIds`; else the sport's own name picker (the
    /// legacy name-only follow), after a choice of sport when two or more are followed.
    private func addFavourite() {
        switch SettingsSportHome.addFavourite(teamIds: model.hasTeamIds, follows: model.follows) {
        case .search: popUp = .addFavourite
        case .names(let sport): openNames(sport)
        case .chooseSport: popUp = .chooseSport
        case .none: break
        }
    }

    /// An older server's name picker for `sport` (`SportNameSearchScreen`): a page on the TV, a step on the iPad.
    private func openNames(_ sport: String) {
        #if os(tvOS)
        route = .sport(sport)
        #else
        steps?.open(.follow(sport))
        #endif
    }
}

// MARK: Choose a sport (Codex R1, M6: an older server's Add favourite)

/// Which followed sport's names "+ Add favourite" opens, where the server cannot search across sports.
struct SettingsChooseSportPopUp: View {
    let sports: [String]
    let choose: (String) -> Void
    #if os(tvOS)
    @FocusState private var focus: String?
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: M.popUpSpacing) {
            Text("Add favourite").font(M.popUpTitle).foregroundStyle(Color.pigText).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.chooseSport.title")
            VStack(alignment: .leading, spacing: M.rowSpacing) {
                ForEach(sports, id: \.self) { sport in
                    Button { choose(sport) } label: {
                        HStack(spacing: PigSpacing.m) {
                            Text(sport).font(SettingsSportType.tileTitle).foregroundStyle(Color.pigText).lineLimit(1)
                            Spacer(minLength: PigSpacing.m)
                            Image(systemName: "chevron.right").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
                        }
                        #if os(tvOS)
                        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
                        #else
                        .frame(minHeight: CGFloat(PadMetrics.minTarget))
                        #endif
                        .contentShape(Rectangle())
                    }
                    #if os(tvOS)
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
                    .focused($focus, equals: sport)
                    #else
                    .buttonStyle(.plain)
                    #endif
                    .accessibilityIdentifier("settings.chooseSport.\(sport)")
                }
            }
        }
        .settingsPopUpCard()
        #if os(tvOS)
        .defaultFocus($focus, sports.first)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = sports.first }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.chooseSport")
    }
}

// MARK: Shared parts

/// An on/off row (#405: a switch, never a tick): on the TV a surface row with the switch drawn on the right (a press
/// flips it), on the iPad the system switch. The action asks for the other state.
struct SettingsSwitchRow: View {
    let title: String
    let on: Bool
    var enabled = true
    let id: String
    var hint: String? = nil
    let action: () -> Void

    var body: some View {
        #if os(tvOS)
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                Text(title).font(SettingsSportType.tileTitle).foregroundStyle(Color.pigText).lineLimit(1)
                Spacer(minLength: 8)
                SettingsSwitchGlyph(on: on)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .disabled(!enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(id)
        #else
        Toggle(isOn: Binding(get: { on }, set: { _ in action() })) {
            Text(title)
        }
        .tint(Color.pigAccent)
        .disabled(!enabled)
        .accessibilityHint(hint ?? "")
        .accessibilityIdentifier(id)
        #endif
    }
}

/// A pop-up's search field, with the magnifier.
struct SettingsSearchField: View {
    let prompt: String
    @Binding var text: String
    let id: String
    /// The pop-up's focus for the field (the TV puts it there as the pop-up opens).
    var focus: FocusState<Bool>.Binding? = nil

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            field
        }
        #if os(iOS)
        .padding(.horizontal, PigSpacing.m)
        .frame(minHeight: CGFloat(PadMetrics.minTarget))
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
        #endif
    }

    @ViewBuilder
    private var field: some View {
        let plain = TextField(prompt, text: $text)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .accessibilityIdentifier(id)
        if let focus { plain.focused(focus) } else { plain }
    }
}

extension View {
    /// A Settings › Sport pop-up's card: on the TV its own surface, 960 wide, growing as the pop-up opens (the iPad's is
    /// `PadCard`'s). #434: on the iPad the content is bound to the card's inner width (`SettingsPadPopUp`), so its rows
    /// never run past the card's edge.
    @ViewBuilder
    func settingsPopUpCard() -> some View {
        #if os(tvOS)
        self.padding(PigSpacing.xl)
            .frame(width: SettingsSportHomeMetrics.popUpWidth, alignment: .topLeading)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
            .pigPopUpCard(width: .medium)
            .focusSection()
        #else
        self.frame(maxWidth: CGFloat(SettingsPadPopUp.maxContentWidth), alignment: .topLeading)
        #endif
    }
}

// MARK: Team pop-up (Mock 9)

/// A favourite's pop-up: its badge, name and sport, Favourite and Record all games, then the next game its rule has
/// booked (none: no section). Favourite off unfollows at once with Undo (Q4, no question); Record all games on adds or
/// turns on the team rule (with its ESPN id where the server keeps them), off removes it with Undo.
struct SettingsTeamPopUp: View {
    @ObservedObject var model: SportFollowSettingsModel
    let browse: BrowseModel
    let sport: String
    let name: String
    /// Codex R1 (H2): the card's team (nil: a name with no ESPN id). Its rule, unfollow and Record all games are its own.
    let team: SportTeamID?
    let logo: String?
    /// #431: the card's display name (ESPN's short name when the follows carry it); `name` stays the identity.
    let title: String
    let games: [SportsGame]
    /// This account: a name rule shared with another card that another account made is theirs to change (Codex R2, H2).
    let me: String?
    let presenter: AppPresenter
    let closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void
    #if os(tvOS)
    @FocusState private var focus: Row?
    #endif

    enum Row: Hashable { case favourite, record }

    /// The sport, and the competition when the name is followed with more than one team (which Sydney FC).
    private var subtitle: String {
        // #428: two clubs of the name, not one club in two competitions.
        guard let team, SettingsSportHome.clubCount(model.entry(sport), name: name) > 1 else { return sport }
        return "\(sport) · \(model.label(team.league))"
    }

    private var next: SettingsSportHome.NextRecording? {
        let browse = browse
        return SettingsSportHome.nextRecording(rule: model.teamRule(sport, name, team: team), schedules: browse.schedules,
                                               hidden: { browse.cancellationInProgress($0) }, games: games,
                                               label: { model.label($0) }, now: Date())
    }

    var body: some View {
        let records = model.recordsAll(sport, name, team: team)
        let canRecord = model.canEdit && !model.ruleIsBusy(sport, name)
            && !(records && model.recordingOffIsLocked(sport, name, team: team, me: me))
        VStack(alignment: .leading, spacing: M.popUpSpacing) {
            header
            SettingsSwitchRow(title: "Favourite", on: true, enabled: model.canEdit, id: "settings.team.favourite") { unfollow() }
                #if os(tvOS)
                .focused($focus, equals: .favourite)
                #endif
            if model.rulesAvailable {
                SettingsSwitchRow(title: "Record all games", on: records, enabled: canRecord, id: "settings.team.record",
                                  hint: RecordingRule.coverage(sport: sport)) { setRecording(!records) }
                    #if os(tvOS)
                    .focused($focus, equals: .record)
                    #endif
            }
            if let next { nextSection(next) }
        }
        .settingsPopUpCard()
        #if os(tvOS)
        .defaultFocus($focus, .favourite)
        .task {
            // Once the card is up, if the default focus lost the race with the cover's own (as Upcoming).
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = .favourite }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.team")
    }

    private var header: some View {
        HStack(spacing: PigSpacing.l) {
            if let logo {
                SportBadge(name: title, logo: logo, league: "", client: model.client, size: M.popUpBadge)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(title).font(M.popUpTitle).foregroundStyle(Color.pigText).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("settings.team.name")
                Text(subtitle).font(M.popUpSubtitle).foregroundStyle(Color.pigAccentText).lineLimit(1)
            }
        }
    }

    private func nextSection(_ next: SettingsSportHome.NextRecording) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            Divider()
            Text("Next recording").font(M.small).foregroundStyle(Color.pigSecondary)
            HStack(spacing: PigSpacing.s) {
                Text(next.title).font(M.rowTitle).foregroundStyle(Color.pigText).lineLimit(1)
                PigRecordingMark(state: next.mark, size: M.mark)
            }
            Text(next.line).font(M.small).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.team.next")
    }

    /// Favourite off: the pop-up closes (its team is no longer a favourite), the team is unfollowed, then the Undo toast.
    private func unfollow() {
        let model = model, presenter = presenter, sport = sport, name = name, team = team
        closeThen {
            Task {
                guard let removed = await model.unfollowNow(sport, name, team: team) else { return }
                SettingsSportUndo.unfollowed(removed, model: model, presenter: presenter)
            }
        }
    }

    private func setRecording(_ on: Bool) {
        let model = model, sport = sport, name = name, team = team
        if on {
            Task { await model.startRecording(sport, name, team: team) }
        } else {
            let presenter = presenter
            let aliases = SettingsSportHome.aliases(of: team, entry: model.entry(sport), games: games)
            SettingsSportUndo.act(closeThen) {
                _ = model.stopRecordingWithUndo(sport, name, team: team, aliases: aliases, presenter: presenter)
            }
        }
    }
}

// MARK: Choose competitions (Mock 10)

/// A sport's catalogue competitions, each with its switch; a press saves at once. The sport's last one off stops
/// following the sport (the server keeps at least one league per sport): the pop-up closes, with Undo.
struct SettingsCompetitionsPopUp: View {
    @ObservedObject var model: SportFollowSettingsModel
    let sport: String
    /// This account.
    let me: String?
    let presenter: AppPresenter
    let closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void
    @State private var search = ""
    #if os(tvOS)
    @FocusState private var focus: String?
    #endif

    var body: some View {
        let rows = SettingsSportHome.competitionRows(sport, catalog: model.catalog, follows: model.follows, search: search)
        VStack(alignment: .leading, spacing: M.popUpSpacing) {
            Text(sport).font(M.popUpTitle).foregroundStyle(Color.pigText).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.competitions.title")
            SettingsSearchField(prompt: "Search competitions", text: $search, id: "settings.competitions.search")
            if rows.isEmpty {
                Text(SportNameSearchModel.noneWords).font(M.small).foregroundStyle(Color.pigSecondary)
                    .accessibilityIdentifier("settings.competitions.none")
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: M.rowSpacing) {
                        ForEach(rows) { row in
                            SettingsSwitchRow(title: row.label, on: row.on, enabled: model.canEdit,
                                              id: "settings.competitions.\(row.league)") { press(row) }
                                #if os(tvOS)
                                .focused($focus, equals: row.league)
                                #endif
                        }
                    }
                    // #422 (audit): the focused row's lift and ring are not cut by the list's scroll view.
                    .padding(.vertical, max(PigSpacing.xs, M.listRoom)).padding(.horizontal, M.listInset)
                    #if os(tvOS)
                    .focusSection()
                    #endif
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: M.listHeight)
            }
        }
        .settingsPopUpCard()
        #if os(tvOS)
        .defaultFocus($focus, rows.first?.league)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = rows.first?.league }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.competitions")
    }

    /// Codex R1 (H1): the press is queued as the competition and the state asked for; the save decides, on the follows it
    /// reads, whether that is an ordinary change or the sport's last competition (the sport stopped; its team rules book
    /// nothing meanwhile, the server's Q2). A press that looks like the last closes the pop-up first (TV: the toast is under its cover); one that
    /// turns out to be the last closes it when the sport goes. Either way the Undo comes once the pop-up has gone.
    private func press(_ row: SettingsSportHome.CompetitionRow) {
        let model = model, sport = sport, league = row.league, on = !row.on, me = me, presenter = presenter
        let closeThen = closeThen
        let run: @MainActor () -> Void = {
            Task {
                let change = await model.setCompetition(sport, league, on: on, me: me)
                guard case .some(.stopSport(let removed)) = change else { return }
                closeThen { SettingsSportUndo.stoppedFollowing(removed, model: model, presenter: presenter) }
            }
        }
        if !on, model.entry(sport)?.leagues == [league] {
            closeThen(run)
        } else {
            run()
        }
    }
}

// MARK: Add favourite (Mock 11)

/// Search across sports (`GET sports/names/search`): rows of badge, name (S4 star when followed), competition and the
/// Favourite switch, saved at once. Only with the server's `sportTeamIds` (an older server's is the sport's name picker).
struct SettingsAddFavouritePopUp: View {
    @ObservedObject var model: SportFollowSettingsModel
    let presenter: AppPresenter
    let closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void
    @StateObject private var search: SportNameSearchModel
    @State private var text = ""
    @FocusState private var searchFocused: Bool

    init(model: SportFollowSettingsModel, presenter: AppPresenter,
         closeThen: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.presenter = presenter
        self.closeThen = closeThen
        _search = StateObject(wrappedValue: SportNameSearchModel(fetch: { [model] query in try await model.searchNames(query) }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: M.popUpSpacing) {
            Text("Add favourite").font(M.popUpTitle).foregroundStyle(Color.pigText).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.addFavourite.title")
            SettingsSearchField(prompt: "Search", text: $text, id: "settings.addFavourite.search", focus: $searchFocused)
            results
        }
        .settingsPopUpCard()
        #if os(tvOS)
        // (first Mac run) the pop-up opens with the focus on its search, as the team pop-up on Favourite
        .defaultFocus($searchFocused, true)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            if !searchFocused { searchFocused = true }
        }
        #endif
        .onChange(of: text) { _, now in search.query(now) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.addFavourite")
    }

    @ViewBuilder
    private var results: some View {
        if search.failed {
            Text(SportNameSearchModel.failedWords).font(M.small).foregroundStyle(Color.pigSecondary)
                .accessibilityIdentifier("settings.addFavourite.failed")
        } else if !search.searching, !search.answered.isEmpty, search.results.isEmpty {
            Text(SportNameSearchModel.noneWords).font(M.small).foregroundStyle(Color.pigSecondary)
                .accessibilityIdentifier("settings.addFavourite.none")
        }
        if !search.results.isEmpty {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: M.rowSpacing) {
                    ForEach(search.results) { result in row(result) }
                }
                // #422 (audit): the focused row's lift and ring are not cut by the list's scroll view.
                .padding(.vertical, max(PigSpacing.xs, M.listRoom)).padding(.horizontal, M.listInset)
                #if os(tvOS)
                .focusSection()
                #endif
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: M.listHeight)
        }
    }

    private func row(_ result: SportNameSearch.Result) -> some View {
        let on = model.isFavourite(result)
        let competition = model.label(result.league)
        let id = "settings.addFavourite.result.\(result.league).\(result.name)"
        let label = HStack(spacing: PigSpacing.m) {
            if let logo = SportBanners.cached(result.logo) {
                SportBadge(name: result.name, logo: logo, league: result.league, client: model.client, size: M.resultBadge)
            }
            Text(result.name).font(M.rowTitle).foregroundStyle(Color.pigText).lineLimit(1)
            // Q2 (S4): a followed name has the rose star after it, and the follow tint on its row.
            SportFollowStar(followed: on)
            Spacer(minLength: PigSpacing.m)
            Text(competition).font(M.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
        }
        #if os(tvOS)
        return Button { toggle(result, on: !on) } label: {
            HStack(spacing: PigSpacing.m) {
                label
                SettingsSwitchGlyph(on: on)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .background {
                if on { RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.pigSelection) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .disabled(!model.canEdit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.name), \(competition)")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(id)
        #else
        return Toggle(isOn: Binding(get: { on }, set: { _ in toggle(result, on: !on) })) { label }
            .tint(Color.pigAccent)
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
            .background {
                if on { RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous).fill(Color.pigSelection) }
            }
            .disabled(!model.canEdit)
            .accessibilityLabel("\(result.name), \(competition)")
            .accessibilityIdentifier(id)
        #endif
    }

    private func toggle(_ result: SportNameSearch.Result, on: Bool) {
        let model = model
        if on {
            Task { await model.setFavourite(result, on: true) }
        } else {
            let presenter = presenter
            SettingsSportUndo.act(closeThen) {
                Task {
                    // Codex R1 (M4): Undo only for an off the server kept, restoring exactly what it took.
                    guard let removed = await model.unfavourite(result) else { return }
                    SettingsSportUndo.unfavourited(removed, model: model, presenter: presenter)
                }
            }
        }
    }
}
