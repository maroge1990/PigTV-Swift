import SwiftUI
import ImageIO

// D-43 (1 Nov, DESIGN.md › Apple TV sport pages): the one banner on the Sport front page and on every sport page. 250 pt
// high under the app's tabs: the hero on the left (kicker, title, one line, Watch / Record or Remind me, over the faded
// badge or the F1 circuit map) and, split by a thin line, a list on the right inside the same banner: three items on the television (four on
// touch), then a "5 more · …" line; moving focus down scrolls the list inside the banner, which never grows. Selecting an item flips
// the hero (front page) or the league (sport page). With one item (one league) the banner runs full width, with no list
// and no line, and the badge or map moves to the right. The items are drawn in the order given (the server's: the
// account's order, anything playing now first, C-R since 0427); the banner never re-sorts them. What it draws of a game
// is the caller's: spoiler-free is applied before the hero's words reach it.

enum SportBannerMetrics {
    #if os(tvOS)
    static let height: CGFloat = 250
    static let radius = PigRadius.hero
    static let padding = EdgeInsets(top: 20, leading: 32, bottom: 20, trailing: 22)
    static let listWidth: CGFloat = 540
    static let gap: CGFloat = 28
    static let listInset: CGFloat = 24
    /// Brand 1.8 §15 (#279): a list row is a 56 pt focus target with 23 pt text.
    static let row: CGFloat = 56
    static let rowGap: CGFloat = 8
    static let rowBadge: CGFloat = 32
    /// Room around the list's rows inside the list (which clips): a focused row's ring, lift and shadow
    /// (`PigFocusLift.listRow`) stay visible; less than `rowGap`, so a row outside the window never shows.
    static let focusRoom: CGFloat = 6
    static let back: CGFloat = 56
    static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
    static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
    static let line: Font = .system(size: PigType.secondary)
    static let rowTitle: Font = .system(size: PigType.caption, weight: .bold)
    static let badgeSize: CGFloat = 300
    static let map = CGSize(width: 420, height: 220)
    #else
    static let height: CGFloat = 220
    static let radius = PigRadius.hero
    static let padding = EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 16)
    static let listWidth: CGFloat = 340
    static let gap: CGFloat = 18
    static let listInset: CGFloat = 16
    static let row: CGFloat = 32
    static let rowGap: CGFloat = 5
    static let rowBadge: CGFloat = 20
    static let focusRoom: CGFloat = 0
    static let back: CGFloat = 44
    static let kicker: Font = .caption.weight(.bold)
    static let title: Font = .title.weight(.heavy)
    static let line: Font = .subheadline
    static let rowTitle: Font = .subheadline.weight(.bold)
    static let badgeSize: CGFloat = 200
    static let map = CGSize(width: 280, height: 150)
    #endif
    /// The window's rows: the list's fixed height.
    static var listHeight: CGFloat { CGFloat(SportBannerWindow.visible) * row + CGFloat(SportBannerWindow.visible - 1) * rowGap }
}

/// The hero's buttons in one row. #298: in an iPad's portrait banner the hero is about 300 pt wide, and the buttons
/// squeezed their words onto two lines, breaking inside them ("Watc/h", "Recor/d"). The row now takes the first that
/// fits: the buttons as drawn; without their symbols; then on one line, the words shrunk (to `minimumScale`) and, past
/// that, cut short. A word is never broken across lines. The Apple TV's hero has room for them as drawn, and its first
/// button is the page's default focus, so it draws the one row (no second copy of a focus binding).
struct SportBannerActions<Actions: View>: View {
    @ViewBuilder let actions: () -> Actions
    static var minimumScale: CGFloat { 0.7 }

    var body: some View {
        #if os(tvOS)
        HStack(spacing: PigSpacing.s) { actions() }.lineLimit(1)
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PigSpacing.s) { actions() }
            HStack(spacing: PigSpacing.s) { actions() }.labelStyle(.titleOnly)
            HStack(spacing: PigSpacing.s) { actions() }.labelStyle(.titleOnly)
                .lineLimit(1).minimumScaleFactor(Self.minimumScale)
        }
        #endif
    }
}
