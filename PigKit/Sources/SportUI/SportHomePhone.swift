import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// The iPhone's Sport home (iPhone design spec, section 1; Mark, 22 Dec 2026): the iPad's home on one long page. Live now,
// Coming up, Catch up, three of the shipped cards each at the full width, then the button into the full list. It is
// `SportHomePage` itself (the same rules, presses, lists and pauses); here are its layout and the rows its two full lists
// draw in their sheets.

extension SportHomeLayout {
    /// The iPhone's one column, `width` between the page's margins.
    nonisolated package static func phone(width: Double) -> SportHomeLayout {
        let family = SportLiveGridRules.phone
        return SportHomeLayout(stacked: true, cardWidth: max(0, width), cardHeight: family.tileHeight, gap: SportPhoneHomeMetrics.gap,
                               headingHeight: SportPhoneHomeMetrics.heading, family: family, scrolls: true, perRow: 1, phone: true)
    }
}

nonisolated package enum SportPhoneHomeMetrics {
    package static let margin: Double = 16
    package static let gap: Double = 8
    /// Between two sections.
    package static let sectionGap: Double = 22
    package static let heading: Double = 26
    package static let foot: Double = 24
    /// A full list's rows (`SportPhoneListRow`).
    package static let row: Double = 62
    package static let upcomingRow: Double = 78
    package static let rowCorner: Double = 14
    package static let rowBadge: Double = 23
    package static let rowName: Double = 15.5
    package static let rowDetail: Double = 12.5
    package static let rowLive: Double = 13
    package static let lineGap: Double = 3
    /// A section's name and count, and the words of a card's button.
    package static let title: Double = 19
    package static let count: Double = 15
    package static let button: Double = 16
    package static let rowStatus: Double = 84
}

#if os(iOS)
/// A game in a full list: its two sides, a line each (or an event's title and session), then the score and its clock, or
/// the day and time.
struct SportPhoneListRow: View {
    struct Side {
        let name: String
        let logo: String?
        var monogram: String? = nil
        var followed = false
        var score: String? = nil
    }

    enum Content {
        case sides([Side])
        case event(title: String, subtitle: String?, logo: String?, followed: Bool)
    }

    enum Status {
        case live(String)
        case upcoming(day: String, time: String)
    }

    private typealias M = SportPhoneHomeMetrics

    let content: Content
    let status: Status
    let league: String
    /// Over the sides (Coming up).
    var competition: String? = nil
    let mark: PigRecordingState?
    let look: SportPhoneRowLook
    let client: APIClient?

