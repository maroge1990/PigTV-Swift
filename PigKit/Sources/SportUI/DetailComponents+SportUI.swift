import SwiftUI
import PigBase
import PigState
import PlayerCore
import SportCore

// Build 28 consistency pass: the parts every detail screen is built from, so
// Programme, Channel, Schedule, Recording, Search, Jump to… and the sign-in
// screens share one language with Home and the guide: the page background,
// a hero card over the channel's blurred logo colours, `guideCell` surfaces,
// the pink focus family (PigSecondaryButtonStyle / PigSurfaceButtonStyle /
// PigPrimaryButtonStyle / GuideFilterStyle) and one type scale.

/// Type scale for detail screens (tvOS sizes; iOS uses text styles).
package enum DetailType {
    #if os(tvOS)
    package static let title: Font = .system(size: PigType.hero, weight: .bold)
    package static let pageTitle: Font = .system(size: PigType.sectionTitle, weight: .bold)
    package static let channel: Font = .system(size: PigType.cardTitle, weight: .semibold)
    package static let meta: Font = .system(size: PigType.body, weight: .medium)
    package static let body: Font = .system(size: PigType.cardTitle)
    package static let rowTitle: Font = .system(size: PigType.cardTitle, weight: .semibold)
    package static let rowDetail: Font = .system(size: PigType.secondary)
    package static let eyebrow: Font = .system(size: PigType.secondary, weight: .bold)
    package static let section: Font = .system(size: PigType.body, weight: .semibold)
    package static let button: Font = .system(size: PigType.body, weight: .medium)
    #else
    package static let title: Font = .title.bold()
    package static let pageTitle: Font = .title2.bold()
    package static let channel: Font = .headline
    package static let meta: Font = .subheadline
    package static let body: Font = .body
    package static let rowTitle: Font = .headline
    package static let rowDetail: Font = .subheadline
    package static let eyebrow: Font = .caption.bold()
    package static let section: Font = .headline
    package static let button: Font = .body
    #endif
}

/// The page's own presentation background, except in the iPad's pop-up host (1.11.1, item 14: the host's is the one).
private struct DetailPresentationBackground: ViewModifier {
    let hosted: Bool

    func body(content: Content) -> some View {
        if hosted {
            content
        } else {
            content.presentationBackground { PigPageBackground() }
        }
    }
}

/// A full-screen detail page: the app's page background, a scroll view, and
/// content at a comfortable width. iOS gets a Done button (tvOS uses Menu).
package struct DetailPage<Content: View>: View {
    package var title: String? = nil
    /// D-44 (#49): pushed on a tab's NavigationStack (Back pops; the system back button on iOS, a "‹ TV Guide"
    /// caption on the TV) instead of presented over it.
    package var pushedFrom: String? = nil
    @ViewBuilder package var content: Content
    @Environment(\.dismiss) private var dismiss
    /// 1.11.1 (Codex round 2): in the iPad's pop-up host (the sport event card) Done closes the pop-up, which no SwiftUI
    /// presentation holds, and the page sets no presentation background of its own.
    @Environment(\.pigPopUpDismiss) private var closePopUp

    package var body: some View {
        if let pushedFrom {
            scroll(back: pushedFrom)
                .background(PigPageBackground())
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        } else {
            NavigationStack {
                scroll(back: nil)
                    .background { pageBackground }
                    #if os(iOS)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { done() } } }
                    #endif
            }
            .modifier(DetailPresentationBackground(hosted: closePopUp != nil))
        }
    }

    private func done() {
        if let closePopUp { closePopUp() } else { dismiss() }
    }

    /// The page's background on a page of its own; in the iPad's pop-up host (the sport event card) the card's surface
    /// (Codex fix check 1: the page background is opaque and is not the card's).
    @ViewBuilder
    private var pageBackground: some View {
        if closePopUp != nil {
            Color.pigSurface
        } else {
            PigPageBackground()
        }
    }

    private func scroll(back: String?) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: DetailMetrics.spacing) {
                    // N5 (D-85): nothing is drawn for Back on the television; Menu goes back.
                    if let title {
                        HStack(spacing: PigSpacing.m) {
                            PigBrandMark(width: 58, height: 48)
                                .accessibilityHidden(true)
                            Text(title).font(DetailType.pageTitle)
                        }
                    }
                    content
                }
                #if os(tvOS)
                .padding(.vertical, PigSpacing.l)
                #else
                .padding(PigSpacing.xl)
                #endif
                .frame(maxWidth: DetailMetrics.pageWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollClipDisabled()
            #if os(tvOS)
            // Covers and sheets do not always inherit the app's default.
            .buttonStyle(PigSecondaryButtonStyle())
            #endif
    }

    package init(title: String? = nil, pushedFrom: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.pushedFrom = pushedFrom
        self.content = content()
    }
}

