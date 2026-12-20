import SwiftUI

// 1.8.0 (iPad parity, SPEC-1.8.0 B; boards IP7 landscape, IP9 portrait, IP8 a quiet day): the iPad Sport home, one page in
// both orientations (before: landscape drew the Apple TV page and portrait the iPhone's widened). A3: no header row; the
// pig is on the tab line (`SportPadPig`, drawn by `SportFrontView`). One screen (A1): the banner at y 80 (264 high on the
// 13-inch, 240 on the 11-inch since 1.11.1 R2, never slimmer), the live count, a grid of always-open game tiles (B1) in the TV's order
// (B2), "All N games ›" when some do not fit (B4), the sport buttons at the foot (B6). `SportPadHomeLayout` is the maths.

#if os(iOS)
struct SportFrontPadPage: View {
    let app: AppModel
    let browse: BrowseModel
    /// Pushes a sport page.
    let open: (String) -> Void
    @ObservedObject private var model: SportFrontModel
    @ObservedObject private var f1: F1PageModel
    @StateObject private var flow = SportRecordFlow()
    /// B4: the full list's card is up.
    @State private var showsAll = false
    /// A2 (cards never stack): a game chosen in the full list, selected once its card has gone.
    @State private var chosen: SportsGame?

    init(app: AppModel, browse: BrowseModel, open: @escaping (String) -> Void) {
        self.app = app
        self.browse = browse
        self.open = open
        _model = ObservedObject(wrappedValue: browse.sportFront)
        _f1 = ObservedObject(wrappedValue: browse.f1Page)
        browse.sportFront.bannersWanted = true
    }

