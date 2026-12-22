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

private struct SportShapeKey: EnvironmentKey {
    #if os(tvOS)
    static let defaultValue = SportShape.tv
    #else
    static let defaultValue = SportShape.padLandscape
    #endif
}

extension EnvironmentValues {
    /// Round 50 phase 3: the skeleton's shape on this screen (SportFrontView sets it on iOS).
    var sportShape: SportShape {
        get { self[SportShapeKey.self] }
        set { self[SportShapeKey.self] = newValue }
    }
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
/// H3: an event page's Watch / Record (tennis, golf, UFC): its C-R card by the event's id, the press
/// (`SportGamePress.select`) and the hold menu's flow. Set by the events page; nil elsewhere.
struct SportEventAction {
    let card: (String) -> SportsGame?
    let select: (SportsGame) -> Void
    let flow: SportRecordFlow
    /// Round 2 H2: the recordings list (for a finished event's recording), and playing one by the event's card id.
    var recordings: () -> [Recording] = { [] }
    var playRecording: (String) -> Void = { _ in }
}

private struct SportEventActionKey: EnvironmentKey { static let defaultValue: SportEventAction? = nil }
extension EnvironmentValues {
    var sportEventAction: SportEventAction? {
        get { self[SportEventActionKey.self] }
        set { self[SportEventActionKey.self] = newValue }
    }
}

/// H3: the event's Watch (on now) or Record (before it), from its C-R card; held: the card's menu (Record, Remind me).
struct SportEventActionButton: View {
    let eventID: String
    /// Round 2 H2: the event page's own state says the event is over.
    var eventDone = false
    let now: Date
    @Environment(\.sportEventAction) private var action

