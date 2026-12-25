import SwiftUI

// Brand 1.8 §9 and §16 (maroge1990/PigTV#280): the accessibility settings' fallbacks, environment-driven and applied
// through the shared roles and styles, never per screen.
//
// Increase Contrast. The colour catalogue carries a high-contrast value for the roles that soften the page: PigBorder
// takes the Control boundary colour (#857B8D / #7E7589), PigSecondary takes the Primary text colour, and PigSelection
// (the accent at 14 %) doubles to 28 %. The system picks them from the environment, so every card, field, tag and
// secondary line follows. The shared surface style (cards and rows, `PigSurfaceButtonStyle`) and the touch secondary
// button add the Control boundary border, which they otherwise do not draw. Before Apple 206 nothing read the setting.
//
// Reduce Transparency. A translucent surface the app draws itself (`pigTranslucentBackground`) becomes the solid canvas
// with the border. The players' panels already had their own fallback (`pigMediaSolidPanel`); system materials and Liquid
// Glass follow the setting by themselves.

package enum PigContrast {
    /// The catalogue roles that change under Increase Contrast, with the role whose value they take.
    package static let strongerRoles: [(role: String, takes: String)] = [("PigBorder", "PigControlBoundary"), ("PigSecondary", "PigText")]
    /// The selection tint's opacity, normally and under Increase Contrast (PigSelection).
    package static let selectionOpacity: (normal: Double, increased: Double) = (0.14, 0.28)

    /// The border a card or row draws: none normally (its fill sets it apart), the Control boundary under Increase
    /// Contrast.
    package static func cardBorder(increased: Bool) -> Color? { increased ? Color.pigControlBoundary : nil }

    /// What a translucent surface the app draws is filled with: the canvas at 85 %, or solid with the border under
    /// Reduce Transparency.
    package static func translucentFill(reduceTransparency: Bool) -> (opacity: Double, border: Bool) {
        reduceTransparency ? (1, true) : (0.85, false)
    }
}

