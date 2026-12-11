import SwiftUI

// Approved Pig family palette. Native control geometry and focus traversal are retained.
extension Color {
    /// PigTV pink, from the asset catalogue. `Color.accentColor` is not used:
    /// on tvOS it resolved to white outside a NavigationStack (the
    /// unreachable and sign-in screens showed blank white primary buttons).
    static let pigAccent = Color("AccentColor")
    // The rose over video (kit §7) is the catalog's PigMediaAccent (Color.pigMediaAccent).
}

// A tvOS surface with the shared focus treatment (PigFocus.swift): the kit's focus fill over the resting fill, the
// outside ring and the lift.
private struct PigFocusSurface<S: InsettableShape>: ViewModifier {
    var focused: Bool
    var scheme: ColorScheme
    var shape: S
    var drawSurface: Bool = true
    var restingFill: Color? = nil
    var lift: PigFocusLift
    func body(content: Content) -> some View {
        // #293: `drawSurface` decides only the resting background; focused, the fill is there either way.
        let layer = PigFocus.fillLayer(focused: focused, drawsSurface: drawSurface)
        #if os(tvOS)
        content
            .pigTarget()
            .foregroundStyle(.primary)
            .background(drawSurface ? (layer == .underContent ? PigFocus.fill : restingFill ?? Color.guideCell(scheme)) : .clear, in: shape)
            .overlay { PigFocusTint(shape: shape, shown: layer == .overContent) }
            .modifier(PigOptionalContrastBorder(shape: shape, draws: drawSurface))
            .pigFocus(focused, in: shape, lift: lift)
        #else
        // Touch (keyboard focus on iPad): the look before brand 1.8, a pink ring inside the shape over the focus fill.
        content
            .foregroundStyle(.primary)
            .background(drawSurface ? (layer == .underContent ? PigFocus.fill : restingFill ?? Color.guideCell(scheme)) : .clear, in: shape)
            .overlay { PigFocusTint(shape: shape, shown: layer == .overContent) }
            .modifier(PigOptionalContrastBorder(shape: shape, draws: drawSurface))
            .overlay { shape.stroke(focused ? Color.pigAccent : .clear, lineWidth: 3) }
        #endif
    }
}

/// #293: the focus fill over content that draws its own surface (`drawSurface: false`).
private struct PigFocusTint<S: InsettableShape>: View {
    var shape: S
    var shown: Bool
    var body: some View {
        if shown { shape.fill(PigFocus.fill).allowsHitTesting(false).accessibilityHidden(true) }
    }
}

/// #280: the Control boundary border under Increase Contrast, on a surface the style draws (PigContrast.swift).
private struct PigOptionalContrastBorder<S: InsettableShape>: ViewModifier {
    var shape: S
    var draws: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if draws { content.pigContrastBorder(shape) } else { content }
    }
}

/// #243: the one secondary action (Record beside Watch, Channel schedule, Details, Delete, Open …, Cancel). Only a
/// screen's one primary action has the accent fill (`pigPrimaryButton()`). On tvOS a dark capsule with the shared focus
/// ring (also the app-wide default there); on touch a neutral capsule with secondary text, never the accent.
/// D-85 (rule 33, S5, N10): it rests on the translucent `pigFillSecondary` on every platform, never outlined; on the
/// television its words are 26 pt semibold and it is at least 56 pt high (`pigTarget()` in the shared surface).
struct PigSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    /// Rule 33: the fill at rest, on every platform.
    static let restFill = Color.pigFillSecondary

    func makeBody(configuration: Configuration) -> some View {
        #if os(tvOS)
        configuration.label
            .font(PigButtonType.tv)
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .modifier(PigFocusSurface(focused: focused, scheme: scheme, shape: Capsule(), restingFill: Self.restFill, lift: .control))
        #else
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .foregroundStyle(Color.pigSecondary)
            .background(Self.restFill, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
            .contentShape(Capsule())
        #endif
    }
}