    var body: some View {
        if let action, let choice = SportEventsSkeletonRules.eventAction(card: action.card(eventID), eventID: eventID,
                                                                          eventDone: eventDone, now: now,
                                                                          recordings: action.recordings()) {
            switch choice.press {
            case .card(let card):
                Button(choice.word) { action.select(card) }
                    .buttonStyle(PigPrimaryButtonStyle())
                    .contextMenu { SportCardMenu(flow: action.flow, game: card, event: SportFrontText.event(card)) }
                    .accessibilityIdentifier("sport.event.action")
            case .recording(let id):
                // Over: its recording only, with no hold menu (nothing to record or be reminded of).
                Button(choice.word) { action.playRecording(id) }
                    .buttonStyle(PigPrimaryButtonStyle())
                    .accessibilityLabel("Watch the recording")
                    .accessibilityIdentifier("sport.event.action")
            }
        }
    }
}

struct SportStrip: View {
    let title: String
    var detail: String? = nil
    /// H3: the event the page is about (tennis, golf, UFC), for its Watch / Record beside the title.
    var eventID: String? = nil
    /// Round 2 H2: the event page says the event is over (its recording, never the card's channel).
    var eventDone = false
    /// Round 2 M2: false when the chips only show a status (a Test's days): text, not buttons.
    var chipsAct = true
    /// Round 2 M2 (validation): the keys of the chips that do something (nil: every chip); the others are status text.
    var acting: Set<String>? = nil
    /// 1.8.0 (Mark, 14 Dec, F1 option A): on the iPad the title (the race weekend's name) is a 12 pt line at the left of
    /// the strip's row, so the strip still sits 12 below the page's title. Elsewhere the strip's heading as before.
    var titleInRow = false
    let periods: [SportPeriod]
    let selected: String?
    let now: Date
    var focus: FocusState<SportFocusKey?>.Binding
    let onSelect: (SportPeriod) -> Void
    @Environment(\.sportShape) private var shape
    /// 1.8.0 C2: the iPad page's strip (nil elsewhere).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
            if pad != nil, shape != .phone {
                // 1.8.0 C2: five equal cells, 48 high, 12 below the title line (no heading above them); an event page
                // keeps its heading for its Watch / Record (H3).
                if let eventID {
                    HStack(alignment: .center, spacing: PigSpacing.s) {
                        SportHeadingLine(title: title, note: detail, identifier: "sport.strip.heading")
                        Spacer(minLength: 0)
                        SportEventActionButton(eventID: eventID, eventDone: eventDone, now: now)
                    }
                }
                HStack(spacing: CGFloat(SportPadPageLayout.gap)) {
                    if titleInRow, eventID == nil, !title.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title).font(.system(size: CGFloat(PadMetrics.minType), weight: .bold)).lineLimit(2)
                            if let detail, !detail.isEmpty {
                                Text(detail).font(.system(size: CGFloat(PadMetrics.minType)))
                                    .foregroundStyle(Color.pigSecondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: CGFloat(SportPadPageLayout.stripTitleWidth), alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("sport.strip.heading")
                    }
                    ForEach(periods) { period in
                        SportStripChip(period: period, selected: period.key == selected, now: now,
                                       acts: chipsAct && acting?.contains(period.key) != false) { onSelect(period) }
                            .focused(focus, equals: .chip(period.key))
                    }
                }
                .frame(height: CGFloat(SportPadPageLayout.chipHeight))
            } else if shape == .phone {
                // The iPhone: the detail under the title (R50Phone*).
                HStack(alignment: .center, spacing: PigSpacing.s) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(SportSkeletonType.heading).lineLimit(1).accessibilityAddTraits(.isHeader)
                        if let detail, !detail.isEmpty {
                            Text(detail).font(SportSkeletonType.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sport.strip.heading")
                    Spacer(minLength: 0)
                    if let eventID { SportEventActionButton(eventID: eventID, eventDone: eventDone, now: now) }
                }
                phoneChips
            } else if titleInRow, eventID == nil, !title.isEmpty {
                // 1.12.0 (item 6, T1): the weekend's name leads the session row in a fixed-width column (no heading line
                // above), so the cells line up across weekends.
                HStack(spacing: SportSkeletonMetrics.chipGap) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(SportSkeletonType.heading).lineLimit(2).accessibilityAddTraits(.isHeader)
                        if let detail, !detail.isEmpty {
                            Text(detail).font(SportSkeletonType.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                    }
                    .frame(width: SportSkeletonMetrics.stripTitleWidth, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sport.strip.heading")
                    ForEach(periods) { period in
                        SportStripChip(period: period, selected: period.key == selected, now: now,
                                       acts: chipsAct && acting?.contains(period.key) != false) { onSelect(period) }
                            .focused(focus, equals: .chip(period.key))
                    }
                }
                .frame(height: SportSkeletonMetrics.chipHeight)
                .tvFocusSection()
            } else {
                HStack(alignment: .center, spacing: PigSpacing.s) {
                    SportHeadingLine(title: title, note: detail, identifier: "sport.strip.heading")
                    Spacer(minLength: 0)
                    if let eventID { SportEventActionButton(eventID: eventID, eventDone: eventDone, now: now) }
                }
                .tvFocusSection()
                HStack(spacing: SportSkeletonMetrics.chipGap) {
                    ForEach(periods) { period in
                        SportStripChip(period: period, selected: period.key == selected, now: now,
                                       acts: chipsAct && acting?.contains(period.key) != false) { onSelect(period) }
                            .focused(focus, equals: .chip(period.key))
                    }
                }
                .frame(height: SportSkeletonMetrics.chipHeight)
                .tvFocusSection()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.strip")
    }

    /// Rules 42, 43: the iPhone's chips scroll sideways, each at least 124 pt and as wide as its label, scrolled so the
    /// selected chip is the last whole one.
    private var phoneChips: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SportSkeletonMetrics.chipGap) {
                    ForEach(periods) { period in
                        SportStripChip(period: period, selected: period.key == selected, now: now, sized: true,
                                       acts: chipsAct && acting?.contains(period.key) != false) { onSelect(period) }
                            .frame(minWidth: SportSkeletonMetrics.statusWidth)
                            .id(period.key)
                    }
                }
                .frame(height: SportSkeletonMetrics.chipHeight)
            }
            .scrollClipDisabled()
            .onAppear { if let selected { reader.scrollTo(selected, anchor: .trailing) } }
            .onChange(of: selected) { _, chosen in
                if let chosen { withAnimation(PigMotion.standard) { reader.scrollTo(chosen, anchor: .trailing) } }
            }
        }
    }
}