    /// The same decision as the TV page (#278).
    private var hidden: Bool { SportSpoilers.hidden(preference: f1.hidesSpoilers, answer: model.front?.spoilerFree, page: false) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            GeometryReader { proxy in
                page(size: proxy.size, now: context.date)
            }
            // The page lays itself out in the window's points (A3: the tab bar floats over its top).
            .ignoresSafeArea()
        }
        .whileVisible { await model.keepFresh(preferences: f1) }
        .splashPageReady("Sport", when: model.state != .loading)
        .task { await model.loadLabels(enabled: browse.sportFollowsEnabled) }
        .onChange(of: f1.hidesSpoilers) { Task { await model.load() } }
        .sportRecordFlow(flow, app: app)
    }

    @ViewBuilder
    private func page(size: CGSize, now: Date) -> some View {
        let metrics = PadMetrics(width: size.width, height: size.height)
        VStack(alignment: .leading, spacing: 0) {
            switch model.state {
            case .loading:
                SportFrontPlaceholder()
                    .padding(.top, SportPadHomeLayout.bannerTop)
            case .failed(let failure):
                PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.front.error", schedule: model.schedule)
                    .pigStateFillsPage()
                    .padding(.top, SportPadHomeLayout.bannerTop)
            case .empty, .emptyStale, .content, .stale:
                if let front = model.front { content(front, size: size, now: now) }
            }
        }
        .padding(.horizontal, metrics.margin)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front")
    }

    @ViewBuilder
    private func content(_ front: SportFront, size: CGSize, now: Date) -> some View {
        let row = SportFrontBannerRules.tvRow(front)
        // B2: live first, then starting soon (rule 48), as on the TV.
        let games = row.live + row.soon
        let chips = SportFrontBannerRules.chips(front, labels: model.labels)
        let stale = model.state.isStale
        let layout = SportPadHomeLayout.make(width: size.width, height: size.height, games: games.count, sports: chips.count,
                                             notice: stale ? SportPadHomeMetrics.notice : 0)
        let banners = model.banners ?? SportFrontBannerRules.fallback(front)
        let shown = SportSpoilers.hidden(preference: false, answer: banners.spoilerFree, page: hidden)
        let barSaysIt = !banners.fallback && !banners.banners.isEmpty
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                if stale {
                    PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.front.stale")
                        .frame(height: SportPadHomeMetrics.notice, alignment: .center)
                }
                // B5: the TV banner's content at the iPad's size, never slimmer on a busy day.
                SportBannerCarousel(banners: banners, front: front, hidden: shown, now: now, app: app, client: browse.client,
                                    flow: flow, settings: browse.sportFollowsEnabled, labels: model.labels, reveal: model.reveal,
                                    revealed: { model.revealed() })
                    // 1.11.1 (R2.5): a window under 900 wide (the 11-inch upright) takes the narrow bar.
                    .environment(\.sportBannerMetrics,
                                 .pad(layout.metrics.size, narrow: SportBannerPad.narrow(width: layout.metrics.width)))
                    .frame(height: layout.bannerHeight)
                    .clipped()
            }
            .padding(.top, SportPadHomeLayout.bannerTop)

            label(row: row, note: front.scoresUnavailable && !barSaysIt)
                .frame(height: SportPadHomeLayout.labelHeight)
                .offset(y: layout.labelTop)

            if row.isEmpty {
                quiet.offset(y: layout.gridTop)
            } else {
                grid(Array(games.prefix(layout.shown)), front: front, layout: layout, hidden: shown, now: now)
                    .offset(y: layout.gridTop)
            }

            if layout.showsLink {
                allGamesLink(count: games.count)
                    .frame(width: layout.metrics.contentWidth, height: SportPadHomeLayout.linkHeight, alignment: .trailing)
                    .offset(y: layout.linkTop)
            }

            if !chips.isEmpty {
                SportPadChips(chips: chips, portrait: !layout.metrics.landscape, width: layout.buttonWidth, now: now,
                              open: open)
                    .offset(y: layout.buttonsTop)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // 1.11.1 (item 13): the full games list in the pop-up host, over the blurred page (the wide card grows from 97 %).
        .pigPopUp(isPresented: $showsAll, afterClose: {
            if let action = pendingMenu {
                pendingMenu = nil
                action()
            }
            guard let game = chosen else { return }
            chosen = nil
            SportGamePress.select(game, app: app, presenter: presenter)
        }) {
            PadCard(width: .wide, hug: false, close: { showsAll = false }) {
                SportPadAllGames(games: games, front: front, labels: model.labels, hidden: shown, now: now, app: app,
                                 client: browse.client, flow: flow, choose: { game in
                                     chosen = game
                                     showsAll = false
                                 })
            }
            .environment(\.sportPresenter, presenter)
            .environment(\.sportMenuGate) { action in
                pendingMenu = action
                showsAll = false
            }
        }
        // Playback started elsewhere (Watch when it starts) closes every cover: the list too, with nothing queued.
        .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
            chosen = nil
            pendingMenu = nil
            showsAll = false
        }
    }

    /// A hold menu's action from a tile in the All games card, run once the card has gone (A2).
    @State private var pendingMenu: (@MainActor () -> Void)?

    @Environment(\.sportPresenter) private var presenter

    /// "● 10 live" alone (IP7: the row label is the live count), "Starting soon" with nothing live; without the scores
    /// feed the note sits at its right, once.
    private func label(row: SportFrontBannerRules.TVRow, note: Bool) -> some View {
        let words = SportFrontBannerRules.rowLabel(live: row.live.count, soon: !row.soon.isEmpty)
        return HStack(spacing: PigSpacing.xs) {
            if let count = words.live {
                Circle().fill(Color.pigDanger).frame(width: SportPadHomeMetrics.liveDot, height: SportPadHomeMetrics.liveDot)
                    .accessibilityHidden(true)
                Text(count).foregroundStyle(Color.pigLiveText)
            }
            if let rest = words.rest, !row.isEmpty { Text(rest).foregroundStyle(Color.pigSecondary) }
            if note {
                Spacer(minLength: PigSpacing.m)
                Text(SportFrontBannerRules.noScoresTitle).foregroundStyle(Color.pigSecondary)
                    .accessibilityIdentifier("sport.front.scoresUnavailable")
            }
        }
        .font(SportPadHomeMetrics.label).pigFigures().lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("sport.front.row.label")
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(SportFrontBannerRules.quietTitle).font(SportPadHomeMetrics.noteTitle)
            Text(SportFrontBannerRules.quietText).font(SportPadHomeMetrics.small).foregroundStyle(Color.pigSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sport.front.quiet")
    }

    private func grid(_ games: [SportsGame], front: SportFront, layout: SportPadHomeLayout, hidden: Bool,
                      now: Date) -> some View {
        let columns = Array(repeating: GridItem(.fixed(layout.tileWidth), spacing: PadMetrics.gap, alignment: .topLeading),
                            count: layout.columns)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: PadMetrics.gap) {
            ForEach(games) { game in
                SportPadTile(game: game, front: front, labels: model.labels, hidden: hidden, now: now, app: app,
                             client: browse.client, flow: flow, height: layout.tileHeight)
                    .frame(width: layout.tileWidth, height: layout.tileHeight)
            }
        }
        .frame(width: layout.metrics.contentWidth, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SportFrontBannerRules.rowTitle)
        .accessibilityIdentifier("sport.front.row")
    }

    /// B4: "All 24 games ›", rose, 14 pt semibold; a tap opens every game as a centred card (A2).
    private func allGamesLink(count: Int) -> some View {
        Button { showsAll = true } label: {
            Text(SportPadHomeMetrics.allGames(count))
                .font(.system(size: PadMetrics.linkSize, weight: .semibold))
                .foregroundStyle(Color.pigAccentText)
                .frame(minHeight: PadMetrics.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sport.front.allGames")
    }
}

/// B1: a game tile, always open (A4: the TV shows it open only on focus). Both sides (disc 16, name 14, the score live or
/// finished, else the record), then the clock or start bottom-left and the competition badge bottom-right. Padding 8/12
/// (6 above and below on a 72 pt tile). 1.11.1 (R2.7): no "venue · channel" line (the tile's pop-up has it). A followed
/// team: the pink tint and ★. Tap is the TV's Select (Watch), touch and hold its long press (the card menu).
struct SportPadTile: View {
    let game: SportsGame
    let front: SportFront
    var labels: [String: String] = [:]
    let hidden: Bool
    let now: Date
    let app: AppModel
    let client: APIClient?
    let flow: SportRecordFlow
    /// R2.7: the tile's height, for its padding (`SportPadHomeLayout.tilePadding`).
    var height: Double = SportPadHomeLayout.hug(.small)
    /// In a card (B4): the choice goes to the card's owner, which selects it once the card has gone (A2).
    var choose: ((SportsGame) -> Void)? = nil
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // 1.11.1 (item 5): this device's own waiting-rule answer shows at once (the reader observes the presenter).
        if let presenter {
            SportCardMarkReader(presenter: presenter, game: game) { tile(mark: $0) }
        } else {
            tile(mark: SportCardMark(game, waiting: game.recordWhenListed != nil))
        }
    }

    private func tile(mark: SportCardMark?) -> some View {
        let followed = game.followed == true
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let words = SportRowTile.words(game, in: front, hidden: hidden, labels: labels, now: now)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let records = SportRowTile.records(game, in: front, hidden: hidden)
        return Button {
            if let choose { choose(game) } else { SportGamePress.select(game, app: app, presenter: presenter) }
        } label: {
            face(scores: SportFrontBannerRules.tileScores(scores, open: true), records: records, words: words,
                 stars: stars, followed: followed, mark: mark)
        }
        .buttonStyle(SportGameTileStyle())
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(SportRowTile.accessibilityLabel(game, words: words, scores: scores, followed: followed, mark: mark))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    private func face(scores: [String]?, records: [String]?, words: SportRowTile.Words, stars: [Int], followed: Bool,
                      mark: SportCardMark?) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let light = scheme == .light
        return VStack(alignment: .leading, spacing: 0) {
            sides(scores: scores, records: records, stars: stars, followed: followed)
            Spacer(minLength: SportPadTileMetrics.timeGap)
            bottomLine(words, mark: mark)
        }
        .padding(.vertical, CGFloat(SportPadHomeLayout.tilePadding(height)))
        .padding(.horizontal, SportPadTileMetrics.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                shape.fill(light ? Color.pigSurface : Color.pigRaised)
                if followed { shape.fill(Color.pigSelection) }
            }
            .accessibilityHidden(true)
        }
        .clipShape(shape)
    }

    @ViewBuilder
    private func sides(scores: [String]?, records: [String]?, stars: [Int], followed: Bool) -> some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: SportPadTileMetrics.sidesGap) {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    HStack(spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: client,
                                   size: SportPadTileMetrics.disc, monogram: side.abbreviation, ground: scheme == .light ? .surface : .raised)
                        Text(side.name).font(SportPadTileMetrics.name).lineLimit(1).truncationMode(.tail)
                        if stars.contains(index) { star }
                        Spacer(minLength: PigSpacing.xs)
                        if let scores, scores.indices.contains(index) {
                            Text(scores[index]).font(SportPadTileMetrics.score).pigFigures().lineLimit(1)
                                .fixedSize().layoutPriority(1)
                        } else if let records, records.indices.contains(index), !records[index].isEmpty {
                            Text(records[index]).font(SportPadTileMetrics.record).foregroundStyle(Color.pigSecondary)
                                .pigFigures().lineLimit(1).fixedSize().layoutPriority(1)
                        }
                    }
                    .frame(height: SportPadTileMetrics.sideHeight)
                }
            }
        } else {
            HStack(spacing: PigSpacing.s) {
                Text(game.session ?? game.title).font(SportPadTileMetrics.name).lineLimit(2)
                if followed { star }
            }
        }
    }

    private var star: some View {
        Image(systemName: "star.fill").font(SportPadTileMetrics.small).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    private func bottomLine(_ words: SportRowTile.Words, mark: SportCardMark?) -> some View {
        HStack(spacing: PigSpacing.xs) {
            if words.live && words.rest.isEmpty {
                SportBannerChip(text: "Live")
            } else if words.live {
                Circle().fill(Color.pigDanger).frame(width: SportPadHomeMetrics.liveDot, height: SportPadHomeMetrics.liveDot)
                    .accessibilityHidden(true)
                Text(words.rest).font(SportPadTileMetrics.status).foregroundStyle(Color.pigLiveText).pigFigures().lineLimit(1)
            } else {
                Text(words.rest).font(SportPadTileMetrics.status).pigFigures().lineLimit(1)
            }
            Spacer(minLength: 0)
            if let mark {
                SportCardMarkIcon(mark: mark).frame(width: SportLiveTileLayout.disc, height: SportLiveTileLayout.disc)
            }
            SportCompetitionBadge(text: words.badge, colorName: words.badgeColor)
        }
        .frame(height: SportRowTile.badgeHeight)
    }
}