/// The channel's logo tile (the guide's neutral tile, adaptive).
package struct ChannelLogoTile: View {
    package let logo: String?
    package let client: APIClient?
    package let name: String
    package var size = DetailMetrics.logo
    @Environment(\.colorScheme) private var scheme

    package var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.logoTile(scheme))
            if logo != nil {
                ChannelArtwork(logo: logo, client: client)
                    .padding(.horizontal, size.width * 0.1).padding(.vertical, size.height * 0.12)
            } else {
                Text(name).font(DetailType.rowDetail.weight(.semibold)).multilineTextAlignment(.center)
                    .lineLimit(3).pigMinimumScale(0.6, size: PigType.secondary).padding(PigSpacing.s)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    package init(logo: String?, client: APIClient?, name: String, size: CGSize = DetailMetrics.logo) {
        self.logo = logo
        self.client = client
        self.name = name
        self.size = size
    }
}

/// Small label above a title ("On now", "Tomorrow"), in the words' own case (N2: no capitals, no letter-spacing).
package struct Eyebrow: View {
    package let text: String
    package var colour: Color = .pigAccentText
    package var body: some View {
        Text(text).font(DetailType.eyebrow).foregroundStyle(colour)
    }

    package init(text: String, colour: Color = .pigAccentText) {
        self.text = text
        self.colour = colour
    }
}

/// A section heading on a detail page (Settings uses the same).
package struct PigSectionHeader: View {
    package let title: String
    package var body: some View {
        Text(title).font(DetailType.section).foregroundStyle(.secondary)
            .padding(.top, PigSpacing.s)
            .accessibilityAddTraits(.isHeader)
    }

    package init(title: String) {
        self.title = title
    }
}

/// The row of actions under a hero. On tvOS it is a focus section so Down
/// from the hero lands in it.
package struct DetailActions<Content: View>: View {
    @ViewBuilder package var content: Content
    package var body: some View {
        #if os(tvOS)
        HStack(spacing: PigSpacing.l) { content }
            .font(DetailType.button)
            .focusSection()
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PigSpacing.m) { content }
            VStack(alignment: .leading, spacing: PigSpacing.m) { content }
        }
        .buttonStyle(PigSecondaryButtonStyle()) // #243: the one primary keeps its own style
        #endif
    }

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
}

extension View {
    /// Keep native field surfaces and focus rendering on both platforms.
    @ViewBuilder
    package func pigField() -> some View {
        #if os(tvOS)
        // Preserve the existing footprint without a second shape behind the native capsule.
        self.padding(.horizontal, PigSpacing.xs).padding(.vertical, PigSpacing.xxs)
        #else
        // #243: the television's capsule on the card's surface, not the system's black rounded rectangle
        self.textFieldStyle(.plain)
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .background(Color.pigSurface, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.pigBorder, lineWidth: 1) }
        #endif
    }

    /// A detail page over the current one: full screen on tvOS (a tvOS
    /// sheet is a narrow panel), a sheet on iOS. #14: every such page closes when playback is started from outside it
    /// (a Top Shelf channel, a "watch when it starts" timer): the player cannot present over a cover.
    @ViewBuilder
    package func detailCover<Item: Identifiable, Page: View>(item: Binding<Item?>, @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item) { page($0).pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #else
        sheet(item: item) { page($0).pigPopUpOverPage().pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #endif
    }

    /// As above, with an action once the page has gone (play after a
    /// cover closes: the player cannot present over another cover).
    @ViewBuilder
    package func detailCover<Item: Identifiable, Page: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void,
                                                     @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item, onDismiss: onDismiss) { page($0).pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #else
        sheet(item: item, onDismiss: onDismiss) { page($0).pigPopUpOverPage().pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #endif
    }

    @ViewBuilder
    package func detailCover<Page: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                 @ViewBuilder page: @escaping () -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) { page().pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in isPresented.wrappedValue = false }
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss) { page().pigPopUpOverPage().pigCountsAsUp() }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in isPresented.wrappedValue = false }
        #endif
    }
}
