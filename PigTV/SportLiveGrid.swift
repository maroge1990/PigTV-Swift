import SwiftUI
import UIKit

// 1.20.0 (L2b, Mark's decision): the All live games pop-up's game, drawn as the Sport home's Live now card (the team
// tints, the line art, the followed star, the live top line and the scores) at the fixed sizes of `SportLiveGridRules`,
// in the Apple TV's card (`SportLiveGridTVCard`) and the iPad's (`SportPadHomeList`). The press, the hold menu, the
// return to the held row and the Top Shelf arrival are the home's (`SportHomePage.listTile`, `SportHomeListRequest`).

/// One live game in the All live games grid: the home's Live now card at fixed sizes, as tall as
/// `SportLiveGridRules.Sizes.tileHeight` (top line, gap, two side rows each as tall as the badge).
struct SportLiveGridTile: View {
    let game: SportsGame
    let front: SportFront
    let labels: [String: String]
    let hidden: Bool
    let now: Date
    let client: APIClient?
    /// The tile's width and height with the fixed sizes (`SportHomeCardMetrics.fixed`).
    let metrics: SportHomeCardMetrics
    let sizes: SportLiveGridRules.Sizes
    let mark: PigRecordingState?
    /// UI tests only (`SportLiveGridProbe`): the prefix of the side rows' probes.
    var probe: String? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let top = SportHomeRules.topLine(game, labels: labels)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let scores = SportHomeRules.scores(game, in: front, hidden: hidden)
        let look = SportCardTint.look(game, followedSides: stars)
        VStack(alignment: .leading, spacing: 0) {
            SportHomeTopLine(left: top.competition,
                             right: SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now),
                             live: true, mark: mark, metrics: metrics)
                .frame(height: CGFloat(sizes.topLineHeight))
                .padding(.bottom, CGFloat(sizes.topGap))
            if game.competitors.count == 2 {
                VStack(alignment: .leading, spacing: CGFloat(sizes.sideGap)) {
                    ForEach(0..<2, id: \.self) { index in
                        let side = game.competitors[index]
                        SportHomeSideRow(name: side.name, logo: side.cachedLogo, league: game.league,
                                         monogram: side.abbreviation, followed: stars.contains(index),
                                         score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                         client: client, metrics: metrics, fills: true, checksContrast: true,
                                         fill: look.fill, probe: probe.map { "\($0).\(index)" })
                            .frame(height: CGFloat(sizes.sideHeight))
                    }
                }
            } else {
                let lines = SportHomeRules.eventLines(game)
                SportHomeEventLines(title: lines.title, subtitle: lines.subtitle, logo: game.cachedCompetitionLogo,
                                    client: client, metrics: metrics)
                    .frame(height: CGFloat(2 * sizes.sideHeight + sizes.sideGap), alignment: .leading)
            }
        }
        .padding(CGFloat(sizes.padding))
        .frame(width: metrics.width, height: metrics.height, alignment: .topLeading)
        .coordinateSpace(name: SportHomeCardSpace.name)
        .background {
            SportHomeCardSurface(league: game.league, followed: look.rose,
                                 art: SportHomeRules.lineArt(league: game.league,
                                                             sport: SportFrontLayout.sport(of: game.league, in: front),
                                                             compact: false),
                                 fill: look.fill)
        }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        // #421: a tinted card's words are white in light mode too (as the home's Live now card).
        .environment(\.colorScheme, look.fill == .league ? scheme : .dark)
    }
}

// MARK: UI test probes

/// 1.20.0 (L2b): UI tests (DEBUG, `PIGTV_UI_TEST_FRAME_PROBE=1`) read a tile's card, badges, names and scores as
/// accessibility elements with their frames ("sport.live.grid.<game>.card", "sport.live.grid.<game>.0.badge", ...), so
/// the screenshot check measures in points. A tile is a button, which would merge anything inside it into one element:
/// the parts report their frames out (`Key`) and the probes are drawn over the button, beside it in the tree.
nonisolated enum SportLiveGridProbe {
    #if DEBUG
    static let enabled = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_FRAME_PROBE"] == "1"
    #else
    static let enabled = false
    #endif
    static let space = "sportLiveGridProbe"

    /// The probe prefix for a game's tile, or nil when probes are off.
    static func prefix(_ game: String) -> String? { enabled ? "sport.live.grid.\(game)" : nil }

    struct Key: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }
}

