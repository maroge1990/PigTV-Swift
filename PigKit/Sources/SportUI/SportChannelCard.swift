import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// 1.6.0 item 18 (board CC1Chooser, option B, Mark 13 Dec): Choose a channel on Apple TV is a pop-up card centred over
// the page it came from (as the Record pop-up), not a full-screen page. Header: the two sides' discs, the kicker Watch
// (rose), the title and one meta line. Then one row per channel, every row one height: logo, name, number, and the
// quality buttons at the right in aligned columns, words only, all one width. The recommended channel is the first row,
// rose-tinted. Focus opens on its best quality; Down or Up into another row lands on that row's first button. Row order,
// which qualities show and what each does are the picker's as before (`ChannelGrouping`, `SportRows.channelAction`).
// iPhone keeps the page (`SportChannelPicker`). 1.12.0 (item 12, Q7 B, Mark): the TV no longer opens it (Select plays the
// best feed, the player's Quality list is the only watch-side choice); the iPad draws it in its card host (`PadCard`).

/// The card's pure rules: each row's buttons, their one width, the list's height and where focus goes. Tested in
/// `SportChannelCardTests`.
nonisolated enum SportChannelCardRules {
    /// One quality button: its words (never an icon) and the copy it acts on.
    nonisolated struct QualityButton<Copy>: Identifiable {
        let id: String
        let title: String
        let copy: Copy
        /// Its copy airs at another time than the row's: its start ("8:30 pm"), shown and spoken; else nil.
        let starts: String?
    }

    /// A row's buttons, best first (the picker's order: "Other", a copy with no quality, is always last). A channel in
    /// one unknown quality has one button, "Watch". `startText`: a copy airing at another time than the row's, its start.
    static func buttons<Copy>(_ group: ChannelNameGroup<Copy>,
                              startText: (ChannelChoice<Copy>) -> String? = { _ in nil }) -> [QualityButton<Copy>] {
        group.choices.map { choice in
            let words = choice.chip?.text ?? (group.choosesQuality ? "Other" : "Watch")
            let starts = startText(choice)
            return QualityButton(id: choice.id, title: starts.map { "\(words) · \($0)" } ?? words, copy: choice.copy,
                                 starts: starts)
        }
    }

    /// Labels never shrink: a row that needs more room scrolls sideways instead, and shrinking would take TV text under
    /// the brand's 23 pt floor (BrandRulesTests).
    static let minimumScale: CGFloat = 1

    /// The one label width every quality button of the card has (the columns line up across the rows): the widest
    /// label's, or a share of `room` among the most buttons any row has when that is narrower, but never narrower than
    /// the widest label at `minimumScale`, so no label is cut short. A row whose buttons then need more than `room`
    /// scrolls sideways inside the card (`overflows`).
    static func buttonWidth(widest: CGFloat, columns: Int, room: CGFloat, gap: CGFloat,
                            minimumScale: CGFloat = minimumScale) -> CGFloat {
        let widest = widest.rounded(.up)
        guard columns > 0 else { return widest }
        let share = ((room - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
        return max((widest * minimumScale).rounded(.up), min(widest, share))
    }

    /// The width `count` buttons of label width `width` take, each with `padding` either side, `gap` apart.
    static func blockWidth(labelWidth width: CGFloat, count: Int, padding: CGFloat, gap: CGFloat) -> CGFloat {
        CGFloat(count) * (width + 2 * padding) + CGFloat(max(count - 1, 0)) * gap
    }

    /// The buttons need more than the columns' room: the row's buttons scroll sideways inside the card.
    static func overflows(block: CGFloat, room: CGFloat) -> Bool { block > room }

    /// What VoiceOver says for a quality button: what it does on the channel, its quality, and its start when its copy
    /// airs at another time than the row's (two airings of one channel and quality are told apart, as the old picker's).
    static func spokenLabel(name: String, quality: String?, starts: String?, action: SportRows.ChannelAction,
                            scheduled: Bool) -> String {
        let text = action == .ended ? "Not on now on \(name)" : action == .play ? "Watch on \(name)"
            : scheduled ? "Recording scheduled on \(name)" : "Record or watch \(name) when it starts"
        return text + (quality.map { ", \($0)" } ?? "") + (starts.map { ", starts \($0)" } ?? "")
    }

    /// Rows shown before the list scrolls inside the card (its header stays).
    static let visibleRows = 6

    /// The list's height: up to `visibleRows` rows, with `room` above and below for a focused button's lift.
    static func listHeight(rows: Int, rowHeight: CGFloat, spacing: CGFloat, room: CGFloat) -> CGFloat {
        let shown = min(max(rows, 0), visibleRows)
        return CGFloat(shown) * rowHeight + CGFloat(max(shown - 1, 0)) * spacing + 2 * room
    }

    /// A button of the card: its row (0 is the recommended channel) and column (0 is the best quality).
    nonisolated struct Position: Hashable, Sendable {
        let row: Int
        let column: Int
    }

    /// The first button of `row` that can be pressed (a copy whose airing has ended cannot).
    static func first(in row: Int, enabled: [[Bool]]) -> Position? {
        guard enabled.indices.contains(row), let column = enabled[row].firstIndex(of: true) else { return nil }
        return Position(row: row, column: column)
    }

    /// Where the card opens: the recommended row's best quality, so Select plays at once (a later row when none of its
    /// buttons can be pressed).
    static func initial(enabled: [[Bool]]) -> Position? {
        enabled.indices.lazy.compactMap { first(in: $0, enabled: enabled) }.first
    }

    /// Where focus settles once the focus engine has moved it from `old` to `new`: into another row (Down or Up from any
    /// column), that row's first button, never the column it came from; within a row (Left, Right), where it went.
    static func settle(from old: Position?, to new: Position, enabled: [[Bool]]) -> Position {
        guard let old, old.row != new.row, let first = first(in: new.row, enabled: enabled) else { return new }
        return first
    }
}

/// Item 18: the Choose a channel card (Apple TV), presented by `sportPages` with `pigPopUpPresentation`.
struct SportChannelCard: View {
    let event: SportEvent
    let app: AppModel
    /// Not observed (audit R05): the card marks scheduled recordings and draws the logos.
    let browse: BrowseModel
    let clock: Date
    /// Closes the card, then runs the action (playback or a wait).
    let play: (@escaping () -> Void) -> Void
    /// Back (Menu): closes the card; focus goes back to what opened it.
    let close: () -> Void
    /// #347: the recording's game (`SportPresentation.gameID`), sent as its `gameId` by a Record from the wait choice.
    var gameID: String? = nil

    private typealias Rules = SportChannelCardRules
    private typealias Position = SportChannelCardRules.Position

    @State private var choosing: SportEventChannel?
    /// The widest quality label's own width, measured (0 until then).
    @State private var widestLabel: CGFloat = 0
    @FocusState private var focus: Position?

    var body: some View {
        // The clock moves while the card is open (it may have been presented minutes ago).
        TimelineView(.periodic(from: .now, by: 30)) { context in
            card(now: max(context.date, clock))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(now: Date) -> some View {
        let groups = ChannelGrouping.group(event)
        let rows = groups.map { group in Rules.buttons(group, startText: { chipStartText(group, $0) }) }
        let enabled = rows.map { buttons in buttons.map { SportRows.channelAction(event, on: $0.copy, now: now) != .ended } }
        let columns = rows.map(\.count).max() ?? 0
        let labelRoom = Metrics.columnsRoom - CGFloat(columns) * 2 * Metrics.buttonPadding
        let labelWidth: CGFloat? = widestLabel > 0
            ? Rules.buttonWidth(widest: widestLabel, columns: columns, room: labelRoom, gap: Metrics.columnGap) : nil
        let initial = Rules.initial(enabled: enabled)
        return VStack(alignment: .leading, spacing: Metrics.gap) {
            header(now: now)
            list(groups: groups, rows: rows, enabled: enabled, columns: columns, labelWidth: labelWidth, now: now)
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.cardWidth, alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        // Every quality label, unseen, so the widest sets the one width (`PigOneWidthRow`'s rule, across the rows).
        .background {
            ZStack {
                ForEach(Array(Set(rows.flatMap { $0.map(\.title) })).sorted(), id: \.self) { title in
                    Text(title).font(PigButtonType.tv).lineLimit(1).pigFigures().fixedSize()
                }
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widestLabel = $0 }
            .hidden()
            .accessibilityHidden(true)
        }
        .buttonStyle(PigSecondaryButtonStyle())
        .tvFocusSection()
        #if os(tvOS)
        .onExitCommand(perform: close)
        #endif
        .defaultFocus($focus, initial)
        .onAppear { focus = initial }
        .sportChannelWaitChoice($choosing, event: event, app: app, browse: browse, clock: now, play: play, gameID: gameID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Watch \(event.title)")
        .accessibilityIdentifier("sport.channelCard")
    }

    // MARK: Header

    /// As the Record card's: the two sides' discs (else the best channel's logo), Watch, the title, one meta line.
    private func header(now: Date) -> some View {
        let teams = browse.recordSides(title: event.title, league: event.league,
                                       game: browse.sportFront.front?.game(gameID), team: nil).teams
        return HStack(alignment: .center, spacing: Metrics.headerGap) {
            if teams.count == 2 {
                HStack(spacing: PigSpacing.s) {
                    ForEach(Array(teams.enumerated()), id: \.offset) { _, team in
                        SportBadge(name: team.name, logo: team.logo, league: event.league, client: browse.client,
                                   size: Metrics.badge)
                    }
                }
                .accessibilityHidden(true)
            } else if let best = event.best {
                ChannelLogoTile(logo: browse.logo(for: best), client: browse.client, name: best.name, size: DetailMetrics.smallLogo)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Watch").font(Metrics.kicker).foregroundStyle(Color.pigAccentText).lineLimit(1)
                Text(event.title).font(Metrics.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(metaLine(now: now)).font(Metrics.meta).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                    .accessibilityIdentifier("sport.channelCard.meta")
            }
        }
    }

    /// "Cricket · Live · ends in 25 min": the league's label, then the picker's timing.
    private func metaLine(now: Date) -> String {
        let label = browse.sportFront.labels[event.league].flatMap { $0.isEmpty ? nil : $0 } ?? event.league
        return [label, SportRows.timing(event, now: now)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Rows

    private func list(groups: [ChannelNameGroup<SportEventChannel>], rows: [[Rules.QualityButton<SportEventChannel>]],
                      enabled: [[Bool]], columns: Int, labelWidth: CGFloat?, now: Date) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: Metrics.rowSpacing) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        row(group, index: index, buttons: rows[index], enabled: enabled[index], columns: columns,
                            labelWidth: labelWidth, recommended: index == 0 && groups.count > 1, now: now)
                            .id(group.id)
                    }
                }
                .padding(.vertical, Metrics.focusRoom)
            }
            .scrollIndicators(.hidden)
            .frame(height: Rules.listHeight(rows: groups.count, rowHeight: Metrics.rowHeight, spacing: Metrics.rowSpacing,
                                            room: Metrics.focusRoom))
            // Down or Up lands on the row's first button, never the column it came from; the focused row in full view.
            .onChange(of: focus) { old, new in
                guard let new else { return }
                let settled = Rules.settle(from: old, to: new, enabled: enabled)
                if settled != new { focus = settled }
                if old?.row != settled.row, groups.indices.contains(settled.row) {
                    withAnimation(PigMotion.standard) { proxy.scrollTo(groups[settled.row].id) }
                }
            }
        }
    }

    private func row(_ group: ChannelNameGroup<SportEventChannel>, index: Int, buttons: [Rules.QualityButton<SportEventChannel>],
                     enabled: [Bool], columns: Int, labelWidth: CGFloat?, recommended: Bool, now: Date) -> some View {
        let best = group.best.copy
        let action = SportRows.channelAction(event, on: best, now: now)
        let scheduled = action != .play && group.choices.contains { browse.isScheduled(event, on: $0.copy) }
        // Every row's button area is as wide as the card's widest row (the columns line up), at most the columns' room;
        // a row needing more scrolls sideways.
        let block = labelWidth.map { width in
            Rules.blockWidth(labelWidth: width, count: columns, padding: Metrics.buttonPadding, gap: Metrics.columnGap)
        }
        let overflows = block.map { Rules.overflows(block: $0, room: Metrics.columnsRoom) } ?? false
        return HStack(spacing: Metrics.rowGap) {
            ChannelLogoTile(logo: browse.logo(for: best), client: browse.client, name: best.name, size: SportMetrics.rowLogo)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                Text(best.name).font(DetailType.rowTitle).lineLimit(1).layoutPriority(1)
                if let number = best.number {
                    ChannelNumberText(number: String(number), font: DetailType.rowDetail).fixedSize()
                }
                if action == .ended {
                    Text("Not on now").font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                } else if scheduled {
                    Text("Recording scheduled").font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: PigSpacing.m)
            ScrollView(.horizontal) {
                HStack(spacing: Metrics.columnGap) {
                    ForEach(Array(buttons.enumerated()), id: \.element.id) { column, button in
                        let copyAction = SportRows.channelAction(event, on: button.copy, now: now)
                        Button { choose(button.copy) } label: {
                            Text(button.title).lineLimit(1).pigFigures()
                                .frame(width: labelWidth)
                                // 1.8.0 A6 (Codex round 2): on the iPad each channel button is a 44 pt touch target.
                                .frame(minHeight: PadIdiom.isPad ? CGFloat(PadMetrics.minTarget) - 2 * PigSpacing.s : nil)
                        }
                        .disabled(!enabled[column])
                        .focused($focus, equals: Position(row: index, column: column))
                        .accessibilityLabel(Rules.spokenLabel(name: button.copy.name, quality: button.copy.chip?.spoken,
                                                              starts: button.starts, action: copyAction, scheduled: scheduled))
                        .accessibilityIdentifier("sport.channel.\(button.copy.id)")
                    }
                }
                // Room inside the scroller's clip for a focused button's lift and ring.
                .padding(Metrics.liftRoom)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(!overflows)
            .frame(width: block.map { min($0, Metrics.columnsRoom) + 2 * Metrics.liftRoom }, alignment: .leading)
            .padding(.horizontal, -Metrics.liftRoom)
        }
        .padding(.horizontal, Metrics.rowPadding)
        .frame(maxWidth: .infinity, minHeight: Metrics.rowHeight, maxHeight: Metrics.rowHeight, alignment: .leading)
        // The recommended channel: the rose tint of a chosen pill, no word.
        .background(recommended ? Color.pigSelection : Color.pigRaised,
                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        // Coming into the row (Down or Up) lands on its first button; `Rules.settle` (the list's onChange) makes sure.
        .defaultFocus($focus, enabled.firstIndex(of: true).map { Position(row: index, column: $0) }, priority: .userInitiated)
        .tvFocusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.channelGroup.\(best.id)")
    }

    /// What choosing one copy does, decided again at the press (the card may have been open since before the airing
    /// ended): play it, or offer Record / Watch when it starts. As `SportChannelList`'s.
    private func choose(_ channel: SportEventChannel) {
        switch SportRows.channelAction(event, on: channel, now: Date()) {
        case .play: play { app.playSportEvent(event, channel: channel) }
        case .wait: choosing = channel
        case .ended: break
        }
    }

    private enum Metrics {
        #if os(tvOS)
        static let cardWidth: CGFloat = 1280
        static let padding = EdgeInsets(top: 56, leading: 72, bottom: 52, trailing: 72)
        static let gap: CGFloat = 32
        static let headerGap: CGFloat = 30
        static let badge: CGFloat = 96
        static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
        static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let meta: Font = .system(size: PigType.cardTitle)
        static let rowHeight: CGFloat = 96
        static let rowSpacing: CGFloat = 12
        static let rowPadding: CGFloat = 24
        static let rowGap: CGFloat = 24
        static let columnGap: CGFloat = 16
        static let focusRoom: CGFloat = 16
        static let liftRoom: CGFloat = 10
        /// The room the quality columns may take in a row (the rest is the logo and the name).
        static let columnsRoom: CGFloat = 640
        #else
        // Not shown on touch (item 18 is Apple TV only); sized so it still draws.
        static let cardWidth: CGFloat = 640
        static let padding = EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24)
        static let gap: CGFloat = 16
        static let headerGap: CGFloat = 12
        static let badge: CGFloat = 44
        static let kicker: Font = .caption.weight(.bold)
        static let title: Font = .title3.weight(.heavy)
        static let meta: Font = .subheadline
        static let rowHeight: CGFloat = 56
        static let rowSpacing: CGFloat = 8
        static let rowPadding: CGFloat = 12
        static let rowGap: CGFloat = 12
        static let columnGap: CGFloat = 8
        static let focusRoom: CGFloat = 4
        static let liftRoom: CGFloat = 4
        static let columnsRoom: CGFloat = 300
        #endif
        /// `PigSecondaryButtonStyle`'s padding either side of its words.
        static let buttonPadding: CGFloat = PigSpacing.l
    }
}
