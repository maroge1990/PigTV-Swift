import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// App 1.10.0 (iPad parity, part 3: the players; SPEC-1.10.0 P1-P6): the iPad's live sport, live TV and recording players
// translate the Apple TV's info card. One tap on the picture shows the card, the top pills and the middle transport (P1);
// the card's buttons open the lists above themselves (P6). These are the rules behind them, pure so they are tested
// without a player (`PadPlayerModelTests`); the views are PadPlayerViews.swift and PadPlayerChrome.swift. iPhone keeps
// `TouchPlayerChrome` and `RecordingTouchPlayer` unchanged.
//
// The spec gives the numbers for the 13-inch in landscape (1376 × 1032) and the 11-inch upright (820 × 1180). The other
// two (Claude's call, approved 14 Dec): the card stays pinned to the bottom with the same margins and stretches to the
// width; upright keeps the two tiers.

// MARK: Card

nonisolated enum PadPlayerLayout {
    enum Orientation: Equatable, Sendable { case landscape, portrait }

    static func orientation(_ screen: CGSize) -> Orientation { screen.width > screen.height ? .landscape : .portrait }

    /// The card's side margin: x 24 in landscape, x 16 upright.
    static func sideMargin(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 24 : 16 }
    /// Under the card, both ways (13-inch landscape: 816 + 192 = 1008 of 1032; 11-inch upright: 876 + 280 = 1156 of 1180).
    static let bottomMargin: CGFloat = 24
    static func cardHeight(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 192 : 280 }
    static var cornerRadius: CGFloat { PigRadius.padPlayerCard }

    /// The card in screen points.
    static func card(in screen: CGSize) -> CGRect {
        let way = orientation(screen)
        let margin = sideMargin(way), height = cardHeight(way)
        return CGRect(x: margin, y: screen.height - bottomMargin - height, width: max(0, screen.width - margin * 2),
                      height: height)
    }

    // MARK: Buttons (P5: as tight as the TV's)

    static let buttonCell: CGFloat = 80
    static let buttonPitch: CGFloat = 96
    static let buttonCircle: CGFloat = 52
    static let buttonLabel: CGFloat = 12
    /// From the circle to its two-line label.
    static let buttonLabelGap: CGFloat = 6
    /// The most buttons a card has (live sport: Audio & subtitles, Record, Last channel, Live games, Quality; live TV:
    /// Audio & subtitles, Favourite, Record, Last channel, Channels). The identity's room is kept for all five, so it never
    /// moves while Last channel or Audio & subtitles come and go.
    static let maxButtons = 5
    /// Landscape: five buttons from x 824 in the 1328 card leave 40 after the last (824 + 4 × 96 + 80 = 1288).
    static let landscapeButtonsInset: CGFloat = 40
    /// The identity ends this far before the first of five buttons (x 784 in the 13-inch card).
    static let identityClearance: CGFloat = 40
    /// The card's content inset (logos at the card's outer edges, the artwork slot, the start time).
    static let inset: CGFloat = 24

    static func buttonsWidth(_ count: Int) -> CGFloat {
        count > 0 ? CGFloat(count - 1) * buttonPitch + buttonCell : 0
    }

    /// Button `index` of `count`'s left edge in the card: landscape right-aligned (five from x 824 in the 13-inch card),
    /// upright centred in the second tier.
    static func buttonLeft(_ index: Int, of count: Int, cardWidth: CGFloat, _ orientation: Orientation) -> CGFloat {
        let first: CGFloat
        switch orientation {
        case .landscape: first = cardWidth - landscapeButtonsInset - buttonsWidth(count)
        case .portrait: first = ((cardWidth - buttonsWidth(count)) / 2).rounded()
        }
        return first + CGFloat(index) * buttonPitch
    }

    /// The circles' top in the card: beside the identity in landscape, the second tier upright.
    /// Landscape: the circles' centres on the logos' (y 56); upright the second tier.
    static func buttonTop(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 30 : 132 }

    // MARK: Identity

    /// The identity's span in the card: landscape from the inset to 40 before where five buttons start; upright the
    /// whole first tier.
    static func identity(cardWidth: CGFloat, _ orientation: Orientation) -> ClosedRange<CGFloat> {
        switch orientation {
        case .landscape:
            let end = buttonLeft(0, of: maxButtons, cardWidth: cardWidth, .landscape) - identityClearance
            return inset...max(inset, end)
        case .portrait:
            return inset...max(inset, cardWidth - inset)
        }
    }

    /// Top and height of the identity's block (the teams and score, or the artwork and its words).
    static let identityTop: CGFloat = 16
    static func identityHeight(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 96 : 92 }
    /// The live sport identity: logos 56, the score 48 heavy, the red dot and clock 13 semibold under it, names 20 bold.
    static let logo: CGFloat = 56
    static let score: CGFloat = 48
    static let clock: CGFloat = 13
    static let teamName: CGFloat = 20
    /// The names start (away) or end (home) this far from the score's slot.
    static let nameGap: CGFloat = 16
    /// The score's slot when it is short ("2 – 1", "v"); a longer one widens about its centre.
    static let scoreSlot: CGFloat = 112
    /// The score's slot: 112 for a short score or "v"; a long one (a Test match's) as wide as it needs, to 280 (it then
    /// scales down rather than pushing the names off).
    static func scoreWidth(_ score: String?) -> CGFloat {
        guard let score else { return scoreSlot }
        // At 48 heavy rounded a space is about 12 and anything else at most 30.
        let needed = score.reduce(CGFloat(0)) { $0 + ($1 == " " ? 12 : 30) }
        return min(280, max(scoreSlot, needed.rounded(.up)))
    }
    /// The grey line ('League · Round · Channel', 13 pt white 80 %) under the identity.
    static func greyLineCentre(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 124 : 118 }
    static let greyLine: CGFloat = 13
    /// The card's small type (the clock, the grey line, the progress row): 13 pt.
    static let small: CGFloat = 13

    /// The general card's artwork slot (16:9), as high as its text: the identity's height.
    static func artwork(_ orientation: Orientation) -> CGSize {
        let height: CGFloat = orientation == .landscape ? 112 : 100
        return CGSize(width: (height * 16 / 9).rounded(), height: height)
    }

    // MARK: Progress row

    /// The progress row's centre in the card, and its height (a 44 pt line for the slots' pills).
    static func progressCentre(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 162 : 252 }
    static let progressHeight: CGFloat = 40
    /// The bar: landscape x 144-1160 in the 13-inch card (168 kept at the right for Live and the clock or Go to live),
    /// upright x 144-644 in the 11-inch card; the start time and the live slot are equal, so the bar is centred.
    static func bar(cardWidth: CGFloat, _ orientation: Orientation) -> ClosedRange<CGFloat> {
        let left: CGFloat = 144
        let right = cardWidth - (orientation == .landscape ? 168 : 144)
        return left...max(left, right)
    }

    /// The live progress row's slots in the card. Sport (P3): the start time and the live slot are equal, so the bar is
    /// centred (`bar`). General (the TV's card): "Next …" keeps its slot at the right, the bar shortening for it.
    struct LiveProgress: Equatable, Sendable {
        var start: ClosedRange<CGFloat>
        var bar: ClosedRange<CGFloat>
        /// '● Live' and the clock, how far behind, or Go to live.
        var live: ClosedRange<CGFloat>
        var next: ClosedRange<CGFloat>?
    }

    static let slotGap: CGFloat = 8
    static func nextSlot(_ orientation: Orientation) -> CGFloat { orientation == .landscape ? 320 : 176 }
    static let liveSlot: CGFloat = 128

    static func liveProgress(cardWidth: CGFloat, _ orientation: Orientation, next: Bool) -> LiveProgress {
        let start = inset...(144 - slotGap)
        guard next else {
            let bar = bar(cardWidth: cardWidth, orientation)
            return LiveProgress(start: start, bar: bar, live: (bar.upperBound + slotGap)...max(bar.upperBound + slotGap, cardWidth - inset),
                                next: nil)
        }
        let nextLeft = cardWidth - inset - nextSlot(orientation)
        let live = (nextLeft - slotGap * 2 - liveSlot)...(nextLeft - slotGap * 2)
        let barRight = max(144, live.lowerBound - slotGap)
        return LiveProgress(start: start, bar: 144...barRight, live: live, next: nextLeft...(cardWidth - inset))
    }

    /// A recording's progress row: elapsed, the bar, remaining, then `slots` fixed slots for Skip break and Go to live
    /// (held for the whole play, so the bar never changes length while they come and go).
    struct RecordingProgress: Equatable, Sendable {
        var elapsed: ClosedRange<CGFloat>
        var bar: ClosedRange<CGFloat>
        var remaining: ClosedRange<CGFloat>
        var slots: [ClosedRange<CGFloat>]
    }

    static let recordingSlot: CGFloat = 136
    static let timeSlot: CGFloat = 88

    static func recordingProgress(cardWidth: CGFloat, _ orientation: Orientation, slots: Int) -> RecordingProgress {
        let elapsed = inset...(inset + timeSlot)
        let count = max(0, slots)
        let slotsWidth = CGFloat(count) * recordingSlot + CGFloat(max(0, count - 1)) * slotGap
        let slotsLeft = cardWidth - inset - slotsWidth
        let remainingRight = count == 0 ? cardWidth - inset : slotsLeft - slotGap * 2
        let remaining = (remainingRight - timeSlot)...remainingRight
        let bar = (elapsed.upperBound + slotGap * 2)...max(elapsed.upperBound + slotGap * 2, remaining.lowerBound - slotGap * 2)
        let ranges = (0..<count).map { index -> ClosedRange<CGFloat> in
            let left = slotsLeft + CGFloat(index) * (recordingSlot + slotGap)
            return left...(left + recordingSlot)
        }
        return RecordingProgress(elapsed: elapsed, bar: bar, remaining: remaining, slots: ranges)
    }

    // MARK: Middle transport (P4)

    static let skipCircle: CGFloat = 60
    static let pauseCircle: CGFloat = 80
    /// The skip circles' centres sit this far left and right of the Pause circle's.
    static let skipOffset: CGFloat = 120
    /// Upright, the transport sits this far above the picture's centre.
    static let portraitLift: CGFloat = 120
    /// P4: back and forward 10 s (the iPad's ±15 s are gone).
    static let skipSeconds: Double = 10

    /// The Pause circle's centre in screen points.
    static func transportCentre(in screen: CGSize) -> CGPoint {
        let lift = orientation(screen) == .portrait ? portraitLift : 0
        return CGPoint(x: screen.width / 2, y: screen.height / 2 - lift)
    }

    // MARK: Pills (P4)

    static let pillHeight: CGFloat = 44
    static let pillText: CGFloat = 15
    /// Below the safe area's top.
    static let pillTopGap: CGFloat = 16
}