/// A strip chip: its label, then its status ("Finished", "● 1 live" red, "Sat 19 Dec"); selected, the rose tint; a
/// recording, the mark inside its corner.
struct SportStripChip: View {
    let period: SportPeriod
    let selected: Bool
    let now: Date
    /// The iPhone: as wide as the label (never cut), not an equal share.
    var sized = false
    /// Round 2 M2: false: a status only (a Test's day), drawn the same but not a button.
    var acts = true
    let action: () -> Void
    /// 1.8.0 C2: the iPad page's 48 pt cell (nil elsewhere).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        let status = SportSkeletonText.chipStatus(period, now: now)
        Group {
            if acts {
                Button(action: action) { face(status) }
                    .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card, lift: .control))
                    .accessibilityValue(selected ? "Selected" : "")
            } else {
                face(status)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .accessibilityLabel("\(period.label), \(status.text)")
        .accessibilityIdentifier("sport.strip.chip.\(period.key)")
    }

    private func face(_ status: SportSkeletonText.ChipStatus) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            // 1.8.0 C2: on the iPad's 48 pt cell, one line of 14 pt heavy over a 12 pt status (A6: never below 12).
            Text(period.label).font(pad == nil ? SportSkeletonType.chipTitle : Self.padTitle).lineLimit(sized || pad != nil ? 1 : 2)
                .fixedSize(horizontal: sized, vertical: false).pigMinimumScale(0.75, size: PigType.cardTitle)
            HStack(spacing: PigSpacing.xs) {
                if status.live { SportLiveDot() }
                Text(status.text).font(pad == nil ? SportSkeletonType.chipStatus : Self.padStatus).lineLimit(1)
                    .foregroundStyle(status.live ? Color.pigLiveText : Color.pigSecondary)
            }
        }
        .padding(.horizontal, SportSkeletonMetrics.rowInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(selected && acts ? Color.pigSelection : Color.pigRaised,
                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .sportRecCorner(period.rec)
        .contentShape(Rectangle())
    }

    static let padTitle: Font = .system(size: PigPadType.label, weight: .heavy)
    static let padStatus: Font = .system(size: CGFloat(PadMetrics.minType))
}

