import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

// The iPhone's Recordings (iPhone design spec, section 2; Mark, 22 Dec 2026): the iPad's page in one column. The switch
// Recorded / Scheduled N / Recurring N on top, Continue watching (the two newest, then See all N), then the library with
// Downloads and the filter. It is `RecordedPage` itself (the same rules, presses, hold menu and pop-ups); here are the
// parts only the iPhone draws, and the amber card of a recording that was missed or failed.

/// What the iPhone's library lists: the tiles, and what was missed or failed in its place among them.
nonisolated enum RecordedPhoneEntry: Identifiable {
    case tile(RecordedRules.Tile)
    case attention(AttentionItem)

    var id: String {
        switch self {
        case .tile(let tile): "l:" + tile.id
        case .attention(let item): "a:" + item.id
        }
    }

    /// In `library`'s own order: each problem goes before the first tile that sorts after it (newest first: never above one
    /// still recording). A filter in use lists recordings only; the sort alone leaves nothing out.
    static func entries(_ library: [RecordedRules.Tile], attention: [AttentionItem], sort: RecordedRules.Sort = .newest,
                        filtered: Bool) -> [RecordedPhoneEntry] {
        guard !filtered else { return library.map(Self.tile) }
        let name = { (item: AttentionItem) in RecordedRules.fold(item.title) }
        var waiting = attention.sorted { a, b -> Bool in
            switch sort {
            case .newest: (a.at, a.id) > (b.at, b.id)
            case .oldest: (a.at, a.id) < (b.at, b.id)
            case .title: (name(a), a.id) < (name(b), b.id)
            }
        }[...]
        let goesBefore = { (item: AttentionItem, tile: RecordedRules.Tile) -> Bool in
            switch sort {
            case .newest: !tile.isRecording && item.at >= tile.newest
            case .oldest: item.at <= tile.oldest
            case .title: name(item) <= RecordedRules.fold(RecordedRules.title(tile))
            }
        }
        var entries: [RecordedPhoneEntry] = []
        for tile in library {
            while let next = waiting.first, goesBefore(next, tile) {
                entries.append(.attention(next))
                waiting.removeFirst()
            }
            entries.append(.tile(tile))
        }
        return entries + waiting.map(Self.attention)
    }
}

extension AttentionItem {
    nonisolated var title: String {
        switch self {
        case .schedule(let item): item.title
        case .recording(let item): item.title
        }
    }

    nonisolated var channel: String? {
        switch self {
        case .schedule(let item): item.channel_name
        case .recording(let item): item.channel_name
        }
    }

    /// When it was to start (milliseconds, 0 when not known).
    nonisolated var at: Double {
        switch self {
        case .schedule(let item): item.program_start
        case .recording(let item): item.started_at ?? 0
        }
    }

    nonisolated var gameID: String? {
        switch self {
        case .schedule(let item): item.game
        case .recording(let item): item.gameId
        }
    }

    nonisolated var image: String? {
        switch self {
        case .schedule(let item): item.image
        case .recording(let item): item.image ?? item.channel_logo
        }
    }

    /// The amber word in the card's corner.
    nonisolated var word: String {
        if case .schedule(let item) = self, item.status == "missed" { return "Missed" }
        return "Failed"
    }
}

extension View {
    /// A Recordings pop-up's own card: its padding, width and surface; the iPhone's sheet has those already.
    func recordedPopUp() -> some View {
        let padding = RecordedHeaderMetrics.cardPadding
        return pigPopUpPadding(EdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding))
            .pigPopUpWidth(RecordedHeaderMetrics.cardWidth)
            .pigPopUpSurface()
    }

    /// A panel at the right (a group's parts, the filter); in the iPhone's sheet it is as tall as its rows.
    func recordedPanel() -> some View { modifier(RecordedPanelFrame()) }
}

private struct RecordedPanelFrame: ViewModifier {
    @Environment(\.pigPopUpInSheet) private var inSheet