/// B1's sizes, pure (A6: type at least 12 pt). The padding above and below is `SportPadHomeLayout.tilePadding`.
nonisolated enum SportPadTileMetrics {
    static let horizontal: CGFloat = 12
    static let disc: CGFloat = 16
    static let sideHeight: CGFloat = 18
    static let sidesGap: CGFloat = 1
    /// 1.11.1 (R2.7): at least this between the second team line and the time line (whose 12 pt words sit centred in its
    /// 22 pt height, so about 4 pt of clear space at the hug height).
    static let timeGap: CGFloat = 1
    static let name: Font = .system(size: PigPadType.label, weight: .semibold)
    static let score: Font = .system(size: PigPadType.label, weight: .heavy)
    static let record: Font = .system(size: PigPadType.small, weight: .semibold)
    static let small: Font = .system(size: PigPadType.small)
    static let status: Font = .system(size: PigPadType.small, weight: .bold)
}

/// The Sport home's own sizes on iPad.
nonisolated enum SportPadHomeMetrics {
    static let label: Font = .system(size: PigPadType.label, weight: .bold)
    static let noteTitle: Font = .system(size: PigPadType.label, weight: .bold)
    static let small: Font = .system(size: PigPadType.small)
    static let liveDot: CGFloat = 8
    /// A failed refresh's slim notice above the banner.
    static let notice: Double = 44

    /// B4's words.
    static func allGames(_ count: Int) -> String { "All \(count) games ›" }

    /// B6: in portrait the sport button's second line drops "Next" so it fits one line ("Tue 10:33 am").
    static func chipLine(_ line: String?, portrait: Bool) -> String? {
        guard let line, portrait, line.hasPrefix("Next ") else { return line }
        return String(line.dropFirst("Next ".count))
    }
}

