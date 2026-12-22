import SwiftUI

enum DetailMetrics {
    #if os(tvOS)
    /// Round 53 (R53TvProgramme): the hero x 80–1206, "Later on" from x 1270.
    static let tvHeroWidth: CGFloat = 1126
    static let tvColumnGap: CGFloat = 64
    static let pageWidth: CGFloat = .infinity
    static let readingWidth: CGFloat = 1100
    static let heroPadding: CGFloat = 52
    static let logo = CGSize(width: 208, height: 117)
    static let smallLogo = CGSize(width: 104, height: 58)
    static let timeColumn: CGFloat = 170
    static let spacing: CGFloat = PigSpacing.xl
    static let radius = PigRadius.hero
    #else
    static let pageWidth: CGFloat = 820
    static let readingWidth: CGFloat = 680
    static let heroPadding: CGFloat = 20
    static let logo = CGSize(width: 112, height: 63)
    static let smallLogo = CGSize(width: 72, height: 40)
    static let timeColumn: CGFloat = 84
    static let spacing: CGFloat = PigSpacing.xl
    static let radius = PigRadius.hero
    #endif
}

extension Notification.Name {
    /// #14: close every detail page, so the player can present (AppModel.playOverCovers).
    static let pigCloseCovers = Notification.Name("PigTV.closeCovers")
}
