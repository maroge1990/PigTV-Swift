import SwiftUI
import PigBase
import PigState
import PlayerUI
import SportCore

// Round 50 (9 Dec 2026, board R50TvF1): Formula 1 in the sport skeleton. The strip: the weekend's sessions (short names,
// never cut: FP1, Quali, Sprint, Race), live as a red dot and "Live" (S1: no LIVE badge), done "Finished" (or its
// result's word), before its start; pressing one does what its tile did (watch live, record before, its recording
// after). The main area, as the board: the latest result (starting grid or race, top ten) beside the drivers' standings
// (top ten), so neither half is empty (S8). The side: the constructors' standings (all eleven), display only.
// Spoiler-free hides every list (one line).

nonisolated enum SportF1SkeletonRules {
    /// M2: the result is hidden by the account, the server's `results.hidden` or the page's spoiler; its words.
    static func resultsHidden(_ page: F1Page, accountHidden: Bool) -> String? {
        if accountHidden { return SportSkeletonFields.hiddenText(nil) }
        if page.results?.hidden == true || page.skeleton.spoiler?.hidden == true {
            return SportSkeletonFields.hiddenText(page.skeleton.spoiler?.reason)
        }
        return nil
    }

    /// M2: the standings: the account's hiding, `standings.hidden` and the page's spoiler hide them; a frozen table
    /// (C-AA) shows with its label.
    static func standings(_ page: F1Page, accountHidden: Bool) -> SportSkeletonFields.TableState {
        page.skeleton.tableState(accountHidden: accountHidden)
    }

    /// 1.11.1 (item 8, Mark): the iPad's landscape side column (Constructors) sat beside the strip, its heading above
    /// "Last race" and "Drivers". The main column's headings start below the strip and `gapAbove`; the side column starts
    /// at the same y, so the three headings are level. Elsewhere (portrait: the side is below the main area; the
    /// Apple TV and the iPhone) no offset.
    static func sideTop(padLandscape: Bool, stripHeight: Double, gapAbove: Double) -> Double {
        padLandscape ? stripHeight + gapAbove : 0
    }

    /// Where the main column's headings start below the column's top (the strip, then `gapAbove`).
    static func mainHeadingTop(stripHeight: Double, gapAbove: Double) -> Double { stripHeight + gapAbove }

    static func periods(_ weekend: F1Weekend, now: Date, spoilerFree: Bool) -> [SportPeriod] {
        let tiles = SportMotorText.tiles(weekend, now: now, spoilerFree: spoilerFree)
        let pick = tiles.firstIndex { $0.state == .live } ?? tiles.firstIndex { $0.state == .next }
            ?? tiles.lastIndex { $0.state == .done } ?? 0
        return tiles.enumerated().map { index, tile in
            let session = weekend.sessions.first { $0.id == tile.id }
            let state: SportPeriod.State = tile.state == .live ? .live : tile.state == .done ? .finished : .upcoming
            return SportPeriod(key: tile.id, label: SportMotorText.shortTitle(tile.title), state: state,
                               start: tile.when.timeIntervalSince1970 * 1000, selected: index == pick, rec: session?.rec)
        }
    }

    /// The results as table lines (place, driver and team colour, team), every row.
    static func grid(_ page: F1Page, followed: [String]) -> [SportTableLine] {
        let wanted = Set(followed.map { $0.lowercased() })
        return (page.results?.rows ?? []).map {
            SportTableLine(id: "\($0.pos)", place: String($0.pos), name: $0.driver, disc: nil, color: $0.teamColor,
                           values: [$0.team ?? ""], followed: wanted.contains($0.driver.lowercased()))
        }
    }

    static func standings(_ rows: [F1StandingRow], followed: [String], limit: Int) -> [SportTableLine] {
        let wanted = Set(followed.map { $0.lowercased() })
        return rows.prefix(limit).map {
            SportTableLine(id: "\($0.pos)-\($0.name)", place: String($0.pos), name: $0.name, color: $0.teamColor,
                           values: [F1PageText.points($0.points)], followed: wanted.contains($0.name.lowercased()))
        }
    }
}

