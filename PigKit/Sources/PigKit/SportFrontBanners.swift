import SwiftUI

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

/// 1.8.0 (iPad parity, B5): the banner carousel's sizes as one value, so the iPad Sport home can draw the TV banner's
/// content at its own size (264 high on the 13-inch, 240 on the 11-inch since 1.11.1 R2; title 30 or 26 pt; the
/// last-result strip 88 high) while the Apple TV and the iPhone keep `SportFrontMetrics` (`.standard`).
struct SportFrontBannerMetrics {
    var panelHeight: CGFloat
    var barHeight: CGFloat
    var topInset: EdgeInsets
    var barInset: CGFloat
    var ladderWidth: CGFloat
    var ladderRow: CGFloat
    var ladderPos: CGFloat
    var divider: CGFloat
    var tile: CGFloat
    var openTile: CGFloat
    var tileLogo: CGFloat
    var sessionWidth: CGFloat
    var sessionMinWidth: CGFloat
    var sessionHeight: CGFloat
    var todayLine: CGSize
    var backdrop: CGFloat
    var backdropOpacity: Double
    var liveDot: CGFloat
    var kicker: Font
    var title: Font
    var meta: Font
    var session: Font
    var small: Font
    var ladder: Font
    var tileTitle: Font
    var chipText: Font
    var noteTitle: Font
    /// 1.11.1 (R2.2): how far a ladder row's highlight reaches left of the bar's inset, and its words' inset inside it.
    var ladderBleed: CGFloat = 0
    var ladderRowPadding: CGFloat = PigSpacing.s
    /// R2.2 (Codex round 2): a ladder name keeps its room first and the value is never cut (the iPad banner only; the
    /// Apple TV and the iPhone lay the row out as before).
    var ladderFullNames = false
    /// R2.3: a result chip's words from its sides.
    var chipPadding: CGFloat = PigSpacing.xs
    /// R2.4: a tile's recording mark and its disc.
    var recDisc: CGFloat = PigRecordingMarkMetrics.tileDisc
    var recMark: CGFloat = PigRecordingMarkMetrics.tileMark
    /// R2.6: the head's buttons' height (nil: the button styles' own).
    var buttonHeight: CGFloat? = nil
    /// R2.5: the bar leaves out its oldest finished game (`SportBannerPad.droppedPast`).
    var dropsPast = false
    /// 1.11.1 (item 9): the words of the head's second button (From start beside Resume, Watched, Delete); nil: the
    /// secondary style's own. On the iPad the touch secondary style's grey (`pigSecondary`) sat on the team colour,
    /// against S6 (every label on the team colour solid white); the Apple TV's style draws them white already.
    var secondaryWords: Color? = nil
    /// 1.12.1 (FIXES.md item G, Mark 17 Dec): an F1 session box's name and date stacked and centred in the box (the
    /// iPad's 48 pt box), not pinned to its top and bottom edges by a spacer (the Apple TV's 128 pt box keeps that).
    var sessionCentred = false
    /// The session box's inner padding (G: the iPad's is slimmer top and bottom, so both lines sit inside 48 pt).
    var sessionPadding = EdgeInsets(top: PigSpacing.m, leading: PigSpacing.m, bottom: PigSpacing.m, trailing: PigSpacing.m)

    /// The platform's own (Apple TV, iPhone).
    static let standard = SportFrontBannerMetrics(
        panelHeight: SportFrontMetrics.panelHeight, barHeight: SportFrontMetrics.barHeight,
        topInset: SportFrontMetrics.topInset, barInset: SportFrontMetrics.barInset,
        ladderWidth: SportFrontMetrics.ladderWidth, ladderRow: SportFrontMetrics.ladderRow,
        ladderPos: SportFrontMetrics.ladderPos, divider: SportFrontMetrics.divider, tile: SportFrontMetrics.tile,
        openTile: SportFrontMetrics.openTile, tileLogo: SportFrontMetrics.tileLogo,
        sessionWidth: SportFrontMetrics.sessionWidth, sessionMinWidth: SportFrontMetrics.sessionMinWidth,
        sessionHeight: SportFrontMetrics.sessionHeight, todayLine: SportFrontMetrics.todayLine,
        backdrop: SportFrontMetrics.backdrop, backdropOpacity: SportFrontMetrics.backdropOpacity,
        liveDot: SportFrontMetrics.liveDot, kicker: SportFrontMetrics.kicker, title: SportFrontMetrics.title,
        meta: SportFrontMetrics.meta, session: SportFrontMetrics.session, small: SportFrontMetrics.small,
        ladder: SportFrontMetrics.ladder, tileTitle: SportFrontMetrics.tileTitle, chipText: SportFrontMetrics.chipText,
        noteTitle: SportFrontMetrics.noteTitle)

    /// B5 on the iPad (IP7, IP9): the whole banner `SportPadHomeLayout.bannerHeight` high. 1.11.1 (R2): the Apple TV bar
    /// scaled (`SportBannerPad`): an 88 pt bar, the ladder 240 (180 `narrow`), 64 pt tiles, 44 pt buttons.
    static func pad(_ size: PadMetrics.Size, narrow: Bool = false) -> SportFrontBannerMetrics {
        let large = size == .large
        return SportFrontBannerMetrics(
            panelHeight: CGFloat(SportPadHomeLayout.bannerHeight(size)), barHeight: SportBannerPad.barHeight,
            topInset: EdgeInsets(top: large ? 18 : 14, leading: 20, bottom: SportBannerPad.buttonsAbove, trailing: 20),
            barInset: 20, ladderWidth: SportBannerPad.ladderWidth(narrow: narrow), ladderRow: SportBannerPad.ladderRow,
            ladderPos: SportBannerPad.ladderPos, divider: 40, tile: SportBannerPad.tile,
            openTile: SportBannerPad.openTile(narrow: narrow), tileLogo: SportBannerPad.tileLogo,
            sessionWidth: 92, sessionMinWidth: 76, sessionHeight: 48, todayLine: CGSize(width: 3, height: 30),
            backdrop: 150, backdropOpacity: SportFrontMetrics.backdropOpacity, liveDot: 8,
            kicker: .system(size: PigPadType.small, weight: .bold), title: .system(size: SportBannerPad.title(size), weight: .heavy),
            meta: .system(size: PigPadType.meta), session: .system(size: PigPadType.meta, weight: .bold), small: .system(size: PigPadType.small),
            ladder: .system(size: PigPadType.label, weight: .semibold), tileTitle: .system(size: PigPadType.small, weight: .heavy),
            chipText: .system(size: PigPadType.small, weight: .heavy), noteTitle: .system(size: PigPadType.label, weight: .bold),
            ladderBleed: SportBannerPad.ladderBleed, ladderRowPadding: SportBannerPad.ladderBleed, ladderFullNames: true,
            chipPadding: SportBannerPad.chipPadding, recDisc: PigRecordingMarkMetrics.padBannerDisc,
            recMark: PigRecordingMarkMetrics.padBannerMark, buttonHeight: SportBannerPad.buttonHeight, dropsPast: narrow,
            secondaryWords: Color.pigMediaText, sessionCentred: true,
            sessionPadding: EdgeInsets(top: PigSpacing.xs, leading: PigSpacing.m, bottom: PigSpacing.xs, trailing: PigSpacing.m))
    }

