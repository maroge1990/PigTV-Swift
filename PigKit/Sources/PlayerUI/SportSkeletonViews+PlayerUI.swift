import SwiftUI
import PigBase
import PigState
import PlayerCore
import SportCore

package enum SportSkeletonType {
    #if os(tvOS)
    package static let heading: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let note: Font = .system(size: PigType.caption)
    package static let chipTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let chipStatus: Font = .system(size: PigType.caption)
    package static let name: Font = .system(size: PigType.cardTitle, weight: .semibold)
    package static let score: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let status: Font = .system(size: PigType.cardTitle, weight: .semibold)
    package static let detail: Font = .system(size: PigType.caption)
    package static let kicker: Font = .system(size: PigType.caption)
    package static let table: Font = .system(size: PigType.secondary, weight: .semibold)
    package static let tableHead: Font = .system(size: PigType.caption)
    package static let more: Font = .system(size: PigType.cardTitle, weight: .semibold)
    #else
    package static let heading: Font = .title3.weight(.heavy)
    package static let note: Font = .subheadline
    package static let chipTitle: Font = .headline.weight(.heavy)
    package static let chipStatus: Font = .subheadline
    package static let name: Font = .body.weight(.semibold)
    package static let score: Font = .body.weight(.heavy)
    package static let status: Font = .body.weight(.semibold)
    package static let detail: Font = .subheadline
    package static let kicker: Font = .subheadline
    package static let table: Font = .subheadline.weight(.semibold)
    package static let tableHead: Font = .subheadline
    package static let more: Font = .body.weight(.semibold)
    #endif
}

// MARK: The recording mark

/// Rule 14, 41: a 12 pt rose ring (will record), dot (recorded, not watched) or half dot (partly watched) on a 22 pt
/// dark disc, inside its tile or row 10 pt from the top trailing corner.
struct SportRecMark: View {
    let rec: SportRec

    var body: some View {
        let size = SportSkeletonMetrics.recMark
        ZStack {
            Circle().fill(Color.pigMediaCanvas.opacity(0.7))
                .frame(width: SportSkeletonMetrics.recDisc, height: SportSkeletonMetrics.recDisc)
            switch rec {
            case .will:
                Circle().strokeBorder(Color.pigAccent, lineWidth: size / 5).frame(width: size, height: size)
            case .unwatched:
                Circle().fill(Color.pigAccent).frame(width: size, height: size)
            case .partial:
                ZStack {
                    Circle().strokeBorder(Color.pigAccent, lineWidth: size / 6)
                    SportHalfDisc().fill(Color.pigAccent)
                }
                .frame(width: size, height: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(rec.label)
        .accessibilityIdentifier("sport.rec.\(rec.rawValue)")
    }
}

/// The left half of a circle (the partly-watched mark).
nonisolated struct SportHalfDisc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

extension View {
    /// The recording mark in the top trailing corner (nothing without one).
    @ViewBuilder package func sportRecCorner(_ rec: SportRec?) -> some View {
        overlay(alignment: .topTrailing) {
            if let rec { SportRecMark(rec: rec).padding(SportSkeletonMetrics.recInset) }
        }
    }
}

/// The live dot (S1: red only means live).
package struct SportLiveDot: View {
    package var body: some View {
        Circle().fill(Color.pigLiveText).frame(width: SportSkeletonMetrics.liveDot, height: SportSkeletonMetrics.liveDot)
            .accessibilityHidden(true)
    }

    package init() {}
}

// MARK: Rows

/// One side of a two-line row.
package struct SportSkeletonSide {
    package var name: String
    package var logo: String? = nil
    package var disc: (text: String, color: String?)? = nil
    /// The score as drawn ("2", "6 3", "–" hidden); nil for none (to come, or missing).
    package var score: String? = nil
    package var followed = false
    /// A finished game's loser: dimmed (rule 5, 52).
    package var dimmed = false
    /// UFC's winner (no score): a rose tick before the name (rule 5).
    package var tick = false
    /// Draw a badge (team sports).
    package var badge = true

    package init(
        name: String,
        logo: String? = nil,
        disc: (text: String, color: String?)? = nil,
        score: String? = nil,
        followed: Bool = false,
        dimmed: Bool = false,
        tick: Bool = false,
        badge: Bool = true
    ) {
        self.name = name
        self.logo = logo
        self.disc = disc
        self.score = score
        self.followed = followed
        self.dimmed = dimmed
        self.tick = tick
        self.badge = badge
    }
}

/// A two-line row (a game, a match, a bout): each side's badge, name, star and score, a thin line, then the status
/// column. Followed: the light rose tint. A recording: the mark in the corner.
package struct SportSkeletonRowLabel: View {
    package let sides: [SportSkeletonSide]
    package let league: String
    package let status: SportSkeletonStatus
    package var rec: SportRec? = nil
    /// UFC: the weight class above the names.
    package var kicker: String? = nil
    package let client: APIClient?
    /// 1.8.0 C3: the iPad page's 72 pt row (nil elsewhere: the platform's).
    @Environment(\.sportPadPage) private var pad

    private var height: CGFloat { pad == nil ? SportSkeletonMetrics.gameRow : CGFloat(SportPadPageLayout.gameRow) }

    package var body: some View {
        let followed = sides.contains { $0.followed }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                if let kicker {
                    Text(kicker).font(SportSkeletonType.kicker).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                    HStack(spacing: PigSpacing.s) {
                        if side.tick {
                            Image(systemName: "checkmark").font(SportSkeletonType.detail.weight(.bold))
                                .foregroundStyle(Color.pigAccentText).accessibilityLabel("Winner")
                        }
                        if side.badge {
                            SportBadge(name: side.name, logo: side.logo, league: league, client: client,
                                       size: SportSkeletonMetrics.badge, disc: side.disc, ground: .raised)
                        }
                        Text(side.name).font(SportSkeletonType.name).lineLimit(1).pigMinimumScale(0.85, size: PigType.cardTitle)
                            .foregroundStyle(side.dimmed ? Color.pigSecondary : Color.pigText)
                        if side.followed {
                            Image(systemName: "star.fill").font(SportSkeletonType.detail).foregroundStyle(Color.pigAccentText)
                                .accessibilityLabel("Following")
                        }
                        Spacer(minLength: PigSpacing.xs)
                        if let score = side.score {
                            Text(score).font(SportSkeletonType.score).pigFigures().fixedSize().layoutPriority(1)
                                .foregroundStyle(side.dimmed ? Color.pigSecondary : Color.pigText)
                        }
                    }
                }
            }
            .padding(.leading, SportSkeletonMetrics.rowInset)
            .padding(.trailing, PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Color.pigBorder).frame(width: 1).padding(.vertical, PigSpacing.l).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    if status.tone == .live { SportLiveDot() }
                    Text(status.text).font(SportSkeletonType.status).pigFigures().lineLimit(1).fixedSize()
                        .foregroundStyle(status.tone == .live ? Color.pigLiveText : status.tone == .finished ? Color.pigSecondary : Color.pigText)
                }
                if let detail = status.detail, !detail.isEmpty {
                    Text(detail).font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            .padding(.leading, PigSpacing.m)
            .frame(width: SportSkeletonMetrics.statusWidth, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background(followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
        .sportRecCorner(rec)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(followed ? "Following" : "")
    }

    package init(
        sides: [SportSkeletonSide],
        league: String,
        status: SportSkeletonStatus,
        rec: SportRec? = nil,
        kicker: String? = nil,
        client: APIClient?
    ) {
        self.sides = sides
        self.league = league
        self.status = status
        self.rec = rec
        self.kicker = kicker
        self.client = client
    }
}
