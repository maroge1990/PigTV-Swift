#if os(iOS)
import SwiftUI
import PigBase
import PigState
import SportCore

/// The top of an iPhone pop-up about a game, a recording or a programme (spec, section 6; `7-popups/B1`): its name, when it
/// is, and its badges at the right, on its own colours, which run to the sheet's edges and under its grab bar. The colours are
/// the home card's (`SportHomeCardSurface`): the two teams', else the competition's; a programme has none.
package struct SportSheetHeading<Badges: View>: View {
    package let title: String
    package let detail: String
    package var followed = false
    package var league: String? = nil
    package var fill: SportCardTint.Fill = .league
    @ViewBuilder package let badges: () -> Badges
    @Environment(\.colorScheme) private var scheme

    package var body: some View {
        HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(title).font(.system(size: SportSheetHeadingMetrics.title, weight: .heavy)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    SportFollowStar(followed: followed)
                }
                if !detail.isEmpty {
                    Text(detail).font(.system(size: SportSheetHeadingMetrics.detail)).foregroundStyle(Color.pigSecondary)
                        .pigFigures().lineLimit(2)
                        .accessibilityIdentifier("sheet.detail")
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: PigSpacing.s) { badges() }.accessibilityHidden(true)
        }
        .foregroundStyle(Color.pigText)
        .padding(.bottom, SportSheetHeadingMetrics.foot)
        .background { if tinted { tint } }
        // Two team colours are dark in light mode too, as on the home cards.
        .environment(\.colorScheme, fill == .league ? scheme : .dark)
    }

    private var tinted: Bool { fill != .league || league != nil || followed }

    private var tint: some View {
        let edge = PigSheetMetrics.padding
        // Past the edges by its own corners, then cut: square at the foot, the sheet's own corners at the top.
        return SportHomeCardSurface(league: league, followed: followed, fill: fill)
            .padding(-PigRadius.card)
            .clipped()
            .padding(EdgeInsets(top: -edge.top, leading: -edge.leading, bottom: 0, trailing: -edge.trailing))
    }

    package init(title: String, detail: String, followed: Bool = false, league: String? = nil,
                 fill: SportCardTint.Fill = .league, @ViewBuilder badges: @escaping () -> Badges) {
        self.title = title
        self.detail = detail
        self.followed = followed
        self.league = league
        self.fill = fill
        self.badges = badges
    }
}

nonisolated package enum SportSheetHeadingMetrics {
    package static let title: CGFloat = 20
    package static let detail: CGFloat = 14
    package static let badge: CGFloat = 38
    package static let foot: CGFloat = 14
}
#endif
