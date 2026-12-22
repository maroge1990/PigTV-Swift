import SwiftUI

package enum DetailMetrics {
    #if os(tvOS)
    /// Round 53 (R53TvProgramme): the hero x 80–1206, "Later on" from x 1270.
    package static let tvHeroWidth: CGFloat = 1126
    package static let tvColumnGap: CGFloat = 64
    package static let pageWidth: CGFloat = .infinity
    package static let readingWidth: CGFloat = 1100
    package static let heroPadding: CGFloat = 52
    package static let logo = CGSize(width: 208, height: 117)
    package static let smallLogo = CGSize(width: 104, height: 58)
    package static let timeColumn: CGFloat = 170
    package static let spacing: CGFloat = PigSpacing.xl
    package static let radius = PigRadius.hero
    #else
    package static let pageWidth: CGFloat = 820
    package static let readingWidth: CGFloat = 680
    package static let heroPadding: CGFloat = 20
    package static let logo = CGSize(width: 112, height: 63)
    package static let smallLogo = CGSize(width: 72, height: 40)
    package static let timeColumn: CGFloat = 84
    package static let spacing: CGFloat = PigSpacing.xl
    package static let radius = PigRadius.hero
    #endif
}

extension Notification.Name {
    /// #14: close every detail page, so the player can present (AppModel.playOverCovers).
    package static let pigCloseCovers = Notification.Name("PigTV.closeCovers")
}
