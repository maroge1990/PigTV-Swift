import SwiftUI

// D-43 (1 Nov): what every sport page's content under the banner shares: its type sizes, a list card (a title, a note
// and rows), the "hidden while spoiler-free" note, and a followed name's pink tint and star (rows) or pink outline
// (cards; the star alone on the television). Brand tokens only.

/// The star before a followed name.
struct SportFollowStar: View {
    let followed: Bool
    #if os(tvOS)
    private static let font: Font = .system(size: PigType.caption)
    #else
    private static let font: Font = .caption
    #endif

    var body: some View {
        if followed {
            Image(systemName: "star.fill").font(Self.font).foregroundStyle(Color.pigAccentText)
                .accessibilityLabel("Following")
        }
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

// MARK: The iPhone's sport pages

#if os(iOS)
enum SportPageMetrics {
    static let cardTitle: Font = .headline
    static let note: Font = .caption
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

extension View {
    /// A followed name's row: the pink tint (D-43 point 6).
    func sportFollowedRow(_ followed: Bool) -> some View {
        padding(.horizontal, 8)
            .background(followed ? Color.pigAccent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityValue(followed ? "Following" : "")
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
    static let title: Font = .largeTitle.weight(.heavy)
    static let pill: Font = .subheadline.weight(.semibold)
    static let pillSelected: Font = .subheadline.weight(.heavy)
    static let moduleTitle: Font = .title3.weight(.heavy)
    static let moduleNote: Font = .footnote
    static let status: Font = .footnote.weight(.bold)
    static let titleGap: CGFloat = PigSpacing.l
    static let belowHeader: CGFloat = PigSpacing.xl
    static let sectionGap: CGFloat = PigSpacing.section
    static let gameRow: CGFloat = 60
    static let tourRow: CGFloat = 44
    static let line: CGFloat = 24
    static let rowGap: CGFloat = PigSpacing.m
    static let liveDot: CGFloat = 8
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

    /// Pills from two leagues (round 50, rule 18).
    static let fewestPills = 1

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            titleText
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
    }

    private var titleText: some View {
        Text(title).font(SportB2Metrics.title)
            .lineLimit(1).pigMinimumScale(0.7, size: PigType.pageTitle)
            .fixedSize(horizontal: false, vertical: false)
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

    @ViewBuilder func sportRowButton() -> some View {
        pigPressable()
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
#endif