// MARK: Lists (P6)

/// The lists the card's buttons open (Live games, Quality, Channels): above their button, attached by a caret, over a light
/// dim. As many rows as fit, capped at 8; the rest scroll inside with a visible scroll bar.
///
/// "As many as fit" (Claude's call, flagged in the 1.10.0 report): the list rises no higher than the top of the middle
/// transport's place (the transport fades while a list is open, so the two never meet), which gives the spec's 5 rows on
/// the 13-inch in landscape and 8 (the cap) on the 11-inch upright.
nonisolated enum PadPlayerList {
    static let rowHeight: CGFloat = 44
    /// The list's title line ("Live games", "Quality", "Channels").
    static let header: CGFloat = 36
    /// Inside the list, above the title and below the last row.
    static let padding: CGFloat = 12
    /// From the list's bottom to the card's top: the caret and a gap.
    static let caretGap: CGFloat = 20
    static let caret = CGSize(width: 24, height: 12)
    static let cap = 8
    static let width: CGFloat = 380
    static var cornerRadius: CGFloat { PigRadius.hero }
    /// A row's lead: a game's home badge, a channel's logo tile.
    static let rowBadge: CGFloat = 28
    static let rowLogo = CGSize(width: 48, height: 27)
    /// The light dim over the picture while a list is open.
    static let dim: Double = 0.25

    /// The height the list may use above the card on `screen`.
    static func available(in screen: CGSize) -> CGFloat {
        let card = PadPlayerLayout.card(in: screen)
        let transportTop = PadPlayerLayout.transportCentre(in: screen).y - PadPlayerLayout.pauseCircle / 2
        return max(0, card.minY - caretGap - transportTop)
    }

    /// How many rows show without scrolling: as many as fit in `available`, never more than 8 nor more than there are.
    static func visibleRows(available: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let fit = Int(((available - header - padding * 2) / rowHeight).rounded(.down))
        return max(1, min(count, cap, fit))
    }

    static func visibleRows(in screen: CGSize, count: Int) -> Int {
        visibleRows(available: available(in: screen), count: count)
    }

    /// More rows than show: the list scrolls with its scroll bar visible.
    static func scrolls(in screen: CGSize, count: Int) -> Bool { visibleRows(in: screen, count: count) < count }

    /// The list's height with `rows` rows showing.
    static func height(rows: Int) -> CGFloat { header + padding * 2 + CGFloat(rows) * rowHeight }

    /// The list's frame in screen points over the button whose centre is at `buttonX` (screen): centred on it, kept
    /// inside the card's margins; its bottom `caretGap` above the card.
    static func frame(in screen: CGSize, buttonX: CGFloat, count: Int) -> CGRect {
        let card = PadPlayerLayout.card(in: screen)
        let rows = visibleRows(in: screen, count: count)
        let height = height(rows: rows)
        let x = min(max(buttonX - width / 2, card.minX), card.maxX - width)
        return CGRect(x: x, y: card.minY - caretGap - height, width: width, height: height)
    }

    /// The caret's centre x in the list (it points at its button even where the list was kept inside the margins).
    static func caretX(listFrame: CGRect, buttonX: CGFloat) -> CGFloat {
        let half = caret.width / 2 + cornerRadius
        return min(max(buttonX, listFrame.minX + half), listFrame.maxX - half) - listFrame.minX
    }
}