    var body: some View {
        HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: M.lineGap) {
                if let competition {
                    Text(competition).font(.system(size: M.rowDetail)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                switch content {
                case .sides(let sides):
                    ForEach(sides.indices, id: \.self) { line(sides[$0]) }
                case .event(let title, let subtitle, let logo, let followed):
                    event(title, subtitle, logo: logo, followed: followed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing.frame(width: M.rowStatus, alignment: .trailing)
        }
        .padding(.horizontal, PigSpacing.m)
        .frame(maxWidth: .infinity, minHeight: competition == nil ? M.row : M.upcomingRow)
        .background {
            if look == .followed {
                RoundedRectangle(cornerRadius: M.rowCorner, style: .continuous).fill(Color.pigSelection)
            }
        }
        // In the gap between two rows, halfway.
        .overlay(alignment: .bottom) {
            if look == .plain(line: true) { Divider().overlay(Color.pigBorder).offset(y: M.gap / 2) }
        }
        .contentShape(Rectangle())
    }

    private func line(_ side: Side) -> some View {
        HStack(spacing: PigSpacing.s) {
            SportBadge(name: side.name, logo: side.logo, league: league, client: client, size: M.rowBadge,
                       monogram: side.monogram, ground: .surface)
            Text(side.name).font(.system(size: M.rowName, weight: .semibold)).lineLimit(1)
            if side.followed { star }
            Spacer(minLength: PigSpacing.xs)
            if let score = side.score {
                Text(score).font(.system(size: M.rowName, weight: .heavy)).pigFigures().lineLimit(1).fixedSize()
            }
        }
    }

    private func event(_ title: String, _ subtitle: String?, logo: String?, followed: Bool) -> some View {
        HStack(spacing: PigSpacing.s) {
            if let logo { SportCompetitionLogo(logo: logo, client: client, height: M.rowBadge, maxWidth: M.rowBadge * 2) }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(title).font(.system(size: M.rowName, weight: .semibold)).lineLimit(subtitle == nil ? 2 : 1)
                    if followed { star }
                }
                if let subtitle {
                    Text(subtitle).font(.system(size: M.rowDetail)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
        }
    }

    private var star: some View {
        Image(systemName: "star.fill").font(.system(size: M.rowName * 0.6)).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    private var trailing: some View {
        HStack(spacing: PigSpacing.xs) {
            if let mark { PigRecordingMark(state: mark, size: 12) }
            switch status {
            case .live(let words):
                Text(words).font(.system(size: M.rowLive, weight: .semibold)).foregroundStyle(Color.pigLiveText)
                    .pigFigures().lineLimit(1).pigMinimumScale(0.85, size: M.rowDetail)
            case .upcoming(let day, let time):
                VStack(alignment: .trailing, spacing: PigSpacing.xxs) {
                    if !time.isEmpty { Text(time).font(.system(size: M.rowName, weight: .bold)).pigFigures() }
                    Text(day).font(.system(size: M.rowDetail)).foregroundStyle(Color.pigSecondary)
                }
                .lineLimit(1)
            }
        }
    }
}

extension SportPhoneListRow {
    /// A game of All live games.
    init(live game: SportsGame, front: SportFront, hidden: Bool, now: Date, mark: PigRecordingState?, last: Bool,
         client: APIClient?) {
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let scores = SportHomeRules.scores(game, in: front, hidden: hidden)
        self.init(content: Self.content(game, stars: stars, scores: scores),
                  status: .live(SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now)), league: game.league,
                  mark: mark, look: .of(followed: game.followed == true, last: last), client: client)
    }

    /// A row of Coming up.
    init(upcoming row: SportScheduleRules.Row, front: SportFront, last: Bool, client: APIClient?) {
        let content: Content
        if let game = row.twoSided {
            let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
            content = Self.content(game, stars: stars, scores: nil)
        } else {
            var logo: String?
            if case .logo(let found) = row.art { logo = found }
            content = .event(title: row.title, subtitle: row.subtitle, logo: logo, followed: row.followed)
        }
        self.init(content: content, status: .upcoming(day: row.day, time: row.time), league: row.league,
                  competition: row.competition, mark: row.mark, look: .of(followed: row.followed, last: last), client: client)
    }

    private static func content(_ game: SportsGame, stars: [Int], scores: [SportHomeRules.Score]?) -> Content {
        guard game.competitors.count == 2 else {
            let lines = SportHomeRules.eventLines(game)
            return .event(title: lines.title, subtitle: lines.subtitle, logo: game.cachedCompetitionLogo,
                          followed: game.followed == true)
        }
        return .sides(game.competitors.indices.map { index in
            let side = game.competitors[index]
            return Side(name: side.name, logo: side.cachedLogo, monogram: side.abbreviation, followed: stars.contains(index),
                        score: scores.flatMap { $0.indices.contains(index) ? $0[index].value : nil })
        })
    }
}

/// All live games in its sheet: the title and count, the two filters, then the rows, which scroll under them.
struct SportPhoneLiveList<Tile: View>: View {
    let title: String
    let count: String
    let pills: SportHomeListPills
    let games: [SportsGame]
    var arriveAt: SportsGame.ID? = nil
    let close: () -> Void
    @ViewBuilder let tile: (SportsGame) -> Tile

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(title).font(.system(size: PigSheetRowMetrics.title, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(count).font(.system(size: SportPhoneHomeMetrics.count)).foregroundStyle(Color.pigSecondary).pigFigures()
                }
                .lineLimit(1)
                .accessibilityIdentifier("sport.list.heading")
                pills
            }
            .padding(.horizontal, PigSheetMetrics.padding.leading)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    // Not lazy: the sheet is as tall as its rows.
                    VStack(spacing: SportPhoneHomeMetrics.gap) {
                        ForEach(games) { game in tile(game).id(game.id) }
                    }
                    .padding(.horizontal, PigSheetMetrics.padding.leading)
                    .padding(.bottom, PigSheetMetrics.padding.bottom)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .pigSheetPullsToClose(close: close)
                .accessibilityIdentifier("sport.list.scroll")
                .onAppear {
                    guard let target = SportListReturn.scrollTarget(arriveAt, in: games.map(\.id)) else { return }
                    Task { @MainActor in proxy.scrollTo(target, anchor: .center) }
                }
            }
        }
        .padding(.top, PigSheetMetrics.padding.top)
    }
}

/// The page while its first answer comes.
struct SportPhoneHomePlaceholder: View {
    let layout: SportHomeLayout

    var body: some View {
        PigLoadingPage(identifier: "sport.front.loading") {
            VStack(alignment: .leading, spacing: SportPhoneHomeMetrics.sectionGap) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SportPhoneHomeMetrics.gap) {
                        PigPlaceholderBar(width: 120).frame(height: layout.headingHeight, alignment: .bottomLeading)
                        ForEach(0..<layout.rows, id: \.self) { _ in
                            PigPlaceholderBlock(width: layout.cardWidth, height: layout.cardHeight)
                        }
                        PigPlaceholderBlock(width: layout.cardWidth, height: SportHomeLayout.button)
                    }
                }
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }
}
#endif
