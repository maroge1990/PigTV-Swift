import SwiftUI

// Round 50 (9 Dec 2026): the sport pages' shared skeleton views (rules: SportSkeletonModels.swift). The strip heading
// and its five equal chips, a heading line, a game row of the platform's height (116 pt on the Apple TV, 92 on iPad)
// with its 196 pt status column, a one-line list row, an "All N … ›" row, a side table of 36 pt rows, the rose recording
// mark, and the page's loading layout. The Apple TV draws its sport pages from them (round 50, phase 2); the iPad and
// the iPhone take them in phase 3. Only focus draws a ring (S7): selection is a tint, follow a tint and a star, live a
// red dot and red status (S1), a recording a rose mark on a dark disc (rule 14).

/// What can hold focus on a skeleton page: a strip chip, a row, an "All N ›" row or a side control.
nonisolated enum SportFocusKey: Hashable, Sendable {
    case chip(String)
    case row(String)
    case more(String)
    case side(String)
}

enum SportSkeletonType {
    #if os(tvOS)
    static let heading: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let note: Font = .system(size: PigType.caption)
    static let chipTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let chipStatus: Font = .system(size: PigType.caption)
    static let name: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let score: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let status: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let detail: Font = .system(size: PigType.caption)
    static let kicker: Font = .system(size: PigType.caption)
    static let table: Font = .system(size: PigType.secondary, weight: .semibold)
    static let tableHead: Font = .system(size: PigType.caption)
    static let more: Font = .system(size: PigType.cardTitle, weight: .semibold)
    #else
    static let heading: Font = .title3.weight(.heavy)
    static let note: Font = .subheadline
    static let chipTitle: Font = .headline.weight(.heavy)
    static let chipStatus: Font = .subheadline
    static let name: Font = .body.weight(.semibold)
    static let score: Font = .body.weight(.heavy)
    static let status: Font = .body.weight(.semibold)
    static let detail: Font = .subheadline
    static let kicker: Font = .subheadline
    static let table: Font = .subheadline.weight(.semibold)
    static let tableHead: Font = .subheadline
    static let more: Font = .body.weight(.semibold)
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
    @ViewBuilder func sportRecCorner(_ rec: SportRec?) -> some View {
        overlay(alignment: .topTrailing) {
            if let rec { SportRecMark(rec: rec).padding(SportSkeletonMetrics.recInset) }
        }
    }
}

// MARK: Headings

/// A heading line: its bold title and a grey note after it ("Week 15  1 live · 3 finished · 6 to come").
struct SportHeadingLine: View {
    let title: String
    var note: String? = nil
    var identifier: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(title).font(SportSkeletonType.heading).lineLimit(1).fixedSize()
                .accessibilityAddTraits(.isHeader)
            if let note, !note.isEmpty {
                Text(note).font(SportSkeletonType.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
            }
        }
        .frame(height: SportSkeletonMetrics.headingHeight, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier ?? "sport.heading")
    }
}

// MARK: The strip

/// The strip: its heading (the event or league and a grey detail), then up to five equal chips. Selecting one calls
/// `onSelect` with its key.
struct SportStrip: View {
    let title: String
    var detail: String? = nil
    let periods: [SportPeriod]
    let selected: String?
    let now: Date
    var focus: FocusState<SportFocusKey?>.Binding
    let onSelect: (SportPeriod) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
            SportHeadingLine(title: title, note: detail, identifier: "sport.strip.heading")
            HStack(spacing: SportSkeletonMetrics.chipGap) {
                ForEach(periods) { period in
                    SportStripChip(period: period, selected: period.key == selected, now: now) { onSelect(period) }
                        .focused(focus, equals: .chip(period.key))
                }
            }
            .frame(height: SportSkeletonMetrics.chipHeight)
            .tvFocusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.strip")
    }
}

/// A strip chip: its label, then its status ("Finished", "● 1 live" red, "Sat 19 Dec"); selected, the rose tint; a
/// recording, the mark inside its corner.
struct SportStripChip: View {
    let period: SportPeriod
    let selected: Bool
    let now: Date
    let action: () -> Void