// MARK: Buttons

/// The round buttons each iPad card has (SPEC-1.10.0 P2, P3, P5 and "Other players"), left to right. A button that does
/// not apply is left out and the rest close up, as on the TV (`PlayerButtons`).
nonisolated enum PadPlayerButton: String, Equatable, Hashable, Sendable {
    case tracks, favourite, record, lastChannel, liveGames, quality, channels, autoSkip

    /// Live sport (P2, P3): no Favourite (the favourite is the channel's), Live games and Quality as two buttons.
    static func liveSport(tracks: Bool, lastChannel: Bool) -> [PadPlayerButton] {
        [tracks ? .tracks : nil, .record, lastChannel ? .lastChannel : nil, .liveGames, .quality].compactMap { $0 }
    }

    /// Live TV (the TV's general card): Favourite kept; Channels opens the channel list (P6).
    static func liveGeneral(tracks: Bool, lastChannel: Bool) -> [PadPlayerButton] {
        [tracks ? .tracks : nil, .favourite, .record, lastChannel ? .lastChannel : nil, .channels].compactMap { $0 }
    }

    /// A recording: Auto-skip (when breaks were found) and Audio & subtitles (when the file has a choice). Pause is in the
    /// middle transport; Skip break and Go to live keep their slots on the progress row.
    static func recording(hasBreaks: Bool, tracks: Bool) -> [PadPlayerButton] {
        [hasBreaks ? .autoSkip : nil, tracks ? .tracks : nil].compactMap { $0 }
    }

    /// The buttons that open a list above themselves (P6).
    var opensList: Bool { self == .liveGames || self == .quality || self == .channels }

    var label: String {
        switch self {
        case .tracks: return "Audio & subtitles"
        case .favourite: return "Favourite"
        case .record: return "Record"
        case .lastChannel: return "Last channel"
        case .liveGames: return "Live games"
        case .quality: return "Quality"
        case .channels: return "Channels"
        case .autoSkip: return PlayerButtonText.autoSkipShort
        }
    }

    /// The SF Symbol in its circle; Live games and Quality draw words instead (`PadPlayerCard.circleText`).
    var icon: String {
        switch self {
        case .tracks: return "captions.bubble"
        case .favourite: return "heart"
        case .record: return "record.circle"
        case .lastChannel: return "arrow.uturn.backward"
        case .liveGames: return "sportscourt"
        case .quality: return "sparkles.tv"
        case .channels: return "list.bullet"
        case .autoSkip: return PlayerButtonText.autoSkipIcon(on: false)
        }
    }

    /// The accessibility identifier (the UI tests).
    var identifier: String { "player.pad.\(rawValue)" }
}