/// The live dot (S1: red only means live).
struct SportLiveDot: View {
    var body: some View {
        Circle().fill(Color.pigLiveText).frame(width: SportSkeletonMetrics.liveDot, height: SportSkeletonMetrics.liveDot)
            .accessibilityHidden(true)
    }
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

/// Rule 3 for a fixture game: live, its clock in red ("62′", "Q2 4:51") and its channel; finished, "Finished" and its
/// day; postponed or cancelled, the word and its day; before, its start (rule 17) and its channel.
nonisolated enum SportSkeletonRowText {
    /// M3: a row's results are hidden by the account's switch, the page's `spoilerFree` or `unknown`, or (`unwatched`)
    /// only when this game is itself unwatched or partly watched: the other games keep their scores.
    static func hidden(_ game: FixtureLeague.Game, accountHidden: Bool, spoiler: SportSkeletonFields.Spoiler?) -> Bool {
        if accountHidden { return true }
        guard let spoiler, spoiler.hidden else { return false }
        if spoiler.reason == "unwatched" { return game.rec == .unwatched || game.rec == .partial }
        return true
    }

    /// Round 2 M8: a game stopped without a result (C-T `done` with detail "Suspended", or the status itself): never
    /// "Finished", no result placeholders, no loser.
    static func suspended(_ game: FixtureLeague.Game) -> Bool {
        game.status == "suspended"
            || (["done", "break", "live"].contains(game.status) && game.detail?.lowercased().hasPrefix("suspend") == true)
    }

    /// Hidden or the scores feed missing: neutral words, no live detail or situation (it would be stale or a spoiler).
    static func status(_ game: FixtureLeague.Game, now: Date, channel: String?, hidden: Bool, missing: Bool = false,
                       calendar: Calendar = .current) -> SportSkeletonStatus {
        if suspended(game) {
            return SportSkeletonStatus(text: "Suspended", tone: .finished, detail: SportSkeletonText.day(game.start, now: now, calendar: calendar))
        }
        if game.ongoing {
            let neutral = hidden || missing
            return SportSkeletonStatus(text: neutral ? "Live" : (game.detail ?? "Live"), tone: .live,
                                       detail: neutral ? channel : game.situation ?? channel)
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
        // M8: suspended: the score when it stopped, if shown and sent; never dashes as if a result were hidden.
        if suspended(game) { return hidden || missing ? (nil, nil) : (game.home.score, game.away.score) }
        let played = game.ongoing || game.status == "done"
        if missing || !played { return (nil, nil) }
        // Hidden, or redacted by the server (a played game without its scores): dashes (M3).
        if hidden || (game.home.score == nil && game.away.score == nil) { return ("–", "–") }
        return (game.home.score ?? "–", game.away.score ?? "–")
    }

    /// Which side lost a finished game (by score), for dimming; nil while live, level or unknown (rule 52).
    static func loser(_ game: FixtureLeague.Game, hidden: Bool) -> Int? {
        guard game.status == "done", !suspended(game), !hidden, let home = game.home.score.flatMap(Double.init),
              let away = game.away.score.flatMap(Double.init), home != away else { return nil }
        return home < away ? 0 : 1
    }
}

extension SportSkeletonRowText {
    /// M8: a game row as VoiceOver reads it: each side with its score when shown, then the status and its detail.
    nonisolated static func spoken(_ game: FixtureLeague.Game, awayFirst: Bool, hidden: Bool, missing: Bool, now: Date, channel: String?,
                       calendar: Calendar = .current) -> String {
        let drawn = Self.scores(game, hidden: hidden, missing: missing)
        let sides = awayFirst ? [(game.away, drawn.1), (game.home, drawn.0)] : [(game.home, drawn.0), (game.away, drawn.1)]
        let state = Self.status(game, now: now, channel: channel, hidden: hidden, missing: missing, calendar: calendar)
        let named = sides.map { side, score in
            guard let score else { return side.name }
            return score == "–" ? "\(side.name), score hidden" : "\(side.name) \(score)"
        }
        return (named + [state.text, state.detail].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: ", ")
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
    var valueWidth: CGFloat = SportSkeletonMetrics.valueWidth
    var badges = true
    /// Round 2 M5: in a table that scrolls, each row takes focus (the remote reaches the last).
    var focusableRows = false
    /// 1.8.0 C4, C5, C7: on the iPad page, the table's fitted columns and row height (`SportPadPageLayout.table`).
    var pad: SportPadPageLayout.Table? = nil
    @Environment(\.sportShape) private var shape
    /// A13: the focused row of a table that scrolls, kept in view.
    @FocusState private var focusedRow: String?
    /// The scroll view around the table (`SportBounded`), nil when it fits.
    @Environment(\.sportScrollTo) private var scrollTo

    /// The row height, type and value widths: the iPad page's fitted ones, else the platform's.
    private var rowHeight: CGFloat { pad.map { CGFloat($0.row) } ?? SportSkeletonMetrics.tableRow }
    private var bodyFont: Font { pad.map { Font.system(size: CGFloat($0.typeSize), weight: .semibold) } ?? SportSkeletonType.table }
    private var headFont: Font { pad.map { Font.system(size: CGFloat($0.headSize)) } ?? SportSkeletonType.tableHead }
    private var badgeSize: CGFloat { pad.map { min(SportSkeletonMetrics.tableBadge, CGFloat($0.row) - 4) } ?? SportSkeletonMetrics.tableBadge }

    /// 1.8.0 C7 (#387: the NFL's Pct cut to "1…", the AFL's % to "13…"): on the iPad each value column as wide as its
    /// longest text needs.
    private func width(_ index: Int) -> CGFloat {
        guard let pad else { return valueWidth }
        let values = rows.map { index < $0.values.count ? $0.values[index] : "" } + [index < columns.count ? columns[index] : ""]
        return CGFloat(SportPadPageLayout.valueWidth(values: values, size: pad.typeSize))
    }

    var body: some View {
        let parts = pad.map { SportSkeletonText.columns(rows, per: max(1, $0.perColumn)) } ?? (shape.splitsSide ? shape.table(rows) : [rows])
        // A13 (Apple TV): in a table that scrolls (`SportBounded`), focus moving down the standings scrolls the focused
        // row into the table's view, so focus never sits on a row below the screen. Codex round 1 (medium): the reader
        // must enclose the scroll view, so it is `SportBounded`'s, handed down as `sportScrollTo`; in a table that fits,
        // there is none and nothing scrolls.
        Group {
            Group {
                if parts.count > 1 {
                    // The iPad in portrait: the side below the main area, its table in two columns (R50IPadPFootball).
                    HStack(alignment: .top, spacing: pad == nil ? SportSkeletonMetrics.columnGap : CGFloat(SportPadPageLayout.gap)) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in card(part) }
                    }
                } else {
                    card(rows)
                }
            }
            .onChange(of: focusedRow) { _, id in
                guard focusableRows, let id, let scrollTo else { return }
                scrollTo(id, SportTableScroll.anchor(id, in: rows.map(\.id)))
            }
        }
    }

    private func card(_ rows: [SportTableLine]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: PigSpacing.s) {
                Text("#").frame(width: SportSkeletonMetrics.badge, alignment: .trailing)
                Text("Team").padding(.leading, PigSpacing.xs)
                Spacer(minLength: PigSpacing.xs)
                ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                    Text(column).lineLimit(1).frame(width: width(index), alignment: .trailing)
                }
            }
            .font(headFont).foregroundStyle(Color.pigSecondary)
            .padding(.horizontal, SportSkeletonMetrics.rowInset)
            .frame(height: rowHeight)
            .accessibilityHidden(true)
            ForEach(rows, id: \.id) { row in
                HStack(spacing: PigSpacing.s) {
                    Text(row.place).font(bodyFont).foregroundStyle(Color.pigSecondary).pigFigures()
                        .frame(width: SportSkeletonMetrics.badge, alignment: .trailing)
                    if badges {
                        SportBadge(name: row.name, logo: row.logo, league: league, client: client, size: badgeSize,
                                   disc: row.disc.map { (text: $0, color: row.color) }, ground: .raised)
                    }
                    Text(row.name).font(bodyFont).lineLimit(1).pigMinimumScale(0.85, size: PigType.secondary)
                    if row.followed {
                        Image(systemName: "star.fill").font(SportSkeletonType.detail).foregroundStyle(Color.pigAccentText)
                            .accessibilityLabel("Following")
                    }
                    Spacer(minLength: PigSpacing.xs)
                    ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                        Text(value).font(index == row.values.count - 1 ? bodyFont.weight(.heavy) : bodyFont)
                            .pigFigures().lineLimit(1).frame(width: width(index), alignment: .trailing)
                    }
                }
                .padding(.horizontal, SportSkeletonMetrics.rowInset)
                .frame(height: rowHeight)
                .background(row.followed ? Color.pigAccent.opacity(SportSkeletonMetrics.followTint) : .clear)
                .accessibilityElement(children: .combine)
                .accessibilityValue(row.followed ? "Following" : "")
                .sportDisplayRow(focusableRows)
                .focused($focusedRow, equals: row.id)
                .id(row.id)
                .accessibilityIdentifier("sport.table.row.\(row.id)")
            }
        }
        .padding(.vertical, PigSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }
}