/// B6: the sport buttons, six across at the foot (48 high, the league's colours), each opening its page.
struct SportPadChips: View {
    let chips: [SportFrontBannerRules.Chip]
    let portrait: Bool
    let width: Double
    var now: Date = Date()
    let open: (String) -> Void

    var body: some View {
        HStack(spacing: PadMetrics.gap) {
            ForEach(chips) { chip in
                let colour = Color(SportFrontText.leagueColorName(chip.league ?? ""))
                Button { open(chip.sport) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(chip.title.isEmpty ? chip.sport : chip.title)
                            .font(.system(size: PigPadType.label, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.86)
                        if chip.live > 0 {
                            HStack(spacing: PigSpacing.xs) {
                                Circle().fill(Color.pigDanger)
                                    .frame(width: SportPadHomeMetrics.liveDot, height: SportPadHomeMetrics.liveDot)
                                Text("\(chip.live) live").pigFigures()
                            }
                            .font(.system(size: PigPadType.small, weight: .semibold))
                            .accessibilityHidden(true)
                        } else if let next = SportPadHomeMetrics.chipLine(SportFrontBannerRules.nextWords(chip.next, now: now),
                                                                          portrait: portrait) {
                            Text(next).font(.system(size: PigPadType.small, weight: .semibold)).pigFigures().lineLimit(1)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(Color.pigOnStatus)
                    .padding(.horizontal, PigSpacing.m)
                    .frame(width: width, height: SportPadHomeLayout.buttonHeight, alignment: .leading)
                    .background(LinearGradient(colors: [colour, colour.opacity(0.25)], startPoint: .topLeading,
                                               endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: PigRadius.card))
                    .background(Color.pigMediaSolidPanel, in: RoundedRectangle(cornerRadius: PigRadius.card))
                }
                .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card))
                .accessibilityLabel(SportFrontChips.label(chip, showsLive: true, now: now))
                .accessibilityIdentifier("sport.chip.\(chip.sport)")
            }
        }
    }
}