/// What the cards say (P2, P3).
nonisolated enum PadPlayerCard {
    /// P3: the live sport card has no Next; the general card keeps "Next …" on its progress row.
    static func showsNext(sport: Bool) -> Bool { !sport }

    /// P2: the Live games circle: how many other games are live (the one playing is not counted).
    static func liveGamesCircle(otherLiveGames: Int) -> String { "\(max(0, otherLiveGames))" }

    /// P2: the Quality circle: the quality playing now (4K, HD or SD): the picture's decoded height, else the server's
    /// measure of the channel, else the channel's name ("… UHD", "… 4K", "… HD"); a dash before any is known.
    static func qualityCircle(measured: MeasuredQuality?, channelName: String, decodedHeight: CGFloat) -> String {
        // Codex 1.10.0: what is decoding beats the server's measure and the name ("Fox Sports 4K" playing 720p says HD).
        let height = max(0, decodedHeight)
        if height >= 2000 { return "4K" }
        if height >= 700 { return "HD" }
        if height > 0 { return "SD" }
        if let label = measured?.known?.label { return word(label) }
        return nameQuality(channelName) ?? "–"
    }

    /// P2: what a Quality row says about its feed: its quality, in more detail than the circle ("4K · 50 fps", "HD 1080",
    /// "HD 720", "SD"), else what the name says, else nothing. (Commentary is not known to the app yet: nothing is said.)
    /// 1.12.1 (#399 item 9): the server label for the feed (`server`) before the name, as the Record pop-up list reads it.
    static func feedDetail(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String) -> String? {
        FeedQualityLabel.quality(measured: measured, server: server, channelName: channelName)
    }

    /// 1.11.1 (items 15, 16): a row of the player's Channel list: the channel's name alone (no number), the programme on now
    /// as its sub text.
    static func channelListRow(channelName: String, programme: String?) -> (title: String, detail: String?) {
        (channelName, programme)
    }

    /// 1.11.1 (items 15, 16): a row of the Quality list: the quality is the main line ("4K · 50 fps", "HD 1080"; "Quality
    /// unknown" when nothing says), the channel's name (no number) the sub text.
    static func qualityListRow(quality: String?, channelName: String) -> (title: String, detail: String?) {
        (quality ?? FeedQualityLabel.unknown, channelName)
    }

    /// #464 (live-switcher-rows B): a row of the Live games list, as the Apple TV switcher's game peek: the home side's
    /// badge, "short name score short name" (`PlayerGames.switcherScore`: "v" while a score is withheld), the away side's
    /// badge; the league alone under it (no channel). A game without two sides (a race) has its title and no badges.
    struct GameListRow: Equatable, Sendable {
        let title: String
        let detail: String
        let home: PlayerGame.Side?
        let away: PlayerGame.Side?
    }

    static func gameListRow(_ game: PlayerGame) -> GameListRow {
        guard let sides = game.sides, sides.count == 2 else {
            return GameListRow(title: game.title, detail: game.league, home: nil, away: nil)
        }
        let title = "\(sides[0].switcherName) \(PlayerGames.switcherScore(sides)) \(sides[1].switcherName)"
        return GameListRow(title: title, detail: game.league, home: sides[0], away: sides[1])
    }

    static func word(_ label: MeasuredQuality.Label) -> String {
        switch label {
        case .uhd: return "4K"
        case .fhd, .hd: return "HD"
        case .sd: return "SD"
        }
    }

    /// The quality a channel's name gives ("Fox Sports 4K", "Kayo UHD", "Seven HD"), as a word: nil when it says none.
    static func nameQuality(_ name: String) -> String? { FeedQualityLabel.nameQuality(name) }

    /// P2: the Live games list: every live game but the one playing (`PlayerGames.switcherGames`, the TV's L4).
    static func liveGames(_ games: [PlayerGame], playing: Int?) -> [PlayerGame] {
        PlayerGames.switcherGames(games, playing: playing)
    }

    /// P5: a name too long at 20 bold (scaled to 0.85) shows the short name ("Eagles").
    static let nameScale: CGFloat = 0.85
}