/// A13: where a scrolling table puts its focused row: the first row at the top, the last at the bottom, any other in
/// the middle (its neighbours in view either side, so the next press never lands on a row out of sight); nil for an id
/// the table does not hold. Pure.
nonisolated enum SportTableScroll {
    static func anchor(_ id: String, in ids: [String]) -> UnitPoint? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        if index == 0 { return .top }
        if index == ids.count - 1 { return .bottom }
        return .center
    }
}

// MARK: The whole page

/// The skeleton's two regions on wide shapes: the main column (the strip, then the main area) and the side column
/// beside it, both from the strip heading's line; nothing scrolls on the Apple TV.
struct SportSkeletonLayout<Main: View, Side: View>: View {
    @ViewBuilder let main: () -> Main
    @ViewBuilder let side: () -> Side
    @Environment(\.sportShape) private var shape
    /// 1.8.0 C4, C5: the iPad page's side column (nil elsewhere).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        if let pad, shape.isPad {
            // 1.8.0 C4: in landscape the side column (400 pt on the 13-inch, 340 on the 11-inch) 24 pt beside the main
            // area; C5: in portrait 16 below it. C6: the spare height stays empty.
            if pad.landscape {
                HStack(alignment: .top, spacing: CGFloat(SportPadPageLayout.tableGap)) {
                    VStack(alignment: .leading, spacing: 0) { main() }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 0) { side() }
                        .frame(width: CGFloat(pad.sideWidth), alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    main()
                    VStack(alignment: .leading, spacing: 0) { side() }
                        .padding(.top, CGFloat(SportPadPageLayout.sectionGap))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            shaped
        }
    }