    var body: some View {
        let status = SportSkeletonText.chipStatus(period, now: now)
        Button(action: action) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(period.label).font(SportSkeletonType.chipTitle).lineLimit(2).pigMinimumScale(0.75, size: PigType.cardTitle)
                HStack(spacing: PigSpacing.xs) {
                    if status.live { SportLiveDot() }
                    Text(status.text).font(SportSkeletonType.chipStatus).lineLimit(1)
                        .foregroundStyle(status.live ? Color.pigDanger : Color.pigSecondary)
                }
            }
            .padding(.horizontal, SportSkeletonMetrics.rowInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(selected ? Color.pigSelection : Color.pigRaised,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .sportRecCorner(period.rec)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card, lift: .control))
        .accessibilityLabel("\(period.label), \(status.text)")
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityIdentifier("sport.strip.chip.\(period.key)")
    }
}

/// The live dot (S1: red only means live).
struct SportLiveDot: View {
    var body: some View {
        Circle().fill(Color.pigDanger).frame(width: SportSkeletonMetrics.liveDot, height: SportSkeletonMetrics.liveDot)
            .accessibilityHidden(true)
    }
}

// MARK: Rows

/// One side of a two-line row.
struct SportSkeletonSide {
    var name: String
    var logo: String? = nil
    var disc: (text: String, color: String?)? = nil
    /// The score as drawn ("2", "6 3", "–" hidden); nil for none (to come, or missing).
    var score: String? = nil
    var followed = false
    /// A finished game's loser: dimmed (rule 5, 52).
    var dimmed = false
    /// UFC's winner (no score): a rose tick before the name (rule 5).
    var tick = false
    /// Draw a badge (team sports).
    var badge = true
}

/// A row's status column: the status (white; red with the dot live; grey "Finished") and a grey detail.
nonisolated struct SportSkeletonStatus: Equatable, Sendable {
    enum Tone: Equatable, Sendable { case live, finished, upcoming }
    var text: String
    var tone: Tone
    var detail: String? = nil
}

/// Rule 3 for a fixture game: live, its clock in red ("62′", "Q2 4:51") and its channel; finished, "Finished" and its
/// day; postponed or cancelled, the word and its day; before, its start (rule 17) and its channel.
nonisolated enum SportSkeletonRowText {
    static func status(_ game: FixtureLeague.Game, now: Date, channel: String?, hidden: Bool,
                       calendar: Calendar = .current) -> SportSkeletonStatus {
        if game.ongoing {
            return SportSkeletonStatus(text: hidden ? "Live" : (game.detail ?? "Live"), tone: .live, detail: game.situation ?? channel)
        }
        switch game.status {
        case "done":
            return SportSkeletonStatus(text: "Finished", tone: .finished, detail: SportSkeletonText.day(game.start, now: now, calendar: calendar))
        case "postponed", "cancelled":
            return SportSkeletonStatus(text: game.status == "postponed" ? "Postponed" : "Cancelled", tone: .finished,
                                       detail: SportSkeletonText.day(game.start, now: now, calendar: calendar))
        default:
            return SportSkeletonStatus(text: SportSkeletonText.when(game.start, now: now, calendar: calendar), tone: .upcoming,
                                       detail: channel)
        }
    }

    /// The scores as drawn: hidden, "–" for a game under way or over (rule 6); missing (the scores feed is down) or to
    /// come, none (blank, never "–"); else each side's.
    static func scores(_ game: FixtureLeague.Game, hidden: Bool, missing: Bool) -> (String?, String?) {
        let played = game.ongoing || game.status == "done"
        if missing || !played { return (nil, nil) }
        if hidden { return ("–", "–") }
        return (game.home.score, game.away.score)
    }

    /// Which side lost a finished game (by score), for dimming; nil while live, level or unknown (rule 52).
    static func loser(_ game: FixtureLeague.Game, hidden: Bool) -> Int? {
        guard game.status == "done", !hidden, let home = game.home.score.flatMap(Double.init),
              let away = game.away.score.flatMap(Double.init), home != away else { return nil }
        return home < away ? 0 : 1
    }
}

