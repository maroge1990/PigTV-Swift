import SwiftUI

package enum GuideTypography {
    package static var body: Font {
        #if os(tvOS)
        .system(size: PigType.body)
        #else
        .subheadline
        #endif
    }
    package static var small: Font {
        #if os(tvOS)
        .system(size: PigType.secondary)
        #else
        .caption
        #endif
    }
}

extension Color {
    // Guide surfaces: clearly separated from the page in both appearances.
    package static func guideCell(_ scheme: ColorScheme) -> Color {
        Color.pigRaised
    }
    // Neutral translucent logo backing: darker in light mode so the tile is
    // clearly separated from the page, lighter grey in dark mode and over video.
    package static func logoTile(_ scheme: ColorScheme) -> Color {
        Color.pigSecondary.opacity(scheme == .dark ? 0.38 : 0.42)
    }
}
