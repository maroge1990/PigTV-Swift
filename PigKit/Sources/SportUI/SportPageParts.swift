import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// D-43 (1 Nov): what every sport page's content under the banner shares: its type sizes, a list card (a title, a note
// and rows), the "hidden while spoiler-free" note, and a followed name's pink tint and star (rows) or pink outline
// (cards; the star alone on the television). Brand tokens only.

enum SportPageMetrics {
    #if os(tvOS)
    static let cardTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let note: Font = .system(size: PigType.caption)
    static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
    static let rowName: Font = .system(size: PigType.secondary, weight: .semibold)
    static let rowPos: Font = .system(size: PigType.secondary, weight: .bold)
    static let rowDetail: Font = .system(size: PigType.caption)
    static let tileTitle: Font = .system(size: PigType.body, weight: .bold)
    static let tileDetail: Font = .system(size: PigType.caption)
    static let score: Font = .system(size: PigType.body, weight: .heavy)
    static let spacing: CGFloat = PigSpacing.l
    /// B2 (8 Dec): 64 pt between a page's columns ("more room").
    static let gap: CGFloat = 64
    static let radius: CGFloat = 20
    static let row: CGFloat = 40
    static let badge: CGFloat = 28
    static let padding = EdgeInsets(top: 16, leading: 22, bottom: 16, trailing: 22)
    static let tileHeight: CGFloat = 150
    #else
    static let cardTitle: Font = .headline
    static let note: Font = .caption
    static let kicker: Font = .caption2.weight(.bold)
    static let rowName: Font = .subheadline.weight(.semibold)
    static let rowPos: Font = .subheadline.weight(.bold)
    static let rowDetail: Font = .caption
    static let tileTitle: Font = .subheadline.weight(.bold)
    static let tileDetail: Font = .caption
    static let score: Font = .headline.weight(.heavy)
    static let spacing: CGFloat = PigSpacing.l
    static let gap: CGFloat = 32
    static let radius: CGFloat = 16
    static let row: CGFloat = 30
    static let badge: CGFloat = 22
    static let padding = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
    static let tileHeight: CGFloat = 120
    #endif
}

/// A titled card of rows. On tvOS the card is one focus stop (pressing it does `action`, if any), so a page whose lists
/// sit below its buttons still scrolls to them.
struct SportListCard<Content: View>: View {
    let title: String
    var note: String? = nil
    var identifier: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(title).font(SportPageMetrics.cardTitle).lineLimit(1)
                    Spacer(minLength: 8)
                    if let note { Text(note).font(SportPageMetrics.note).foregroundStyle(.secondary).lineLimit(1) }
                }
                content()
            }
            .padding(SportPageMetrics.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: SportPageMetrics.radius, style: .continuous))
        }
        .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: SportPageMetrics.radius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier ?? "sport.list.\(title)")
    }
}

/// "Scores hidden": spoiler-free is on (or the account's choice is not known yet).
struct SportHiddenNote: View {
    let title: String
    var text: String? = nil
    var minHeight: CGFloat = 200

