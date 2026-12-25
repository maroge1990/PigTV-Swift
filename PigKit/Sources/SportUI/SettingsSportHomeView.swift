import SwiftUI
import Combine
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// 1.16.0 (SPEC-sport-home.md Mocks 8-11): Settings › Sport on the Apple TV and the iPad, and its three pop-ups (the team,
// Choose competitions, Add favourite), each centred over the S16 backdrop (`pigPopUp`): no Done, Back (TV) or a tap
// outside (iPad) closes it, and on the TV focus goes back to the row or card that opened it. Every on/off is a switch
// (#405). Act, then Undo (Q4): Favourite off, Record all games off, a sport's Following off and Add favourite's off
// act at once with the Undo toast; on the TV the pop-up closes first (the toast is under its cover), as Upcoming's cancel.
// #438 (1.20.0, D1): My sports' followed tiles lead in the account's order and move with a hold (`SportTileReorder`); a
// followed tile's press opens its sport pop-up (Following, then its competitions). What it says and decides is
// `SettingsSportHome`.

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
    /// #436: the sport tiles (Board D2: four to a row).
    static let tileHeight: CGFloat = 164
    static let tilePadding: CGFloat = 18
    static let tileTitle: Font = .system(size: PigType.cardTitle, weight: .bold)
    static let tileTitleScale: CGFloat = 1
    static let tileLine: Font = .system(size: PigType.secondary)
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
    /// #436: the sport tiles (Board D2: four to a row); #405: the iPad's own switch (`PigSwitchMetrics.pad`).
    static let tileHeight: CGFloat = 140
    static let tilePadding: CGFloat = 14
    static let tileTitle: Font = .system(size: PigPadType.cardTitle, weight: .bold)
    /// An upright iPad's narrower tiles cut a long sport name mid-word: it shrinks a little first.
    static let tileTitleScale: CGFloat = 0.8
    static let tileLine: Font = .system(size: PigPadType.label)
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

    /// #436: a sport tile not followed is drawn slightly muted (Board D2). Look review: 0.6 left its name at 4.2:1 in light
    /// mode, under the 4.5:1 that text needs.
    static let tileMuted: Double = 0.7
    /// #438 (1.20.0, D1): while a followed tile is lifted, the tiles not followed dim further (they can't be passed).
    static let tileDimmed: Double = 0.3

    /// #461 (1.21.0): a sport tile's face on the iPad and the Apple TV. It draws no switch: its press already follows a
    /// sport not followed and opens a followed one's pop-up (whose Following row stops it), so a tile not followed shows
    /// so by its muted look alone, dimmer while another tile is lifted. Pure.
    struct TileFace: Equatable, Sendable {
        let showsSwitch: Bool
        let opacity: Double
    }

    static func tileFace(followed: Bool, dimmed: Bool) -> TileFace {
        TileFace(showsSwitch: false, opacity: dimmed ? tileDimmed : followed ? 1 : tileMuted)
    }
    /// #462 (1.21.0): whether a lifted tile draws its own rose ring. On the TV the tile stays focused while lifted, so the
    /// focus ring (`PigSurfaceButtonStyle`) is its one ring and the lift adds only shadow and raise; the iPad draws no
    /// focus, so its lift ring is the lift's cue and stays.
    #if os(tvOS)
    static let tileLiftRing = false
    #else
    static let tileLiftRing = true
    #endif
    /// #438: how far a lifted tile rises over its landing place (the empty well under it). On the iPad it follows the
    /// finger, drawn over the grid, and its place shows the well alone.
    #if os(tvOS)
    static let liftRaise: CGFloat = 12
    #else
    static let liftRaise: CGFloat = 0
    #endif
    /// #438: the tile grid's own space (the iPad's drag is measured in it).
    static let tileSpace = "settings.sport.tiles"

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

