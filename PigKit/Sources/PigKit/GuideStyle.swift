import SwiftUI

// The guide's shared look (split out of GuideView.swift in build 39): tiles (#280: the retry banner gave way to PigStaleNotice),
// metrics, typography and colours, also used by other screens.

// Logo tile for the channel column. The logo replaces the channel name; the
// name is only drawn here when no artwork is available.
struct ChannelTile: View {
    let name: String
    // Build 29: no channel number on the tile (Mark: it obscured logos and
    // is not important to him); numbers appear only as muted text beside a
    // channel's name (`ChannelNumberText`).
    let logo: String?
    let client: APIClient?
    /// The TV Guide's pinned tile under focus (#293): the focus fill over the backing, under the logo.
    var focused = false
    /// Q1 A (D-85 S4): a favourite channel: the follow tint over the backing and a rose star after its name (the logo is
    /// the name when there is one, so the star sits at the logo's trailing foot).
    var favourite = false
    @Environment(\.colorScheme) private var scheme

    /// The focus fill a focused tile takes (#293: lift, ring and tint everywhere), nil at rest.
    static func focusFill(focused: Bool) -> Color? { focused ? PigFocus.fill : nil }

    /// S4: the follow tint (rose 10%), never an outline.
    static func followTint(favourite: Bool) -> Color? { favourite ? Color.pigAccent.opacity(0.1) : nil }

    var body: some View {
        ZStack {
            // The only app-provided artwork backing: one neutral translucent
            // tile, the same for every channel, with the logo inset so it
            // never touches the tile edge.
            RoundedRectangle(cornerRadius: PigRadius.compact).fill(Color.logoTile(scheme))
            if let tint = Self.followTint(favourite: favourite) {
                RoundedRectangle(cornerRadius: PigRadius.compact).fill(tint)
            }
            if let tint = Self.focusFill(focused: focused) {
                RoundedRectangle(cornerRadius: PigRadius.compact).fill(tint)
            }
            if logo != nil {
                ChannelArtwork(logo: logo, client: client)
                    .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
                    .overlay(alignment: .bottomTrailing) { if favourite { FavouriteStar() } }
            } else {
                // Two lines at 23 pt fill the 72 pt tile on the television (#279); three on touch.
                (Text(name) + (favourite ? Text(" ★").foregroundStyle(Color.pigAccent) : Text("")))
                    .font(GuideTypography.small.weight(.semibold)).lineLimit(PigType.minimum > 0 ? 2 : 3)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center).pigMinimumScale(0.7, size: PigType.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// S4's star after a followed or favourite name, in rose.
struct FavouriteStar: View {
    var body: some View {
        Text("★").font(GuideTypography.small.weight(.semibold)).foregroundStyle(Color.pigAccent)
            .accessibilityLabel("Favourite")
            .accessibilityIdentifier("guide.channel.favourite")
    }
}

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

// Lets a label style be chosen at runtime (SwiftUI's styles are distinct types).
package struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    package init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    package func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

extension Color {
    // Guide surfaces: clearly separated from the page in both appearances.
    static func guideCell(_ scheme: ColorScheme) -> Color {
        Color.pigRaised
    }
    // Neutral translucent logo backing: darker in light mode so the tile is
    // clearly separated from the page, lighter grey in dark mode and over video.
    static func logoTile(_ scheme: ColorScheme) -> Color {
        Color.pigSecondary.opacity(scheme == .dark ? 0.38 : 0.42)
    }
}
