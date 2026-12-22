import SwiftUI

// Approved Pig family palette. Native control geometry and focus traversal are retained.
extension Color {
    /// PigTV pink, from the asset catalogue. `Color.accentColor` is not used:
    /// on tvOS it resolved to white outside a NavigationStack (the
    /// unreachable and sign-in screens showed blank white primary buttons).
    package static let pigAccent = Color("AccentColor")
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
package struct PigSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    /// Rule 33: the fill at rest, on every platform.
    package static let restFill = Color.pigFillSecondary
    /// 1.12.1 (FIXES.md item A, Mark 16 Dec): the touch words are the text colour, not the grey `pigSecondary`, which on
    /// the translucent fill over a banner's artwork or a pop-up was hard to read ("From start", now "Start again"). The TV's are white
    /// already (the shared focus surface's primary).
    package static let touchWords = Color.pigText

    package func makeBody(configuration: Configuration) -> some View {
        #if os(tvOS)
        configuration.label
            .font(PigButtonType.tv)
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .modifier(PigFocusSurface(focused: focused, scheme: scheme, shape: Capsule(), restingFill: Self.restFill, lift: .control))
        #else
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .foregroundStyle(Self.touchWords)
            .background(Self.restFill, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
            .contentShape(Capsule())
        #endif
    }

    package init() {}
}

// List row / cell. Rounded-rect; optionally suppresses its own surface when the
// content already draws one (`drawSurface: false`).
package struct PigSurfaceButtonStyle: ButtonStyle {
    package var drawSurface = true
    package var cornerRadius: CGFloat = PigRadius.compact
    /// How far it lifts when focused (a full-width row lifts less on its own: `PigFocusLift.scale(forWidth:)`).
    package var lift: PigFocusLift = .card
    /// The surface at rest (nil: the guide cell's), for a control on a raised tile that needs its own visible surface.
    package var restingFill: Color? = nil
    /// A11: a row inside a card that clips (`SportSkeletonCard`, a side table): the ring's outer edge lies on the row's
    /// own frame, at `cornerRadius`, and the fill inside it, so the card's clip never cuts the ring into a different shape.
    package var ringInside = false
    @Environment(\.isFocused) private var focused
    @Environment(\.colorScheme) private var scheme

    package func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(PigFocusSurface(focused: focused, scheme: scheme,
                                      shape: RoundedRectangle(cornerRadius: cornerRadius)
                                          .inset(by: PigFocusRing.inset(inside: ringInside)),
                                      drawSurface: drawSurface, restingFill: restingFill, lift: lift))
    }

    package init(
        drawSurface: Bool = true,
        cornerRadius: CGFloat = PigRadius.compact,
        lift: PigFocusLift = .card,
        restingFill: Color? = nil,
        ringInside: Bool = false
    ) {
        self.drawSurface = drawSurface
        self.cornerRadius = cornerRadius
        self.lift = lift
        self.restingFill = restingFill
        self.ringInside = ringInside
    }
}

/// A11: how far a focus shape sits inside its control so the ring (drawn `PigFocus.ringOutset` outside the shape) ends on
/// the control's own edge: 0 normally (the ring outside), the outset for a row in a clipping card.
package enum PigFocusRing {
    package static func inset(inside: Bool) -> CGFloat { inside ? PigFocus.ringOutset : 0 }
}

