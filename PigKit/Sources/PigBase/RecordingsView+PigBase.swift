import Combine
import SwiftUI

// D-44 batch 5 (Apple 119, R5-Recordings-*): the Recordings tab. No library: the featured recording across the top
// (Continue, else the newest), the rest as large cards, and Coming up as a slim strip at the bottom whose "All ›" opens
// Scheduled. The iPhone draws the same recordings as a swipeable card stack, with Coming up as a fixed card at the
// bottom that opens Scheduled. What it lists is `RecordingsHome` (pure, tested).

/// Sizes for the Recordings tab.
package enum RecordingsMetrics {
    /// S7 (D-85): a clash's warning tint.
    nonisolated package static let clashTint: Double = 0.14
    #if os(tvOS)
    package static let pagePadding: CGFloat = 40
    package static let gap: CGFloat = 28
    package static let featuredArtWidth: CGFloat = 760
    package static let featuredArtHeight: CGFloat = 428
    package static let cardWidth: CGFloat = 330
    package static let cardBadge: CGFloat = 70
    package static let spacing: CGFloat = PigSpacing.l
    package static let title: Font = .system(size: PigType.body, weight: .semibold)
    package static let detail: Font = .system(size: PigType.caption)
    #else
    package static let pagePadding: CGFloat = 20
    package static let gap: CGFloat = 18
    package static let featuredArtWidth: CGFloat = 500
    package static let featuredArtHeight: CGFloat = 282
    package static let cardWidth: CGFloat = 250
    package static let cardBadge: CGFloat = 46
    package static let spacing: CGFloat = PigSpacing.l
    package static let title: Font = .subheadline.weight(.semibold)
    package static let detail: Font = .caption
    #endif
    package static let artRatio: CGFloat = 16 / 9
    /// #229 (Mark, 4 Nov 2026): the iPhone's recording card, empty card and Coming up card share one edge, the page
    /// header's (PigPageHeaderMetrics.edge). Before Apple 149 they sat 28, 20 and 12 pt in: three widths.
    package static let phoneEdge: CGFloat = 16
    /// The iPhone recording card's height while the first answer loads (a placeholder of the card's size, no jump).
    package static let phoneCardHeight: CGFloat = 420
    /// #280: the Coming up strip's and the iPhone's Coming up card's heights, for their placeholders while loading.
    #if os(tvOS)
    package static let comingUpStripHeight: CGFloat = 78
    #else
    package static let comingUpStripHeight: CGFloat = 52
    #endif
    package static let comingUpCardHeight: CGFloat = 84
}
