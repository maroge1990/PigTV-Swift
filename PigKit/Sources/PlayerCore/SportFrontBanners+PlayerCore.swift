import SwiftUI

// sport-followed-redesign (Mark, 8 Dec 2026; agreed board "AgreedTV", motion "AgreedTVMotion"): the Apple TV Sport front
// page's banner carousel (C-Z), one panel per follow in C-R's order; the current one full width with its neighbours
// peeking at the edges. Its top: the kicker, the event's name, the meta line, one rose button (and a second where
// needed), an F1 weekend's sessions or a Test's days, and the follow's logo faded on the right. Its bar: the ladder slice
// (or "No scores right now") and the event tiles, logo or circuit only, with a result chip, a corner dot for a recording
// and the "today" line; the selected tile is open (name and competition, or the date of a game to come), and moving across
// the tiles changes which event the top shows. Left of the first button, or right of the last session or tile, moves to
// the previous or next follow. What everything says is pure (`SportFrontBannerRules`). The iPad draws this page too;
// its peeks are tapped to move, and a swipe across the top moves too (504 item 27; since 1.11.1 item 2 the iPad's banners
// are a paging scroll that follows the finger).
// Build 2 (D9, D12; M2 option A): the banners are ONE horizontal strip of whole cards (1712 wide, a 1740 pitch on the
// television) moved by a single offset with one 0.6 s glide; every part of a card is fixed inside it (no per-part
// fades, offsets or matched geometry), and the neighbours are the same cards, dimmed with brightness and saturation
// (never opacity, so cards stay solid). `SportBannerStrip` is the layout, pure.

enum SportFrontMetrics {
    #if os(tvOS)
    static let panelHeight: CGFloat = 470
    static let barHeight: CGFloat = 150
    static let topInset = EdgeInsets(top: 30, leading: 56, bottom: 22, trailing: 56)
    static let barInset: CGFloat = 44
    static let ladderWidth: CGFloat = 360
    static let ladderRow: CGFloat = 36
    static let ladderPos: CGFloat = 40
    static let divider: CGFloat = 110
    static let tile: CGFloat = 108
    static let openTile: CGFloat = 446
    static let tileLogo: CGFloat = 60
    static let sessionWidth: CGFloat = 176
    /// TestFlight 504 (A9): the narrowest a session tile gets when a weekend's five do not fit beside the words.
    static let sessionMinWidth: CGFloat = 132
    static let sessionHeight: CGFloat = 128
    static let todayLine = CGSize(width: 4, height: 72)
    /// Build 2 (D6): the 4 pt divider between the live tiles and those to come, a tile high.
    static let rowTodayLine = CGSize(width: 4, height: 170)
    static let backdrop: CGFloat = 340
    // Build 2 (D6, D13; Q3 option B, M3 option A): one row of 236 x 170 tiles that never widen on focus (before: 240 x
    // 140, opening to 580); the header row's room went to the taller tiles and the 90 pt sport buttons.
    static let miniWidth: CGFloat = 236
    static let miniHeight: CGFloat = 170
    static let rowLabelGap: CGFloat = PigSpacing.s
    static let miniBadge: CGFloat = 36
    static let miniPadding: CGFloat = 16
    static let liveDot: CGFloat = 12
    /// 1.4.1: wide enough for the longest next date at full size ("Next Wed 12:45 pm", 223 pt; 236 cut it off). The text
    /// is at the brand's television minimum already, so the button grows, not the text down (SportFrontBannersTests).
    static let chip = CGSize(width: 264, height: 90)
    static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
    static let title: Font = .system(size: PigType.hero, weight: .heavy)
    static let meta: Font = .system(size: PigType.cardTitle)
    static let session: Font = .system(size: PigType.cardTitle, weight: .bold)
    static let small: Font = .system(size: PigType.caption)
    static let ladder: Font = .system(size: PigType.body, weight: .semibold)
    static let tileTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let chipText: Font = .system(size: PigType.caption, weight: .heavy)
    static let label: Font = .system(size: PigType.caption, weight: .bold)
    static let score: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let name: Font = .system(size: PigType.secondary, weight: .bold)
    static let sport: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let noteTitle: Font = .system(size: PigType.body, weight: .bold)
    #else
    static let panelHeight: CGFloat = 360
    static let barHeight: CGFloat = 112
    static let topInset = EdgeInsets(top: 24, leading: 32, bottom: 16, trailing: 32)
    static let barInset: CGFloat = 28
    static let ladderWidth: CGFloat = 220
    static let ladderRow: CGFloat = 24
    static let ladderPos: CGFloat = 26
    static let divider: CGFloat = 76
    static let tile: CGFloat = 76
    static let openTile: CGFloat = 300
    static let tileLogo: CGFloat = 42
    static let sessionWidth: CGFloat = 116
    static let sessionMinWidth: CGFloat = 88
    static let sessionHeight: CGFloat = 84
    static let todayLine = CGSize(width: 3, height: 50)
    static let rowTodayLine = CGSize(width: 3, height: 116)
    static let backdrop: CGFloat = 220
    static let miniWidth: CGFloat = 170
    static let miniHeight: CGFloat = 116
    static let miniBadge: CGFloat = 24
    static let miniPadding: CGFloat = 10
    static let liveDot: CGFloat = 8
    static let rowLabelGap: CGFloat = PigSpacing.m
    static let chip = CGSize(width: 160, height: 52)
    static let kicker: Font = .caption.weight(.bold)
    static let title: Font = .largeTitle.weight(.heavy)
    static let meta: Font = .subheadline
    static let session: Font = .subheadline.weight(.bold)
    static let small: Font = .caption
    static let ladder: Font = .subheadline.weight(.semibold)
    static let tileTitle: Font = .subheadline.weight(.heavy)
    static let chipText: Font = .caption.weight(.heavy)
    static let label: Font = .caption.weight(.bold)
    static let score: Font = .headline.weight(.heavy)
    static let name: Font = .subheadline.weight(.bold)
    static let sport: Font = .headline.weight(.heavy)
    static let noteTitle: Font = .subheadline.weight(.bold)
    #endif
    /// How faint the follow's logo is behind the panel (round 47: 14% on the team colour).
    static let backdropOpacity = 0.14
}