    var body: some View {
        VStack(spacing: PigSpacing.s) {
            Image(systemName: "eye.slash").font(.system(size: PigType.sectionTitle, weight: .semibold)).accessibilityHidden(true)
            if !title.isEmpty { Text(title).font(SportPageMetrics.cardTitle) }
            if let text { Text(text).font(SportPageMetrics.note).multilineTextAlignment(.center).frame(maxWidth: 480) }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A followed name's row: the pink tint (D-43 point 6).
    func sportFollowedRow(_ followed: Bool) -> some View {
        padding(.horizontal, 8)
            .background(followed ? Color.pigAccent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityValue(followed ? "Following" : "")
    }

    /// A followed name's card on touch: the follow tint (S4, D-85; no outline). The television marks it by its star alone
    /// (brand 1.8, #279).
    @ViewBuilder
    func sportFollowedCard(_ followed: Bool, radius: CGFloat = SportPageMetrics.radius) -> some View {
        #if os(tvOS)
        self
        #else
        background {
            if followed {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.pigAccent.opacity(SportSkeletonMetrics.followTint))
                    .accessibilityHidden(true)
            }
        }
        #endif
    }
}

/// The star before a followed name.
package struct SportFollowStar: View {
    package let followed: Bool
    package var body: some View {
        if followed {
            Image(systemName: "star.fill").font(SportPageMetrics.rowDetail).foregroundStyle(Color.pigAccentText)
                .accessibilityLabel("Following")
        }
    }

    package init(followed: Bool) {
        self.followed = followed
    }
}

/// A game or event's Watch and Record through its C-R card (C-R's card actions, #204's record choice), else its own
/// channels as a C-I event.
@MainActor
enum SportCardActions {
    /// `cardID` (#347): the page item's own front card id, for an item the front page no longer has (`card` nil): its
    /// recording's game, and once `finished` the recording it plays.
    static func select(card: SportsGame?, event: SportEvent?, app: AppModel, presenter: SportPresenter?,
                       cardID: String? = nil, finished: Bool = false) {
        switch route(card: card, event: event, cardID: cardID, finished: finished) {
        case .recording(let game):
            SportGamePress.playFinished(gameId: game, app: app)
            return
        case .card(let card):
            SportGamePress.select(card, app: app, presenter: presenter)
            return
        case .event:
            break
        }
        // #345: the cards' one rule (`SportCardRules`): Watch while it airs, the record page before, else nothing.
        guard let event else { return }
        switch SportCardRules.select(event, now: Date()) {
        case .watch:
            // The best of its channels on air now (#345 review: not the best channel when that one is not airing it).
            guard let live = SportCardRules.playable(event, now: Date()) else { return }
            if let presenter { presenter.play(live) } else { app.playSportEvent(live, origin: SportFrontView.origin) }
        case .record: app.record(event, game: card, card: cardID)
        case .recordWhenListed, .playRecording, .playRecordingFromStart, .none: break
        }
    }

    nonisolated enum Route: Equatable, Sendable { case recording(String?), card(SportsGame), event }

    /// Which rule a press follows (pure, `SportPageCardTests`). #347 (Codex review of 320): a finished page item plays
    /// its recording (by its own card id, else its front card's) first, whatever a front card cached earlier says: a stale
    /// live card would otherwise play its channel, which now shows the result. A card with no channel yet while the
    /// page's own event has one (a fixture, #345 review): the event decides, the card's game kept for the recording.
    nonisolated static func route(card: SportsGame?, event: SportEvent?, cardID: String?, finished: Bool) -> Route {
        if finished { return .recording(cardID ?? card?.id) }
        if let card, !SportCardRules.usesPageEvent(card: card, event: event) { return .card(card) }
        return .event
    }
}

// D-44 (Apple 142): a sport page's panels side by side where there is room (the Apple TV, an iPad in landscape), stacked
// where there is not (an iPad in portrait, the iPhone's league page, #177), so nothing runs off the page.
private struct SportNarrowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The sport page is too narrow for its panels side by side.
    var sportNarrow: Bool {
        get { self[SportNarrowKey.self] }
        set { self[SportNarrowKey.self] = newValue }
    }
}

enum SportColumns {
    /// Below this width (pt) a sport page stacks its panels (an iPad 13" in portrait is 1032 pt).
    static let narrowBelow: CGFloat = 1100

    /// Side by side, top-aligned; stacked when narrow.
    static func layout(narrow: Bool, spacing: CGFloat) -> AnyLayout {
        narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
    }
}

extension View {
    /// A side panel's fixed width beside the main one; the full width when stacked.
    func sportSideWidth(_ width: CGFloat, narrow: Bool) -> some View {
        frame(width: narrow ? nil : width).frame(maxWidth: narrow ? .infinity : nil, alignment: .topLeading)
    }
}

// #192 (Codex batch 7b, high, Apple 143): the sport page's own spoiler decision (the account's preference, unknown
// counting as on, OR the C-R answer's `spoilerFree`). Every league panel ORs it with its own preference, so a page whose
// header reads "Scores hidden" never shows a score, result or standing below it, nor reads one out.
private struct SportHidesSpoilersKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var sportHidesSpoilers: Bool {
        get { self[SportHidesSpoilersKey.self] }
        set { self[SportHidesSpoilersKey.self] = newValue }
    }
}

// MARK: B2 (8 Dec 2026, Mark's agreed sport pages)

// B2: no banner. A sport page opens with the sport's title and its leagues as pills beside it (the selected one tinted,
// bolder; no selection bar), 48 pt of room, then the selected league's D-43 module laid out with more room: games as
// two-line rows (98 pt on the television) in a card of rows, tables of 48 pt rows, a cricket tour of 60 pt rows, 64 pt
// between columns. A followed team's row: a light tint and a small star. One screen on the television and an iPad in
// landscape; an iPad in portrait stacks the columns; the iPhone scrolls.