    func body(content: Content) -> some View {
        let side = PigSpacing.l
        content
            .pigPopUpPadding(EdgeInsets(top: side, leading: side, bottom: side, trailing: side))
            .frame(maxHeight: inSheet ? nil : .infinity, alignment: .topLeading)
            .pigPopUpSurface(.pigRaised)
    }
}

#if os(iOS)
nonisolated enum RecordedPhoneMetrics {
    static let margin = CGFloat(SportPhoneHomeMetrics.margin)
    static let gap = CGFloat(SportPhoneHomeMetrics.gap)
    static let sectionGap = CGFloat(SportPhoneHomeMetrics.sectionGap)
    static let heading: CGFloat = 19
    static let count: CGFloat = 15
    static let switchHeight: CGFloat = 44
    static let switchWords: CGFloat = 15
    static let button: CGFloat = 44
    static let buttonWords: CGFloat = 16
    static let rowTitle: CGFloat = 16
    static let rowDetail: CGFloat = 13
    static let rowTrailing: CGFloat = 78
    static let rowPadding = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
    /// Continue watching's cards before See all.
    static let continueShown = 2
}

/// The switch over the page: three equal parts, the chosen one filled, each count after its name.
struct RecordedSectionSwitch: View {
    let section: RecordedRules.Section
    let scheduled: Int
    let recurring: Int
    let choose: (RecordedRules.Section) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RecordedRules.Section.allCases) { item in
                let chosen = item == section
                Button { choose(item) } label: {
                    words(item)
                        .font(.system(size: RecordedPhoneMetrics.switchWords, weight: .semibold)).pigFigures()
                        .foregroundStyle(Color.pigText)
                        .lineLimit(1).pigMinimumScale(0.85, size: RecordedPhoneMetrics.switchWords)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(chosen ? Color.pigSelection : .clear,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .padding(PigSpacing.xs)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(RecordedRules.sectionTitle(item, scheduled: scheduled, recurring: recurring))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("recordings.section.\(item.rawValue)")
            }
        }
        .frame(height: RecordedPhoneMetrics.switchHeight)
        .background(Color.pigFillSecondary, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.sections")
    }

    private func words(_ item: RecordedRules.Section) -> Text {
        switch item {
        case .recorded: Text("Recorded")
        case .scheduled: Text("Scheduled \(Text("\(scheduled)").foregroundStyle(Color.pigSecondary))")
        case .recurring: Text("Recurring \(Text("\(recurring)").foregroundStyle(Color.pigSecondary))")
        }
    }
}

/// A section's heading and its count.
struct RecordedPhoneHeading: View {
    let title: String
    var count: Int? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(title).font(.system(size: RecordedPhoneMetrics.heading, weight: .bold))
            if let count {
                Text("\(count)").font(.system(size: RecordedPhoneMetrics.count)).foregroundStyle(Color.pigSecondary).pigFigures()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// See all N: the full width under the cards.
struct RecordedPhoneButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        configuration.label
            .font(.system(size: RecordedPhoneMetrics.buttonWords, weight: .semibold)).pigFigures().lineLimit(1)
            .foregroundStyle(Color.pigText)
            .frame(maxWidth: .infinity, minHeight: RecordedPhoneMetrics.button)
            .background(Color.pigFillSecondary, in: shape)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
    }
}

// MARK: Missed and failed

/// A missed or failed recording asked about: its header and Delete.
struct AttentionRequest: Identifiable {
    let item: AttentionItem
    let look: RecordedLook
    let meta: String
    var id: String { item.id }
}