extension View {
    /// L2b (UI tests): reports this view's frame in the tile's probe space under `id`; nil reports nothing.
    @ViewBuilder
    func sportLiveGridProbe(_ id: String?) -> some View {
        if let id {
            background {
                GeometryReader { proxy in
                    Color.clear.preference(key: SportLiveGridProbe.Key.self,
                                           value: [id: proxy.frame(in: .named(SportLiveGridProbe.space))])
                }
            }
        } else {
            self
        }
    }

    /// L2b (UI tests): over a tile's button, one accessibility element per frame its parts reported, and the card's own
    /// ("<prefix>.card"); nil draws none.
    @ViewBuilder
    func sportLiveGridProbes(_ prefix: String?) -> some View {
        if let prefix {
            coordinateSpace(name: SportLiveGridProbe.space)
                .overlayPreferenceValue(SportLiveGridProbe.Key.self) { frames in
                    ZStack(alignment: .topLeading) {
                        SportLiveGridProbeMark(identifier: "\(prefix).card")
                        ForEach(frames.keys.sorted(), id: \.self) { key in
                            if let frame = frames[key] {
                                SportLiveGridProbeMark(identifier: key)
                                    .frame(width: frame.width, height: frame.height)
                                    .position(x: frame.midX, y: frame.midY)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .allowsHitTesting(false)
                }
        } else {
            self
        }
    }
}

/// A probe: an empty UIKit view that is its own accessibility element (as `PigPopUpProbe`), never touched or focused.
struct SportLiveGridProbeMark: UIViewRepresentable {
    let identifier: String

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = identifier
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = identifier
    }
}

// MARK: The Apple TV's card

#if os(tvOS)
/// The Apple TV's All live games: a centred 1680 card, the header (title, count, the filter pills at the right), then
/// the even 3-column grid (`SportLiveGridRules.tv`) in a scroll view whose foot cuts the next row through its badges.
/// Focus arrives on `arriveAt` (a Top Shelf link, a hold-menu action's return) when the list has it, else on the first
/// live game (N4, as `SportTVListCard`); Menu closes it (the pop-up's cover).
struct SportLiveGridTVCard<Tile: View>: View {
    let title: String
    /// "15 games".
    let count: String
    let pills: SportHomeListPills
    let games: [SportsGame]
    let grid: SportLiveGridRules.Grid
    var arriveAt: SportsGame.ID? = nil
    @ViewBuilder let tile: (SportsGame) -> Tile
    @FocusState private var focus: SportsGame.ID?

    private typealias R = SportListCardRules

    private var ordered: [SportsGame] { R.ordered(games, live: { SportFrontText.showsLive($0) }) }

    /// N4: the first live game, else the next to start, else the first.
    private var arrival: SportsGame.ID? {
        if let arriveAt, games.contains(where: { $0.id == arriveAt }) { return arriveAt }
        let list = ordered
        return R.arrival(list, live: { SportFrontText.showsLive($0) }, upcoming: { !SportFrontText.showsLive($0) },
                         start: { $0.start }).map { list[$0].id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(SportLiveGridRules.tvHeaderGap)) {
            header
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: CGFloat(grid.gap)) {
                    ForEach(Array(R.rows(ordered, columns: SportLiveGridRules.columns).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: CGFloat(grid.gap)) {
                            ForEach(line) { game in
                                tile(game)
                                    .focused($focus, equals: game.id)
                                    .frame(width: CGFloat(grid.columnWidth), height: CGFloat(grid.sizes.tileHeight))
                            }
                        }
                    }
                }
                // #422: the focused tile's lift and ring stay inside the scroll view, which clips.
                .padding(CGFloat(grid.inset))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .focusSection()
            }
            .frame(height: CGFloat(grid.visibleHeight), alignment: .top)
            .accessibilityIdentifier("sport.list.scroll")
        }
        .padding(.horizontal, CGFloat(SportLiveGridRules.tvSidePadding))
        .padding(.vertical, CGFloat(SportLiveGridRules.tvEndPadding))
        .frame(width: CGFloat(SportLiveGridRules.tvCardWidth), alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .pigPopUpCard(width: .wide)
        .focusSection()
        .defaultFocus($focus, arrival)
        .task {
            // Once the card is up, if the default focus lost the race with the cover's own.
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = arrival }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.card")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                Text(title).font(.system(size: PigType.pageTitle, weight: .heavy)).lineLimit(1)
                Text(count).font(.system(size: PigType.cardTitle)).foregroundStyle(Color.pigSecondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text([title, count].joined(separator: ", ")))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("sport.list.heading")
            Spacer(minLength: PigSpacing.m)
            pills.focusSection()
        }
        .frame(height: CGFloat(SportLiveGridRules.tvHeader))
    }
}
#endif
