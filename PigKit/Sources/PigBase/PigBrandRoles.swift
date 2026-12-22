import SwiftUI

// Shared brand roles that are not colours in the catalog (PigBrand guide 1.8.1, tokens 1.7.0). Colours are roles in
// Assets.xcassets (Color.pigCanvas, .pigBorder, .pigDanger, .pigMediaPanel, ...); BrandRulesTests keeps typed-in colours
// and literal radii out of the views.

/// Corner radii by role (kit §6). Television: compact 10, cards 18, heroes 32; touch: cards 16, heroes 22 (the kit gives
/// no touch compact radius, so it uses the 10 pt control radius). `inner` is the kit's concentric minimum, for a shape
/// nested inside another with no room left to curve.
nonisolated enum PigRadius {
    #if os(tvOS)
    static let compact: CGFloat = 10
    static let card: CGFloat = 18
    static let hero: CGFloat = 32
    #else
    static let compact: CGFloat = 10
    static let card: CGFloat = 16
    static let hero: CGFloat = 22
    #endif
    static let inner: CGFloat = 6
    /// 1.10.0 (SPEC-1.10.0, Layout): the iPad player's info card, regular glass at radius 28.
    static let padPlayerCard: CGFloat = 28
}

/// Spacing by step (maroge1990/PigTV#243): every padding and stack spacing in the views is one of these, so screens built
/// at different times share one rhythm. Six steps on touch; the television's are 1.5 times as large (read from ten feet),
/// rounded. `section`, `empty` and the television safe margins are the few larger distances. BrandRulesTests fails on a
/// literal padding or spacing outside this file.
nonisolated enum PigSpacing {
    #if os(tvOS)
    static let xxs: CGFloat = 3
    static let xs: CGFloat = 6
    static let s: CGFloat = 12
    static let m: CGFloat = 18
    static let l: CGFloat = 24
    static let xl: CGFloat = 36
    /// Between a page's sections.
    static let section: CGFloat = 48
    /// Around an empty or loading state's message.
    static let empty: CGFloat = 80
    #else
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let section: CGFloat = 32
    static let empty: CGFloat = 60
    #endif
    /// The television's title-safe margins (Apple's tvOS layout guide): 90 at the sides, 60 at the top and bottom. Used
    /// by full-screen chrome drawn over video, which has no safe-area layout of its own.
    static let tvSafeSide: CGFloat = 90
    static let tvSafeTop: CGFloat = 60
}

/// Type sizes by role (maroge1990/PigTV#243). The television's sizes are the twenty sizes the views used, merged where
/// they were within 2 pt; touch sizes follow the system's text styles. Weight and design stay at the call site:
/// `.font(.system(size: PigType.body, weight: .semibold))`. BrandRulesTests fails on a literal font size outside this file.
/// Brand 1.8 §15 (#279, Apple 199): no text on the television is under 23 pt, so caption, kicker and secondary are body
/// size there; they keep their place in the hierarchy by weight, colour (secondary) and case (kicker), not size.
/// BrandRulesTests fails on a tvOS value under 23.
nonisolated enum PigType {
    #if os(tvOS)
    static let caption: CGFloat = 23
    /// A small uppercase label over a title (ON NOW, YOUR SPORTS).
    static let kicker: CGFloat = 23
    static let secondary: CGFloat = 23
    static let body: CGFloat = 23
    static let cardTitle: CGFloat = 26
    static let sectionTitle: CGFloat = 32
    /// Large figures and symbols inside a card (a score, a sport's symbol).
    static let display: CGFloat = 40
    static let pageTitle: CGFloat = 46
    /// A banner's title, an empty state's symbol.
    static let hero: CGFloat = 56
    /// Letters inside a small badge (a league's initials in a 22 pt square): artwork, not text (#279), and unused on the
    /// television today.
    static let micro: CGFloat = 13
    /// A code read across the room (the pairing code).
    static let jumbo: CGFloat = 72
    /// The smallest text the television draws (brand 1.8 §15).
    static let minimum: CGFloat = 23
    #else
    static let caption: CGFloat = 12
    static let kicker: CGFloat = 12
    static let secondary: CGFloat = 15
    static let body: CGFloat = 17
    static let cardTitle: CGFloat = 20
    static let sectionTitle: CGFloat = 24
    static let display: CGFloat = 30
    static let pageTitle: CGFloat = 34
    static let hero: CGFloat = 44
    /// Brand 1.8 §16 (#280): nothing on touch is under 11 pt, badge letters included (was 9).
    static let micro: CGFloat = 11
    static let jumbo: CGFloat = 56
    static let minimum: CGFloat = 0
    /// The smallest text on iPhone and iPad (brand 1.8 §16); BrandRulesTests reads the roles against it.
    static let touchMinimum: CGFloat = 11
    #endif
}

extension Color {
    /// White labels on a status fill (LIVE on `pigDanger`) or a team-colour disc (#190, Apple 104). The kit names no
    /// on-danger role; its white is `media.text` (light `onAccent`), so this is that asset under the name the views mean.
    static let pigOnStatus = Color.pigMediaText