/// A recording that was missed or failed, in its place in the library (Mark, 22 Dec: "C"): the same card in amber, with
/// the word where the length sits, no bar and no line art.
struct RecordedAttentionCard: View {
    let item: AttentionItem
    let look: RecordedLook
    let client: APIClient
    let metrics: SportHomeCardMetrics

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        SportHomeCard(left: look.competition ?? item.channel, corner: .length(nil), content: content, league: nil, client: client,
                      metrics: metrics,
                      badgeFallback: look.isSport ? SportBadgeFallback(competitionLogo: look.logo, sport: nil) : nil)
            .overlay { shape.fill(Color.pigWarning.opacity(0.2)).allowsHitTesting(false) }
            .overlay(alignment: .topTrailing) {
                Text(item.word).font(.system(size: SportLiveGridRules.phone.topLine, weight: .bold))
                    .foregroundStyle(Color.pigWarning)
                    .frame(height: metrics.topLineHeight)
                    .padding(.top, metrics.padding).padding(.trailing, metrics.sidePadding)
            }
    }

    private var content: SportHomeCard.Content {
        guard look.sides.count == 2 else {
            return .event(title: look.title, subtitle: look.subtitle, logo: look.logo, followed: look.followed)
        }
        return .sides(look.sides.indices.map { index in
            SportHomeCard.Side(name: look.sides[index].name, logo: look.sides[index].cachedLogo,
                               followed: look.followedSides.contains(index))
        })
    }
}

/// Its pop-up: the header and Delete, which acts at once with Undo.
struct AttentionOptionsCard: View {
    let request: AttentionRequest
    let client: APIClient
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            Button(action: delete) { Text("Delete").foregroundStyle(Color.pigDangerText).lineLimit(1) }
                .buttonStyle(RecordedRowStyle())
                .accessibilityIdentifier("recorded.attention.delete")
        }
        .recordedPopUp()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded.attention")
    }
}

// MARK: Rows of Scheduled and Recurring

/// A booking or a rule on the iPhone: its art, what it is and its lines, then the time (or nothing) at the right.
struct RecordedPhoneRow<Art: View>: View {
    struct Line: Identifiable {
        let id: String
        let words: String
        var warning = false
    }

    let title: String
    let followed: Bool
    let lines: [Line]
    var trailing: String? = nil
    var trailingNote: String? = nil
    var mark: PigRecordingState? = nil
    let artWidth: CGFloat
    @ViewBuilder let art: () -> Art

    private typealias M = RecordedPhoneMetrics

    var body: some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            art().frame(width: artWidth, height: ScheduledSectionMetrics.artHeight).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(title).font(.system(size: M.rowTitle, weight: .bold)).lineLimit(1)
                    SportFollowStar(followed: followed)
                }
                ForEach(lines) { line in
                    Text(line.words).font(.system(size: M.rowDetail, weight: line.warning ? .semibold : .regular)).pigFigures()
                        .foregroundStyle(line.warning ? Color.pigWarning : Color.pigSecondary)
                        .lineLimit(line.warning ? 3 : 1).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(line.id)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing {
                VStack(alignment: .trailing, spacing: PigSpacing.xxs) {
                    HStack(spacing: PigSpacing.xs) {
                        if let mark { PigRecordingMark(state: mark, size: 12).accessibilityHidden(true) }
                        Text(trailing).font(.system(size: M.rowTitle, weight: .semibold)).pigFigures().lineLimit(1)
                    }
                    if let trailingNote {
                        Text(trailingNote).font(.system(size: M.rowDetail, weight: .semibold)).foregroundStyle(Color.pigWarning)
                    }
                }
                .frame(width: M.rowTrailing, alignment: .trailing)
            }
        }
        .padding(M.rowPadding)
        .frame(maxWidth: .infinity, minHeight: ScheduledSectionMetrics.rowHeight, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The page while its first answer comes: the shapes of the cards to come.
struct RecordedPhonePlaceholder: View {
    var body: some View {
        PigLoadingPage(identifier: "recordings.loading") {
            VStack(alignment: .leading, spacing: RecordedPhoneMetrics.gap) {
                PigPlaceholderBar(width: 170).frame(height: CGFloat(SportPhoneHomeMetrics.heading), alignment: .bottomLeading)
                ForEach(0..<4, id: \.self) { _ in
                    PigPlaceholderBlock(height: CGFloat(SportLiveGridRules.phone.tileHeight))
                }
            }
        }
    }
}
#endif
