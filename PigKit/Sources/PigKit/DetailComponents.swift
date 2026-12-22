import SwiftUI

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

/// D-44 (Apple 108): a page's hero card (R5-Programme-*, R5-Channel-*): the surface at the hero radius, no wash.
struct PigHeroCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) { content }
            .padding(DetailMetrics.heroPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }
}

/// #243 (Apple 170): the one hero for a programme, on the programme page and on the channel page (its programme on now).
/// The channel (small logo, name · number) with a status pill, the kicker, the title, date · times · length, progress
/// and what is left while it is on, the description, then the actions, inside the card on both pages. The channel page
/// adds its Up next column (`beside`): beside the hero on Apple TV, under a rule on touch. Before, the two pages laid
/// the same facts out two ways (a large logo and Watch inside the card on one, a small logo and the actions below the
/// card on the other).
struct ProgrammeHero<Actions: View>: View {
    let logo: String?
    let client: APIClient?
    let channelName: String
    /// "ABC TV · 2".
    let channelLine: String
    /// "On now", "Starts in 20 min", "Tomorrow", "Ended", "On now · REC".
    let kicker: String
    var kickerColour: Color = .pigAccentText
    /// The red dot before the kicker (the channel is recording).
    var recording = false
    /// nil: nothing in the guide right now.
    let title: String?
    let meta: String
    /// 0...1 while the programme is on.
    var progress: Double? = nil
    /// "29 min left".
    var remaining: String? = nil
    var description: String? = nil
    /// #56: the programme's LIVE / NEW badges and episode, under the title (nothing when it has none).
    var tags: ProgrammeTags? = nil
    var status: AnyView? = nil
    var beside: AnyView? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        PigHeroCard {
            #if os(tvOS)
            HStack(alignment: .top, spacing: PigSpacing.xl) {
                main.frame(maxWidth: .infinity, alignment: .leading)
                if let beside {
                    beside
                        .frame(width: ProgrammeHeroMetrics.besideWidth, alignment: .leading)
                        .padding(.leading, PigSpacing.xl)
                        .overlay(alignment: .leading) { Rectangle().fill(Color.pigBorder).frame(width: 1) }
                }
            }
            #else
            main
            if let beside {
                Rectangle().fill(Color.pigBorder).frame(height: 1).accessibilityHidden(true)
                beside
            }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("programme.hero")
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .top, spacing: PigSpacing.l) {
                HStack(spacing: PigSpacing.m) {
                    ChannelLogoTile(logo: logo, client: client, name: channelName, size: DetailMetrics.smallLogo)
                    Text(channelLine).font(DetailType.channel).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let status { status }
            }
            HStack(spacing: PigSpacing.s) {
                if recording {
                    // D-85 (rules 13, 41): recording now is the rose filled mark; red means live only.
                    PigRecordingMark(state: .recording)
                }
                Eyebrow(text: kicker, colour: kickerColour)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, PigSpacing.s)
            if let title {
                Text(title).font(DetailType.title).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let tags { ProgrammeTagsRow(tags: tags, title: title) }
                Text(meta).font(DetailType.meta).foregroundStyle(Color.pigSecondary).pigFigures()
            } else {
                Text("No programme information right now").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
            }
            if let progress {
                HStack(spacing: PigSpacing.m) {
                    PigProgressBar(fraction: progress, height: 6).frame(maxWidth: ProgrammeHeroMetrics.progressWidth)
                    if let remaining {
                        Text(remaining).font(DetailType.meta).foregroundStyle(Color.pigSecondary)
                            .pigFigures()
                    }
                }
            }
            if let description, !description.isEmpty {
                Text(description)
                    .font(DetailType.body).foregroundStyle(Color.pigSecondary).lineSpacing(6)
                    .frame(maxWidth: DetailMetrics.readingWidth, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, PigSpacing.xs)
            }
            DetailActions { actions }
                .padding(.top, PigSpacing.s)
        }
    }
}

nonisolated enum ProgrammeHeroMetrics {
    #if os(tvOS)
    static let besideWidth: CGFloat = 460
    static let progressWidth: CGFloat = 640
    #else
    static let besideWidth: CGFloat = 320
    static let progressWidth: CGFloat = 480
    #endif
}

/// N9 (D-85): a recording state at the hero's top right: the rose recording mark (a ring when set to record, filled while
/// it records or once recorded) and its words in the secondary colour. A schedule that waits is plain warning words with
/// no mark. Replaces the StatusPill (a red dot and red words on a red fill).
struct RecordingStatusMark: View {
    let state: PigRecordingState?
    let words: String

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            if let state { PigRecordingMark(state: state).accessibilityHidden(true) }
            Text(words).foregroundStyle(state == nil ? Color.pigWarning : Color.pigSecondary)
        }
        .font(DetailType.eyebrow)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("programme.recordingStatus")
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

    package init(logo: String?, client: APIClient?, name: String, size: DetailMetrics = DetailMetrics.logo) {
        self.logo = logo
        self.client = client
        self.name = name
        self.size = size
    }
}

