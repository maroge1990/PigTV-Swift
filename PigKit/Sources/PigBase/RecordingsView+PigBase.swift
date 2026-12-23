import Combine
import SwiftUI

// The Recordings tab's shared sizes. What the page lists is `RecordingsHome`, `RecordedRules` and `ScheduledRules` (pure,
// tested); its views are in RecordingsUI.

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
    #else
    package static let pagePadding: CGFloat = 20
    package static let gap: CGFloat = 18
    package static let featuredArtWidth: CGFloat = 500
    package static let featuredArtHeight: CGFloat = 282
    package static let cardWidth: CGFloat = 250
    package static let cardBadge: CGFloat = 46
    package static let spacing: CGFloat = PigSpacing.l
    #endif
    package static let artRatio: CGFloat = 16 / 9
}