/// Codex round 2 M7: a display-only row. On the Apple TV it is focusable (the remote scrolls a long list to its last
/// row) with the rows' focus look, but it is not a button: VoiceOver reads it, and there is nothing to activate. On
/// touch, the row as it is.
package struct PigDisplayRow: ViewModifier {
    package var cornerRadius: CGFloat
    /// A11: the ring on the row's own edge (a row in a card that clips; `PigSurfaceButtonStyle.ringInside`).
    package var ringInside = false
    package func body(content: Content) -> some View {
        #if os(tvOS)
        PigDisplayRowLook(cornerRadius: cornerRadius, ringInside: ringInside) { content }
            .focusable()
            .accessibilityElement(children: .combine)
        #else
        content
        #endif
    }

    package init(cornerRadius: CGFloat, ringInside: Bool = false) {
        self.cornerRadius = cornerRadius
        self.ringInside = ringInside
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
package struct PigMenuRowStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    package func makeBody(configuration: Configuration) -> some View {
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

    package init() {}
}

// Primary action: appearance-specific label contrast. S5 (Mark, 9 Dec 2026, round 49 and rule 50): on the Apple TV a
// primary button is translucent white at rest and rose only when focused, with the shared lift and outside ring
// (PigFocus.swift); touch keeps one rose primary button at rest.
package struct PigPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    /// S5: the fill and the label for a focus state (tvOS); touch is always the rose.
    package static func fill(focused: Bool) -> Color {
        #if os(tvOS)
        return focused ? .pigAccent : PigSecondaryButtonStyle.restFill
        #else
        return .pigAccent
        #endif
    }

    package static func label(focused: Bool) -> Color {
        #if os(tvOS)
        return focused ? .pigOnAccent : .pigText
        #else
        return .pigOnAccent
        #endif
    }

    package func makeBody(configuration: Configuration) -> some View {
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

    package init() {}
}

/// N10 (D-85): every television button's words are 26 pt semibold (and the shared focus styles make it at least 56 pt high).
nonisolated package enum PigButtonType {
    package static let tvSize: CGFloat = PigType.cardTitle
    package static let tvWeight: Font.Weight = .semibold
    package static var tv: Font { .system(size: tvSize, weight: tvWeight) }
    /// N10: a TV button is at least this high.
    package static let tvMinHeight: CGFloat = 56
}

extension View {
    /// A secondary action (#243): the same look on every screen of a platform.
    package func pigSecondaryButton() -> some View { buttonStyle(PigSecondaryButtonStyle()) }

    @ViewBuilder
    package func pigPrimaryButton() -> some View {
        #if os(tvOS)
        self.buttonStyle(PigPrimaryButtonStyle())
        #else
        // The system style's words are regular weight; every other button's are semibold (`PigSecondaryButtonStyle`).
        self.fontWeight(.semibold).buttonStyle(.glassProminent).tint(Color.pigAccent).foregroundStyle(Color.pigOnAccent)
        #endif
    }
}

// Selection persists as the tint alone (no line); focus is the shared treatment (PigFocus.swift), so a focused chosen chip
// shows both.
package struct GuideFilterStyle: ButtonStyle {
    package var selected = false
    @Environment(\.isFocused) private var focused
    package func makeBody(configuration: Configuration) -> some View {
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

    package init(selected: Bool = false) {
        self.selected = selected
    }
}

/// The in-app canvas: the canvas colour with one rose radial gradient from the top leading corner
/// (mirrored for right-to-left layouts), fading out by 0.62 of the canvas diagonal. Plain canvas with Reduce
/// Transparency. Cards, bars and controls sit opaque above it. `PageBackdrop` paints the same gradient into UIKit
/// containers' layers, so a UIKit-hosted screen shows this canvas too (see PageBackdrop.swift).
package struct PigPageBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    package var body: some View {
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

    package init() {}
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
package struct PigBrandMark: View {
    package var width: CGFloat
    package var height: CGFloat
    package var body: some View {
        let inkWidth = min(width, height * 1000 / 797)
        let side = inkWidth / BrandLayout.markInkFraction
        Image("PigLogo").resizable().scaledToFit().frame(width: side, height: side)
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }

    package init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }
}


/// The one page header every tab draws (16 Oct: Home, Guide, Sport, Recordings and Settings each had their own, so
/// the pig and the title changed size, font or vanished between tabs). Pig mark, title, an optional secondary line
/// (Home's and Guide's date), then trailing controls. Same mark and type on every tab of a platform.
/// 18 Oct (test team: the pig and title still moved between tabs): the header also owns its placement. It insets itself
/// from the page's leading edge by `PigPageHeaderMetrics.edge` and is always `rowHeight` tall, with taller trailing
/// controls overflowing rather than re-centring the row, so a page places it at its top-leading corner with no padding of
/// its own (PageHeaderPlacementUITests).
package struct PigPageHeader<Trailing: View>: View {
    package let title: String
    package var subtitle: Text? = nil
    @ViewBuilder package var trailing: Trailing

    package var body: some View {
        #if os(tvOS)
        // Build 2 (D2): no header row on the Apple TV tab roots; the tab view's corner pig (PigCornerMark) and the selected
        // tab name the page.
        EmptyView()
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

    package init(title: String, subtitle: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }
}

extension PigPageHeader where Trailing == EmptyView {
    package init(title: String, subtitle: Text? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// #243: the one way a tab header writes its date ("Fri, 6 Nov"), on every tab and device.
nonisolated package enum PigHeaderDate {
    package static let format: Date.FormatStyle = .dateTime.weekday(.abbreviated).day().month(.abbreviated)
    package static func string(_ date: Date) -> String { date.formatted(format) }
    package static func text(_ date: Date) -> Text { Text(date, format: format) }
}

/// #243: the Sport tab's header on every device: the shared page header with today's date. Build 2 (D7): no Scores
/// chip; scores on or off lives only in Settings › Sport › Scores (the scores being shown or not shows the state).
package struct SportTabHeader: View {
    package let now: Date
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    #endif

    package var body: some View {
        #if os(iOS)
        // #298: at the accessibility text sizes the title and the date do not fit on one line ("S… We…"): the header
        // keeps the title, and the date goes on a line of its own beneath it.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                PigPageHeader(title: "Sport")
                date.padding(.horizontal, PigPageHeaderMetrics.edge)
            }
        } else {
            PigPageHeader(title: "Sport", subtitle: PigHeaderDate.text(now))
        }
        #else
        // Build 2 (D2, D7): no header row, date or Scores chip on the Apple TV Sport home.
        EmptyView()
        #endif
    }

    private var date: some View {
        PigHeaderDate.text(now).font(GuideTypography.body).foregroundStyle(.secondary).lineLimit(1)
    }

    package init(now: Date) {
        self.now = now
    }
}

nonisolated package enum PigPageHeaderMetrics {
    #if os(tvOS)
    // Round 53, F1 B: the television's tab header is PigRootHeader (these are its sizes).
    package static let markWidth: CGFloat = PigRootHeaderMetrics.markWidth
    package static let markHeight: CGFloat = PigRootHeaderMetrics.markHeight
    /// The row is the pig's height on every tab, whatever the trailing controls need.
    package static let rowHeight: CGFloat = markHeight
    package static let spacing: CGFloat = PigSpacing.s
    /// From the safe area's leading edge (where Home and Sport already drew it).
    package static let edge: CGFloat = 0
    package static var title: Font { .system(size: PigType.sectionTitle, weight: .bold) }
    #else
    // #226 (Mark, 4 Nov 2026): every iPhone and iPad tab takes the Sport page's pig (34 x 28 at a 16 pt edge), and the
    // title is smaller and lighter than the Sport page's 34 pt heavy: 22 pt semibold (title2), level with the pig. Before
    // Apple 147 the Sport tab drew its own header and the other tabs a 58 x 48 pig with a 20 pt bold title at 20 pt.
    package static let markWidth: CGFloat = 34
    package static let markHeight: CGFloat = 28
    /// One touch row on every tab, whatever the trailing controls need.
    package static let rowHeight: CGFloat = 44
    package static let spacing: CGFloat = PigSpacing.m
    package static let edge: CGFloat = 16
    package static var title: Font { .title2.weight(.semibold) }
    #endif
}

/// Sign-in brand block: a static halo (the splash's values) centred on the pig mark only, on top of the page's
/// corner-bloom canvas (OnboardingView sits on `PigPageBackground`). No card fill, and nothing behind the text fields:
/// radiance stays off forms. The pig is the stacked lockup's, `markInkWidth` wide, at the block's top leading padding.
package struct PigIdentityBackdrop: View {
    package static let markInkWidth: CGFloat = 150
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    package var body: some View {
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

    package init() {}
}
