import SwiftUI

/// #424 (1.19.0): the sport's line art on Sport cards and the Settings › Sport tiles. Fable's locked set of 14 drawings
/// (`SportLineArtData`, generated from `Tools/lineart/*.svg`), one per catalogue sport. Format (Fable's notes): a 568 x 300
/// canvas, the drawing in its lower-right 270 x 250, one 2.3 stroke in #F5F1F4 at 12 % for the whole drawing (crossing
/// lines do not add up), faded toward the upper left (the text side). Use: anchored bottom right, scaled to the card's or
/// tile's full height, clipped by the card's rounded corner. Compact live tiles draw none.
nonisolated package enum SportLineArtRules {
    package static let canvas = CGSize(width: 568, height: 300)
    package static let strokeWidth: CGFloat = 2.3
    package static let opacity: Double = 0.12
    /// The fade: transparent at (236, 64), full at (408, 140), in canvas points (the SVGs' linearGradient).
    package static let fadeStart = CGPoint(x: 236, y: 64)
    package static let fadeEnd = CGPoint(x: 408, y: 140)

    /// League -> catalogue sport, as the server's `sportCatalog.js` (a fallback for when no catalogue is loaded).
    package static let sportOfLeague: [String: String] = {
        let table: [String: [String]] = [
            "Australian football": ["AFL", "AFLW"],
            "Football": ["EPL", "Championship", "Scottish Premiership", "La Liga", "Bundesliga", "Serie A", "Ligue 1",
                         "Eredivisie", "MLS", "A-League", "FA Cup", "League Cup", "Champions League", "Europa League",
                         "Conference League", "WSL", "A-League Women", "Internationals", "Women's Internationals"],
            "Cricket": ["Cricket", "Women's Cricket", "IPL", "BBL", "WBBL", "SA20", "The Hundred", "Sheffield Shield",
                        "One-Day Cup", "WNCL", "Other cricket"],
            "Rugby league": ["NRL", "NRLW"],
            "Rugby union": ["Super Rugby", "Premiership Rugby", "Top 14", "Champions Cup", "Rugby Championship",
                            "Six Nations", "Rugby World Cup"],
            "Basketball": ["NBA", "NBL", "WNBA"],
            "American football": ["NFL"],
            "Ice hockey": ["NHL"],
            "Baseball": ["MLB"],
            "Motorsport": ["F1", "IndyCar", "NASCAR", "MotoGP", "Supercars"],
            "Tennis": ["Grand Slams", "ATP Tour", "WTA Tour"],
            "Golf": ["Majors", "PGA Tour", "DP World Tour", "LIV", "LPGA"],
            "Combat": ["UFC"],
            "Netball": ["Super Netball"],
        ]
        var out: [String: String] = [:]
        for (sport, leagues) in table { for league in leagues { out[league.lowercased()] = sport } }
        return out
    }()

    /// The drawing's sport for a card: the sport itself when it has a drawing, else the sport of its league (the server
    /// catalogue's, then the built-in table). nil: no drawing (the card shows none).
    package static func sport(sport: String? = nil, league: String?, catalog: SportCatalog? = nil) -> String? {
        if let sport, SportLineArtData.strokes[sport] != nil { return sport }
        guard let league = league?.trimmingCharacters(in: .whitespacesAndNewlines), !league.isEmpty else { return nil }
        if let found = catalog?.sports.first(where: { entry in
            entry.leagues.contains { $0.league.caseInsensitiveCompare(league) == .orderedSame }
        })?.sport, SportLineArtData.strokes[found] != nil { return found }
        return sportOfLeague[league.lowercased()]
    }

    /// The strokes of one sport as points in the canvas; empty when the sport has no drawing.
    package static func strokes(_ sport: String) -> [[CGPoint]] {
        (SportLineArtData.strokes[sport] ?? []).compactMap { text in
            let numbers = text.split(separator: " ").compactMap { Double($0) }
            guard numbers.count >= 4, numbers.count.isMultiple(of: 2) else { return nil }
            return stride(from: 0, to: numbers.count, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
        }
    }

    /// Canvas -> a box of `size`: scaled to the box's full height, the canvas's bottom-right corner on the box's.
    package static func transform(for size: CGSize) -> CGAffineTransform {
        let scale = size.height / canvas.height
        return CGAffineTransform(translationX: size.width - canvas.width * scale, y: 0).scaledBy(x: scale, y: scale)
    }

    package static func path(_ sport: String, in size: CGSize) -> Path {
        var path = Path()
        for stroke in strokes(sport) {
            guard let first = stroke.first else { continue }
            path.move(to: first)
            for point in stroke.dropFirst() { path.addLine(to: point) }
        }
        return path.applying(transform(for: size))
    }
}

/// The line art as a background layer: fills its box (put it in the card's background, under the text, clipped by the
/// card's shape). Draws nothing for a sport with no drawing.
struct SportLineArt: View {
    let sport: String?
    /// The lift the card gets when the drawing is to sit a little lower (e.g. behind a live card's scores); 1 = as drawn.
    var scale: CGFloat = 1

    var body: some View {
        if let sport, SportLineArtData.strokes[sport] != nil {
            GeometryReader { geo in
                let box = CGSize(width: geo.size.width, height: geo.size.height * scale)
                let t = SportLineArtRules.transform(for: box)
                let dy = geo.size.height - box.height
                SportLineArtRules.path(sport, in: box)
                    .offsetBy(dx: 0, dy: dy)
                    .stroke(Color.sportLineArtStroke,
                            style: StrokeStyle(lineWidth: SportLineArtRules.strokeWidth * t.a, lineCap: .round, lineJoin: .round))
                    .mask(
                        LinearGradient(colors: [Color.sportLineArtStroke.opacity(0), Color.sportLineArtStroke],
                                       startPoint: unit(SportLineArtRules.fadeStart.applying(t), in: geo.size, dy: dy),
                                       endPoint: unit(SportLineArtRules.fadeEnd.applying(t), in: geo.size, dy: dy))
                    )
                    .compositingGroup()
                    .opacity(SportLineArtRules.opacity)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func unit(_ p: CGPoint, in size: CGSize, dy: CGFloat) -> UnitPoint {
        guard size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: p.x / size.width, y: (p.y + dy) / size.height)
    }
}

/// #448 item 3 (1.20.1, Board E): with no team or competition logo, our line art for the sport stands in the badge's
/// slot: the whole drawing fitted to `badgeShare` of the badge, centred, in the text colour at 80 %, a stroke a badge
/// can carry (`badgeStroke`). Never initials.
nonisolated extension SportLineArtRules {
    package static let badgeShare: CGFloat = 0.8
    package static let badgeOpacity: Double = 0.8

    /// The stroke on a badge `side` points square.
    package static func badgeStroke(_ side: CGFloat) -> CGFloat { max(1.5, (side / 22 * 10).rounded() / 10) }

    /// The drawing's bounds in the canvas (every stroke's points); nil for a sport with no drawing.
    package static func bounds(_ sport: String) -> CGRect? {
        let points = strokes(sport).flatMap { $0 }
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { box, point in
            box.union(CGRect(origin: point, size: .zero))
        }
    }

    /// The drawing fitted (aspect kept, centred) into `badgeShare` of a `side` x `side` badge.
    package static func badgePath(_ sport: String, side: CGFloat) -> Path? {
        guard let box = bounds(sport), box.width > 0 || box.height > 0, side > 0 else { return nil }
        let room = side * badgeShare
        let scale = room / max(box.width, box.height)
        let dx = (side - box.width * scale) / 2 - box.minX * scale
        let dy = (side - box.height * scale) / 2 - box.minY * scale
        var path = Path()
        for stroke in strokes(sport) {
            guard let first = stroke.first else { continue }
            path.move(to: first)
            for point in stroke.dropFirst() { path.addLine(to: point) }
        }
        return path.applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale))
    }
}

/// #448 item 3: the sport's line art as a badge (`SportLineArtRules.badgePath`).
struct SportLineArtBadge: View {
    let sport: String
    let size: CGFloat

    var body: some View {
        Group {
            if let path = SportLineArtRules.badgePath(sport, side: size) {
                path.stroke(Color.pigText.opacity(SportLineArtRules.badgeOpacity),
                            style: StrokeStyle(lineWidth: SportLineArtRules.badgeStroke(size), lineCap: .round,
                                               lineJoin: .round))
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