    /// R2.6: the height of a head button's words for `buttonHeight` (the system prominent style's inset for the primary,
    /// the secondary style's own for the others); nil: the styles' own.
    func buttonWords(primary: Bool) -> CGFloat? {
        buttonHeight.map { $0 - 2 * (primary ? SportBannerPad.prominentInset : PigSpacing.s) }
    }
}

private struct SportFrontBannerMetricsKey: EnvironmentKey {
    static let defaultValue = SportFrontBannerMetrics.standard
}

extension EnvironmentValues {
    var sportBannerMetrics: SportFrontBannerMetrics {
        get { self[SportFrontBannerMetricsKey.self] }
        set { self[SportFrontBannerMetricsKey.self] = newValue }
    }
}

/// Build 2 (D9, D12; M2 option A): the banner strip's layout, pure. Every card sits at `index * pitch` inside the strip,
/// and only the strip moves (`stripOffset`), so at any moment of a move every card, and everything inside it, has the
/// same offset as every other: no part of a card moves at a different speed.
nonisolated enum SportBannerStrip {
    #if os(tvOS)
    /// M2: a card 1712 wide, the next one 1740 along (a 28 pt gap), so the neighbours peek at the screen's edges.
    static let boardCard: CGFloat = 1712
    static let gap: CGFloat = 28
    #else
    static let gap: CGFloat = PigSpacing.l
    #endif
    /// Cards drawn either side of the current one: the visible neighbours and the ones gliding in or out of sight.
    static let window = 2
    /// The neighbours' dimming: opaque treatments only (D9: cards stay solid).
    static let neighbourBrightness: Double = -0.22
    static let neighbourSaturation: Double = 0.7

    /// A card's width in a strip `container` wide: the board's 1712 on the television (never wider than the container),
    /// the container's width on touch (an iPad in landscape).
    static func cardWidth(container: CGFloat) -> CGFloat {
        #if os(tvOS)
        min(boardCard, max(0, container))
        #else
        max(0, container)
        #endif
    }

    /// From one card's leading edge to the next's.
    static func pitch(container: CGFloat) -> CGFloat { cardWidth(container: container) + gap }

    /// The strip's one offset with `current` in place.
    static func stripOffset(current: Int, container: CGFloat) -> CGFloat { -CGFloat(current) * pitch(container: container) }

    /// The strip's offset part-way (`progress` 0...1) through a move from `from` to `to`: what the glide draws.
    static func stripOffset(from: Int, to: Int, progress: Double, container: CGFloat) -> CGFloat {
        let start = stripOffset(current: from, container: container)
        let end = stripOffset(current: to, container: container)
        return start + (end - start) * CGFloat(progress)
    }

    /// Card `index`'s place inside the strip: fixed, whatever is current.
    static func cardOrigin(index: Int, container: CGFloat) -> CGFloat { CGFloat(index) * pitch(container: container) }

    /// Card `index`'s leading edge on screen for the strip's offset.
    static func cardX(index: Int, stripOffset: CGFloat, container: CGFloat) -> CGFloat {
        cardOrigin(index: index, container: container) + stripOffset
    }

    /// A part of card `index` placed `inset` from the card's leading edge, on screen: always the card's x plus `inset`.
    static func partX(index: Int, inset: CGFloat, stripOffset: CGFloat, container: CGFloat) -> CGFloat {
        cardX(index: index, stripOffset: stripOffset, container: container) + inset
    }

    /// Whether card `index` is drawn (the current one and `window` either side).
    static func drawn(index: Int, current: Int) -> Bool { abs(index - current) <= window }

    /// Whether card `index` is a dimmed neighbour.
    static func dimmed(index: Int, current: Int) -> Bool { index != current }
}

/// Where focus is inside the current banner panel.
enum SportBannerFocus: Hashable {
    case button(Int), session(Int), event(Int)
    /// The title area of a panel with nothing else to focus (`SportFrontBannerRules.titleTakesFocus`).
    case title
    /// D9/D12: what a neighbour card's controls are bound to (never set): only the current card's take the values above,
    /// so a move to the next card is a change of the control bound to the value, never two controls sharing it.
    case neighbour
}

/// Mark, 8 Dec 2026 (sport-followed-redesign): a banner card (an event tile, a session tile) focuses with the shared lift
/// and the rose ring but without the focus fill: its own selection tint stays visible under focus.
struct SportBannerCardStyle: ButtonStyle {
    var cornerRadius: CGFloat = PigRadius.card
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .pigFocus(focused, in: shape, lift: .card)
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}

/// A move to the previous or next panel from the edge of the current one (tvOS: a press left or right where nothing is
/// focusable that way).
private struct SportCarouselEdges: ViewModifier {
    var left: (() -> Void)? = nil
    var right: (() -> Void)? = nil

    func body(content: Content) -> some View {
        #if os(tvOS)
        content.onMoveCommand { direction in
            switch direction {
            case .left: left?()
            case .right: right?()
            default: break
            }
        }
        #else
        content
        #endif
    }
}

/// TestFlight 504 (A14): on touch (an iPad in landscape), a swipe left or right across the panel's top moves to the next
/// or previous panel, as tapping a peek does. Only the top: the bar's tiles scroll sideways themselves. Nothing on tvOS.
private struct SportCarouselSwipe: ViewModifier {
    let previous: () -> Void
    let next: () -> Void
    /// Only the current card follows a swipe (the neighbours are the same cards, dimmed).
    var enabled = true
    /// 1.11.1 (item 2): the cards are in a paging scroll (the iPad), which moves them itself: no drag here at all, so
    /// nothing competes with the scroll's own.
    var paging = false

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if paging {
            content
        } else {
            swipe(content)
        }
        #else
        content
        #endif
    }

    #if os(iOS)
    private func swipe(_ content: Content) -> some View {
        content
            .contentShape(Rectangle())
            // simultaneous: the page's vertical scroll (the iPad page scrolls) and the buttons keep working
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        guard enabled else { return }
                        let across = value.translation.width
                        // Mostly sideways and far enough: a vertical drag is the page's scroll.
                        guard abs(across) > abs(value.translation.height), abs(across) >= 60 else { return }
                        if across < 0 { next() } else { previous() }
                    }
            )
    }
    #endif
}

/// 1.11.1 (R2.2): the iPad ladder rows' highlight reaching `bleed` left of the bar's inset; with none (the Apple TV, the
/// iPhone) the rows as they were, untouched.
private struct SportLadderBleed: ViewModifier {
    let bleed: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if bleed != 0 {
            content.padding(.leading, -bleed)
        } else {
            content
        }
    }
}

/// An event's logo (an opponent's badge, a circuit map): nothing while it loads, without one, or when it fails (never a
/// monogram).
struct SportBannerLogo: View {
    let logo: String?
    let client: APIClient?
    let size: CGFloat
    @State private var decoded: DecodedLogo?

    var body: some View {
        ZStack {
            if let decoded { Image(uiImage: decoded.image).resizable().scaledToFit() }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: logo) {
            decoded = nil
            guard let logo, let client, let key = client.artworkKey(logo) else { return }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: logo, client: client)
            guard !Task.isCancelled else { return }
            decoded = result
        }
    }
}

