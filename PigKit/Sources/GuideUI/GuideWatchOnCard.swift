import SwiftUI
import PigBase
import PigState
import PlayerCore
import RecordingsUI
import SportCore
import SportUI

/// 1.12.0 (Codex R1 #11 follow-up, S17 "Quality, not channel"): the Guide's "Watch on" chooser for a live event carried
/// by several channels, as a pop-up card of the shared ✓-list rows (the Record pop-up's Quality page, the player's Quality
/// list): each row is the quality first, the channel's name under it in the secondary colour, no channel numbers. Before,
/// a system confirmation dialog drew each choice as one newline-joined string, so it could not show the two lines styled.
/// The choice is checked again at the press (`WatchOn.play`) and played once the card has gone (`GuideView`).
struct GuideWatchOnCard: View {
    let event: SportEvent
    let choices: [WatchOn.Choice]
    let choose: (WatchOn.Choice) -> Void
    let close: () -> Void
    @FocusState private var focused: String?
    /// The TV pop-up's cover it is in, if any (its Menu closes it).
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Watch on").font(Metrics.kicker).foregroundStyle(Metrics.kickerColour).lineLimit(1)
                Text(event.title).font(Metrics.title).foregroundStyle(Color.pigText).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
            }
            // 1.12.0 (Codex V1): the feeds as they are while they fit; a longer list scrolls inside the card (focus scrolls
            // it on the TV), so no choice and no Cancel is ever off-screen. Before, the list could not scroll.
            // Codex V2: the scrolling list keeps its viewport's clipping (no row draws over the title or Cancel); the rows
            // are inset by the focus lift's room inside it, and the viewport reaches that far into the card's padding, so
            // a lifted row is never cut and the rows still line up with the title.
            ViewThatFits(in: .vertical) {
                feeds
                ScrollView { feeds.padding(Metrics.liftRoom) }
                    .padding(-Metrics.liftRoom)
            }
            #if os(tvOS)
            .focusSection()
            #endif
            #if os(iOS)
            // Touch has no Menu button: the card's own way out (outside the scrolling list, so always on the card).
            Button("Cancel", action: close)
                .pigSecondaryButton()
                .frame(maxWidth: .infinity)
                // Not "watchOn.…": the UI tests count the feed rows by that prefix.
                .accessibilityIdentifier("watchOnCard.cancel")
            #endif
        }
        .padding(Metrics.padding)
        // 1.12.0 (Codex V1): up to its width, narrower where the container is (a narrow iPhone), and kept off the
        // container's edges. Before, a fixed 420 pt on touch could clip.
        .frame(maxWidth: Metrics.width)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .padding(Metrics.margin)
        #if os(tvOS)
        // 1.12.0 (Codex V1, as the Watch/Resume and Category cards): in a pop-up's cover (`pigPopUp`) Menu is the cover's:
        // its close plays, then the request is set back. Before, the card's own handler set it back at once.
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, choices.first?.id)
        .onAppear { focused = choices.first?.id }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watchOn")
    }

    /// The feed rows (only these scroll when the list is long).
    private var feeds: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            ForEach(choices) { choice in row(choice) }
        }
    }

    /// One feed: the quality over the channel's name (two text views, the name in the secondary colour).
    private func row(_ choice: WatchOn.Choice) -> some View {
        Button { choose(choice) } label: {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(choice.title).font(Metrics.rowTitle).foregroundStyle(Color.pigText).lineLimit(1)
                    .accessibilityIdentifier("watchOn.\(choice.channel.id).quality")
                Text(choice.detail).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    .accessibilityIdentifier("watchOn.\(choice.channel.id).channel")
            }
            .padding(Metrics.rowInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row, restingFill: Color.pigRaised))
        .focused($focused, equals: choice.id)
        .accessibilityLabel("\(choice.title), \(choice.detail)")
        .accessibilityIdentifier("watchOn.\(choice.channel.id)")
    }

    private enum Metrics {
        #if os(tvOS)
        static let width: CGFloat = 720
        /// Between the card and the screen's safe area.
        static let margin: CGFloat = 48
        static let padding = EdgeInsets(top: 48, leading: 48, bottom: 48, trailing: 48)
        static let gap: CGFloat = 32
        static let rowSpacing: CGFloat = 12
        static let rowInsets = EdgeInsets(top: 24, leading: 32, bottom: 24, trailing: 32)
        /// The focus lift's room around a scrolling row (the row grows and its shadow spreads), inside the card's padding.
        static let liftRoom: CGFloat = 24
        static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
        static let kickerColour = Color.pigAccentText
        static let title: Font = .system(size: PigType.sectionTitle, weight: .heavy)
        static let rowTitle: Font = .system(size: PigType.sectionTitle, weight: .semibold)
        static let note: Font = .system(size: PigType.caption)
        #else
        static let width: CGFloat = 420
        /// Between the card and the container's edges (a narrow iPhone).
        static let margin: CGFloat = 16
        static let padding = EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24)
        static let gap: CGFloat = 16
        static let rowSpacing: CGFloat = 8
        static let rowInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        /// Room for a pressed row's highlight inside the scrolling list (touch has no focus lift).
        static let liftRoom: CGFloat = 4
        static let kicker: Font = .caption.weight(.bold)
        static let kickerColour = Color.pigSecondary
        static let title: Font = .title3.weight(.heavy)
        static let rowTitle: Font = .body.weight(.semibold)
        static let note: Font = .footnote
        #endif
    }
}