/// A two-line row (a game, a match, a bout): each side's badge, name, star and score, a thin line, then the status
/// column. Followed: the light rose tint. A recording: the mark in the corner.
struct SportSkeletonRowLabel: View {
    let sides: [SportSkeletonSide]
    let league: String
    let status: SportSkeletonStatus
    var rec: SportRec? = nil
    /// UFC: the weight class above the names.
    var kicker: String? = nil
    let client: APIClient?

    var body: some View {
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
                                       size: SportSkeletonMetrics.badge, disc: side.disc)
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
                        .foregroundStyle(status.tone == .live ? Color.pigDanger : status.tone == .finished ? Color.pigSecondary : Color.pigText)
                }
                if let detail = status.detail, !detail.isEmpty {
                    Text(detail).font(SportSkeletonType.detail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            .padding(.leading, PigSpacing.m)
            .frame(width: SportSkeletonMetrics.statusWidth, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: SportSkeletonMetrics.gameRow, maxHeight: SportSkeletonMetrics.gameRow)
        .background(followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
        .sportRecCorner(rec)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(followed ? "Following" : "")
    }
}

/// The "All N … ›" row (rule 8): one row slot, quiet words and a chevron.
struct SportMoreRowLabel: View {
    let text: String
    var height: CGFloat = SportSkeletonMetrics.gameRow

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Text(text).font(SportSkeletonType.more).foregroundStyle(Color.pigText.opacity(0.85)).lineLimit(1)
            Spacer(minLength: PigSpacing.s)
            Image(systemName: "chevron.right").font(SportSkeletonType.detail.weight(.bold)).foregroundStyle(Color.pigSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, SportSkeletonMetrics.rowInset)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .contentShape(Rectangle())
    }
}

/// A card of equal rows with thin lines between them (the rows draw themselves).
struct SportSkeletonCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }
}

/// The thin line between two rows of a card.
struct SportRowLine: View {
    var body: some View { Rectangle().fill(Color.pigBorder.opacity(0.6)).frame(height: 1).accessibilityHidden(true) }
}

// MARK: Side tables

/// A side table's row (rule 9, 10): place, badge, name and star, values (the last bold), a followed row tinted.
nonisolated struct SportTableLine: Equatable, Sendable {
    var id: String
    var place: String
    var name: String
    var logo: String? = nil
    var disc: String? = nil
    var color: String? = nil
    var values: [String]
    var followed = false
}

/// A side table: its column heads and rows of `tableRow` points, display only (rule 27); an optional footer row.
struct SportSideTable: View {
    let columns: [String]
    let rows: [SportTableLine]
    let league: String
    let client: APIClient?
    var valueWidth: CGFloat = 64
    var badges = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: PigSpacing.s) {
                Text("#").frame(width: SportSkeletonMetrics.badge, alignment: .trailing)
                Text("Team").padding(.leading, PigSpacing.xs)
                Spacer(minLength: PigSpacing.xs)
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    Text(column).lineLimit(1).frame(width: valueWidth, alignment: .trailing)
                }
            }
            .font(SportSkeletonType.tableHead).foregroundStyle(Color.pigSecondary)
            .padding(.horizontal, SportSkeletonMetrics.rowInset)
            .frame(height: SportSkeletonMetrics.tableRow)
            .accessibilityHidden(true)
            ForEach(rows, id: \.id) { row in
                HStack(spacing: PigSpacing.s) {
                    Text(row.place).font(SportSkeletonType.table).foregroundStyle(Color.pigSecondary).pigFigures()
                        .frame(width: SportSkeletonMetrics.badge, alignment: .trailing)
                    if badges {
                        SportBadge(name: row.name, logo: row.logo, league: league, client: client, size: SportSkeletonMetrics.tableBadge,
                                   disc: row.disc.map { (text: $0, color: row.color) })
                    }
                    Text(row.name).font(SportSkeletonType.table).lineLimit(1).pigMinimumScale(0.85, size: PigType.secondary)
                    if row.followed {
                        Image(systemName: "star.fill").font(SportSkeletonType.detail).foregroundStyle(Color.pigAccentText)
                            .accessibilityLabel("Following")
                    }
                    Spacer(minLength: PigSpacing.xs)
                    ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                        Text(value).font(index == row.values.count - 1 ? SportSkeletonType.table.weight(.heavy) : SportSkeletonType.table)
                            .pigFigures().lineLimit(1).frame(width: valueWidth, alignment: .trailing)
                    }
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: SportSkeletonMetrics.tableRow)
                .background(row.followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
                .accessibilityElement(children: .combine)
                .accessibilityValue(row.followed ? "Following" : "")
            }
        }
        .padding(.vertical, PigSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }
}