/// A tile's corner mark, the shared rose recording mark on its dark disc (rules 13, 14, 41; D-85; the 12 pt mark on the
/// 22 pt disc, as on every tile), so neither the tile's surface nor a chosen tile's rose tint shows through: a dot
/// (recorded, not watched), a half (partly watched) or a ring (set to record; red before D-85). 1.11.1 (R2.4): the iPad
/// banner's is a 7 pt mark on a 16 pt disc (`sportBannerMetrics`), so it no longer covers the 36 pt logo.
struct SportBannerDotView: View {
    let dot: SportFrontBannerRules.Dot
    @Environment(\.sportBannerMetrics) private var m

    var body: some View {
        switch dot {
        case .none:
            EmptyView()
        case .unwatched:
            PigRecordingMark(state: .recorded, disc: true, discSize: m.recDisc, markSize: m.recMark)
                .accessibilityLabel("Recorded, not watched")
        case .partial:
            PigRecordingMark(state: .partlyWatched, disc: true, discSize: m.recDisc, markSize: m.recMark)
        case .scheduled:
            PigRecordingMark(state: .willRecord, disc: true, discSize: m.recDisc, markSize: m.recMark)
        }
    }
}

/// 1.11.1 (Codex round 1): iPad's tile dot observes this device's own Record-when-listed answer, so the mark changes at once.
struct SportBannerObservedDot: View {
    @ObservedObject var presenter: SportPresenter
    let event: SportBanners.Event
    let cardRule: Int?

    var body: some View {
        let waiting = SportFrontBannerRules.waiting(event, cardRule: cardRule, answered: presenter.futureAnswers[event.id])
        SportBannerDotView(dot: SportFrontBannerRules.dot(watch: event.watch, status: event.status, recording: event.recording,
                                                          waitingRule: waiting))
    }
}

/// A result or LIVE chip at a tile's bottom-left. 1.11.1 (R2.3): its type and padding are the banner's
/// (`sportBannerMetrics`: on the iPad banner 12 pt, 5 either side); elsewhere the platform's own.
struct SportBannerChip: View {
    let text: String
    @Environment(\.sportBannerMetrics) private var m

    var body: some View {
        let tone = SportFrontBannerRules.chipTone(text)
        if tone == .live {
            // S1 / N2: "Live" beside the red dot, in the live-text role; never a red badge.
            HStack(spacing: PigSpacing.xxs) {
                SportLiveDot()
                Text(text).font(m.chipText).foregroundStyle(Color.pigLiveText)
            }
        } else {
            chip(tone)
        }
    }

    private func chip(_ tone: SportFrontBannerRules.ChipTone) -> some View {
        Text(text).font(m.chipText).pigFigures()
            .foregroundStyle(tone == .plain || tone == .draw ? Color.pigText : Color.pigOnStatus)
            .padding(.horizontal, m.chipPadding)
            .background(fill(tone), in: RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
    }

    private func fill(_ tone: SportFrontBannerRules.ChipTone) -> Color {
        switch tone {
        case .win: Color.pigSuccess
        case .loss, .live: Color.pigDanger
        case .draw: Color.pigBorder
        case .plain: Color.pigRaised
        }
    }
}

struct SportBannerCarousel: View {
    /// 1.11.1 (item 5): iPad's tiles mark a game whose `game` rule waits for its listing (no channel yet); the Apple TV's
    /// are unchanged.
    #if os(tvOS)
    static let showsWaitingRule = false
    #else
    static let showsWaitingRule = true
    #endif
    let banners: SportBanners
    let front: SportFront
    /// Scores hidden (the page's decision, or the banners' own `spoilerFree`).
    let hidden: Bool
    let now: Date
    let app: AppModel
    let client: APIClient?
    let flow: SportRecordFlow
    /// The server has per-account follows (C-U): the empty banner offers Choose teams.
    let settings: Bool
    /// 1.4.0 (D2): the catalogue's league labels, so a follow's usual league is never named on its tiles.
    var labels: [String: String] = [:]
    /// A game asked for from outside the page (the Top Shelf, `SportFrontModel.reveal`), and what to call once shown.
    var reveal: SportFrontBannerRules.Reveal? = nil
    var revealed: () -> Void = {}
    @Environment(\.sportPresenter) private var presenter
    /// 1.8.0 (B5): the banner's sizes; the iPad Sport home sets its own (`SportFrontBannerMetrics.pad`), else the platform's.
    @Environment(\.sportBannerMetrics) private var m
    /// The panel shown, by its follow (a list reordered by the next answer keeps it).
    @State private var currentKey: String?
    /// The event each panel shows, by follow; absent: its default (the server's featured).
    @State private var chosenEvent: [String: Int] = [:]
    /// The session chosen on an event, by "<follow>|<event>"; absent: the event's own words.
    @State private var chosenSession: [String: Int] = [:]
    @FocusState private var focus: SportBannerFocus?
    /// 1.11.1 (item 2): the card the iPad's paging scroll rests on (`pagingStrip`), kept in step with `currentKey`.
    @State private var scrolledKey: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var current: Int {
        currentKey.flatMap { key in banners.banners.firstIndex { $0.id == key } } ?? 0
    }

    private var scoresUnavailable: Bool { banners.scoresUnavailable || front.scoresUnavailable }

    /// 1.11.1 (item 2): on the iPad the banners are a paging scroll that follows the finger (`pagingStrip`); the Apple TV
    /// (and an iPhone drawing this page) keep the one strip and its glide.
    private var pages: Bool {
        #if os(iOS)
        PadIdiom.isPad
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if banners.banners.isEmpty {
                empty
            } else {
                GeometryReader { proxy in
                    let container = proxy.size.width
                    #if os(iOS)
                    if pages {
                        pagingStrip(container: container)
                    } else {
                        glidingStrip(container: container)
                    }
                    #else
                    glidingStrip(container: container)
                    #endif
                }
                .frame(height: m.panelHeight)
            }
        }
        .onChange(of: focus) { _, value in chose(value) }
        .onChange(of: reveal, initial: true) { _, value in show(value) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front.banners")
    }