/// C-A, build 29: a channel number as small, muted text placed after the
/// channel's name, never over artwork (Mark: numbers are secondary to him).
/// `Text(verbatim:)` so it is never locale-grouped.
package struct ChannelNumberText: View {
    package let number: String
    package let font: Font
    /// Over the player's always-dark chrome use a fixed white; elsewhere the
    /// hierarchy's tertiary style.
    package var onDark = false
    package var body: some View {
        Text(verbatim: number).font(font).pigFigures()
            .foregroundStyle(onDark ? AnyShapeStyle(Color.pigMediaText.opacity(0.5)) : AnyShapeStyle(.tertiary))
    }

    package init(number: String, font: Font, onDark: Bool = false) {
        self.number = number
        self.font = font
        self.onDark = onDark
    }
}

/// Small uppercase label above a title ("ON NOW", "TOMORROW").
package struct Eyebrow: View {
    package let text: String
    package var colour: Color = .pigAccentText
    package var body: some View {
        Text(text.uppercased()).font(DetailType.eyebrow).tracking(2.5).foregroundStyle(colour)
    }

    package init(text: String, colour: Color = .pigAccentText) {
        self.text = text
        self.colour = colour
    }
}

/// The pink progress bar (Home cards, detail heroes).
package struct PigProgressBar: View {
    package let fraction: Double
    package var height: CGFloat = 4
    package var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pigBorder)
                Capsule().fill(Color.pigAccent)
                    .frame(width: max(height, geometry.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    package init(fraction: Double, height: CGFloat = 4) {
        self.fraction = fraction
        self.height = height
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

/// Favourite toggle for detail screens: reads and writes BrowseModel's
/// favourites (so the guide's Favourites filter and Home agree at once).
package struct FavouriteButton: View {
    package let model: BrowseModel
    private let library: LibraryStore
    package let channel: Channel
    /// The words before the channel is a favourite (1.9.0: the iPad channel card says "Favourite").
    package let addTitle: String
    @State private var busy = false
    @State private var failed = false

    package init(model: BrowseModel, channel: Channel, addTitle: String = "Add to favourites") {
        self.model = model
        self.library = model.library
        self.channel = channel
        self.addTitle = addTitle
    }

    package var body: some View {
        let saved = model.isFavourite(channel)
        Button {
            Task {
                busy = true
                failed = !(await model.setFavourite(channel, !saved))
                busy = false
            }
        } label: {
            // 1.5.0 (R6): the one button look: words only, filling the width its group gives it.
            PigOneWidthLabel(failed ? "Try again" : (saved ? "In favourites" : addTitle))
        }
        .pigSecondaryButton()
        .disabled(busy)
        .accessibilityValue(saved ? "In favourites" : "Not in favourites")
        .accessibilityIdentifier("details.favourite")
    }
}

extension View {
    /// Keep native field surfaces and focus rendering on both platforms.
    @ViewBuilder
    func pigField() -> some View {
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
    func detailCover<Item: Identifiable, Page: View>(item: Binding<Item?>, @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #else
        sheet(item: item, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #endif
    }

    /// As above, with an action once the page has gone (play after a
    /// cover closes: the player cannot present over another cover).
    @ViewBuilder
    func detailCover<Item: Identifiable, Page: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void,
                                                     @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item, onDismiss: onDismiss, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #else
        sheet(item: item, onDismiss: onDismiss, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in item.wrappedValue = nil }
        #endif
    }

    @ViewBuilder
    func detailCover<Page: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                 @ViewBuilder page: @escaping () -> Page) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in isPresented.wrappedValue = false }
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: page)
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in isPresented.wrappedValue = false }
        #endif
    }
}

extension Notification.Name {
    /// #14: close every detail page, so the player can present (AppModel.playOverCovers).
    static let pigCloseCovers = Notification.Name("PigTV.closeCovers")
}

extension View {
    /// #179: a screen's own fullScreenCover or sheet (not a `detailCover`) closes for a play started from outside the
    /// screen too: `close` sets its presentation state back.
    func closesForOutsidePlay(_ close: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in close() }
    }
}

extension GuideProgramme {
    /// "8:30 – 10:00 pm".
    nonisolated var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
    /// "1 h 30 min", "45 min".
    nonisolated var durationText: String { DetailText.duration(end.timeIntervalSince(start)) }
}

nonisolated package enum DetailText {
    /// "1 h 30 min", "45 min", "2 h".
    package static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    /// "Today", "Tomorrow", else "Saturday 27 September".
    package static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