// MARK: Visibility (P1)

/// P1: one tap on the picture shows the card, the top pills and the middle transport together; the card's buttons open
/// the lists; a second tap hides everything. With a list open, a tap on the picture closes the list (P6) and leaves the
/// rest up.
nonisolated struct PadPlayerChromeState: Equatable, Sendable {
    var visible = true
    /// The open list's button, if any.
    var list: PadPlayerButton?
    /// Audio & subtitles is open (a centred card).
    var tracks = false

    mutating func tapPicture() {
        if tracks { tracks = false; return }
        if list != nil { list = nil; return }
        visible.toggle()
    }

    /// A list button: opens its list, or closes it when it is the one open (P6).
    mutating func tapListButton(_ button: PadPlayerButton) {
        guard button.opensList else { return }
        list = list == button ? nil : button
        tracks = false
        visible = true
    }

    mutating func openTracks() { list = nil; tracks = true; visible = true }

    /// A row was chosen: it switches and the list closes (P6).
    mutating func choseRow() { list = nil }

    /// The idle timer hides everything; it never runs while a list or Audio & subtitles is open (`panelOpen`).
    mutating func hide() { visible = false; list = nil; tracks = false }

    /// A list or Audio & subtitles is open: the idle timer waits.
    var panelOpen: Bool { list != nil || tracks }

    /// The middle transport shows with the card, and fades while a list is open (the list's place, P6).
    var showsTransport: Bool { visible && !panelOpen }
}