/// How the page is laid out: as on the Apple TV and the iPad beside the menu, or the iPhone's own page (iPhone design
/// spec, section 8; `iphone-design/9-settings/A2`). What it says and does is the same page.
nonisolated struct SettingsSportLook: Sendable {
    var sections = SettingsSportHome.sections
    var tileColumns = SettingsSportHome.tileColumns
    var gridGap = SettingsSportHomeMetrics.gridGap
    var tileHeight = SettingsSportHomeMetrics.tileHeight
    var tilePadding = SettingsSportHomeMetrics.tilePadding
    var tileSpacing = PigSpacing.xs
    var tileTitle = SettingsSportHomeMetrics.tileTitle
    var tileLine = SettingsSportHomeMetrics.tileLine
    var tileTitleLines = 2
    /// The › at a followed tile's foot.
    var tileChevron = true
    var heading = SettingsSportType.heading
    var badge = SettingsSportHomeMetrics.badge
    var cardSpacing = SettingsSportHomeMetrics.cardSpacing
    var cardPadding = SettingsSportHomeMetrics.cardPadding
    var cardHeight = SettingsSportHomeMetrics.cardHeight
    var cardText = SettingsSportHomeMetrics.cardText
    var cardName = SettingsSportHomeMetrics.cardName
    var cardLine = SettingsSportHomeMetrics.cardLine
    var cardNameLines = 2
    var cardTextSpacing = SettingsSportHomeMetrics.textSpacing
    /// The iPhone: a sport followed from its tile offers Undo (the others open its competitions when it has several), and
    /// Score delay's presses have no fill behind them.
    var phone = false

    static let wide = SettingsSportLook()

    #if os(iOS)
    /// The iPhone's sizes: a tile's name and line, a heading, a card's name and line.
    private enum PhoneSize {
        static let tileTitle: CGFloat = 16
        static let line: CGFloat = 13
        static let heading: CGFloat = 19
        static let cardName: CGFloat = 15
    }

    static let phone = SettingsSportLook(
        sections: SettingsSportHome.phoneSections, tileColumns: SettingsSportHome.phoneTileColumns, gridGap: 8,
        tileHeight: 72, tilePadding: 12, tileSpacing: 3, tileTitle: .system(size: PhoneSize.tileTitle, weight: .bold),
        tileLine: .system(size: PhoneSize.line), tileTitleLines: 1, tileChevron: false, heading: .system(size: PhoneSize.heading, weight: .bold),
        badge: 28, cardSpacing: 10, cardPadding: 12, cardHeight: 54, cardText: 36,
        cardName: .system(size: PhoneSize.cardName, weight: .medium), cardLine: .system(size: PhoneSize.line), cardNameLines: 1, cardTextSpacing: 1,
        phone: true)
    #endif
}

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

    /// 1.19.0 Codex R1 (medium): the stopped entry is kept while the toast is open, so the tile's press restores it (and
    /// ends the toast: `restoredByTile`).
    /// 1.19.0 Codex R2 (high): the model keeps the entry as soon as the stop is confirmed (`stopFollowingNow`); a tile
    /// press that has already brought it back leaves no Undo to offer.
    static func stoppedFollowing(_ removed: SettingsSportHome.RemovedSport, model: SportFollowSettingsModel, presenter: AppPresenter) {
        guard model.stoppedSports[removed.entry.sport] == removed else { return }
        presenter.offerUndo(SettingsSportHome.stoppedFollowing(removed.entry.sport), key: "sport:\(removed.entry.sport)",
                            undone: { Task { await model.restoreSport(removed) } }, commit: { model.forgetStopped(removed) })
    }

    /// The iPhone: a sport followed from its tile. Undo stops it again (unless it has changed since), and leaves no Undo of
    /// its own.
    static func followed(_ added: SportFollows.Entry, model: SportFollowSettingsModel, presenter: AppPresenter) {
        presenter.offerUndo(SettingsSportHome.followed(added.sport), key: "followed:\(added.sport)", undone: {
            Task {
                if let removed = await model.stopFollowingNow(added.sport, only: added) { model.forgetStopped(removed) }
            }
        }, commit: {})
    }

    /// The sport's tile followed it again: its stop's Undo, if still open, has nothing left to do and goes.
    static func restoredByTile(_ sport: String, presenter: AppPresenter) {
        presenter.commitPendingUndo(key: "sport:\(sport)")
    }

    /// Codex R1 (M4): Undo of Add favourite's off puts back exactly the name and ids that went (never a competition).
    static func unfavourited(_ removed: SettingsSportHome.Removed, model: SportFollowSettingsModel, presenter: AppPresenter) {
        let ids = removed.ids.map { "\($0.espnId)@\($0.league)" }.joined(separator: ",")
        presenter.offerUndo(SettingsSportHome.unfollowed(removed.name), key: "favourite:\(removed.sport)|\(removed.name)|\(ids)",
                            undone: { Task { await model.restore(removed) } }, commit: {})
    }
}

// MARK: The page (Mock 8)