// List row / cell. Rounded-rect; optionally suppresses its own surface when the
// content already draws one (`drawSurface: false`).
struct PigSurfaceButtonStyle: ButtonStyle {
    var drawSurface = true
    var cornerRadius: CGFloat = PigRadius.compact
    /// How far it lifts when focused (a full-width row lifts less on its own: `PigFocusLift.scale(forWidth:)`).
    var lift: PigFocusLift = .card
    /// The surface at rest (nil: the guide cell's), for a control on a raised tile that needs its own visible surface.
    var restingFill: Color? = nil
    /// A11: a row inside a card that clips (`SportSkeletonCard`, a side table): the ring's outer edge lies on the row's
    /// own frame, at `cornerRadius`, and the fill inside it, so the card's clip never cuts the ring into a different shape.
    var ringInside = false
    @Environment(\.isFocused) private var focused
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(PigFocusSurface(focused: focused, scheme: scheme,
                                      shape: RoundedRectangle(cornerRadius: cornerRadius)
                                          .inset(by: PigFocusRing.inset(inside: ringInside)),
                                      drawSurface: drawSurface, restingFill: restingFill, lift: lift))
    }
}

/// A11: how far a focus shape sits inside its control so the ring (drawn `PigFocus.ringOutset` outside the shape) ends on
/// the control's own edge: 0 normally (the ring outside), the outset for a row in a clipping card.
enum PigFocusRing {
    static func inset(inside: Bool) -> CGFloat { inside ? PigFocus.ringOutset : 0 }
}

/// Codex round 2 M7: a display-only row. On the Apple TV it is focusable (the remote scrolls a long list to its last
/// row) with the rows' focus look, but it is not a button: VoiceOver reads it, and there is nothing to activate. On
/// touch, the row as it is.
struct PigDisplayRow: ViewModifier {
    var cornerRadius: CGFloat
    /// A11: the ring on the row's own edge (a row in a card that clips; `PigSurfaceButtonStyle.ringInside`).
    var ringInside = false
    func body(content: Content) -> some View {
        #if os(tvOS)
        PigDisplayRowLook(cornerRadius: cornerRadius, ringInside: ringInside) { content }
            .focusable()
            .accessibilityElement(children: .combine)
        #else
        content
        #endif
    }
}

#if os(tvOS)
private struct PigDisplayRowLook<Label: View>: View {
    let cornerRadius: CGFloat
    var ringInside = false
    @ViewBuilder let label: () -> Label
    @Environment(\.isFocused) private var focused
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        label().modifier(PigFocusSurface(focused: focused, scheme: scheme,
                                         shape: RoundedRectangle(cornerRadius: cornerRadius)
                                             .inset(by: PigFocusRing.inset(inside: ringInside)),
                                         drawSurface: false, restingFill: nil, lift: ringInside ? .cell : .row))
    }
}
#endif

/// D-44 (Apple 107): a row of the long-press menu: nothing drawn until focused (tvOS) or pressed (touch), then the shared
/// focus look (PigFocus.swift).
struct PigMenuRowStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        let on = focused || configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .background(on ? PigFocus.fill : .clear, in: shape)
            .pigFocus(focused, in: shape, lift: .row)
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .background(on ? PigFocus.fill : .clear, in: shape)
            .overlay { shape.stroke(focused ? Color.pigAccent : .clear, lineWidth: 3) }
            .scaleEffect(focused ? 1.03 : 1)
            .pigAnimation(value: focused, moves: true)
        #endif
    }
}