enum SportB2Metrics {
    #if os(tvOS)
    static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
    static let pill: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let pillSelected: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let moduleTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let moduleNote: Font = .system(size: PigType.caption)
    static let rowName: Font = .system(size: PigType.body, weight: .semibold)
    static let rowScore: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let status: Font = .system(size: PigType.caption, weight: .bold)
    static let statusDetail: Font = .system(size: PigType.caption)
    static let tableHead: Font = .system(size: PigType.caption)
    /// Between the title and the first pill.
    static let titleGap: CGFloat = PigSpacing.xl
    /// 48 pt between the league pills and the module.
    static let belowHeader: CGFloat = PigSpacing.section
    /// 52 pt above a module's second section (cricket's Also today).
    static let sectionGap: CGFloat = 52
    static let gameRow: CGFloat = 116
    static let tableRow: CGFloat = 48
    static let tourRow: CGFloat = 60
    /// One side's line in a game row.
    static let line: CGFloat = 32
    static let badge: CGFloat = 30
    static let statusWidth: CGFloat = 150
    /// Between the two columns of game rows.
    static let rowGap: CGFloat = PigSpacing.m
    static let liveDot: CGFloat = 10
    #else
    static let title: Font = .largeTitle.weight(.heavy)
    static let pill: Font = .subheadline.weight(.semibold)
    static let pillSelected: Font = .subheadline.weight(.heavy)
    static let moduleTitle: Font = .title3.weight(.heavy)
    static let moduleNote: Font = .footnote
    static let rowName: Font = .callout.weight(.semibold)
    static let rowScore: Font = .callout.weight(.heavy)
    static let status: Font = .footnote.weight(.bold)
    static let statusDetail: Font = .footnote
    static let tableHead: Font = .caption
    static let titleGap: CGFloat = PigSpacing.l
    static let belowHeader: CGFloat = PigSpacing.xl
    static let sectionGap: CGFloat = PigSpacing.section
    static let gameRow: CGFloat = 60
    static let tableRow: CGFloat = 34
    static let tourRow: CGFloat = 44
    static let line: CGFloat = 24
    static let badge: CGFloat = 22
    static let statusWidth: CGFloat = 96
    static let rowGap: CGFloat = PigSpacing.m
    static let liveDot: CGFloat = 8
    #endif
    /// The light tint on a followed team's row.
    static let followedTint: Double = 0.10
}

/// The page's layout choices. Pure (tests `SportPageTests`).
nonisolated enum SportPageLayout {
    /// Game rows split into `columns` columns, top to bottom then the next column (the first columns take the extra).
    static func split<T>(_ items: [T], columns: Int) -> [[T]] {
        guard columns > 1, items.count > 1 else { return items.isEmpty ? [] : [items] }
        let per = (items.count + columns - 1) / columns
        return stride(from: 0, to: items.count, by: per).map { Array(items[$0..<min($0 + per, items.count)]) }
    }

    /// A table's first `limit` rows and, when a followed team is further down, its row after them, each with its place.
    static func topRows(_ rows: [FixtureLeague.Row], limit: Int = 10) -> [(place: Int, row: FixtureLeague.Row)] {
        let placed = rows.enumerated().map { (place: $0.element.rank ?? $0.offset + 1, row: $0.element) }
        return Array(placed.prefix(limit)) + placed.dropFirst(limit).filter { $0.row.followed }
    }
}

/// B2: the sport's title and its leagues as pills (Apple TV and iPad: beside the title; iPhone: under it, scrolling
/// sideways). The selected pill is tinted and bolder; a league playing now has the live dot.
struct SportPageHeader: View {
    let title: String
    let pills: [SportPageRules.Pill]
    let selected: String?
    var focus: FocusState<String?>.Binding
    let onSelect: (String) -> Void
    /// Round 50 (rule 51), touch: the full-list screen's back control, a rose chevron in the margin and the title.
    var back: (() -> Void)? = nil
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var stacked: Bool { sizeClass == .compact }
    /// 1.8.0 C1: the iPad page's title line (nil elsewhere).
    @Environment(\.sportPadPage) private var pad
    #else
    private let stacked = false
    private let pad: SportPadPageLayout? = nil
    #endif

