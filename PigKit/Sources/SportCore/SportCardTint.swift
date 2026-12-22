import Foundation
import PigBase

// #421 (1.19.0, Mark 19 Dec 2026): the Sport home's game cards tint by the two sides' team colours (C-O
// `competitors[].color`/`alternateColor`), first side on the left and second on the right along a 107.6 degree diagonal,
// blended softly, with a shade for depth (`SportHomeCardSurface`). The colours are raw brand colours: this rule mutes
// them into the brand's plum so white text reads on every one. Plain sRGB, each channel 0-255. Checked against the mock
// generator's samples (Arsenal EF0107 -> 611929, Gold FFCD00 -> 473923, ...: `SportCardTintTests`).

/// What a Sport home card's surface draws and the colour rule behind it. Pure.
nonisolated package enum SportCardTint {
    package struct RGB: Equatable, Hashable, Sendable {
        package let r: Int
        package let g: Int
        package let b: Int

        package init(_ r: Int, _ g: Int, _ b: Int) {
            self.r = min(255, max(0, r))
            self.g = min(255, max(0, g))
            self.b = min(255, max(0, b))
        }

        /// Six hex digits, with or without "#"; nil for anything else.
        package init?(hex: String?) {
            guard let raw = hex?.trimmingCharacters(in: CharacterSet(charactersIn: "# \n")), raw.count == 6,
                  raw.allSatisfy(\.isHexDigit), let value = UInt32(raw, radix: 16) else { return nil }
            self.init(Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF))
        }

        /// Six upper-case hex digits ("611929").
        package var hex: String { String(format: "%02X%02X%02X", r, g, b) }
        package var channels: [Int] { [r, g, b] }
    }

    /// The brand's plum: what a team colour is muted into, and a side's colour when nothing else is known.
    package static let plum = RGB(0x2A, 0x22, 0x36)
    /// A dark grey side (black kits): never pure black.
    package static let charcoal = RGB(0x3A, 0x38, 0x40)
    /// A light grey side (white kits): never white.
    package static let grey = RGB(0x47, 0x44, 0x4E)
    /// The top-to-bottom shade over a two-sided card (0 at the top to `shadeOpacity` at the bottom).
    package static let shade = RGB(0x21, 0x1B, 0x2B)
    package static let shadeOpacity = 0.38
    /// The diagonal's angle (CSS: 0 points up, 90 right) and where each side is solid: the first side 0-40 %, the second
    /// 60-100 %, a soft blend between (no hard edge).
    package static let angle = 107.6
    package static let firstSolid = 0.4
    package static let secondSolid = 0.6

    package static let muteWeight = 0.36
    package static let redMuteWeight = 0.28
    package static let luminanceCeiling = 0.045
    package static let luminanceFloor = 0.016

    // MARK: Measures

    /// Black, white or grey: the channels lie within 32 of each other.
    package static func isGrey(_ c: RGB) -> Bool { (c.channels.max() ?? 0) - (c.channels.min() ?? 0) < 32 }

    /// HSL lightness, 0...1.
    package static func lightness(_ c: RGB) -> Double {
        Double((c.channels.max() ?? 0) + (c.channels.min() ?? 0)) / 2 / 255
    }

    /// HSL hue in degrees (0..<360); nil for a grey (it has none for this rule).
    package static func hue(_ c: RGB) -> Double? {
        guard !isGrey(c) else { return nil }
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
        let high = max(r, g, b), low = min(r, g, b), span = high - low
        var h: Double
        if high == r {
            h = (g - b) / span
        } else if high == g {
            h = 2 + (b - r) / span
        } else {
            h = 4 + (r - g) / span
        }
        h *= 60
        if h < 0 { h += 360 }
        return h
    }

    /// A red (hue 340-20 degrees) is muted more.
    package static func isRed(_ c: RGB) -> Bool {
        guard let h = hue(c) else { return false }
        return h >= 340 || h <= 20
    }

    /// WCAG relative luminance.
    package static func luminance(_ c: RGB) -> Double {
        func lin(_ v: Int) -> Double {
            let s = Double(v) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// `weight` of `a` (channels as given, possibly scaled) and the rest `b`, each channel rounded half up.
    package static func mix(_ a: [Double], _ b: RGB, weight: Double) -> RGB {
        let v = zip(a, b.channels).map { Int((weight * $0 + (1 - weight) * Double($1)).rounded()) }
        return RGB(v[0], v[1], v[2])
    }

    // MARK: The rule

    /// Step 1: a side's colour is its primary; a black, white or grey primary gives way to an alternate that is not.
    /// Nil when the primary is missing or not hex.
    package static func sideColour(primary: String?, alternate: String?) -> RGB? {
        guard let p = RGB(hex: primary) else { return nil }
        if isGrey(p), let a = RGB(hex: alternate), !isGrey(a) { return a }
        return p
    }

    /// Steps 2-5: the tint a side's colour draws. A grey is not mixed (charcoal when dark, grey when light); any other
    /// colour is 36 % itself and 64 % plum (a red 28 %), its colour darkened (x f, f down 0.02 at a time) until the tint's
    /// luminance is at most 0.045, then white mixed in 3 % at a time while it is under 0.016.
    package static func tint(_ c: RGB) -> RGB {
        if isGrey(c) { return lightness(c) < 0.5 ? charcoal : grey }
        let weight = isRed(c) ? redMuteWeight : muteWeight
        let colour = c.channels.map { Double($0) }
        var step = 0
        var result = mix(colour, plum, weight: weight)
        while luminance(result) > luminanceCeiling && step < 50 {
            step += 1
            let f = 1 - 0.02 * Double(step)
            result = mix(colour.map { $0 * f }, plum, weight: weight)
        }
        var lift = 0
        while luminance(result) < luminanceFloor && lift < 100 {
            lift += 1
            result = mix([255, 255, 255], result, weight: 0.03)
        }
        return result
    }

    /// Step 6: two sides' colours clash when both are greys on the same side of 50 % lightness, or both have a hue and
    /// the hues lie less than 30 degrees apart.
    package static func clashes(_ a: RGB, _ b: RGB) -> Bool {
        if isGrey(a) && isGrey(b) { return (lightness(a) < 0.5) == (lightness(b) < 0.5) }
        guard let ha = hue(a), let hb = hue(b) else { return false }
        let d = abs(ha - hb)
        return min(d, 360 - d) < 30
    }

    /// The league colours of the asset catalogue (`SportFrontText.leagueColorName`), as hex for this rule; an unknown
    /// league is LeagueOther's, as the catalogue's. `SportCardTintTests` checks they match the catalogue.
    package static func leagueHex(_ league: String) -> String {
        ["NFL": "013369", "F1": "E10600", "NBA": "C9082A", "AFL": "0B3D91", "AFLW": "0B3D91", "Cricket": "1F7A3A",
         "EPL": "3D195B", "MLB": "041E42", "NRL": "00843F"][league] ?? "5A5466"
    }

    // MARK: What a card draws

    package struct Side: Equatable, Sendable {
        package var color: String?
        package var alternateColor: String?
        package var followed = false

        package init(color: String? = nil, alternateColor: String? = nil, followed: Bool = false) {
            self.color = color
            self.alternateColor = alternateColor
            self.followed = followed
        }
    }

    package enum Fill: Equatable, Sendable {
        /// Today's muted competition gradient (a single event, a card without two sides, or no team colour at all).
        case league
        /// The two sides' tints, first (left) and second (right), blended on the diagonal under the shade.
        case sides(RGB, RGB)
    }

    /// Steps 6 and 7 over a card's sides. Not two sides, or neither with a colour: `.league`. A side with no colour takes
    /// its league's colour muted the same way (plum with no league). When the two team colours clash the side not
    /// followed (the second when neither or both are) moves to its alternate if that does not clash, else to charcoal
    /// (grey when the other side is charcoal). The clash rule applies only between two team colours.
    package static func fill(sides: [Side], league: String?) -> Fill {
        guard sides.count == 2 else { return .league }
        let colours = sides.map { sideColour(primary: $0.color, alternate: $0.alternateColor) }
        guard colours.contains(where: { $0 != nil }) else { return .league }
        let fallback = league.flatMap { RGB(hex: leagueHex($0)) }.map(tint) ?? plum
        var tints = colours.map { $0.map(tint) ?? fallback }
        if let a = colours[0], let b = colours[1], clashes(a, b) {
            let mover = sides[1].followed && !sides[0].followed ? 0 : 1
            let other = mover == 0 ? b : a
            if let alternate = RGB(hex: sides[mover].alternateColor), !clashes(alternate, other) {
                tints[mover] = tint(alternate)
            } else {
                tints[mover] = tints[1 - mover] == charcoal ? grey : charcoal
            }
        }
        return .sides(tints[0], tints[1])
    }

    /// What a Sport home game card's surface draws: its fill, and whether the rose follow tint (S4) goes over it.
    package struct Look: Equatable, Sendable {
        package let fill: Fill
        package let rose: Bool
    }

    /// A Sport home game card's look: its two competitors' colours (the followed side as the card's star shows it), and
    /// the rose tint only on a followed single event (a two-sided card's star alone marks the followed side, #421).
    package static func look(_ game: SportsGame, followedSides: [Int]) -> Look {
        let sides = game.competitors.enumerated().map { pair in
            Side(color: pair.element.color, alternateColor: pair.element.alternateColor,
                 followed: followedSides.contains(pair.offset))
        }
        return Look(fill: fill(sides: sides, league: game.league),
                    rose: game.followed == true && game.competitors.count != 2)
    }

    /// The diagonal's ends in unit coordinates of a card.
    package struct Diagonal: Equatable, Sendable {
        package let startX: Double
        package let startY: Double
        package let endX: Double
        package let endY: Double
    }

    /// As CSS draws `linear-gradient(<degrees>deg, ...)` on a `width` x `height` card: the line through the centre at
    /// `degrees` (0 up, 90 right), long enough that its ends' perpendiculars touch the corners, in unit coordinates.
    package static func diagonal(width: Double, height: Double, degrees: Double = angle) -> Diagonal {
        guard width > 0, height > 0 else { return Diagonal(startX: 0, startY: 0.5, endX: 1, endY: 0.5) }
        let radians = degrees * .pi / 180
        let dx = sin(radians), dy = -cos(radians)
        let half = (abs(width * dx) + abs(height * dy)) / 2
        let ux = dx * half / width, uy = dy * half / height
        return Diagonal(startX: 0.5 - ux, startY: 0.5 - uy, endX: 0.5 + ux, endY: 0.5 + uy)
    }

    /// #425 (1.19.0 Codex R1, medium): the colour a `.sides` card draws at a point (`x`, `y` in unit coordinates of a
    /// `width` x `height` card), as `SportHomeCardSurface` paints it: the diagonal's two tints there (solid to
    /// `firstSolid`, from `secondSolid`, blended between), then the shade at that height (0 at the top, `shadeOpacity` at
    /// the bottom). A badge's contrast is judged against it (`PigLogoContrast`). Nil for `.league` (the caller's
    /// league-gradient estimate).
    package static func surface(_ fill: Fill, x: Double, y: Double, width: Double, height: Double) -> RGB? {
        guard case .sides(let first, let second) = fill else { return nil }
        let line = diagonal(width: width, height: height)
        let sx = line.startX * width, sy = line.startY * height
        let ex = line.endX * width - sx, ey = line.endY * height - sy
        let length = ex * ex + ey * ey
        let along = length > 0 ? min(1, max(0, ((x * width - sx) * ex + (y * height - sy) * ey) / length)) : 0
        let blend = min(1, max(0, (along - firstSolid) / (secondSolid - firstSolid)))
        let colour = mix(second.channels.map(Double.init), first, weight: blend)
        return mix(shade.channels.map(Double.init), colour, weight: shadeOpacity * min(1, max(0, y)))
    }
}

nonisolated extension PigLogoContrast {
    /// A team tint's colour (`SportCardTint.surface`), as this rule reads colours.
    package static func rgb(_ tint: SportCardTint.RGB) -> RGB {
        RGB(red: Double(tint.r) / 255, green: Double(tint.g) / 255, blue: Double(tint.b) / 255)
    }
}