    /// D12: one strip. Each card has its fixed place in it (`cardOrigin`); only the strip moves, by one offset with one
    /// glide (PigMotion.glide: 0.6 s, no bounce), so every card and every part of it moves together. Two cards either side
    /// are drawn, so the one leaving glides out of sight and the one coming glides in (Mark, 9 Dec 2026, 423); they appear
    /// and go without a transition of their own.
    private func glidingStrip(container: CGFloat) -> some View {
        let width = SportBannerStrip.cardWidth(container: container)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(banners.banners.enumerated()), id: \.element.id) { index, banner in
                if SportBannerStrip.drawn(index: index, current: current) {
                    card(banner, index: index, width: width)
                        .offset(x: SportBannerStrip.cardOrigin(index: index, container: container))
                        .transition(.identity)
                }
            }
        }
        .frame(width: container, height: m.panelHeight, alignment: .topLeading)
        .offset(x: SportBannerStrip.stripOffset(current: current, container: container))
        .pigGlide(value: current)
    }

    #if os(iOS)
    /// 1.11.1 (item 2): the iPad's banners, one paging scroll: the cards follow the finger and settle on a team, one card
    /// a swipe (before, a drag moved nothing until it was lifted, then stepped one card: the banner "grabbed"). The card
    /// it settles on becomes the current one (`settle`); a move made another way (a peek tapped, a Top Shelf game
    /// revealed, a reordered list) scrolls to its card. Each card's own row of tiles still scrolls sideways inside it.
    /// Cards beyond the drawn window hold their place, blank; none is dimmed (no neighbour peeks on a card as wide as the
    /// screen, and a dimmed card would light up only once it had settled).
    private func pagingStrip(container: CGFloat) -> some View {
        let width = SportBannerStrip.cardWidth(container: container)
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: SportBannerStrip.gap) {
                ForEach(Array(banners.banners.enumerated()), id: \.element.id) { index, banner in
                    Group {
                        if SportBannerStrip.drawn(index: index, current: current) {
                            card(banner, index: index, width: width, dims: false)
                        } else {
                            Color.clear.frame(width: width, height: m.panelHeight)
                        }
                    }
                    .id(banner.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $scrolledKey)
        .frame(width: container, height: m.panelHeight)
        .onChange(of: scrolledKey) { _, key in settle(on: key) }
        .onChange(of: currentKey, initial: true) { followCurrent() }
        .onChange(of: banners.banners.map(\.id)) { followCurrent() }
    }

    /// The paging scroll rests on a card: it becomes the current one. Only the current card changes (not `go`'s fresh
    /// start on the featured event): the scroll may report a neighbour part-way through a drag that then springs back.
    private func settle(on key: String?) {
        if let key = SportBannerPaging.settled(on: key, keys: banners.banners.map(\.id), current: current) {
            currentKey = key
        }
    }

    /// The paging scroll follows the current card, gliding to it (none under Reduce Motion; at once the first time).
    private func followCurrent() {
        guard banners.banners.indices.contains(current) else { return }
        let key = banners.banners[current].id
        guard scrolledKey != key else { return }
        if scrolledKey == nil {
            scrolledKey = key
        } else {
            withAnimation(PigMotion.animation(moves: true, glide: true, reduceMotion: reduceMotion)) { scrolledKey = key }
        }
    }
    #endif

    /// Codex round 1 (medium): a Top Shelf game link moves to the banner with that event and selects it (its session,
    /// when the link named one).
    private func show(_ reveal: SportFrontBannerRules.Reveal?) {
        guard case .banner(let key, let index, let session)? = reveal,
              let banner = banners.banners.first(where: { $0.id == key }), banner.events.indices.contains(index) else { return }
        currentKey = key
        chosenEvent[key] = index
        let event = banner.events[index]
        // Codex sign-off (medium): the revealed session (or, for the event itself, none) replaces an earlier choice.
        let sessions = SportFrontBannerRules.revealedSessions(chosenSession, banner: banner, event: event, session: session)
        if sessions != chosenSession { chosenSession = sessions }
        let target: SportBannerFocus?
        if let session, event.sessions.indices.contains(session) {
            target = .session(session)
        } else if !banners.fallback {
            target = .event(index)
        } else {
            target = nil
        }
        if let target { Task { focus = target } }
        revealed()
    }

    // MARK: State

    private typealias Shown = SportFrontBannerRules.Shown

    private func shown(_ banner: SportBanners.Banner) -> Shown {
        SportFrontBannerRules.shown(banner, chosenEvent: chosenEvent[banner.id], chosenSessions: chosenSession, front: front,
                                    hidden: hidden || scoresUnavailable, now: now,
                                    removing: app.browse?.recordingRemovalKeys ?? [])
    }

    private func titleTakesFocus(_ banner: SportBanners.Banner, _ state: Shown) -> Bool {
        SportFrontBannerRules.titleTakesFocus(banner, state, fallback: banners.fallback, count: banners.banners.count)
    }

    private func chose(_ value: SportBannerFocus?) {
        guard banners.banners.indices.contains(current) else { return }
        let banner = banners.banners[current]
        switch value {
        case .event(let index)?:
            if chosenEvent[banner.id] != index { chosenEvent[banner.id] = index }
        case .session(let index)?:
            if let event = shown(banner).event { chosenSession[SportFrontBannerRules.sessionKey(banner, event)] = index }
        default:
            break
        }
    }

    /// Whether `banner` is the current card (its controls bound to the focus values; a neighbour's to `.neighbour`).
    private func isLive(_ banner: SportBanners.Banner) -> Bool {
        banners.banners.indices.contains(current) && banners.banners[current].id == banner.id
    }

    /// The previous (-1) or next (1) follow: it opens on its featured event, focus on its first button.
    private func go(_ step: Int) {
        guard let next = SportFrontBannerRules.step(from: current, by: step, count: banners.banners.count) else { return }
        let banner = banners.banners[next]
        currentKey = banner.id
        chosenEvent[banner.id] = nil
        let state = shown(banner)
        let target: SportBannerFocus?
        if !state.buttons.isEmpty {
            target = .button(0)
        } else if state.event.map({ !$0.sessions.isEmpty }) == true {
            target = .session(0)
        } else if !banners.fallback, let index = state.eventIndex {
            target = .event(index)
        } else if titleTakesFocus(banner, state) {
            target = .title
        } else {
            target = nil
        }
        // D9/D12: every card in the strip binds the same focus values (its first button is .button(0) too), so a move
        // whose target equals the focus held now changed nothing: the card left was disabled under it and focus was lost
        // (Right then Left came back to a card with nothing focused). Cleared first, then set once the cards have swapped.
        // At once (a yield): waiting a frame or more (tried after Codex on 531) let the system move the cleared focus to
        // the tab bar first, and the next Left then moved along the bar.
        if target != nil, target == focus {
            focus = nil
            Task { @MainActor in
                await Task.yield()
                focus = target
            }
        } else {
            Task { focus = target }
        }
    }

    // MARK: Actions

    /// A button or a tile pressed: decided again from the answer (C-R's card for Watch live and Record).
    private func perform(_ action: SportFrontBannerRules.Action, id: String, recordingId: Int?, team: String,
                         watched: Bool? = nil) {
        SportGamePress.banner(action, id: id, recordingId: recordingId, team: team, front: front, banners: banners, app: app,
                              presenter: presenter, flow: flow, watched: watched)
    }

    /// The long press on a tile: the one hold menu (D-44, #345) for C-R's card of the event.
    @ViewBuilder
    private func menu(_ id: String, team: String) -> some View {
        if let game = front.game(id) { SportCardMenu(flow: flow, game: game, team: team) }
    }

    // MARK: The empty banner

    private var empty: some View {
        PigEmptyState(title: SportFrontBannerRules.noFollowsTitle, text: SportFrontBannerRules.noFollowsText,
                      action: settings ? PigStateAction(label: SportFrontBannerRules.chooseTeams) { app.openSettings(.sport) } : nil,
                      identifier: "sport.front.empty")
            .frame(maxWidth: .infinity, minHeight: m.panelHeight)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }

    // MARK: A card in the strip

    /// D9/D12: a whole card. The current one is live; a neighbour is the same card, dimmed (brightness and saturation:
    /// solid, never faded), out of focus's and VoiceOver's reach. On touch a neighbour is tapped to move to it.
    private func card(_ banner: SportBanners.Banner, index: Int, width: CGFloat, dims: Bool = true) -> some View {
        let live = index == current
        let step = index - current
        let dim = dims && SportBannerStrip.dimmed(index: index, current: current)
        return panel(banner, live: live)
            .frame(width: width, height: m.panelHeight)
            .brightness(dim ? SportBannerStrip.neighbourBrightness : 0)
            .saturation(dim ? SportBannerStrip.neighbourSaturation : 1)
            .disabled(!live)
            .accessibilityHidden(!live)
            .overlay { peekTap(banner, step: step, live: live) }
    }

    /// Touch: a neighbour is tapped to move to it. Nothing on tvOS (the edges of the current card move).
    @ViewBuilder
    private func peekTap(_ banner: SportBanners.Banner, step: Int, live: Bool) -> some View {
        #if os(iOS)
        if !live {
            Button { go(step) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(banner.follow.name)
                .accessibilityIdentifier("sport.front.banner.peek.\(abs(step) > 1 ? "far" : step < 0 ? "previous" : "next")")
                .accessibilityHidden(abs(step) > 1)
        }
        #else
        EmptyView()
        #endif
    }

    // MARK: The current panel

    /// The banner's colour (round 47): the follow's own colour, darkened until white text reads on it, else its league's.
    static func tint(_ banner: SportBanners.Banner) -> Color {
        Color(teamHex: SportFrontBannerRules.tintHex(banner.follow.color))
            ?? Color(SportFrontText.leagueColorName(banner.follow.league))
    }

    /// The top's wash: the colour strong on the left (behind the words), fading towards the logo on the right.
    static func wash(_ banner: SportBanners.Banner) -> LinearGradient {
        let tint = tint(banner)
        return LinearGradient(colors: [tint, tint.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
    }

    private func panel(_ banner: SportBanners.Banner, live: Bool) -> some View {
        let state = shown(banner)
        return VStack(spacing: 0) {
            // Round 47: the top always on the dark base with the team's colour, its words white in light mode too.
            top(banner, state)
                // 1.11.1 (item 2): not on the iPad, whose paging scroll moves the cards
                .modifier(SportCarouselSwipe(previous: { go(-1) }, next: { go(1) }, enabled: live, paging: pages))
                .background(alignment: .trailing) { backdrop(banner) }
                .background(Self.wash(banner))
                .background(Color.pigMediaSolidPanel)
                .environment(\.colorScheme, .dark)
            if !banners.fallback { bar(banner, state) }
        }
        .background(Color.pigRaised)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        // AgreedTVMotion: coming into the panel (Down from the tabs) lands on its primary button, wherever it sits; the
        // bar's own rule (the selected tile) applies when moving down inside the panel.
        .defaultFocus($focus, state.buttons.isEmpty && titleTakesFocus(banner, state) ? SportBannerFocus.title : .button(0),
                      priority: .userInitiated)
        .tvFocusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front.banner.panel.\(banner.follow.name)")
    }

    @ViewBuilder
    private func backdrop(_ banner: SportBanners.Banner) -> some View {
        // The follow's logo, faded, at the right of the top.
        if let logo = SportFrontBannerRules.backdropArt(banner.follow), let client {
            ChannelArtwork(logo: logo, client: client, fill: true)
                .frame(width: m.backdrop, height: m.backdrop)
                .opacity(m.backdropOpacity)
                .padding(.trailing, m.barInset)
                .frame(maxHeight: .infinity, alignment: .center)
                .accessibilityHidden(true)
        }
    }

    private func top(_ banner: SportBanners.Banner, _ state: Shown) -> some View {
        let sessions = state.event?.sessions ?? []
        return HStack(alignment: .bottom, spacing: PigSpacing.l) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                heading(banner, state)
                Spacer(minLength: PigSpacing.s)
                buttons(banner, state, last: sessions.isEmpty)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A9: the sessions take their room first (the words give way and scale), so the tiles are never squeezed
            // into each other
            if !sessions.isEmpty { sessionTiles(banner, state, sessions).layoutPriority(1) }
        }
        .padding(m.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The kicker, title and meta line. Codex round 1 (high): on Apple TV, a panel with nothing else to focus makes them
    /// one focusable card that moves to the neighbouring panels (`SportFrontBannerRules.titleTakesFocus`).
    @ViewBuilder
    private func heading(_ banner: SportBanners.Banner, _ state: Shown) -> some View {
        #if os(tvOS)
        if titleTakesFocus(banner, state) {
            Button {} label: {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) { words(banner, state) }
                    .padding(PigSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(SportBannerCardStyle())
            .focused($focus, equals: isLive(banner) ? .title : .neighbour)
            .modifier(SportCarouselEdges(left: { go(-1) }, right: { go(1) }))
            .accessibilityIdentifier("sport.front.banner.focus")
        } else {
            words(banner, state)
        }
        #else
        words(banner, state)
        #endif
    }

    @ViewBuilder
    private func words(_ banner: SportBanners.Banner, _ state: Shown) -> some View {
        if let top = state.top {
            // Codex round 47 (medium): on the team colour, red, pink and grey words lost contrast: all white ("live now"
            // says the state in words)
            Text(top.kicker).font(m.kicker).lineLimit(1).foregroundStyle(Color.pigMediaText)
                .accessibilityIdentifier("sport.front.banner.kicker")
            Text(top.title).font(m.title).lineLimit(1).pigMinimumScale(0.7, size: PigType.hero)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sport.front.banner.title")
            if !top.meta.isEmpty {
                Text(top.meta).font(m.meta).pigFigures().foregroundStyle(Color.pigMediaText).lineLimit(1)
                    .accessibilityIdentifier("sport.front.banner.meta")
            }
        } else {
            Text(banner.follow.name).font(m.title).lineLimit(1).pigMinimumScale(0.7, size: PigType.hero)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sport.front.banner.title")
            // A2: a follow out of season says so
            Text(SportFrontBannerRules.offSeasonKicker(banner) ?? PageWords.nothingSoonTitle)
                .font(m.meta).foregroundStyle(Color.pigMediaText)
                .accessibilityIdentifier("sport.front.banner.meta")
        }
    }

    /// 1.5.0 (R3): one width, words only; on the team colour every label is solid white (S6), Delete included (the top
    /// draws in the dark scheme).
    private func buttons(_ banner: SportBanners.Banner, _ state: Shown, last: Bool) -> some View {
        PigOneWidthRow(spacing: PigSpacing.l) {
            ForEach(Array(state.buttons.enumerated()), id: \.offset) { index, button in
                let edges = SportCarouselEdges(left: index == 0 ? { go(-1) } : nil,
                                               right: last && index == state.buttons.count - 1 ? { go(1) } : nil)
                let press = Button {
                    if let id = state.actsOn {
                        perform(button.action, id: id, recordingId: state.recordingId, team: banner.follow.name,
                                watched: SportFrontBannerRules.watchedTarget(button))
                    }
                } label: { buttonWords(button.label, primary: index == 0) }
                Group {
                    if index == 0 { press.pigPrimaryButton() } else { press.pigSecondaryButton() }
                }
                .accessibilityLabel(SportFrontBannerRules.spoken(button))
                .focused($focus, equals: isLive(banner) ? .button(index) : .neighbour)
                .modifier(edges)
                .accessibilityIdentifier("sport.front.banner.button.\(index)")
            }
        }
        .frame(minHeight: PigFocus.minTarget)
    }

    /// 1.11.1 (R2.6): on the iPad the words' line is tall enough for a 44 pt button (`buttonWords`); elsewhere as it was.
    /// Item 9: a second button's words in the banner's own colour (`secondaryWords`: solid white on the iPad).
    @ViewBuilder
    private func buttonWords(_ title: String, primary: Bool) -> some View {
        let colour = primary ? nil : m.secondaryWords
        if let height = m.buttonWords(primary: primary) {
            PigOneWidthLabel(title, colour: colour).frame(minHeight: height)
        } else {
            PigOneWidthLabel(title, colour: colour)
        }
    }

    private func sessionTiles(_ banner: SportBanners.Banner, _ state: Shown, _ sessions: [SportBanners.Session]) -> some View {
        HStack(spacing: PigSpacing.s) {
            ForEach(Array(sessions.enumerated()), id: \.offset) { index, session in
                let marked = state.markedSession == index
                let dim = session.status == .scheduled && session.watch.state == .none
                let action = SportFrontBannerRules.usable(
                    SportFrontBannerRules.buttons(status: session.status, watch: session.watch, recording: nil,
                                                  noun: SportFrontBannerRules.noun(session.name)),
                    hasCard: front.game(session.id) != nil).first
                Button {
                    if let action {
                        perform(action.action, id: session.id, recordingId: session.watch.recordingId, team: banner.follow.name)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: m.sessionCentred ? PigSpacing.xxs : PigSpacing.xs) {
                        Text(session.name).font(m.session.weight(marked ? .heavy : .bold)).lineLimit(1)
                            .pigMinimumScale(0.85, size: PigType.cardTitle)
                            .foregroundStyle(dim ? Color.pigSecondary : Color.pigText)
                        // G (1.12.1): the iPad's box centres name over date; the TV's keeps the date on its bottom line.
                        if !m.sessionCentred { Spacer(minLength: 0) }
                        // Round 47: a live session's LIVE on the bottom line (beside the name it crowded the dot)
                        if session.status == .live {
                            SportBannerChip(text: "Live")
                        } else {
                            Text(SportFrontBannerRules.shortDate(SportFrontText.date(session.start), now: now))
                                .font(m.small).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
                                .pigMinimumScale(0.85, size: PigType.caption)
                        }
                    }
                    .padding(m.sessionPadding)
                    // A9: each tile its own width (narrower, never overlapping, when five do not fit)
                    .frame(minWidth: m.sessionMinWidth, idealWidth: m.sessionWidth,
                           maxWidth: m.sessionWidth, minHeight: m.sessionHeight,
                           maxHeight: m.sessionHeight, alignment: m.sessionCentred ? .leading : .topLeading)
                    .background(marked ? Color.pigSelection : Color.pigSurface,
                                in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        SportBannerDotView(dot: SportFrontBannerRules.dot(watch: session.watch, status: session.status, recording: nil))
                            .padding(PigSpacing.xs)
                    }
                }
                .buttonStyle(SportBannerCardStyle())
                .focused($focus, equals: isLive(banner) ? .session(index) : .neighbour)
                .modifier(SportCarouselEdges(left: index == 0 && state.buttons.isEmpty ? { go(-1) } : nil,
                                             right: index == sessions.count - 1 ? { go(1) } : nil))
                .contextMenu { menu(session.id, team: banner.follow.name) }
                .accessibilityLabel("\(session.name), \(SportFrontBannerRules.shortDate(SportFrontText.date(session.start), now: now))")
                .accessibilityValue(marked ? "Selected" : "")
                .accessibilityIdentifier("sport.front.banner.session.\(index)")
            }
        }
    }

    // MARK: The bar

    private func bar(_ banner: SportBanners.Banner, _ state: Shown) -> some View {
        // 1.4.3 (item 24): no ladder column (and no divider) when it would hold nothing: the tiles start at the inset
        // (`SportFrontBannerRules.barFirstTileX`).
        let showsLadder = SportFrontBannerRules.barShowsLadder(
            SportFrontBannerRules.ladderShown(banner, hidden: hidden, scoresUnavailable: scoresUnavailable),
            scoresUnavailable: scoresUnavailable)
        return HStack(spacing: PigSpacing.l) {
            if showsLadder {
                // 1.11.1 (R2.2): the rows' highlight bleeds `ladderBleed` left of the inset (`ladderRows`), so the column
                // takes that much less of the bar and its highlight is `ladderWidth` wide.
                ladder(banner)
                    .frame(width: m.ladderWidth - m.ladderBleed, alignment: .leading)
                Rectangle().fill(Color.pigBorder)
                    .frame(width: SportFrontBannerRules.barDivider, height: m.divider)
                    .accessibilityHidden(true)
            }
            tiles(banner, state)
        }
        .padding(.horizontal, m.barInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: m.barHeight)
        .background(Color.pigSurface)
        .defaultFocus($focus, state.eventIndex.map { SportBannerFocus.event($0) }, priority: .userInitiated)
        .tvFocusSection()
    }

    @ViewBuilder
    private func ladder(_ banner: SportBanners.Banner) -> some View {
        if scoresUnavailable {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(SportFrontBannerRules.noScoresTitle).font(m.noteTitle)
                Text(SportFrontBannerRules.noScoresText).font(m.small).foregroundStyle(Color.pigSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sport.front.scoresUnavailable")
        } else {
            switch SportFrontBannerRules.ladderShown(banner, hidden: hidden, scoresUnavailable: scoresUnavailable) {
            case .rows(let rows): ladderRows(rows)
            case .placeholder: ladderPlaceholder
            case .nothing: EmptyView()
            }
        }
    }

    /// A20: a team's ladder held back (an unwatched recording, scores hidden): the same rows, blank, so the bar never
    /// has a hole. Nothing in them is invented.
    private var ladderPlaceholder: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            ForEach(0..<SportFrontBannerRules.ladderRows, id: \.self) { _ in
                RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous).fill(Color.pigRaised)
                    .frame(maxWidth: .infinity)
                    .frame(height: m.ladderRow)
            }
        }
        .modifier(SportLadderBleed(bleed: m.ladderBleed))
        .accessibilityHidden(true)
        .accessibilityIdentifier("sport.front.banner.ladder.placeholder")
    }

    /// 1.11.1 (R2.2): on the iPad banner (`ladderFullNames`) the server's name in full ("Chiefs"): it keeps its room
    /// before the gap to the value gives way, and the value's digits are never cut. Elsewhere the row as it was.
    private func ladderRows(_ rows: [SportBanners.LadderRow]) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: PigSpacing.s) {
                    Text(row.pos).foregroundStyle(Color.pigSecondary)
                        .frame(width: m.ladderPos, alignment: .leading)
                    let name = Text(row.name).fontWeight(row.followed ? .heavy : .semibold).lineLimit(1)
                    let value = Text(row.value ?? "").fontWeight(.heavy)
                    if m.ladderFullNames {
                        name.layoutPriority(1)
                        Spacer(minLength: PigSpacing.s)
                        value.fixedSize()
                    } else {
                        name
                        Spacer(minLength: PigSpacing.s)
                        value
                    }
                }
                .font(m.ladder).pigFigures()
                .padding(.horizontal, m.ladderRowPadding)
                .frame(height: m.ladderRow)
                .background(row.followed ? Color.pigSelection : Color.clear,
                            in: RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
            }
        }
        .modifier(SportLadderBleed(bleed: m.ladderBleed))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sport.front.banner.ladder")
    }

    private func tiles(_ banner: SportBanners.Banner, _ state: Shown) -> some View {
        let today = SportFrontBannerRules.todayLineAfter(banner.events)
        // 1.11.1 (R2.5): a narrow iPad window's bar shows one past game fewer (the oldest; never the chosen one).
        let dropped = m.dropsPast
            ? SportBannerPad.droppedPast(finished: banner.events.map { $0.status == .finished }, open: state.eventIndex) : nil
        return ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.m) {
                ForEach(Array(banner.events.enumerated()), id: \.offset) { index, event in
                    if index != dropped { tile(banner, event, index: index, open: state.eventIndex == index) }
                    if today == index {
                        Capsule().fill(Color.pigText)
                            .frame(width: m.todayLine.width, height: m.todayLine.height)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.vertical, PigSpacing.m)
            .pigAnimation(value: state.eventIndex, moves: true)
        }
        .scrollIndicators(.hidden)
        // 1.11.1 (item 2): on the iPad a row of tiles that fits does not take a swipe, so it pages the banners
        .scrollBounceBehavior(pages ? .basedOnSize : .automatic, axes: .horizontal)
        .scrollClipDisabled()
        // A7 (TestFlight 504): tiles scrolled along stay in their own strip, never sliding under the divider and the
        // ladder on the left; above, below and on the right a focused tile's lift and ring still draw outside it. The
        // leading edge gives a little room for the first tile's ring, less than the gap to the divider.
        .mask {
            Rectangle().fill(Color.pigAccent) // a mask reads only alpha: any opaque role
                .padding(EdgeInsets(top: -m.barHeight, leading: -PigSpacing.s,
                                    bottom: -m.barHeight, trailing: -m.barInset))
        }
    }

    private func tile(_ banner: SportBanners.Banner, _ event: SportBanners.Event, index: Int, open: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        // 1.4.0 (D2, D3): "v/at Opponent" over "when · where" (a live game's clock from C-R's card)
        let clock = event.status == .live ? front.game(event.id).map { SportFrontText.cardClock($0, in: front, hidden: hidden) } : nil
        let lines = SportFrontBannerRules.tileWords(event, follow: banner.follow, labels: labels, clock: clock, now: now)
        let ahead = event.status == .scheduled || event.status == .unknown
        // Codex sign-off (medium): what the panel's primary would do for this event (a live session's card).
        let action = SportFrontBannerRules.tileAction(banner, event: index, chosenSessions: chosenSession, front: front,
                                                      hidden: hidden || scoresUnavailable, now: now,
                                                      removing: app.browse?.recordingRemovalKeys ?? [])
        let chip = SportFrontBannerRules.chip(event, hidden: hidden, scoresUnavailable: scoresUnavailable)
        return Button {
            #if os(iOS)
            // A16 (TestFlight 504): touch has no focus to choose a tile with (an iPad in landscape): a tap chooses it,
            // as focus does on Apple TV, and a tap on the chosen one acts, as a press does there. A game to come with no
            // action was otherwise impossible to choose.
            guard open else {
                chosenEvent[banner.id] = index
                return
            }
            #endif
            if let action {
                perform(action.action, id: action.id, recordingId: action.recordingId, team: banner.follow.name)
            }
        } label: {
            HStack(spacing: PigSpacing.m) {
                // A21: an F1 tile with no art of its own shows the series' logo
                SportBannerLogo(logo: SportFrontBannerRules.tileArt(event, follow: banner.follow), client: client,
                                size: m.tileLogo)
                if open {
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(lines.title).font(m.tileTitle).lineLimit(1)
                        if !lines.details.isEmpty {
                            HStack(spacing: PigSpacing.xs) {
                                if lines.live {
                                    Circle().fill(Color.pigDanger)
                                        .frame(width: m.liveDot, height: m.liveDot)
                                        .accessibilityHidden(true)
                                }
                                SportTileDetail(details: lines.details)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, open ? PigSpacing.m : 0)
            .frame(width: open ? m.openTile : m.tile, height: m.tile,
                   alignment: open ? .leading : .center)
            // S7 (D-85): a game ahead is on the resting fill, never outlined.
            .background(open ? Color.pigSelection : ahead ? Color.pigFillSecondary : Color.pigRaised, in: shape)
            .overlay(alignment: .bottomLeading) {
                // Mark, 9 Dec 2026 (423): inside the tile, so the focus ring never crosses it ("Live" was clipped)
                if let chip { SportBannerChip(text: chip).padding(PigSpacing.xs) }
            }
            .overlay(alignment: .topTrailing) {
                let cardRule = front.game(event.id)?.recordWhenListed?.ruleId
                Group {
                    if Self.showsWaitingRule, let presenter {
                        SportBannerObservedDot(presenter: presenter, event: event, cardRule: cardRule)
                    } else {
                        SportBannerDotView(dot: SportFrontBannerRules.dot(watch: event.watch, status: event.status, recording: event.recording,
                                                                          waitingRule: Self.showsWaitingRule && SportFrontBannerRules.waiting(event, cardRule: cardRule, answered: nil)))
                    }
                }
                .padding(PigSpacing.xs)
            }
        }
        .buttonStyle(SportBannerCardStyle())
        .focused($focus, equals: isLive(banner) ? .event(index) : .neighbour)
        .modifier(SportCarouselEdges(left: index == 0 ? { go(-1) } : nil,
                                     right: index == banner.events.count - 1 ? { go(1) } : nil))
        .contextMenu { menu(event.id, team: banner.follow.name) }
        .accessibilityLabel([lines.title, lines.detail, chip].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(open ? "Selected" : "")
        .accessibilityIdentifier("sport.front.banner.event.\(index)")
    }
}

@MainActor
extension SportGamePress {
    /// A banner's button or tile pressed (Apple TV panel, iPhone card): decided again from the answer (C-R's card for
    /// Watch live and Record).
    static func banner(_ action: SportFrontBannerRules.Action, id: String, recordingId: Int?, team: String, front: SportFront,
                       banners: SportBanners? = nil, app: AppModel, presenter: SportPresenter?, flow: SportRecordFlow,
                       watched: Bool? = nil) {
        switch action {
        case .watchLive:
            if let game = front.game(id) { select(game, app: app, presenter: presenter) }
        case .record:
            // 1.4.2 (item 13): with no C-R card, the banner event's own game (record when it's listed), never nothing.
            guard let game = SportFrontBannerRules.recordGame(id, front: front, banners: banners, now: Date()) else { return }
            // A16 (TestFlight 504): a game to come with no channel yet (a next round among them, which the cards' own
            // rule leaves alone) opens Record as "record when it's listed", never nothing.
            if SportFrontBannerRules.recordsWhenListed(game, now: Date()) {
                app.recordWhenListed(game, team: team, presenter: presenter)
            } else if let event = SportFrontText.event(game),
                      SportCardRules.select(game, now: Date(), recordings: []) == .record || SportFrontText.isNextRound(game) {
                // Codex round 1 (medium): a next-round card may carry a listing; the cards' rule leaves it alone, but the
                // banner offers Record for it, so its airing is recorded (never nothing)
                flow.record(event, game: game, team: team)
            } else {
                select(game, app: app, presenter: presenter)
            }
        case .watch, .resume, .fromStart:
            playRecording(action, gameId: id, recordingId: recordingId, app: app)
        case .notYet:
            // Codex round 2 (high): said where the viewer is (the Sport pages' notice), never in a message nobody shows
            if let presenter { presenter.notice = SportFrontBannerRules.notYetWords }
            else { app.error = SportFrontBannerRules.notYetWords }
        case .toggleWatched, .delete:
            recordingAction(action, gameId: id, recordingId: recordingId, app: app, watched: watched)
        }
    }

    /// 1.5.0 (R3): Watched / Unwatched and Delete on the banner's own recording, by its id only (Codex round 1, high:
    /// never another copy of the game), from the list as it is, else a fresh one; nothing when it has gone or is being
    /// removed. Delete acts at once with the 10 s Undo, as on Recordings.
    @discardableResult
    static func recordingAction(_ action: SportFrontBannerRules.Action, gameId: String, recordingId: Int?,
                                app: AppModel, watched: Bool? = nil) -> Task<Void, Never>? {
        guard let browse = app.browse, let recordingId else { return nil }
        return Task {
            var recording = browse.recordings.first { $0.id == recordingId }
            if recording == nil, let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge) {
                recording = fresh.first { $0.id == recordingId }
            }
            guard app.browse === browse, let recording, !browse.isBeingRemoved(recording) else { return }
            switch action {
            case .toggleWatched:
                await browse.toggleWatched(recording, to: watched)
                await browse.sportFront.loadAfterWrite() // the banner's Watched / Unwatched is the server's
            case .delete: browse.deleteWithUndo(recording, presenter: app.presenter)
            default: break
            }
        }
    }

    /// Watch: the one recording it resolves to (`SportFrontBannerRules.play`), chosen from a fresh recordings list
    /// (none: nothing is played from a stale list), dropped when the session changed meanwhile. Partly watched: the R4
    /// card first.
    @discardableResult
    /// `exact` (1.14.0 Catch up, Codex R2): only the recording pressed, never another copy of the game.
    /// `asksLive` (item 11, the Sport hub's Catch up card): one still being recorded asks Watch from start or Watch from
    /// live (`SportHomeRules.catchUpLiveChoice`) rather than playing from its start.
    static func playRecording(_ action: SportFrontBannerRules.Action, gameId: String, recordingId: Int?, exact: Bool = false,
                              asksLive: Bool = false, app: AppModel) -> Task<Void, Never>? {
        guard let browse = app.browse else { return nil }
        return Task {
            // Codex round 1 (medium): never one whose Delete is waiting on its Undo (or done).
            guard let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge), app.browse === browse,
                  // Codex validate of round 1 (medium): the pressed copy went into Undo meanwhile: no other copy.
                  !(recordingId.map { browse.recordingRemovalKeys.contains(PendingRemoval.key(.recording, $0)) } ?? false),
                  let play = SportFrontBannerRules.play(action, gameId: gameId, recordingId: recordingId,
                                                        in: SportHomeRules.playable(fresh, recordingId: recordingId, exact: exact)
                                                            .filter { !browse.isBeingRemoved($0) })
            else { return }
            // Codex round 2 (medium): Watch decides from where this login is now (after a closing player's last save).
            var resolved = play
            if action == .watch {
                switch play {
                case .finished(let recording, _), .ask(let recording, _):
                    let start = await browse.watchStart(recording)
                    guard app.browse === browse, !browse.isBeingRemoved(recording) else { return }
                    switch start {
                    case .fromStart: resolved = .finished(recording, fromBeginning: true)
                    case .ask(let position): resolved = .ask(recording, position: position)
                    }
                default: break
                }
            }
            switch resolved {
            case .finished(let recording, let fromBeginning):
                app.presenter.present(.playRecording(recording, fromBeginning: fromBeginning))
            case .ask(let recording, let position):
                #if os(tvOS)
                app.presenter.present(.watchAsk(recording, position: position))
                #else
                // The touch apps follow later (PARITY): the player asks, as before.
                _ = position
                app.presenter.present(.playRecording(recording))
                #endif
            case .recording(let recording):
                #if os(tvOS)
                let asks = asksLive
                #else
                let asks = asksLive && PadIdiom.isPad
                #endif
                if SportHomeRules.catchUpLiveChoice(recording, asks: asks) != nil {
                    app.presenter.present(.watchLiveAsk(recording))
                } else {
                    app.presenter.present(.recordingPlayer(recording, noLive: true))
                }
            }
        }
    }

    /// Item 11, Codex R1 (medium): the Watch card's choice for one still recording, checked against a fresh list first:
    /// one that has finished meanwhile is no longer offered from live (the player would start it at its beginning with
    /// no word): it plays as a finished recording does (Watch: the R4 card when partly watched).
    /// Fix check (mediums): the list is one asked for this choice (`choiceMaxAge`), and the answer acts only while the
    /// card that asked is still the one up (Back meanwhile, or a newer screen, wins); a finished one opens the ordinary
    /// player at once (it asks Resume or Start again itself), with no second lookup.
    @discardableResult
    static func playLiveChoice(_ recording: Recording, fromLive: Bool, app: AppModel) -> Task<Void, Never>? {
        guard let browse = app.browse else { return nil }
        let card = app.presenter.presented?.id
        return Task {
            let fresh = await browse.freshRecordings(maxAge: SportHomeRules.choiceMaxAge)
            guard app.browse === browse, !browse.isBeingRemoved(recording), card != nil,
                  app.presenter.presented?.id == card else { return }
            let now = fresh?.first { $0.id == recording.id }
            switch SportHomeRules.liveChoicePlay(fromLive: fromLive, fresh: now) {
            case .recordingPlayer(let live):
                app.presenter.present(.recordingPlayer(now ?? recording, fromLive: live))
            case .finished:
                app.presenter.present(.playRecording(now ?? recording))
            case .gone:
                app.presenter.dismiss()
            }
        }
    }
}

/// 1.4.0 (D2): an event tile's second line, the longest of `details` that fits on one line (the venue goes first, then
/// the competition; the time or clock always stays).
struct SportTileDetail: View {
    let details: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(details, id: \.self) { line in
                Text(line).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
        }
        .font(SportFrontMetrics.small).pigFigures().foregroundStyle(Color.pigSecondary)
    }
}