    @ViewBuilder
    private var shaped: some View {
        switch shape {
        case .tv:
            HStack(alignment: .top, spacing: SportSkeletonMetrics.gutter) {
                VStack(alignment: .leading, spacing: 0) { main() }
                    .frame(width: SportSkeletonMetrics.mainWidth, alignment: .topLeading)
                    .tvFocusSection()
                VStack(alignment: .leading, spacing: 0) { side() }
                    .frame(width: SportSkeletonMetrics.sideWidth, alignment: .topLeading)
                    .tvFocusSection()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .padLandscape:
            // The TV's composition: the main area takes what the side column (570 px × 0.63) leaves.
            HStack(alignment: .top, spacing: SportSkeletonMetrics.gutter) {
                VStack(alignment: .leading, spacing: 0) { main() }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) { side() }
                    .frame(width: SportSkeletonMetrics.sideWidth, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .padPortrait, .phone:
            // The side column below the main area (rule 29 on the iPhone: strip, main, side).
            VStack(alignment: .leading, spacing: 0) {
                main()
                VStack(alignment: .leading, spacing: 0) { side() }
                    .padding(.top, SportSkeletonMetrics.gapAbove)
            }
            .frame(maxWidth: .infinity, maxHeight: shape.scrolls ? nil : .infinity, alignment: .topLeading)
        }
    }
}

/// Codex round 2 M5: what the fixed page draws where it may not fit (a 24-team table, a short window, a long full
/// list): as it is when it fits the height it is given, else in a bounded scroll whose rows take focus (`scrolling`
/// true), so touch and the remote reach the last row. The decision is the available height's, not a row count.
struct SportBounded<Content: View>: View {
    var identifier = "sport.bounded.scroll"
    @ViewBuilder let content: (_ scrolling: Bool) -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(false)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content(true).environment(\.sportScrollTo) { id, anchor in
                        withAnimation(PigMotion.standard) { proxy.scrollTo(id, anchor: anchor) }
                    }
                }
                .accessibilityIdentifier(identifier)
            }
        }
    }
}

private struct SportScrollToKey: EnvironmentKey {
    static let defaultValue: (@MainActor (String, UnitPoint?) -> Void)? = nil
}

extension EnvironmentValues {
    /// A13: scrolls the enclosing `SportBounded` scroll view to a row id (nil outside one, or when its content fits).
    var sportScrollTo: (@MainActor (String, UnitPoint?) -> Void)? {
        get { self[SportScrollToKey.self] }
        set { self[SportScrollToKey.self] = newValue }
    }
}

/// Two main columns of equal rows side by side.
struct SportTwoColumns<Left: View, Right: View>: View {
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    @Environment(\.sportShape) private var shape
    /// 1.8.0 C3, A6: the iPad page's 8 pt grid gap (nil elsewhere).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        if shape == .phone {
            // Rule 44: one column on the iPhone.
            VStack(alignment: .leading, spacing: SportSkeletonMetrics.gapAbove) {
                VStack(alignment: .leading, spacing: 0) { left() }.frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) { right() }.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            HStack(alignment: .top, spacing: pad == nil ? SportSkeletonMetrics.columnGap : CGFloat(SportPadPageLayout.gap)) {
                VStack(alignment: .leading, spacing: 0) { left() }.frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) { right() }.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// 1.3.1: a full-list screen's three columns (rule 51; the TV and an iPad in landscape), each one width with one gap
/// (`columnGap`) between them; shared by the fixture and events lists. Before, the TV's were the main area's two
/// halves and the side column, 551 | 24 | 551 | 64 | 570.
struct SportThreeColumns<First: View, Second: View, Third: View>: View {
    /// Every column's width (the TV's `fullListWidth`); nil shares the width out equally (an iPad).
    var width: CGFloat? = nil
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second
    @ViewBuilder let third: () -> Third

    var body: some View {
        HStack(alignment: .top, spacing: SportSkeletonMetrics.columnGap) {
            column(first())
            column(second())
            column(third())
        }
    }

    /// Min 0 when shared out, so a long name cannot widen its column.
    @ViewBuilder private func column(_ content: some View) -> some View {
        if let width {
            content.frame(width: width, alignment: .topLeading)
        } else {
            content.frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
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