/// B4: every game in a centred card (A2), in columns before it would scroll.
struct SportPadAllGames: View {
    let games: [SportsGame]
    let front: SportFront
    var labels: [String: String] = [:]
    let hidden: Bool
    let now: Date
    let app: AppModel
    let client: APIClient?
    let flow: SportRecordFlow
    let choose: (SportsGame) -> Void

    var body: some View {
        GeometryReader { proxy in
            let room = proxy.size.height - SportPadAllGamesMetrics.title - PadMetrics.gap
            let fit = SportPadAllGamesMetrics.layout(items: games.count, width: proxy.size.width, height: room)
            VStack(alignment: .leading, spacing: PadMetrics.gap) {
                Text(SportPadHomeMetrics.allGames(games.count).replacingOccurrences(of: " ›", with: ""))
                    .font(.system(size: PigPadType.cardTitle, weight: .heavy)).accessibilityAddTraits(.isHeader)
                    .frame(height: SportPadAllGamesMetrics.title, alignment: .leading)
                    // 1.11.1 (gate): the list's name is on its title. On the whole grid it overrode every tile's own
                    // identifier ("sport.front.game.<id>"); PadCard ("pad.card") is the container.
                    .accessibilityIdentifier("sport.front.allGames.card")
                if fit.scrolls {
                    // A2's last resort: more games than four columns of compact rows hold scroll inside the card.
                    ScrollView { grid(fit) }.scrollIndicators(.hidden)
                } else {
                    grid(fit)
                }
            }
        }
    }