// MARK: The whole page

/// The skeleton's two regions on wide shapes: the main column (the strip, then the main area) and the side column
/// beside it, both from the strip heading's line; nothing scrolls on the Apple TV.
struct SportSkeletonLayout<Main: View, Side: View>: View {
    @ViewBuilder let main: () -> Main
    @ViewBuilder let side: () -> Side

    var body: some View {
        HStack(alignment: .top, spacing: SportSkeletonMetrics.gutter) {
            VStack(alignment: .leading, spacing: 0) { main() }
                .frame(width: SportSkeletonMetrics.mainWidth, alignment: .topLeading)
                .tvFocusSection()
            VStack(alignment: .leading, spacing: 0) { side() }
                .frame(width: SportSkeletonMetrics.sideWidth, alignment: .topLeading)
                .tvFocusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Two main columns of equal rows side by side.
struct SportTwoColumns<Left: View, Right: View>: View {
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        HStack(alignment: .top, spacing: SportSkeletonMetrics.columnGap) {
            VStack(alignment: .leading, spacing: 0) { left() }.frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 0) { right() }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// A one-line note in the main area (off-season, scores missing): grey words, no card.
struct SportSkeletonNote: View {
    let text: String
    var identifier = "sport.skeleton.note"

    var body: some View {
        Text(text).font(SportSkeletonType.status).foregroundStyle(Color.pigSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: SportSkeletonMetrics.listRow)
            .accessibilityIdentifier(identifier)
    }
}

/// Round 50 §3: a sport page while its league loads: the title and pills stay real (the page draws them); the strip
/// heading, the chips, two columns of rows and the side card are pulsing blocks of their final sizes. No spinner.
struct SportSkeletonPlaceholder: View {
    var chips = SportSkeletonMetrics.chips

    var body: some View {
        PigLoadingPage(identifier: "sport.league.loading") {
            SportSkeletonLayout {
                PigPlaceholderBar(width: 420, height: PigPlaceholderMetrics.title)
                    .frame(height: SportSkeletonMetrics.headingHeight, alignment: .leading)
                HStack(spacing: SportSkeletonMetrics.chipGap) {
                    ForEach(0..<chips, id: \.self) { _ in PigPlaceholderBlock(height: SportSkeletonMetrics.chipHeight) }
                }
                .padding(.top, SportSkeletonMetrics.stripGap)
                PigPlaceholderBar(width: 380, height: PigPlaceholderMetrics.title)
                    .frame(height: SportSkeletonMetrics.headingHeight, alignment: .leading)
                    .padding(.top, SportSkeletonMetrics.gapAbove)
                SportTwoColumns {
                    rows
                } right: {
                    rows
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
            } side: {
                PigPlaceholderBar(width: 260, height: PigPlaceholderMetrics.title)
                    .frame(height: SportSkeletonMetrics.headingHeight, alignment: .leading)
                PigPlaceholderBlock(height: SportSkeletonMetrics.tableRow * 21)
                    .padding(.top, SportSkeletonMetrics.stripGap)
            }
        }
    }

    private var rows: some View {
        PigPlaceholderBlock(height: SportSkeletonMetrics.gameRow * CGFloat(SportSkeletonMetrics.rowsPerColumn))
    }
}