struct SportF1Skeleton: View {
    let page: F1Page
    let weekend: F1Weekend
    let followed: [String]
    let spoilerFree: Bool
    let now: Date
    let press: (F1Session) -> Void
    @FocusState private var focus: SportFocusKey?
    @State private var opened = false
    @Environment(\.sportShape) private var shape
    /// 1.11.1 (item 8): the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        // 1.11.1 (item 8): the Constructors heading level with Last race and Drivers (iPad landscape only).
        let sideTop = SportF1SkeletonRules.sideTop(padLandscape: pad?.landscape == true && shape.isPad,
                                                   stripHeight: SportPadPageLayout.chipHeight,
                                                   gapAbove: Double(SportSkeletonMetrics.gapAbove))
        let periods = SportF1SkeletonRules.periods(weekend, now: now, spoilerFree: spoilerFree)
        let grid = SportF1SkeletonRules.grid(page, followed: followed)
        let title = page.results.map { $0.kind == "grid" ? "Starting grid" : $0.title } ?? "Last race"
        let table = SportF1SkeletonRules.standings(page, accountHidden: spoilerFree)
        let resultsHidden = SportF1SkeletonRules.resultsHidden(page, accountHidden: spoilerFree)
        let note: String? = {
            switch table {
            case .hidden: return nil
            case .frozen(let label): return label
            case .shown: return nil
            }
        }()
        SportSkeletonLayout {
            SportStrip(title: weekend.name, titleInRow: true, periods: periods,
                       selected: periods.first(where: \.selected)?.key, now: now, focus: $focus) { period in
                if let session = weekend.sessions.first(where: { $0.id == period.key }) { press(session) }
            }
            .accessibilityIdentifier("f1.weekend")
            SportTwoColumns {
                VStack(alignment: .leading, spacing: 0) {
                    SportHeadingLine(title: title, identifier: "f1.results.heading")
                    Group {
                        if let resultsHidden {
                            SportSkeletonNote(text: resultsHidden, identifier: "f1.hidden")
                        } else if grid.isEmpty {
                            SportSkeletonNote(text: "No results yet.")
                        } else {
                            SportF1List(rows: Array(grid.prefix(10)))
                        }
                    }
                    .padding(.top, SportSkeletonMetrics.headingGap)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("f1.results")
                }
            } right: {
                VStack(alignment: .leading, spacing: 0) {
                    SportHeadingLine(title: "Drivers", note: note, identifier: "f1.drivers.heading")
                    side(SportF1SkeletonRules.standings(page.standings?.drivers ?? [], followed: followed, limit: 10),
                         id: "f1.standings.drivers")
                }
            }
            .padding(.top, SportSkeletonMetrics.gapAbove)
        } side: {
            SportHeadingLine(title: "Constructors", note: note, identifier: "f1.constructors.heading")
                .padding(.top, CGFloat(sideTop))
            side(SportF1SkeletonRules.standings(page.standings?.constructors ?? [], followed: [], limit: 11),
                 id: "f1.standings.constructors")
        }
        .task(id: weekend.name) {
            guard !opened else { return }
            try? await Task.sleep(for: .milliseconds(250))
            opened = true
            // N4: arrival focus never goes to a chip; F1's lists are display only, so the system's default stands.
            _ = periods
        }
    }

    @ViewBuilder
    private func side(_ rows: [SportTableLine], id: String) -> some View {
        Group {
            if SportF1SkeletonRules.standings(page, accountHidden: spoilerFree) == .hidden {
                SportSkeletonNote(text: spoilerFree ? SportSkeletonFields.hiddenText(nil) : SportSkeletonFields.hiddenText(page.skeleton.spoiler?.reason))
            }
            else if rows.isEmpty { SportSkeletonNote(text: "No standings yet.") }
            else { SportF1List(rows: rows, points: true) }
        }
        .padding(.top, SportSkeletonMetrics.headingGap)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}

/// F1's rows: place, the team's colour bar, name and star, then the team or the points.
struct SportF1List: View {
    let rows: [SportTableLine]
    var points = false

    var body: some View {
        SportSkeletonCard {
            ForEach(Array(rows.enumerated()), id: \.element.id) { offset, row in
                if offset > 0 { SportRowLine() }
                HStack(spacing: PigSpacing.s) {
                    Text(row.place).font(SportSkeletonType.table).foregroundStyle(Color.pigSecondary).pigFigures()
                        .frame(width: SportSkeletonMetrics.badge, alignment: .trailing)
                    Capsule().fill(Color(teamHex: row.color) ?? Color.pigBorder)
                        .frame(width: SportSkeletonMetrics.liveDot / 2, height: SportSkeletonMetrics.tableBadge)
                        .accessibilityHidden(true)
                    Text(row.name).font(SportSkeletonType.table).lineLimit(1).pigMinimumScale(0.85, size: PigType.secondary)
                    if row.followed {
                        Image(systemName: "star.fill").font(SportSkeletonType.detail).foregroundStyle(Color.pigAccentText)
                            .accessibilityLabel("Following")
                    }
                    Spacer(minLength: PigSpacing.xs)
                    Text(row.values.first ?? "").font(points ? SportSkeletonType.table.weight(.heavy) : SportSkeletonType.detail)
                        .foregroundStyle(points ? Color.pigText : Color.pigSecondary).pigFigures().lineLimit(1)
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: SportSkeletonMetrics.tableRow + PigSpacing.xs)
                .background(row.followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