/// Settings › Sport: beside the menu (Apple TV, iPad), a page of its own on the iPhone. The page is always the model's: its follows, rules and score delay.
package struct SettingsSportHomePage: View {
    package let app: AppModel
    package let browse: BrowseModel
    package let title: String
    /// The iPad draws the page title (PigPageHeader); the Apple TV never (the selected menu row says Sport).
    package let showsTitle: Bool
    /// The loaded Sport front page's follows (their cached logos) and games (Next recording's competition).
    package let frontFollows: [SportFront.Follow]
    package let frontGames: [SportsGame]
    private let look: SettingsSportLook
    @ObservedObject private var model: SportFollowSettingsModel
    @ObservedObject private var delay: ScoreDelaySetting
    @State private var popUp: SettingsSportPopUp?
    /// What runs once the pop-up has gone (an action that offers Undo).
    @State private var afterClose: (@MainActor () -> Void)?
    /// #438 (1.20.0, D1): the followed tile lifted to move (nil: none), and the order dropped, shown until its save
    /// answers so the tiles do not jump back while it is sent.
    @State private var reorder: SportTileReorder?
    @State private var savingOrder: [String]?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    /// The T3 shots' hook (`PIGTV_UI_TEST_SPORT_LIFTED`): its tile was lifted as the fixture's follows arrived.
    @State private var fixtureLifted = false
    #endif
    #if os(tvOS)
    @State private var route: SportSettingsRoute?
    /// #436: a hold on a tile not followed is not also its press (Select's release after the hold).
    @State private var holdGuard = SettingsSportHome.TileHoldGuard()
    /// #438: the focused tile, kept on the lifted one while it moves.
    @FocusState private var focusedTile: String?
    /// #438: Settings' menu lock (`SettingsFocusHold`), held while a tile is lifted.
    @Environment(\.settingsHoldFocus) private var holdFocus
    #else
    /// R9 (iPad): an older server's name picker opens as a step in place of the page.
    @Environment(\.settingsSteps) private var steps
    /// #438: the finger on the lifted tile in the grid's space (nil: no finger, it rests at its landing place), the
    /// point of the tile it holds, and the grid's width.
    @State private var dragAt: CGPoint?
    /// #447 (1.20.1): the tile whose system long press lifted it, and where (the grid's space); nil when no hold of ours
    /// is under way. Only that tile's recognizer moves, drops or puts back the lift (Codex: a second tile's hold must not
    /// strand it).
    @State private var holding: (sport: String, start: CGPoint)?
    @State private var grab: CGSize = .zero
    @State private var gridWidth: CGFloat = 0
    /// #447 (1.20.1): My favourites' grid width (its columns: three, or four when wide enough).
    @State private var favouritesWidth: CGFloat = 0
    #endif

    package init(app: AppModel, browse: BrowseModel, title: String, showsTitle: Bool, frontFollows: [SportFront.Follow],
         frontGames: [SportsGame], phone: Bool = false) {
        #if os(iOS)
        look = phone ? .phone : .wide
        #else
        look = .wide
        #endif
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

    package var body: some View {
        #if os(tvOS)
        let drawsTitle = false
        #else
        let drawsTitle = showsTitle
        #endif
        // #447 (1.20.1): the tiles and favourites grids fill the detail column (a text page keeps 680 on the iPad).
        SettingsPageBody(title: title, showsTitle: drawsTitle, maxWidth: SettingsMetrics.widePageWidth, topMargin: 10) { content }
            #if os(iOS)
            // #447 (1.20.1): while a tile is lifted the finger moves the tile, not the page (the tile's drag is
            // simultaneous with the page's scroll, so a swipe from a tile scrolls when nothing is lifted).
            .scrollDisabled(reorder != nil)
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
            #if os(tvOS)
            // #436: a pop-up takes Select's release: nothing is held once it has gone.
            .onChange(of: popUp) { _, now in if now == nil { holdGuard.reset() } }
            // #438 (1.20.0 Mac gate): while a tile is lifted the Settings menu takes no focus, so Left from a lifted tile
            // with no tile to its left (the waiting ones are disabled) stays on the page; the menu's focus closed it.
            .onChange(of: reorder != nil) { _, lifted in holdFocus?.hold(lifted) }
            .onDisappear { holdFocus?.hold(false) }
            #endif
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
                putDownIfGone(follows)
                #if DEBUG
                liftForShots(follows)
                #endif
            }
            // #438: a lift that leaves the page is put back, nothing saved.
            .onDisappear { putBack() }
            // #438 (Codex fix check of 728, medium): changes can no longer be saved (a failed save left the page offline):
            // the lifted tile, disabled now, could take neither its drop nor Back, and the TV's Settings menu stayed
            // locked; it is put back.
            .onChange(of: model.canEdit) { _, can in if !can { putBack() } }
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
                // #447 (1.20.1): My sports, My favourites, then Scores (`SettingsSportHome.sections`).
                ForEach(SettingsSportHome.sections, id: \.self) { section in pageSection(section, follows: follows) }
            } else {
                loadingOrFailed
            }
        }
        #else
        Section { statusLines }
        if let follows = model.follows {
            // #447 (1.20.1): My sports, My favourites, then Scores (`SettingsSportHome.sections`).
            ForEach(look.sections, id: \.self) { section in pageSection(section, follows: follows) }
        } else {
            Section { loadingOrFailed }
        }
        #endif
    }

    /// #447 (1.20.1): one of the page's sections, in `SettingsSportHome.sections`' order. On the Apple TV a heading after
    /// the first keeps a little room above it; on the iPad each is a Form section under its heading.
    @ViewBuilder
    private func pageSection(_ section: SettingsSportHome.PageSection, follows: SportFollows) -> some View {
        #if os(tvOS)
        let room: CGFloat = section == SettingsSportHome.sections.first ? 0 : PigSpacing.s
        switch section {
        case .mySports:
            sportsHeading.padding(.top, room)
            sportTiles(follows)
        case .myFavourites:
            heading("My favourites", id: "settings.sport.heading.favourites").padding(.top, room)
            favourites(follows).disabled(reorder != nil)
        case .scores:
            heading("Scores", id: "settings.sport.heading.scores").padding(.top, room)
            // #438: while a tile is lifted only it takes focus (the directions move it, not the focus).
            spoilerRow(follows.spoilerFree).disabled(reorder != nil)
            if delay.shown { scoreDelayRow.disabled(reorder != nil) }
        }
        #else
        switch section {
        case .mySports:
            Section {
                sportTiles(follows)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } header: { sportsHeading }
        case .myFavourites:
            Section {
                favourites(follows)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } header: { heading("My favourites", id: "settings.sport.heading.favourites") }
        case .scores:
            Section {
                if look.phone {
                    spoilerRow(follows.spoilerFree)
                    if delay.shown { SportScoreDelayRow(delay: delay, plain: true) }
                } else {
                    SettingsPadGrid {
                        spoilerRow(follows.spoilerFree).settingsPadCard()
                        // R9 (iPad): Score delay is edited here, in place.
                        if delay.shown { SportScoreDelayRow(delay: delay).settingsPadCard() }
                    }
                }
            } header: { heading("Scores", id: "settings.sport.heading.scores") }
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

    /// Words only (the empty-states standard): no sport to draw a tile for yet (the catalogue not read).
    private var noSports: some View {
        Text(PageWords.noSportsTitle).font(SettingsSportType.rowDetail).foregroundStyle(Color.pigSecondary)
            .accessibilityIdentifier("settings.sport.empty")
    }

    private func heading(_ title: String, id: String) -> some View {
        Text(title).font(look.heading).foregroundStyle(Color.pigText)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
            .textCase(nil)
    }

    // MARK: Scores

    private func spoilerRow(_ on: Bool) -> some View {
        SettingsSwitchRow(title: "Hide scores", on: on, enabled: model.canEdit, id: "settings.sport.spoilerFree") {
            Task { await model.setSpoilerFree(!on) }
        }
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
        .accessibilityAction { route = .scoreDelay }
    }
    #endif

    // MARK: My sports (#436, Board D2: the sport tiles)

    /// "My sports" (#435). No "+ Add sport" (#436): every sport is a tile below.
    private var sportsHeading: some View {
        heading(SettingsSportHome.mySports, id: "settings.sport.heading.competitions")
    }

    /// The catalogue's sports as tiles, 4 to a row (Board D2). #438 (1.20.0, D1): the followed tiles first, in the
    /// account's order; a press on a followed tile opens its pop-up, on one not followed follows it; holding a followed
    /// tile lifts it to move. Words only when there is nothing to draw (the catalogue not read yet).
    @ViewBuilder
    private func sportTiles(_ follows: SportFollows) -> some View {
        let tiles = SettingsSportHome.tiles(catalog: model.catalog, follows: follows, order: reorder?.order ?? savingOrder)
        let columns = look.tileColumns
        if tiles.isEmpty {
            noSports
        } else {
            #if os(tvOS)
            // Rows of four, each a focus section across the page (as My favourites), so Down reaches the next row, also
            // a shorter last one.
            VStack(alignment: .leading, spacing: M.gridGap) {
                ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { start in
                    HStack(spacing: M.gridGap) {
                        ForEach(tiles[start..<min(start + columns, tiles.count)]) { tile in
                            sportTile(tile)
                                // #447 (1.20.1): Scores is at the bottom now, so a press on the menu's Sport lands here.
                                .modifier(SportTileFirstFocus(sport: tile.sport, first: tile.sport == tiles.first?.sport,
                                                              focus: $focusedTile))
                                .frame(maxWidth: .infinity)
                        }
                        ForEach(0..<(columns - min(columns, tiles.count - start)), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true)
                        }
                    }
                    .focusSection()
                }
            }
            // #422: the focused tile's lift and ring stay inside the page; #438: and a lifted tile's rise.
            .padding(.horizontal, M.gridRoom).padding(.vertical, M.gridRoom)
            .focusSection()
            // #438: the other followed tiles make room as the lifted one moves (none under Reduce Motion).
            .animation(reduceMotion ? nil : PigMotion.reorder, value: reorder?.order)
            .onChange(of: focusedTile) { _, now in
                if let moving = reorder?.moving, now != moving { focusedTile = moving }
            }
            #else
            let lifted = reorder?.moving.flatMap { moving in tiles.first { $0.sport == moving } }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: look.gridGap), count: columns), alignment: .leading,
                      spacing: look.gridGap) {
                ForEach(tiles) { sportTile($0) }
            }
            .coordinateSpace(name: M.tileSpace)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
            // #438: the lifted tile over the grid, under the finger (at rest: over its landing place's well).
            .overlay(alignment: .topLeading) {
                if let lifted { floatingTile(lifted) }
            }
            .animation(reduceMotion ? nil : PigMotion.reorder, value: reorder?.order)
            #endif
        }
    }

    /// One tile: the sport (up to two lines), its one small grey line when followed (the names when they fit on one
    /// line, else "N of M competitions"), and a followed tile's chevron (its press opens the pop-up, #438); the sport's
    /// line art in the corner; a tile not followed is muted, and dims further while another is lifted. #461: no switch
    /// (`M.tileFace`).
    private func tileFace(_ tile: SettingsSportHome.SportTile, dimmed: Bool) -> some View {
        let face = M.tileFace(followed: tile.followed, dimmed: dimmed)
        return VStack(alignment: .leading, spacing: look.tileSpacing) {
            Text(tile.sport).font(look.tileTitle).foregroundStyle(Color.pigText).lineLimit(look.tileTitleLines).pigMinimumScale(M.tileTitleScale, size: PigType.cardTitle)
                .multilineTextAlignment(.leading)
            if tile.followed, let names = tile.names, let count = tile.count {
                ViewThatFits(in: .horizontal) {
                    Text(names).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    Text(count).lineLimit(1).truncationMode(.tail)
                }
                .font(look.tileLine).foregroundStyle(Color.pigSecondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: PigSpacing.s) {
                if face.showsSwitch { PigSwitch(on: tile.followed) }
                Spacer(minLength: 0)
                if tile.followed, look.tileChevron {
                    Image(systemName: "chevron.right").font(look.tileLine).foregroundStyle(Color.pigSecondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(look.tilePadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: look.tileHeight)
        .background { SportLineArt(sport: SportLineArtRules.sport(sport: tile.sport, league: nil, catalog: model.catalog)) }
        .opacity(face.opacity)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    /// One tile in the grid. #438: the lifted one rises over its landing place's well (the TV), or leaves the well alone
    /// in its place while it follows the finger (the iPad); the others wait.
    private func sportTile(_ tile: SettingsSportHome.SportTile) -> some View {
        let lifted = reorder?.moving == tile.sport
        let waiting = reorder != nil && !lifted
        let face = tileFace(tile, dimmed: waiting && !tile.followed)
        let read = SportTileAccessibility(tile: tile, lifted: lifted, earlier: moveAction(tile, by: -1),
                                          later: moveAction(tile, by: 1))
        #if os(tvOS)
        return Button { pressTile(tile.sport) } label: { face }
            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
            .focused($focusedTile, equals: tile.sport)
            // The hold lifts a followed tile; the Button keeps the plain press (its pop-up, a follow, or while lifted
            // the drop: the hold's own release is not the drop).
            .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in holdTile(tile.sport) })
            // #462: the focus ring is the lifted tile's one ring; the lift adds shadow and raise.
            .modifier(SportReorderLift(lit: lifted, ring: M.tileLiftRing))
            .onMoveCommand(perform: lifted ? { step($0) } : nil)
            // Back while lifted puts the tile back and stays on the page.
            .onExitCommand(perform: lifted ? { putBack() } : nil)
            .modifier(read)
            .accessibilityAction { pressTile(tile.sport) } // `children: .ignore` drops the Button's own
            // Codex (rebase round 1, as 706 did for the competition rows): outside the tile's one accessibility element,
            // so VoiceOver and the UI tests read a waiting tile (or any, read-only) as dimmed, not as actionable.
            .disabled(!model.canEdit || waiting)
            .background { if lifted { SportTileWell().offset(y: M.liftRaise) } }
            .offset(y: lifted ? -M.liftRaise : 0)
            .zIndex(lifted ? 1 : 0)
        #else
        return face
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            // The lifted tile is drawn over the grid (`floatingTile`); its own place keeps the gesture alive.
            .opacity(lifted ? 0 : 1)
            .onTapGesture { pressTile(tile.sport) }
            // #447 (1.20.1): a swipe that starts on a tile scrolls the page. The hold-then-drag is the system's long press
            // (`SportTileHold`), which fails as soon as the finger moves before the hold, so the Form's pan takes the
            // swipe; after the hold it follows the finger. A SwiftUI drag in the sequence, even a simultaneous one, kept
            // the page still (tf/758 gate, iPad 13 and 11). The page stops scrolling while a tile is lifted
            // (`scrollDisabled`).
            .gesture(SportTileHold { state, point in held(tile.sport, state, at: point) })
            .allowsHitTesting(model.canEdit)
            .modifier(read.pressing { pressTile(tile.sport) })
            .background { if lifted { SportTileWell() } }
        #endif
    }

    /// A press on a tile (#438, D1): a followed sport's pop-up (Following, then its competitions); a sport not followed
    /// is followed at once with its first competition, and its competitions pop-up opens when it has more than one. On
    /// the TV the release that ends a hold is not a press, and while a tile is lifted the press is its drop.
    private func pressTile(_ sport: String) {
        #if os(tvOS)
        if reorder != nil {
            pressWhileLifted()
            return
        }
        guard holdGuard.press(sport, now: Date()) else { return }
        #else
        guard reorder == nil else { return }
        #endif
        let model = model, presenter = app.presenter, offersUndo = look.phone
        switch SettingsSportHome.tilePress(sport, follows: model.follows, catalog: model.catalog, canEdit: model.canEdit) {
        case .open(let sport):
            popUp = .competitions(sport)
        case .follow(let sport, let opensCompetitions):
            Task {
                let result = await model.followSportAdding(sport)
                guard result.followed else { return }
                SettingsSportUndo.restoredByTile(sport, presenter: presenter)
                if offersUndo {
                    // None for a stop this press brought back (that is the Undo), nor for a sport another device had followed.
                    if let added = result.added { SettingsSportUndo.followed(added, model: model, presenter: presenter) }
                    return
                }
                // Opened once the sport is followed (a pop-up whose sport is not followed closes, `closeIfGone`).
                if opensCompetitions, popUp == nil { popUp = .competitions(sport) }
            }
        case .ignored:
            break
        }
    }

    #if os(tvOS)
    /// A hold on a tile: a followed tile lifts; nothing for one not followed, and its release is not a press. (The
    /// iPad's hold is the start of its drag, `held`.)
    private func holdTile(_ sport: String) {
        guard reorder == nil else { return }
        guard case .lift(let sport) = holdGuard.hold(sport, follows: model.follows, now: Date()) else { return }
        // The lift's own release is the lift's (`SportTileReorder.press`), not the guard's.
        holdGuard.reset()
        lift(sport)
    }
    #endif

    // MARK: Moving a tile (#438, D1)

    /// The followed sports in the order the tiles show them now.
    private var shownOrder: [String] {
        SettingsSportHome.followedOrder(SettingsSportHome.tiles(catalog: model.catalog, follows: model.follows, order: savingOrder))
    }

    /// Lifts a followed sport's tile (one at a time, and only while changes can be saved). -> whether it lifted.
    @discardableResult
    private func lift(_ sport: String) -> Bool {
        guard reorder == nil, model.canEdit, model.entry(sport) != nil else { return false }
        var next = SportTileReorder(order: shownOrder, columns: look.tileColumns)
        guard next.begin(sport) else { return false }
        reorder = next
        #if os(tvOS)
        focusedTile = sport
        #else
        dragAt = nil
        grab = .zero
        #endif
        return true
    }

    /// The order dropped, saved at once through the Sport home order's save (`setSportOrder`), and shown until it answers.
    private func commit(_ save: [String]?) {
        guard let save else { return }
        savingOrder = save
        let model = model
        Task {
            await model.setSportOrder(save)
            if savingOrder == save { savingOrder = nil }
        }
    }

    /// Back (the TV), a drag the system cancelled (the iPad), or the page gone: the tile goes back; nothing is saved.
    private func putBack() {
        #if !os(tvOS)
        holding = nil // #447: whichever path puts the tile back ends the hold that lifted it
        #endif
        guard var current = reorder else { return }
        #if os(tvOS)
        // Back in a row it may have left: the focus follows it there.
        if let moving = current.moving { focusedTile = moving }
        #else
        dragAt = nil
        #endif
        current.cancel()
        reorder = nil
    }

    /// The lifted sport is no longer followed (changed on another device): it is put back.
    private func putDownIfGone(_ follows: SportFollows?) {
        if let moving = reorder?.moving, follows?.entry(moving) == nil { putBack() }
    }

    /// VoiceOver and Full Keyboard Access: "Move earlier" / "Move later" on a followed tile, saved at once (nil: not
    /// offered, at an end or for a tile not followed).
    private func moveAction(_ tile: SettingsSportHome.SportTile, by step: Int) -> (() -> Void)? {
        guard tile.followed, model.canEdit, reorder == nil,
              SportTileReorder.moved(shownOrder, tile.sport, by: step) != nil else { return nil }
        let sport = tile.sport
        return { moveTile(sport, by: step) }
    }

    private func moveTile(_ sport: String, by step: Int) {
        guard reorder == nil, model.canEdit else { return }
        commit(SportTileReorder.moved(shownOrder, sport, by: step))
    }

    #if os(tvOS)
    /// Select while a tile is lifted: the hold's release once, else the drop (saved when the order changed).
    private func pressWhileLifted() {
        guard var current = reorder else { return }
        switch current.press() {
        case .release:
            reorder = current
        case .drop(let save):
            reorder = nil
            commit(save)
        }
    }

    /// A direction while a tile is lifted: Left and Right one place, Up and Down one row (not past the followed tiles).
    private func step(_ direction: MoveCommandDirection) {
        guard var current = reorder else { return }
        switch direction {
        case .left: current.move(.left)
        case .right: current.move(.right)
        case .up: current.move(.up)
        case .down: current.move(.down)
        default: return
        }
        reorder = current
    }
    #else
    /// #447 (1.20.1): the system long press on a tile (`SportTileHold`), in the grid's space.
    /// Its start lifts a followed tile; once the finger has moved `touchDragStart` the tile follows it; the release drops
    /// it where it is, or puts it back when it never moved; a cancel puts it back.
    private func held(_ sport: String, _ state: UIGestureRecognizer.State, at point: CGPoint) {
        switch state {
        case .began:
            if holding == nil, lift(sport) { holding = (sport, point) }
        case .changed:
            guard let held = holding, held.sport == sport else { return }
            if dragAt == nil, hypot(point.x - held.start.x, point.y - held.start.y) < CGFloat(SettingsSportHome.touchDragStart) { return }
            dragged(sport, to: point, from: held.start)
        case .ended:
            guard holding?.sport == sport else { return }
            holding = nil
            if dragAt != nil { dropDragged() } else { putBack() }
        case .cancelled, .failed:
            guard holding?.sport == sport else { return }
            holding = nil
            putBack()
        default:
            break
        }
    }

    /// The finger at `location` (the grid's space): the lifted tile follows it, and its landing place is the place under
    /// the tile's centre (among the followed tiles).
    private func dragged(_ sport: String, to location: CGPoint?, from start: CGPoint?) {
        if reorder == nil, !lift(sport) { return }
        guard reorder?.moving == sport, let location, var current = reorder else { return }
        let width = Double(gridWidth), columns = look.tileColumns
        let gap = Double(look.gridGap), height = Double(look.tileHeight)
        if dragAt == nil, let landing = current.landing {
            let origin = SportTileReorder.origin(of: landing, width: width, columns: columns, tileHeight: height, gap: gap)
            let held = start ?? location
            grab = CGSize(width: held.x - CGFloat(origin.x), height: held.y - CGFloat(origin.y))
        }
        dragAt = location
        let tileWidth = SportTileReorder.tileWidth(width: width, columns: columns, gap: gap)
        let centreX = Double(location.x - grab.width) + tileWidth / 2
        let centreY = Double(location.y - grab.height) + height / 2
        let index = SportTileReorder.index(x: centreX, y: centreY, width: width, columns: columns, tileHeight: height,
                                           gap: gap, count: current.order.count)
        if current.place(at: index) { reorder = current }
    }

    /// The finger lifted: the tile drops at its landing place (saved when the order changed).
    private func dropDragged() {
        guard var current = reorder else { return }
        let save = current.drop()
        reorder = nil
        dragAt = nil
        commit(save)
    }

    /// The lifted tile drawn over the grid: under the finger, or at rest over its landing place.
    private func floatingTile(_ tile: SettingsSportHome.SportTile) -> some View {
        let width = Double(gridWidth), columns = look.tileColumns
        let gap = Double(look.gridGap), height = Double(look.tileHeight)
        let rest = SportTileReorder.origin(of: reorder?.landing ?? 0, width: width, columns: columns, tileHeight: height, gap: gap)
        let x = dragAt.map { Double($0.x - grab.width) } ?? rest.x
        let y = dragAt.map { Double($0.y - grab.height) } ?? rest.y
        return tileFace(tile, dimmed: false)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .frame(width: CGFloat(SportTileReorder.tileWidth(width: width, columns: columns, gap: gap)), height: look.tileHeight)
            .modifier(SportTileLiftLook(lit: true))
            .offset(x: CGFloat(x), y: CGFloat(y))
            // It follows the finger at once; only its neighbours glide.
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
    #endif

    #if DEBUG
    /// The T3 shots (`PIGTV_UI_TEST_SPORT_LIFTED=<sport>`): the fixture's page opens with that followed tile lifted.
    private func liftForShots(_ follows: SportFollows?) {
        guard model.isFixture, !fixtureLifted, let sport = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SPORT_LIFTED"],
              follows?.entry(sport) != nil else { return }
        fixtureLifted = true
        // `$follows` publishes before the model holds the new value: lift once it does.
        Task { @MainActor in lift(sport) }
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
            // #447 (1.20.1): four across once the page is wide enough (the wide page, `widePageWidth`), else three; the
            // iPhone's two, as its tiles.
            let columns = look.tileColumns == SettingsSportHome.phoneTileColumns ? look.tileColumns
                : SettingsSportHome.favouriteColumns(width: Double(favouritesWidth), gap: Double(look.gridGap))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: look.gridGap), count: columns), alignment: .leading,
                      spacing: look.gridGap) {
                ForEach(items) { favouriteCard($0) }
                if adds { addFavouriteCard }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { favouritesWidth = $0 }
            #endif
        }
    }

    private func favouriteCard(_ favourite: SettingsSportHome.Favourite) -> some View {
        // The iPhone's narrow card keeps the ring's place only for a favourite that has one.
        let keepsRing = !look.phone || favourite.records
        return Button { popUp = .team(sport: favourite.sport, name: favourite.name, team: favourite.teamID) } label: {
            // #427 (Board D renders): fixed slots in a fixed height: the badge's slot (kept with no badge), then the
            // name (up to two lines) over the small grey line's space.
            HStack(alignment: .center, spacing: look.cardSpacing) {
                ZStack {
                    // #448 item 3 (1.20.1): no logo (a driver, a player): the competition's logo, else the sport's line
                    // art, in the badge's square slot (never an empty slot, never initials).
                    SportBadge(name: favourite.title, logo: favourite.logo, league: "", client: model.client, size: look.badge,
                               fallback: favouriteFallback(favourite))
                }
                .frame(width: look.badge, height: look.badge)
                VStack(alignment: .leading, spacing: look.cardTextSpacing) {
                    // #431: one display name per club (ESPN's short name when the follows carry it).
                    Text(favourite.title).font(look.cardName).foregroundStyle(Color.pigText).lineLimit(look.cardNameLines)
                        .multilineTextAlignment(.leading)
                    // #435: the sport, in the small grey font (and the competition when the name is two clubs).
                    Text(favourite.line).font(look.cardLine).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: look.cardText, maxHeight: look.cardText, alignment: .leading)
                .padding(.trailing, keepsRing ? M.ring : 0)
            }
            .padding(.horizontal, look.cardPadding)
            .frame(maxWidth: .infinity)
            .frame(height: look.cardHeight)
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
        .accessibilityAction { popUp = .team(sport: favourite.sport, name: favourite.name, team: favourite.teamID) }
    }

    /// #448 item 3: a favourite's badge chain: its league (its ESPN id's, else the front page's follow of the name), that
    /// league's competition logo (#463: the follows' first, then the front page's cards'), the sport's line art.
    private func favouriteFallback(_ favourite: SettingsSportHome.Favourite) -> SportBadgeFallback {
        let league = favourite.teamID?.league
            ?? frontFollows.first { $0.name.caseInsensitiveCompare(favourite.name) == .orderedSame }?.league
        return SportBadgeFallback(competitionLogo: SportHomeRules.competitionLogo(league: league, name: favourite.name,
                                                                                  follows: frontFollows, games: frontGames),
                                  sport: SportLineArtRules.sport(sport: favourite.sport, league: league), wide: 1)
    }

    private var addFavouriteCard: some View {
        Button(action: addFavourite) {
            Text("+ Add favourite").font(look.cardName).foregroundStyle(Color.pigText)
                .frame(maxWidth: .infinity)
                .frame(height: look.cardHeight)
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

/// An on/off row (#405: the app's switch, `PigSwitch`, never a tick or the system Toggle): on the TV a surface row with
/// the switch on the right (the row takes the focus, Select flips it), on the iPad the whole row is tapped. A row that
/// can't be changed has its title grey and its switch at 38 %. The action asks for the other state.
struct SettingsSwitchRow: View {
    let title: String
    let on: Bool
    var enabled = true
    let id: String
    var hint: String? = nil
    let action: () -> Void

    private var label: some View {
        Text(title).font(SettingsSportType.tileTitle).foregroundStyle(enabled ? Color.pigText : Color.pigSecondary)
            .lineLimit(1)
    }

    var body: some View {
        #if os(tvOS)
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                label
                Spacer(minLength: 8)
                PigSwitch(on: on)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .pigSwitchAccessibility(title, on: on, hint: hint)
        .accessibilityIdentifier(id)
        .accessibilityAction { if enabled { action() } }
        // 1.19.0 (Mac gate): outside the row's one accessibility element, so VoiceOver and the UI tests read a locked row
        // (the sport's last competition, #436) as dimmed; inside it, only the button was.
        .disabled(!enabled)
        #else
        PigTouchSwitchRow(on: on, action: action) { label }
            .pigSwitchAccessibility(title, on: on, hint: hint)
            .accessibilityIdentifier(id)
            .disabled(!enabled)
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

// MARK: The sport pop-up (Mock 10; #438 D1)

/// A followed sport's pop-up, opened by its tile's press (#438, 1.20.0, D1): a "Following" switch first (off stops
/// following at once, with the Undo toast; on the TV the pop-up closes first), then the sport's catalogue competitions,
/// each with its switch, saved at once. The sport's last competition can't be switched off here (a sport keeps at least
/// one, the server's rule): Following stops the sport. No search (D1).
struct SettingsCompetitionsPopUp: View {
    @ObservedObject var model: SportFollowSettingsModel
    let sport: String
    /// This account.
    let me: String?
    let presenter: AppPresenter
    let closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void
    #if os(tvOS)
    @FocusState private var focus: Row?
    #endif

    /// The pop-up's rows, for the TV's focus: Following, then a competition by its league.
    typealias Row = SettingsSportHome.PopUpFocus

    #if os(tvOS)
    /// Where the TV's focus starts (`SettingsSportHome.popUpStartFocus`).
    private func startFocus(_ rows: [SettingsSportHome.CompetitionRow]) -> Row? {
        SettingsSportHome.popUpStartFocus(rows, entry: model.entry(sport), canEdit: model.canEdit)
    }
    #endif

    var body: some View {
        let rows = SettingsSportHome.competitionRows(sport, catalog: model.catalog, follows: model.follows)
        VStack(alignment: .leading, spacing: M.popUpSpacing) {
            Text(sport).font(M.popUpTitle).foregroundStyle(Color.pigText).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.competitions.title")
            SettingsSwitchRow(title: "Following", on: model.entry(sport) != nil, enabled: model.canEdit,
                              id: "settings.competitions.following") { stopFollowing() }
                #if os(iOS)
                // As the rows below it (it was 4 pt wider each side).
                .padding(.horizontal, M.listInset)
                #endif
                #if os(tvOS)
                .focused($focus, equals: .following)
                #endif
            if rows.isEmpty {
                Text(SportNameSearchModel.noneWords).font(M.small).foregroundStyle(Color.pigSecondary)
                    .accessibilityIdentifier("settings.competitions.none")
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: M.rowSpacing) {
                        ForEach(rows) { row in
                            let last = !SettingsSportHome.canSwitch(row, entry: model.entry(sport))
                            SettingsSwitchRow(title: row.label, on: row.on, enabled: model.canEdit && !last,
                                              id: "settings.competitions.\(row.league)",
                                              hint: last ? SettingsSportHome.lastCompetitionHint(sport) : nil) { press(row) }
                                #if os(tvOS)
                                .focused($focus, equals: .competition(row.league))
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
        // #438 (1.20.0): focus starts on Following, the first row, which can always be switched when the account can edit.
        // 1.19.0 (Mac gate, 706) otherwise: a disabled row (the sport's last competition, #436) cannot take focus, so the
        // first row that can be switched, else the first row.
        .defaultFocus($focus, startFocus(rows))
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = startFocus(rows) }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.competitions")
    }

    /// Following off: the sport stops at once, no question (Q4: act, then Undo), as the tile's press did in 1.19.0. On the
    /// TV the pop-up closes first (the toast is under its cover); on the iPad it closes as the sport goes (`closeIfGone`).
    private func stopFollowing() {
        let model = model, presenter = presenter, sport = sport
        SettingsSportUndo.act(closeThen) {
            Task {
                guard let removed = await model.stopFollowingNow(sport) else { return }
                SettingsSportUndo.stoppedFollowing(removed, model: model, presenter: presenter)
            }
        }
    }

    /// Codex R1 (H1): the press is queued as the competition and the state asked for; the save decides, on the follows it
    /// reads. #436: never the sport's last competition off (`keepsLast`), even one only the save finds was the last (two
    /// quick offs): that press changes nothing, and the sport stays followed.
    private func press(_ row: SettingsSportHome.CompetitionRow) {
        let model = model, sport = sport, league = row.league, on = !row.on, me = me
        Task { _ = await model.setCompetition(sport, league, on: on, me: me, keepsLast: true) }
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
            // Q2 (S4): a followed name has the rose star after it. #405: the switch says on or off; no row tint.
            SportFollowStar(followed: on)
            Spacer(minLength: PigSpacing.m)
            Text(competition).font(M.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
        }
        #if os(tvOS)
        return Button { toggle(result, on: !on) } label: {
            HStack(spacing: PigSpacing.m) {
                label
                PigSwitch(on: on)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .pigSwitchAccessibility("\(result.name), \(competition)", on: on)
        .accessibilityIdentifier(id)
        .disabled(!model.canEdit)
        #else
        return PigTouchSwitchRow(on: on, action: { toggle(result, on: !on) }) { label }
            .pigSwitchAccessibility("\(result.name), \(competition)", on: on)
            .accessibilityIdentifier(id)
            .disabled(!model.canEdit)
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

// MARK: The sport tiles' parts (#436, #438)

/// A sport tile as VoiceOver (and the UI tests) read it: the sport, On (with its competitions) or Off. #438 (1.20.0, D1):
/// a tile not followed is a toggle (its press follows it); a followed one is a button (its press opens its pop-up) with
/// the named actions "Move earlier" and "Move later" (VoiceOver, Full Keyboard Access: the hold's move), and reads as
/// selected while it is lifted (the UI tests find the lift so). #461: the tile draws no switch now; this value still
/// says whether it is followed.
private struct SportTileAccessibility: ViewModifier {
    let tile: SettingsSportHome.SportTile
    let lifted: Bool
    let earlier: (() -> Void)?
    let later: (() -> Void)?
    /// Touch: the tile is no Button, so its press is the default action.
    var press: (() -> Void)? = nil

    /// The same, with the touch tile's press as its default action.
    func pressing(_ action: @escaping () -> Void) -> SportTileAccessibility {
        var next = self
        next.press = action
        return next
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let value = tile.followed ? (["On"] + [tile.names].compactMap { $0 }).joined(separator: ", ") : "Off"
        let read = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tile.sport)
            .accessibilityValue(value)
            .accessibilityAddTraits(tile.followed ? .isButton : .isToggle)
            .accessibilityAddTraits(lifted ? .isSelected : [])
            .accessibilityActions {
                if let earlier { Button("Move earlier", action: earlier) }
                if let later { Button("Move later", action: later) }
            }
            .accessibilityIdentifier(tile.identifier)
        if let press {
            read.accessibilityAddTraits(.isButton).accessibilityAction(.default, press)
        } else {
            read
        }
    }
}

/// #438 (D1): the lifted tile's landing place, an empty well (a recessed fill, never an outline: S7) the size of a tile.
/// The UI tests find it by its identifier.
private struct SportTileWell: View {
    var body: some View {
        RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
            .fill(Color.pigFillSecondary)
            .accessibilityElement()
            .accessibilityLabel("Landing place")
            .accessibilityIdentifier("settings.sport.tile.well")
    }
}

#if os(tvOS)
/// #447 (1.20.1): Scores moved to the bottom of Settings › Sport, so a press on the Settings menu's Sport puts the focus
/// on the first sport tile (as `settingsFirstFocus` did on Hide scores), through the tiles' own focus state.
private struct SportTileFirstFocus: ViewModifier {
    let sport: String
    let first: Bool
    let focus: FocusState<String?>.Binding
    @Environment(\.settingsFocusIntoPage) private var request

    func body(content: Content) -> some View {
        content
            .onAppear { if first, request > 0 { take() } }
            .onChange(of: request) { _, now in if first, now > 0 { take() } }
    }

    private func take() {
        let focus = focus, sport = sport
        Task { @MainActor in
            await Task.yield()
            focus.wrappedValue = sport
        }
    }
}
#endif

#if os(iOS)
/// #438 (D1): the iPad's lifted tile, as the TV's lift (`SportReorderLift`): the rose ring, a deeper shadow and a
/// slight scale (none under Reduce Motion). Touch draws no focus, so this is the lift's only look, and keeps its ring
/// (`M.tileLiftRing`, #462: the TV's lifted tile has the focus ring alone).
private struct SportTileLiftLook: ViewModifier {
    /// The tile is lifted (lit) to move.
    let lit: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private static let ringWidth: CGFloat = 3
    private static let scale: CGFloat = 1.04
    private static let shadowRadius: CGFloat = 14
    private static let shadowY: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
                    .strokeBorder(Color.pigAccent, lineWidth: lit && M.tileLiftRing ? Self.ringWidth : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .shadow(color: lit ? Color.pigShadow.opacity(scheme == .dark ? 0.6 : 0.28) : .clear,
                    radius: lit ? Self.shadowRadius : 0, y: lit ? Self.shadowY : 0)
            .scaleEffect(lit && !reduceMotion ? Self.scale : 1)
    }
}
#endif

#if os(iOS)
/// #447 (1.20.1, tf/758): a sport tile's hold-then-drag as the system's long press. It fails when the finger moves
/// before the hold, so a swipe that starts on a tile scrolls the page; once held it reports the finger until the
/// release, in the tile grid's space. It cancels the tile's tap, so the hold's release opens no pop-up.
private struct SportTileHold: UIGestureRecognizerRepresentable {
    let update: (UIGestureRecognizer.State, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = SportReorder.holdSeconds
        return hold
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        update(recognizer.state, context.converter.location(in: .named(SettingsSportHomeMetrics.tileSpace)))
    }
}
#endif
