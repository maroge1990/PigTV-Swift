import SwiftUI
import PigBase
import SportCore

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

package enum SportFrontMetrics {
    #if os(tvOS)
    package static let panelHeight: CGFloat = 470
    package static let barHeight: CGFloat = 150
    package static let topInset = EdgeInsets(top: 30, leading: 56, bottom: 22, trailing: 56)
    package static let barInset: CGFloat = 44
    package static let ladderWidth: CGFloat = 360
    package static let ladderRow: CGFloat = 36
    package static let ladderPos: CGFloat = 40
    package static let divider: CGFloat = 110
    package static let tile: CGFloat = 108
    package static let openTile: CGFloat = 446
    package static let tileLogo: CGFloat = 60
    package static let sessionWidth: CGFloat = 176
    /// TestFlight 504 (A9): the narrowest a session tile gets when a weekend's five do not fit beside the words.
    package static let sessionMinWidth: CGFloat = 132
    package static let sessionHeight: CGFloat = 128
    package static let todayLine = CGSize(width: 4, height: 72)
    /// Build 2 (D6): the 4 pt divider between the live tiles and those to come, a tile high.
    package static let rowTodayLine = CGSize(width: 4, height: 170)
    package static let backdrop: CGFloat = 340
    // Build 2 (D6, D13; Q3 option B, M3 option A): one row of 236 x 170 tiles that never widen on focus (before: 240 x
    // 140, opening to 580); the header row's room went to the taller tiles and the 90 pt sport buttons.
    package static let miniWidth: CGFloat = 236
    package static let miniHeight: CGFloat = 170
    package static let rowLabelGap: CGFloat = PigSpacing.s
    package static let miniBadge: CGFloat = 36
    package static let miniPadding: CGFloat = 16
    package static let liveDot: CGFloat = 12
    /// 1.4.1: wide enough for the longest next date at full size ("Next Wed 12:45 pm", 223 pt; 236 cut it off). The text
    /// is at the brand's television minimum already, so the button grows, not the text down (SportFrontBannersTests).
    package static let chip = CGSize(width: 264, height: 90)
    package static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
    package static let title: Font = .system(size: PigType.hero, weight: .heavy)
    package static let meta: Font = .system(size: PigType.cardTitle)
    package static let session: Font = .system(size: PigType.cardTitle, weight: .bold)
    package static let small: Font = .system(size: PigType.caption)
    package static let ladder: Font = .system(size: PigType.body, weight: .semibold)
    package static let tileTitle: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let chipText: Font = .system(size: PigType.caption, weight: .heavy)
    package static let label: Font = .system(size: PigType.caption, weight: .bold)
    package static let score: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let name: Font = .system(size: PigType.secondary, weight: .bold)
    package static let sport: Font = .system(size: PigType.cardTitle, weight: .heavy)
    package static let noteTitle: Font = .system(size: PigType.body, weight: .bold)
    #else
    package static let panelHeight: CGFloat = 360
    package static let barHeight: CGFloat = 112
    package static let topInset = EdgeInsets(top: 24, leading: 32, bottom: 16, trailing: 32)
    package static let barInset: CGFloat = 28
    package static let ladderWidth: CGFloat = 220
    package static let ladderRow: CGFloat = 24
    package static let ladderPos: CGFloat = 26
    package static let divider: CGFloat = 76
    package static let tile: CGFloat = 76
    package static let openTile: CGFloat = 300
    package static let tileLogo: CGFloat = 42
    package static let sessionWidth: CGFloat = 116
    package static let sessionMinWidth: CGFloat = 88
    package static let sessionHeight: CGFloat = 84
    package static let todayLine = CGSize(width: 3, height: 50)
    package static let rowTodayLine = CGSize(width: 3, height: 116)
    package static let backdrop: CGFloat = 220
    package static let miniWidth: CGFloat = 170
    package static let miniHeight: CGFloat = 116
    package static let miniBadge: CGFloat = 24
    package static let miniPadding: CGFloat = 10
    package static let liveDot: CGFloat = 8
    package static let rowLabelGap: CGFloat = PigSpacing.m
    package static let chip = CGSize(width: 160, height: 52)
    package static let kicker: Font = .caption.weight(.bold)
    package static let title: Font = .largeTitle.weight(.heavy)
    package static let meta: Font = .subheadline
    package static let session: Font = .subheadline.weight(.bold)
    package static let small: Font = .caption
    package static let ladder: Font = .subheadline.weight(.semibold)
    package static let tileTitle: Font = .subheadline.weight(.heavy)
    package static let chipText: Font = .caption.weight(.heavy)
    package static let label: Font = .caption.weight(.bold)
    package static let score: Font = .headline.weight(.heavy)
    package static let name: Font = .subheadline.weight(.bold)
    package static let sport: Font = .headline.weight(.heavy)
    package static let noteTitle: Font = .subheadline.weight(.bold)
    #endif
    /// How faint the follow's logo is behind the panel (round 47: 14% on the team colour).
    package static let backdropOpacity = 0.14
}