// Primary action: appearance-specific label contrast. S5 (Mark, 9 Dec 2026, round 49 and rule 50): on the Apple TV a
// primary button is translucent white at rest and rose only when focused, with the shared lift and outside ring
// (PigFocus.swift); touch keeps one rose primary button at rest.
struct PigPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    /// S5: the fill and the label for a focus state (tvOS); touch is always the rose.
    static func fill(focused: Bool) -> Color {
        #if os(tvOS)
        return focused ? .pigAccent : PigSecondaryButtonStyle.restFill
        #else
        return .pigAccent
        #endif
    }

    static func label(focused: Bool) -> Color {
        #if os(tvOS)
        return focused ? .pigOnAccent : .pigText
        #else
        return .pigOnAccent
        #endif
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            #if os(tvOS)
            // One size with the capsules beside it (build 28); .headline
            // was 38 pt on tvOS and dwarfed its neighbours.
            .font(PigButtonType.tv)
            .padding(.horizontal, PigSpacing.xl).padding(.vertical, PigSpacing.s)
            #else
            .font(.headline)
            .padding(.horizontal, PigSpacing.xl).padding(.vertical, PigSpacing.l)
            #endif
            .pigTarget()
            .foregroundStyle(Self.label(focused: focused))
            .background(Self.fill(focused: focused), in: Capsule())
            #if os(tvOS)
            .pigFocus(focused, in: Capsule(), lift: .control)
            #else
            .overlay { Capsule().strokeBorder(focused ? Color.pigAccent : .clear, lineWidth: 3).padding(-PigFocus.clearance).allowsHitTesting(false) }
            .scaleEffect(focused ? 1.04 : 1)
            .pigAnimation(value: focused, moves: true)
            #endif
    }
}

/// N10 (D-85): every television button's words are 26 pt semibold (and the shared focus styles make it at least 56 pt high).
nonisolated enum PigButtonType {
    static let tvSize: CGFloat = PigType.cardTitle
    static let tvWeight: Font.Weight = .semibold
    static var tv: Font { .system(size: tvSize, weight: tvWeight) }
    /// N10: a TV button is at least this high.
    static let tvMinHeight: CGFloat = 56
}

extension View {
    /// A secondary action (#243): the same look on every screen of a platform.
    func pigSecondaryButton() -> some View { buttonStyle(PigSecondaryButtonStyle()) }

    @ViewBuilder
    func pigPrimaryButton() -> some View {
        #if os(tvOS)
        self.buttonStyle(PigPrimaryButtonStyle())
        #else
        self.pigGlassProminentButton().tint(Color.pigAccent).foregroundStyle(Color.pigOnAccent)
        #endif
    }
}