    private func grid(_ fit: SportPadAllGamesMetrics.Fit) -> some View {
        HStack(alignment: .top, spacing: PadMetrics.gap) {
            ForEach(0..<fit.columns, id: \.self) { column in
                VStack(spacing: PadMetrics.gap) {
                    ForEach(Array(games.dropFirst(column * fit.rows).prefix(fit.rows))) { game in
                        SportPadTile(game: game, front: front, labels: labels, hidden: hidden, now: now, app: app,
                                     client: client, flow: flow, height: fit.row, choose: choose)
                            .frame(height: fit.row)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }
}

nonisolated enum SportPadAllGamesMetrics {
    static let title: Double = 28
    static let row: Double = 90
    /// The shortest a tile gets before the card scrolls (C3's row height).
    static let compactRow: Double = 72
    /// The narrowest a column of tiles gets: a fourth column only when each stays this wide.
    static let minColumn: Double = 200

    struct Fit: Equatable { let columns: Int; let rows: Int; let row: Double; let scrolls: Bool }

    /// A2: the full list fits the card: up to three columns (four when each stays `minColumn` wide) at 90 pt, then the
    /// rows shrink to 72 pt, and only then does the grid scroll (Codex round 1: 24 games clipped on the 11-inch).
    static func layout(items: Int, width: Double, height: Double) -> Fit {
        let most = (width - 3 * PadMetrics.gap) / 4 >= minColumn ? 4 : 3
        let columns = PadCardWidth.columns(items: items, row: row, available: height, maxColumns: most)
        let rows = max(1, (max(1, items) + columns - 1) / columns)
        let fitted = (height - Double(rows - 1) * PadMetrics.gap) / Double(rows)
        if fitted >= compactRow { return Fit(columns: columns, rows: rows, row: min(row, fitted), scrolls: false) }
        return Fit(columns: columns, rows: rows, row: compactRow, scrolls: true)
    }
}

/// 1.11.1 (R1): the tab bar's measured frame in window points, written by `PadTabBarProbe` (nil until found). The corner pig
/// centres on it (`PadMetrics.pigFrame(bar:)`); with none it sits where the bar is known to be (y 31-75).
@Observable @MainActor
final class PadTabBarState {
    static let shared = PadTabBarState()
    private(set) var bar: CGRect?

    func update(_ frame: CGRect?) {
        let frame = frame.map { CGRect(x: $0.minX.rounded(), y: $0.minY.rounded(), width: $0.width.rounded(), height: $0.height.rounded()) }
        if frame != bar { bar = frame }
    }
}

/// A3, 1.11.1 (R1): the one corner pig on every iPad tab (Sport, Guide, Search, Recordings, Settings; the tabs have no
/// header row): 44 pt at x = margin, centred on the system tab bar, whose frame is measured (fallback y 31-75, centre 53).
/// The splash's pig lands on it (`SplashTimeline.padCornerKey`). The name keeps its callers (`SportFrontView`, `GuideView`).
struct SportPadPig: View {
    private let tabBar = PadTabBarState.shared

    var body: some View {
        GeometryReader { proxy in
            let metrics = PadMetrics(width: proxy.size.width, height: proxy.size.height)
            let frame = metrics.pigFrame(bar: tabBar.bar)
            // 1.12.1 (FIXES.md item C): placed by layout (padding), not `.offset`: an offset only moves the drawing, so
            // the landing spot below measured the unmoved frame at the window's very corner (0, 0) and the splash's pig
            // flew there instead of onto this pig.
            PigBrandMark(width: PadMetrics.pigSize, height: PadMetrics.pigSize)
                .frame(width: PadMetrics.pigSize, height: PadMetrics.pigSize)
                .splashLandingSpot(SplashTimeline.padCornerKey) // R1, item 1: the splash's pig lands here
                .accessibilityIdentifier("sport.pad.pig")
                .padding(.leading, frame.minX)
                .padding(.top, frame.minY)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .background { PadTabBarProbe().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Finds the tab bar controller above this view and keeps `PadTabBarState` at its bar's frame in window coordinates.
private struct PadTabBarProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        private func measure() {
            guard let window else { return }
            var view = superview
            while let candidate = view {
                if let tabs = candidate.next as? UITabBarController {
                    let bar = tabs.tabBar
                    PadTabBarState.shared.update(bar.isHidden ? nil : bar.convert(bar.bounds, to: window))
                    return
                }
                view = candidate.superview
            }
        }
    }
}
#endif
