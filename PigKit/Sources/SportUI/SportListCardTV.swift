import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import SportCore

#if os(tvOS)
/// 1.12.0 (item 9, T8 = Q3 A with Mark's change): the Apple TV's full list as a centred card in columns
/// (`SportListCardRules`): the rose league kicker above the title ("Premier League" / "All 15 games · 4 live"), then the
/// items as 116 pt Sport game rows on their own tiles, live first and filled across the rows; past 3 x 5 the grid scrolls
/// inside by row, the cut sixth row the cue. Focus arrives on the first live item, else the next to start. Presented by
/// `sportPadListCover` (`pigPopUp` + `pigPopUpPresentation(width: nil)`): Menu closes it and focus goes back to "All N";
/// a row's press and its hold menu close it first and act once it has gone (never a second card over it). Since 1.20.0
/// (L2b) the Sport home's All live games is `SportLiveGridTVCard`, not this card.
struct SportTVListCard<Item: Identifiable, Row: View>: View {
    /// The league (or event): the rose kicker.
    let kicker: String
    /// "All 15 games".
    let title: String
    /// In kick-off (or running) order; the card puts the live ones first.
    let items: [Item]
    let live: (Item) -> Bool
    let upcoming: (Item) -> Bool
    let start: (Item) -> Double
    @ViewBuilder let row: (Item) -> Row
    /// 1.14.0 (All live games, Mock 5 B): the count after the title ("15 games") in place of the live note, the filter
    /// pills at the header's right, and no page limit (the list scrolls past 45). An empty `kicker` draws none.
    var count: String? = nil
    var accessory: AnyView? = nil
    var unbounded = false
    /// 1.14.0 (Codex R1): the item focus arrives on when it is in the list (a Top Shelf link), else the N4 rule.
    var arriveAt: Item.ID? = nil
    @FocusState private var focus: Item.ID?

    private typealias R = SportListCardRules

    /// N4: the first live item, else the next to start, else the first.
    private var arrival: Item.ID? {
        if let arriveAt, items.contains(where: { $0.id == arriveAt }) { return arriveAt }
        let ordered = R.ordered(items, live: live)
        return R.arrival(ordered, live: live, upcoming: upcoming, start: start).map { ordered[$0].id }
    }

    var body: some View {
        let ordered = R.ordered(items, live: live)
        if let layout = R.layout(count: ordered.count, unbounded: unbounded) {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                header(live: ordered.filter(live).count)
                if layout.scrolls {
                    // #422 (1.19.0): the tiles keep their focus room inside the scroll view, which clips.
                    ScrollView(.vertical) { grid(ordered, layout: layout).padding(CGFloat(layout.focusRoom)) }
                        .frame(height: CGFloat(layout.gridHeight), alignment: .top)
                        .accessibilityIdentifier("sport.list.scroll")
                } else {
                    grid(ordered, layout: layout)
                }
            }
            .padding(.horizontal, CGFloat(R.sidePadding))
            .padding(.vertical, CGFloat(R.endPadding))
            .frame(width: CGFloat(layout.width), alignment: .leading)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
            // Grows about its own centre with the pop-up's motion (less when it is the wide card).
            .pigPopUpCard(width: layout.columns == R.maxColumns ? .wide : .medium)
            .focusSection()
            .defaultFocus($focus, arrival)
            .task {
                // Once the card is up, if the default focus lost the race with the cover's own.
                try? await Task.sleep(for: .milliseconds(250))
                if focus == nil { focus = arrival }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sport.list.card")
        }
    }

    private func header(live: Int) -> some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                if !kicker.isEmpty {
                    Text(kicker).font(.system(size: PigType.kicker, weight: .bold)).foregroundStyle(Color.pigAccentText).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(title).font(.system(size: count == nil ? PigType.sectionTitle : PigType.pageTitle, weight: .heavy))
                        .lineLimit(1)
                    if let count {
                        Text(count).font(.system(size: PigType.cardTitle)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    } else if let note = R.liveNote(live) {
                        Text("· \(note)").font(.system(size: PigType.caption, weight: .semibold))
                            .foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(count.map { [title, $0].joined(separator: ", ") }
                                     ?? [kicker, R.title(title, live: live)].filter { !$0.isEmpty }.joined(separator: ", ")))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("sport.list.heading")
            if let accessory {
                Spacer(minLength: PigSpacing.m)
                accessory.focusSection()
            }
        }
    }

    /// Filled across the rows (the live ones form the top row), each item on its own tile, the page's row height.
    private func grid(_ ordered: [Item], layout: SportListCardRules.Layout) -> some View {
        VStack(alignment: .leading, spacing: CGFloat(R.rowGap)) {
            ForEach(Array(R.rows(ordered, columns: layout.columns).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: CGFloat(R.columnGap)) {
                    ForEach(line) { item in
                        row(item)
                            .focused($focus, equals: item.id)
                            .frame(width: CGFloat(layout.columnWidth), height: CGFloat(R.row))
                            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                    }
                }
            }
        }
        .focusSection()
    }
}
#endif
