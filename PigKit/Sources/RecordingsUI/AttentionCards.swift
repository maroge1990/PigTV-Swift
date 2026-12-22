import SwiftUI
import PigBase
import PigState
import RecordingsCore
import SportCore
import SportUI

// #416 (Mark, 22 Dec 2026: option C; app-review/attention/AttentionBoard.png): on the Apple TV and the iPad a missed or
// failed recording is an amber card in Recorded's library, where the recording would have been. A press opens its pop-up
// with one action, Delete, at once with Undo. The iPhone keeps its Needs attention list (`ScheduledPage`).

nonisolated extension AttentionItem {
    var title: String {
        switch self {
        case .schedule(let item): item.title
        case .recording(let item): item.title
        }
    }

    /// When it should have been recorded.
    var date: Date? {
        switch self {
        case .schedule(let item): item.start
        case .recording(let item): item.started
        }
    }

    var channel: String? {
        switch self {
        case .schedule(let item): item.channel_name
        case .recording(let item): item.channel_name
        }
    }

    /// The card's amber word.
    var word: String {
        if case .schedule(let item) = self, item.status == "missed" { return "Missed" }
        return "Failed"
    }
}

/// What the library's grid draws, in order: its tiles, and each missed or failed recording in its place among them.
nonisolated enum LibraryEntry: Identifiable {
    case tile(RecordedRules.Tile)
    case attention(AttentionItem)

    var id: String {
        switch self {
        case .tile(let tile): tile.id
        case .attention(let item): "a:" + item.id
        }
    }

    static func merged(_ library: [RecordedRules.Tile], attention: [AttentionItem], sort: RecordedRules.Sort) -> [LibraryEntry] {
        var before: [Int: [AttentionItem]] = [:]
        for item in attention {
            before[RecordedRules.place(date: item.date ?? .distantPast, title: item.title, in: library, by: sort), default: []].append(item)
        }
        return (0...library.count).flatMap { index -> [LibraryEntry] in
            let items = (before[index] ?? []).sorted { a, b in
                switch sort {
                case .newest: (a.date ?? .distantPast) > (b.date ?? .distantPast)
                case .oldest: (a.date ?? .distantPast) < (b.date ?? .distantPast)
                case .title: RecordedRules.fold(a.title) < RecordedRules.fold(b.title)
                }
            }
            return items.map(LibraryEntry.attention) + (library.indices.contains(index) ? [.tile(library[index])] : [])
        }
    }
}

/// The amber card's pop-up asked.
struct AttentionRequest: Identifiable {
    let id = UUID()
    let item: AttentionItem
    let look: RecordedLook
    let meta: String
}

/// The library's card (`SportHomeCard`) on the warning tint, its amber word where a recording has its length.
struct AttentionCard: View {
    let item: AttentionItem
    let look: RecordedLook
    let client: APIClient
    let metrics: SportHomeCardMetrics

    var body: some View {
        SportHomeCard(left: look.competition ?? item.channel, corner: .problem(item.word), content: content, league: look.league,
                      client: client, metrics: metrics)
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

    /// VoiceOver: what the card shows, in reading order.
    static func words(_ item: AttentionItem, look: RecordedLook, day: String?) -> String {
        [look.sides.count == 2 ? "\(look.sides[0].name) v \(look.sides[1].name)" : look.title, look.competition ?? item.channel,
         item.word, day].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The pop-up: the header, then Delete (focused). Back or a tap outside closes it.
struct AttentionOptionsCard: View {
    let request: AttentionRequest
    let client: APIClient
    let delete: () -> Void
    let close: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            Button(action: delete) { Text("Delete").foregroundStyle(Color.pigDangerText).lineLimit(1) }
                .buttonStyle(RecordedRowStyle())
                .focused($focused)
                .accessibilityIdentifier("attention.delete")
        }
        .padding(RecordedHeaderMetrics.cardPadding)
        .frame(width: RecordedHeaderMetrics.cardWidth)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, true)
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("attention.options")
    }
}