    /// Round 50 (rule 18, skeleton step 2): the Apple TV shows a sport's one league as its one pill; touch, from two.
    #if os(tvOS)
    static let fewestPills = 0
    #else
    static let fewestPills = 1
    #endif

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: PigSpacing.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: SportB2Metrics.titleGap))
        layout {
            if let back {
                Button(action: back) {
                    // TestFlight 504: the chevron sits before the title, inside the page's margin; drawn 36 pt into a
                    // 24 pt margin it fell off the iPad's screen and the full list had no back control to see.
                    HStack(spacing: PigSpacing.s) {
                        Image(systemName: "chevron.left").font(SportB2Metrics.pill.weight(.bold))
                            .foregroundStyle(Color.pigAccentText)
                            .accessibilityHidden(true)
                        titleText
                    }
                    .pigTouchTarget(alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back, \(title)")
                .accessibilityIdentifier("sport.list.back")
            } else {
                titleText
            }
            if pills.count > Self.fewestPills {
                ScrollView(.horizontal) {
                    HStack(spacing: PigSpacing.s) {
                        ForEach(Array(pills.enumerated()), id: \.element.league) { index, pill in
                            pillButton(pill, index: index)
                        }
                    }
                    .padding(.vertical, PigSpacing.xs)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .tvFocusSection()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
        // 1.8.0 C1: the title and the pills (36 pt) on one 36 pt line.
        .frame(height: pad == nil ? nil : CGFloat(SportPadPageLayout.titleLine))
        #endif
    }

    private var titleText: some View {
        Text(title).font(pad == nil ? SportB2Metrics.title : Font.system(size: CGFloat(SportPadPageLayout.titleSize), weight: .heavy))
            .lineLimit(1).pigMinimumScale(0.7, size: PigType.pageTitle)
            .fixedSize(horizontal: !stacked, vertical: false)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("sport.page.title")
    }

    private func pillButton(_ pill: SportPageRules.Pill, index: Int) -> some View {
        let on = pill.league == selected
        return Button { onSelect(pill.league) } label: {
            HStack(spacing: PigSpacing.s) {
                // Round 50 (Mark): the live dot leads the name ("● PGA Tour"), as on the strip's chips.
                if pill.live {
                    Circle().fill(Color.pigDanger).frame(width: SportB2Metrics.liveDot, height: SportB2Metrics.liveDot)
                        .accessibilityHidden(true)
                }
                Text(pill.title).font(on ? SportB2Metrics.pillSelected : SportB2Metrics.pill).lineLimit(1)
                    .foregroundStyle(on ? Color.pigText : Color.secondary)
            }
            .padding(.horizontal, PigSpacing.s)
            #if os(iOS)
            // 1.8.0 C1: a 36 pt pill (the style's 8 pt above and below a 20 pt line).
            .frame(height: pad == nil ? nil : CGFloat(SportPadPageLayout.pillHeight - 2 * 8))
            #endif
        }
        .buttonStyle(GuideFilterStyle(selected: on))
        .focused(focus, equals: pill.league)
        .accessibilityLabel(pill.live ? "\(pill.title), live" : pill.title)
        .accessibilityValue(on ? "Selected" : "")
        .accessibilityIdentifier("sport.page.pill.\(index)")
    }
}

/// B2: a module's title, with a quiet note after it ("Matchweek 15", "New Zealand tour  3 Tests · 3 ODIs").
struct SportModuleTitle: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(title).font(SportB2Metrics.moduleTitle).lineLimit(1).accessibilityAddTraits(.isHeader)
            if let note, !note.isEmpty {
                Text(note).font(SportB2Metrics.moduleNote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// One side of a game row.
struct SportRowSide {
    var name: String
    var logo: String?
    /// Nil before the start or when scores are hidden (the caller's rule).
    var score: String?
    var followed: Bool
    /// The team's record ("5-3"), when the page has one.
    var record: String? = nil
    /// A page's own fallback disc (the NFL's colour and abbreviation).
    var disc: (text: String, color: String?)? = nil
}

/// A game row's short status: "FT", "62′" (live), "11:30 pm", with a second line (the channel, the competition's code).
nonisolated struct SportRowStatus: Equatable, Sendable {
    var text: String
    var live = false
    /// Over: drawn quieter.
    var dim = false
    var detail: String? = nil
}

/// B2: a game as a row: its two sides on two lines (badge, name, score), a thin line, then the short status. A followed
/// team's row has the light tint and the star after its name.
struct SportGameRowLabel: View {
    let sides: [SportRowSide]
    let league: String
    let status: SportRowStatus
    let client: APIClient?

    var body: some View {
        let followed = sides.contains { $0.followed }
        HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                    HStack(spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.logo, league: league, client: client, size: SportB2Metrics.badge,
                                   disc: side.disc, ground: .raised)
                        Text(side.name).font(SportB2Metrics.rowName).lineLimit(1).pigMinimumScale(0.85, size: PigType.body)
                        SportFollowStar(followed: side.followed)
                        if let record = side.record {
                            Text(record).font(SportB2Metrics.statusDetail).foregroundStyle(.secondary).lineLimit(1)
                                .layoutPriority(-1)
                        }
                        Spacer(minLength: PigSpacing.xs)
                        // #228: a score is always drawn whole; the name gives way.
                        if let score = side.score {
                            Text(score).font(SportB2Metrics.rowScore).pigFigures().fixedSize().layoutPriority(1)
                        }
                    }
                    .frame(minHeight: SportB2Metrics.line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    if status.live {
                        Circle().fill(Color.pigDanger).frame(width: SportB2Metrics.liveDot, height: SportB2Metrics.liveDot)
                            .accessibilityHidden(true)
                    }
                    Text(status.text).font(SportB2Metrics.status).pigFigures().lineLimit(1)
                        .foregroundStyle(status.dim ? Color.secondary : Color.pigText)
                }
                if let detail = status.detail, !detail.isEmpty {
                    Text(detail).font(SportB2Metrics.statusDetail).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.leading, PigSpacing.m)
            .frame(width: SportB2Metrics.statusWidth, alignment: .leading)
            .overlay(alignment: .leading) { Rectangle().fill(Color.pigBorder).frame(width: 1).accessibilityHidden(true) }
        }
        .padding(.horizontal, PigSpacing.l)
        .frame(maxWidth: .infinity, minHeight: SportB2Metrics.gameRow, alignment: .leading)
        .background(followed ? Color.pigAccent.opacity(SportB2Metrics.followedTint) : .clear,
                    in: RoundedRectangle(cornerRadius: SportPageMetrics.radius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityValue(followed ? "Following" : "")
    }
}

/// B2: a card of rows (the rows draw their own dividers).
struct SportRowsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: SportPageMetrics.radius, style: .continuous))
    }
}

/// B2: a table: its title above, then a card of its column heads and rows. On tvOS the card is one focus stop (as
/// `SportListCard`), so a table below the others is still reached.
struct SportTableCard<Content: View>: View {
    let title: String
    var note: String? = nil
    let identifier: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            SportModuleTitle(title: title, note: note)
            Button {} label: {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: SportPageMetrics.radius, style: .continuous))
            }
            .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: SportPageMetrics.radius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// A11: a sport row's focus shape: the radius of the card it sits in.