    /// S1 (D-85): the words of a live status ("Live", "Q3 4:12") beside the red live dot: brand 1.9.1
    /// `--color-error-text` (#F37171 dark, #A42E25 light), the web's token. The dot itself is `pigDanger`.
    static let pigLiveText = Color.pigDangerText

    // Rule 33 / S5 (D-85, Q4 A): `Color.pigFillSecondary` (catalog) is the translucent fill of a control at rest, white
    // 10% on dark and black 6% on light (the web's `--color-fill-secondary`).

    /// A colour taken from content (a channel logo's tint). Artwork keeps its own colours (kit §4); this is the one
    /// place such a colour is built, so every other colour in the views is a role.
    nonisolated init(artworkRGB rgb: [Double]) {
        self.init(red: rgb[0], green: rgb[1], blue: rgb[2])
    }
}

/// The kit's lockups (kit §3: use the supplied files, never reassemble a pig and wordmark). Each is sized by the width
/// of its pig's ink, so a lockup's pig matches a `PigBrandMark` or the launch pig of the same size exactly.
struct PigLockup: View {
    let kind: BrandLayout.LockupKind
    /// The pig's visible width in points.
    let pigInkWidth: CGFloat
    /// true: the view's layout box is the lockup's ink (the file's clear space, equal on opposite sides, still draws, just
    /// outside the box), so the pig lines up with leading-aligned text like a `PigBrandMark` does.
    var trimmedToInk = false

    var body: some View {
        let geometry = BrandLayout.lockup(kind)
        let scale = pigInkWidth / geometry.pigInk.width
        let clear = trimmedToInk ? CGSize(width: geometry.pigInk.minX * scale, height: geometry.pigInk.minY * scale) : .zero
        Image(kind == .horizontal ? "LockupHorizontal" : "LockupStacked").resizable()
            .frame(width: geometry.canvas.width * scale, height: geometry.canvas.height * scale)
            .padding(.horizontal, -clear.width)
            .padding(.vertical, -clear.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("PigTV")
    }

    /// The pig's ink height for a given ink width (the same in every lockup and in mark.svg).
    static func pigInkHeight(forWidth width: CGFloat) -> CGFloat { width * BrandLayout.markInkAspect }
}

extension Color {
    /// A team colour as C-P sends it ("00D2BE"); nil when absent or not hex.
    nonisolated init?(teamHex: String?) {
        guard let raw = teamHex?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), raw.count == 6,
              let value = UInt32(raw, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

extension View {
    /// `minimumScaleFactor` for text set at `size` points that never shrinks television text under `PigType.minimum`
    /// (brand 1.8 §15, #279). On touch `PigType.minimum` is 0, so the factor is used as given.
    func pigMinimumScale(_ factor: CGFloat, size: CGFloat) -> some View {
        minimumScaleFactor(size > 0 ? max(factor, PigType.minimum / size) : factor)
    }
}

/// Brand §5 and §14 (maroge1990/PigTV#190, #280): a figure a person reads (a score, a clock, a time, a date's numbers, a
/// count, a size, a channel number, a duration) is set in SF Pro Rounded with tabular digits, one way everywhere. Not for
/// running text. BrandRulesTests fails on `monospacedDigit` or the rounded design written anywhere else, and on a known
/// figure without it (the guide grid's UIKit cells build the same font: `roundedMonospacedDigits`).
extension View {
    func pigFigures() -> some View { monospacedDigit().fontDesign(.rounded) }
}

extension Text {
    /// The same for a `Text` that is joined to another (`Text(time).pigFigures() + Text(" · title")`).
    func pigFigures() -> Text { monospacedDigit().fontDesign(.rounded) }
}

/// Brand 1.8 §16 (#280): a control on iPhone and iPad is at least 44 x 44 pt to touch, whatever it draws.
nonisolated enum PigTouch {
    static let minTarget: CGFloat = 44
}

extension View {
    /// At least `PigTouch.minTarget` high and wide on touch, the whole frame touchable; nothing on the television, where
    /// the focus styles carry their own minimum (`pigTarget()`).
    @ViewBuilder func pigTouchTarget(alignment: Alignment = .center) -> some View {
        #if os(tvOS)
        self
        #else
        frame(minWidth: PigTouch.minTarget, minHeight: PigTouch.minTarget, alignment: alignment).contentShape(Rectangle())
        #endif
    }
}

/// 1.8.0 (iPad parity, SPEC-1.8.0 A6, boards IP7-IP10): the iPad pages own sizes, never under 12 pt. The Apple TV and
/// the iPhone keep `PigType`.
nonisolated enum PigPadType {
    /// The smallest iPad text (A6).
    static let small: CGFloat = 12
    static let meta: CGFloat = 13
    /// Names, labels, links and "‹ Sport" (A5, B1, B4).
    static let label: CGFloat = 14
    static let table: CGFloat = 15
    /// 1.11.0 (R2): a recording row's names and status at the iPad's size.
    static let rowTitle: CGFloat = 17
    static let cardTitle: CGFloat = 20
    static let heading: CGFloat = 22
    /// The banner and page titles: 30 on the 13-inch (and every sport page), 26 on the 11-inch banner (B5, C1).
    static let titleSmall: CGFloat = 26
    static let title: CGFloat = 30
}