/// #425 (1.19.0, pack §8): a team badge that would vanish on its card. The server sends ESPN's dark-background logo where
/// there is one; a badge that still would not read against the card's surface (Swansea's black crest on a near-black
/// card) alone gets a subtle neutral backing. Never a white disc on every badge. Pure (PigLogoContrastTests).
/// #448 item 9 (1.20.1): the crest's best-contrast part is judged, not its average colour. A crest of two or more colours
/// averaged to a mid tone that fell under 3:1 on the mid-dark team tints although its outline or white parts stood out,
/// so nearly every crest had a disc. Now a badge is backed only when fewer than `partShare` (25 %) of its opaque pixels
/// reach `partRatio` (2:1) against the card: one pass over the same 24 x 24 sample.
nonisolated package enum PigLogoContrast {
    /// An sRGB colour, components 0...1 (gamma-encoded, as an asset catalogue or a decoded PNG holds them).
    package struct RGB: Equatable, Sendable {
        package var red: Double
        package var green: Double
        package var blue: Double

        package init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    /// A league-gradient card's estimate beside the badge (`SportHomeCardSurface`'s `.league` fill): the surface
    /// (`base`) with the league's colour at about the strength it has there; the surface alone with no league colour.
    package static func leagueCard(_ league: RGB?, base: RGB) -> RGB {
        league.map { blend($0, over: base, amount: 0.2) } ?? base
    }

    /// #448 item 9: the contrast a part of a crest needs against the card to count as standing out.
    package static let partRatio: Double = 2
    /// #448 item 9: a badge reads when at least this share of its opaque pixels stand out (`partRatio`).
    package static let partShare: Double = 0.25
    /// A pixel counts toward a badge's colour at half opacity or more (the clear field round a crest does not).
    package static let opaqueAlpha: UInt8 = 128

    /// #448 item 9: a decoded badge's opaque pixels as the rule reads them: each one's WCAG luminance. Kept by logo; the
    /// backing is decided against the card each draw.
    package struct Sample: Equatable, Sendable {
        package let luminances: [Double]
    }

    /// WCAG 2 relative luminance.
    package static func luminance(_ colour: RGB) -> Double {
        func linear(_ value: Double) -> Double {
            let v = min(1, max(0, value))
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
    }

    /// WCAG 2 contrast ratio, 1...21, either order.
    package static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let (first, second) = (luminance(a), luminance(b))
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// The opaque pixels of straight (not premultiplied) RGBA bytes, each one's luminance; nil when none is opaque.
    package static func sample(rgba bytes: [UInt8]) -> Sample? {
        var luminances: [Double] = []
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index + 3] >= opaqueAlpha {
                luminances.append(luminance(RGB(red: Double(bytes[index]) / 255, green: Double(bytes[index + 1]) / 255,
                                                blue: Double(bytes[index + 2]) / 255)))
            }
            index += 4
        }
        return luminances.isEmpty ? nil : Sample(luminances: luminances)
    }

    /// A sample of one colour (a crest of one flat colour), for the rule's tests and callers that know only a colour.
    package static func sample(_ colour: RGB) -> Sample { Sample(luminances: [luminance(colour)]) }

    /// A decoded badge's sample: drawn small (`side` x `side`, sRGB) and un-premultiplied.
    package static func sample(_ image: CGImage, side: Int = 24) -> Sample? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let raw = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var bytes = [UInt8](UnsafeBufferPointer(start: raw, count: side * side * 4))
        var index = 0
        while index + 3 < bytes.count {
            let alpha = Double(bytes[index + 3])
            if alpha > 0 {
                for channel in 0..<3 {
                    bytes[index + channel] = UInt8(min(255, (Double(bytes[index + channel]) * 255 / alpha).rounded()))
                }
            }
            index += 4
        }
        return sample(rgba: bytes)
    }

    /// `top` laid over `base` at `amount` (0...1).
    package static func blend(_ top: RGB, over base: RGB, amount: Double) -> RGB {
        let a = min(1, max(0, amount))
        return RGB(red: base.red + (top.red - base.red) * a, green: base.green + (top.green - base.green) * a,
                   blue: base.blue + (top.blue - base.blue) * a)
    }

    /// PigTV#673: a card this bright counts as light: its badges are the light-page logos (`APIClient.logoOnLight`), and a
    /// backing on it is the dark one.
    package static let lightCard: Double = 0.18
    package static func isLight(_ card: RGB) -> Bool { luminance(card) >= lightCard }

    /// What goes behind a badge: nothing when enough of it stands out against the card (or nothing is known of it); else
    /// a light backing on a dark card, a dark one on a light card.
    package enum Backing: Equatable, Sendable { case light, dark }

    /// #448 item 9: the share of a sample's pixels that reach `partRatio` against the card.
    package static func standingOut(_ sample: Sample, card: RGB) -> Double {
        guard !sample.luminances.isEmpty else { return 0 }
        let surface = luminance(card)
        let count = sample.luminances.reduce(0) { total, value in
            (max(value, surface) + 0.05) / (min(value, surface) + 0.05) >= partRatio ? total + 1 : total
        }
        return Double(count) / Double(sample.luminances.count)
    }

    package static func backing(sample: Sample?, card: RGB) -> Backing? {
        guard let sample, !sample.luminances.isEmpty, standingOut(sample, card: card) < partShare else { return nil }
        return isLight(card) ? .dark : .light
    }

    /// #459 (1.21.0): what a badge sits on. Every team badge is judged now, not only the Sport home cards': the server's
    /// dark-background logo (a white Jets crest) vanished on Coming up's rows in light appearance. `leagueCard` is the
    /// Sport home card's league gradient (estimated from the catalogue, `SportBadge.leagueCard`); `media` a panel dark in
    /// either appearance (PigMediaSolidPanel: the phone's banner).
    package enum Ground: Equatable, Sendable { case canvas, surface, raised, media, leagueCard }

    /// #459: a ground's colour in that appearance, as the catalogue holds it (PigCanvas, PigSurface, PigRaised: any, dark);
    /// nil for `leagueCard`, which needs the league's colour.
    package static func groundColour(_ ground: Ground, dark: Bool) -> RGB? {
        func hex(_ r: Int, _ g: Int, _ b: Int) -> RGB { RGB(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
        switch ground {
        case .canvas: return dark ? hex(0x15, 0x11, 0x1A) : hex(0xFB, 0xF8, 0xFA)
        case .surface: return dark ? hex(0x1E, 0x19, 0x25) : hex(0xFF, 0xFF, 0xFF)
        case .raised: return dark ? hex(0x25, 0x1E, 0x2E) : hex(0xE9, 0xDE, 0xE6)
        case .media: return hex(0x15, 0x11, 0x1A)
        case .leagueCard: return nil
        }
    }

    /// #459: the backing a badge needs on a named ground in the current appearance.
    package static func backing(sample: Sample?, ground: Ground, dark: Bool) -> Backing? {
        guard let card = groundColour(ground, dark: dark) else { return nil }
        return backing(sample: sample, card: card)
    }

    /// The backing's colour: a subtle neutral disc (never the rose, never solid white).
    @MainActor package static func colour(_ backing: Backing) -> Color {
        switch backing {
        case .light: Color.pigLogoBackingLight.opacity(0.55)
        case .dark: Color.pigLogoBackingDark.opacity(0.5)
        }
    }

    /// How far into a badge's frame the logo sits when it has a backing (the disc shows round it).
    package static let backingInset: CGFloat = 0.12
}

private struct PigContrastBorder<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if let border = PigContrast.cardBorder(increased: contrast == .increased) {
                shape.strokeBorder(border, lineWidth: 1).allowsHitTesting(false)
            }
        }
    }
}

private struct PigTranslucentBackground<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let fill = PigContrast.translucentFill(reduceTransparency: reduceTransparency)
        content
            .background(Color.pigCanvas.opacity(fill.opacity), in: shape)
            .overlay { if fill.border { shape.strokeBorder(Color.pigBorder, lineWidth: 1) } }
    }
}

extension View {
    /// The Control boundary border under Increase Contrast (nothing otherwise).
    package func pigContrastBorder<S: InsettableShape>(_ shape: S) -> some View { modifier(PigContrastBorder(shape: shape)) }

    /// A small surface over artwork: the canvas at 85 %, solid with the border under Reduce Transparency.
    package func pigTranslucentBackground<S: InsettableShape>(_ shape: S) -> some View { modifier(PigTranslucentBackground(shape: shape)) }
}