enum SportRowFocus {
    static let radius: CGFloat = PigRadius.card
}

extension View {
    /// B2: a row inside a card of rows: nothing at rest; focused, the shared lift, ring and fill (tvOS); pressed (touch).
    /// Codex round 2 M7: a row that only shows something (a tennis match, a bout, a golfer): focusable on the Apple TV,
    /// never a button with nothing to do.
    /// A11 (Apple TV): rows sit in cards that clip to `PigRadius.card` (`SportSkeletonCard`, `SportSideTable`), which cut
    /// the ring drawn outside a 20 pt row shape (and the lift) into a different shape from the row. The ring now lies on
    /// the row's own frame at the card's radius, with no scale, so nothing of it is clipped.
    func sportDisplayRow() -> some View {
        modifier(PigDisplayRow(cornerRadius: SportRowFocus.radius, ringInside: true))
    }

    /// A display row only when `on` (a table that scrolls).
    @ViewBuilder func sportDisplayRow(_ on: Bool) -> some View {
        if on { sportDisplayRow() } else { self }
    }

    @ViewBuilder func sportRowButton() -> some View {
        #if os(tvOS)
        buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: SportRowFocus.radius, lift: .cell, ringInside: true))
        #else
        pigPressable()
        #endif
    }
}

/// B2 (off-season): a league with nothing in the guide says what belongs here and when it returns, with one way on:
/// See all sports, back to the Sport front page. No last season's results (Mark: no how-a-season-ended context).
struct SportOffSeason: View {
    let browse: BrowseModel
    let label: String
    /// The next game's start (ms), when the answer knows it.
    var next: Double? = nil
    let now: Date
    var identifier = "sport.page.offSeason"

    var body: some View {
        PigEmptyState(title: PageWords.offSeasonTitle(label),
                      text: PageWords.offSeasonText(next: next.map { SportFrontText.when(SportFrontText.date($0), now: now) }),
                      action: PigStateAction(label: PageWords.seeAllSports, prominent: false) { browse.sportNavigation.showFront() },
                      identifier: identifier)
    }
}
