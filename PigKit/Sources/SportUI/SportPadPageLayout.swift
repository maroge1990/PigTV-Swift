import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// MARK: C8: "All N games ›" and its card

/// C8 (B4's style): "All N games ›", a rose 14 pt semibold link, right-aligned below its section; a 44 pt touch target
/// (A6) around a 20 pt line.
struct SportPadAllLink: View {
    let text: String
    var identifier = "sport.pad.all"
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button(action: action) {
                Text("\(text) ›").font(.system(size: CGFloat(PadMetrics.linkSize), weight: .semibold))
                    .foregroundStyle(Color.pigAccentText).lineLimit(1)
                    .frame(height: CGFloat(SportPadPageLayout.linkHeight))
                    .padding(.vertical, CGFloat((PadMetrics.minTarget - SportPadPageLayout.linkHeight) / 2))
                    .contentShape(Rectangle())
                    .padding(.vertical, CGFloat(-(PadMetrics.minTarget - SportPadPageLayout.linkHeight) / 2))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)
        }
        .frame(height: CGFloat(SportPadPageLayout.linkHeight))
    }
}

/// A2, C8: the full list as a centred card over the dimmed page: its title, then the items in columns (split before it
/// would scroll, `SportPadPageLayout.card`). A tap outside the card closes it (VoiceOver: the escape gesture).
struct SportPadListCard<Item, Row: View>: View {
    let title: String
    let items: [Item]
    let rowHeight: CGFloat
    /// The narrowest a column reads at (0: any width).
    var minColumn: Double = 0
    /// Each item drawn on its own raised tile (a game row), else one card of rows.
    var tiles = true
    let close: () -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        GeometryReader { geo in
            let layout = SportPadPageLayout(width: Double(geo.size.width), height: Double(geo.size.height))
            let card = layout.card(items: items.count, row: Double(rowHeight), minColumn: minColumn,
                                   rowGap: tiles ? SportPadPageLayout.gap : SportPadPageLayout.rowLine)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                content(card)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
    }

    private func content(_ card: SportPadPageLayout.Card) -> some View {
        let columns = SportSkeletonText.columns(items, per: card.perColumn)
        let grid = HStack(alignment: .top, spacing: CGFloat(SportPadPageLayout.gap)) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                VStack(spacing: tiles ? CGFloat(SportPadPageLayout.gap) : 0) {
                    ForEach(Array(column.enumerated()), id: \.offset) { offset, item in
                        if !tiles && offset > 0 { SportRowLine() }
                        if tiles {
                            row(item).frame(height: rowHeight)
                                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                        } else {
                            row(item).frame(height: rowHeight)
                        }
                    }
                }
                .background(tiles ? Color.clear : Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
            }
        }
        return VStack(alignment: .leading, spacing: CGFloat(SportPadPageLayout.cardTitleGap)) {
            Text(title).font(.system(size: PigPadType.heading, weight: .heavy)).lineLimit(1)
                .frame(height: CGFloat(SportPadPageLayout.cardTitle), alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if card.scrolls {
                // Past three columns only (A2: split into columns before it would scroll).
                ScrollView(.vertical) { grid }
            } else {
                grid
            }
        }
        .padding(CGFloat(SportPadPageLayout.cardPadding))
        .frame(width: CGFloat(card.width))
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        // 1.11.1 (item 13): grows about its own centre in the pop-up host (less when it is the wide card).
        .pigPopUpCard(width: card.width > PadCardWidth.medium.points + 0.5 ? .wide : .medium)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("sport.pad.list.card")
    }
}

extension View {
    /// C8: the full-list card as a pop-up (A2, the Record card's presentation) on an iPad, and since 1.12.0 (item 9, Q3 A)
    /// on the Apple TV (`SportTVListCard`, the same presentation and the same rules for a row's press and hold menu).
    /// `onDismiss` runs once the card has gone (a row's press, so a second card never stacks on the first).
    /// A hold menu inside the card opens its cover once the card has gone, and the app's close-covers signal (playback
    /// started elsewhere) closes it (Codex round 1).
    func sportPadListCover<Card: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                       @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(SportPadListCover(isPresented: isPresented, onDismiss: onDismiss, card: card))
    }
}

private struct SportPadListCover<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let card: () -> Card
    @State private var pending: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content
            // 1.11.1 (item 13): in the pop-up host, over the blurred page; the card grows itself (its width varies).
            // Codex fix check 1: the caller's `onDismiss` (a row's press kept for after the card: Fixture, Cricket) is a
            // viewer's action, so it runs after the close of the card it was chosen on, never for a dropped request.
            .pigPopUp(isPresented: $isPresented, afterClose: {
                onDismiss?()
                if let action = pending {
                    pending = nil
                    action()
                }
            }) {
                card().pigPopUpPresentation(width: nil)
                    .environment(\.sportMenuGate) { action in
                        pending = action
                        isPresented = false
                    }
            }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
                pending = nil
                isPresented = false
            }
    }
}