// Selection persists as the tint alone (no line); focus is the shared treatment (PigFocus.swift), so a focused chosen chip
// shows both.
struct GuideFilterStyle: ButtonStyle {
    var selected = false
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GuideTypography.body)
            .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .pigTarget()
            #if os(tvOS)
            .background(focused ? PigFocus.fill : selected ? Color.pigSelection : Color.pigRaised, in: Capsule())
            #else
            .background(selected ? Color.pigSelection : Color.pigRaised, in: Capsule())
            #endif
            #if os(tvOS)
            .pigFocus(focused, in: Capsule(), lift: .control)
            #else
            .overlay {
                Capsule().strokeBorder(focused ? Color.pigAccent : .clear, lineWidth: 3).padding(-PigFocus.clearance)
                    .allowsHitTesting(false)
            }
            #endif
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The in-app canvas: the canvas colour with one rose radial gradient from the top leading corner
/// (mirrored for right-to-left layouts), fading out by 0.62 of the canvas diagonal. Plain canvas with Reduce
/// Transparency. Cards, bars and controls sit opaque above it. `PageBackdrop` paints the same gradient into UIKit
/// containers' layers, so a UIKit-hosted screen shows this canvas too (see PageBackdrop.swift).
struct PigPageBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        GeometryReader { geometry in
            let diagonal = hypot(geometry.size.width, geometry.size.height)
            ZStack {
                Color.pigCanvas
                if !reduceTransparency {
                    RadialGradient(stops: BrandLayout.cornerBloom(dark: scheme == .dark).gradientStops,
                                   center: layoutDirection == .rightToLeft ? .topTrailing : .topLeading,
                                   startRadius: 0, endRadius: diagonal * BrandLayout.cornerBloomRadiusOfDiagonal)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension [BrandLayout.Stop] {
    /// The stops as SwiftUI gradient stops (sRGB).
    var gradientStops: [Gradient.Stop] {
        map { Gradient.Stop(color: Color(.sRGB, red: $0.r / 255, green: $0.g / 255, blue: $0.b / 255, opacity: $0.a), location: $0.at) }
    }
}

/// The pig mark (the PigTV product pig, vector). `width` x `height` is the footprint the pig's ink used to fill (the old
/// raster was ink-wide, 1000:797); mark.svg is a 1024 square with the pig optically centred, ink about 65% of its width,
/// so the square is sized by the ink fraction and centred: the pig stays the same size on screen.
struct PigBrandMark: View {
    var width: CGFloat
    var height: CGFloat
    var body: some View {
        let inkWidth = min(width, height * 1000 / 797)
        let side = inkWidth / BrandLayout.markInkFraction
        Image("PigLogo").resizable().scaledToFit().frame(width: side, height: side)
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}


/// The one page header every tab draws (16 Oct: Home, Guide, Sport, Recordings and Settings each had their own, so
/// the pig and the title changed size, font or vanished between tabs). Pig mark, title, an optional secondary line
/// (Home's and Guide's date), then trailing controls. Same mark and type on every tab of a platform.
/// 18 Oct (test team: the pig and title still moved between tabs): the header also owns its placement. It insets itself
/// from the page's leading edge by `PigPageHeaderMetrics.edge` and is always `rowHeight` tall, with taller trailing
/// controls overflowing rather than re-centring the row, so a page places it at its top-leading corner with no padding of
/// its own (PageHeaderPlacementUITests).
struct PigPageHeader<Trailing: View>: View {
    let title: String
    var subtitle: Text? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        #if os(tvOS)
        // Round 53, F1 B: on the television every tab root takes the pig-led root header (pig 66, 46 pt title).
        PigRootHeader(title: title, subtitle: subtitle, pills: { EmptyView() }) { trailing }
        #else
        HStack(spacing: PigPageHeaderMetrics.spacing) {
            PigBrandMark(width: PigPageHeaderMetrics.markWidth, height: PigPageHeaderMetrics.markHeight)
                .splashLandingSpot(title) // #342: the splash's pig lands here
            Text(title).font(PigPageHeaderMetrics.title).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.header.title")
            if let subtitle {
                subtitle.font(GuideTypography.body).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            trailing
            // D-66 (#57): Search from every page.
            PigHeaderSearchButton()
        }
        .frame(height: PigPageHeaderMetrics.rowHeight)
        .padding(.horizontal, PigPageHeaderMetrics.edge)
        #endif
    }
}

extension PigPageHeader where Trailing == EmptyView {
    init(title: String, subtitle: Text? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// #243: the one way a tab header writes its date ("Fri, 6 Nov"), on every tab and device.
nonisolated enum PigHeaderDate {
    static let format: Date.FormatStyle = .dateTime.weekday(.abbreviated).day().month(.abbreviated)
    static func string(_ date: Date) -> String { date.formatted(format) }
    static func text(_ date: Date) -> Text { Text(date, format: format) }
}

/// #243: the Sport tab's header on every device: the shared page header with today's date, and whether scores show.
struct SportTabHeader: View {
    let now: Date
    let hidden: Bool
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        #if os(iOS)
        // #298: at the accessibility text sizes the title, the date and the chip do not fit on one line ("S… We… Sc…"):
        // the header keeps the title, and the date and the chip go on a line of their own beneath it (under each other
        // when they do not fit side by side).
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                PigPageHeader(title: "Sport")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PigSpacing.m) { date; chip }
                    VStack(alignment: .leading, spacing: PigSpacing.xs) { date; chip }
                }
                .padding(.horizontal, PigPageHeaderMetrics.edge)
            }
        } else {
            PigPageHeader(title: "Sport", subtitle: PigHeaderDate.text(now)) { chip }
        }
        #else
        PigPageHeader(title: "Sport", subtitle: PigHeaderDate.text(now)) { chip }
        #endif
    }

    private var date: some View {
        PigHeaderDate.text(now).font(GuideTypography.body).foregroundStyle(.secondary).lineLimit(1)
    }

    @ViewBuilder
    private var chipFace: some View {
        #if os(iOS)
        // #57: on a compact iPhone the header also holds the magnifier, so the chip is its icon (eye / eye.slash) and its
        // words are what VoiceOver reads; at the accessibility sizes it has its own line and keeps them.
        if sizeClass == .compact && !typeSize.isAccessibilitySize {
            Image(systemName: SportPhoneLayout.scoresIcon(hidden: hidden))
                .accessibilityLabel(SportPhoneLayout.scoresChip(hidden: hidden))
        } else {
            Text(SportPhoneLayout.scoresChip(hidden: hidden))
        }
        #else
        Text(SportPhoneLayout.scoresChip(hidden: hidden))
        #endif
    }

    private var chip: some View {
        #if os(tvOS)
        // A8: the Search pill's metrics (PigRootPillStyle at rest: 26 pt medium, 28 pt each side, 66 high, the resting
        // fill), so the chip and Search beside it are one size; it was 23 pt in a ~51 pt capsule. The text stays
        // secondary: the chip is a status, not a button.
        chipFace
            .font(.system(size: PigRootHeaderMetrics.pillSize, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, PigRootHeaderMetrics.pillPadding)
            .frame(height: PigRootHeaderMetrics.pillHeight)
            .background(Color.pigFillSecondary, in: Capsule())
            .fixedSize()
            .accessibilityIdentifier("sport.front.scores")
        #else
        chipFace
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .background(Color.pigRaised, in: Capsule())
            .accessibilityIdentifier("sport.front.scores")
        #endif
    }
}

nonisolated enum PigPageHeaderMetrics {
    #if os(tvOS)
    // Round 53, F1 B: the television's tab header is PigRootHeader (these are its sizes).
    static let markWidth: CGFloat = PigRootHeaderMetrics.markWidth
    static let markHeight: CGFloat = PigRootHeaderMetrics.markHeight
    /// The row is the pig's height on every tab, whatever the trailing controls need.
    static let rowHeight: CGFloat = markHeight
    static let spacing: CGFloat = PigSpacing.s
    /// From the safe area's leading edge (where Home and Sport already drew it).
    static let edge: CGFloat = 0
    static var title: Font { .system(size: PigType.sectionTitle, weight: .bold) }
    #else
    // #226 (Mark, 4 Nov 2026): every iPhone and iPad tab takes the Sport page's pig (34 x 28 at a 16 pt edge), and the
    // title is smaller and lighter than the Sport page's 34 pt heavy: 22 pt semibold (title2), level with the pig. Before
    // Apple 147 the Sport tab drew its own header and the other tabs a 58 x 48 pig with a 20 pt bold title at 20 pt.
    static let markWidth: CGFloat = 34
    static let markHeight: CGFloat = 28
    /// One touch row on every tab, whatever the trailing controls need.
    static let rowHeight: CGFloat = 44
    static let spacing: CGFloat = PigSpacing.m
    static let edge: CGFloat = 16
    static var title: Font { .title2.weight(.semibold) }
    #endif
}

/// Sign-in brand block: a static halo (the splash's values) centred on the pig mark only, on top of the page's
/// corner-bloom canvas (OnboardingView sits on `PigPageBackground`). No card fill, and nothing behind the text fields:
/// radiance stays off forms. The pig is the stacked lockup's, `markInkWidth` wide, at the block's top leading padding.
struct PigIdentityBackdrop: View {
    static let markInkWidth: CGFloat = 150
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack(alignment: .topLeading) {
            if !reduceTransparency {
                let r = BrandLayout.haloRadius / BrandLayout.pigInkWidth * Self.markInkWidth
                RadialGradient(stops: BrandLayout.halo(dark: scheme == .dark).gradientStops,
                               center: .center, startRadius: 0, endRadius: r)
                    .frame(width: 2 * r, height: 2 * r)
                    .offset(x: DetailMetrics.heroPadding + Self.markInkWidth / 2 - r,
                            y: DetailMetrics.heroPadding + PigLockup.pigInkHeight(forWidth: Self.markInkWidth) / 2 - r)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
