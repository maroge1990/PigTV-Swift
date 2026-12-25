import SwiftUI
import PigBase
import PigState
import SportCore

/// A team's badge: its logo (a logo-cache path, as channel logos, through the same cache) or a monogram disc in the
/// league's colour: without a logo, while it loads, and when it fails (C-R, D-39), never an empty disc.
/// `disc` (#205): a page's own fallback disc (the NFL page's team colour and abbreviation) in place of the monogram.
package struct SportBadge: View {
    package let name: String
    package let logo: String?
    package let league: String
    package let client: APIClient?
    package var size: CGFloat
    package var disc: (text: String, color: String?)? = nil
    /// #334: the letters on the monogram disc in place of the name's initials (the player's live games: the team code).
    package var monogram: String? = nil
    /// #459 (1.21.0): what the badge sits on; a logo that would vanish there, in the current appearance, gets a subtle
    /// neutral backing (`PigLogoContrast`). Every badge is judged (#425 judged only the Sport home cards').
    package var ground: PigLogoContrast.Ground = .surface
    /// #425 (1.19.0 Codex R1, medium): the card's colour under the badge, as drawn (a team-tinted card's tint and shade
    /// there, `SportCardTint.surface`); nil: `ground`.
    package var surface: PigLogoContrast.RGB? = nil
    /// #448 item 3 (1.20.1): the Sport home cards' and My favourites' chain when there is no team logo (or it fails):
    /// the competition's logo, then our line art for the sport, never initials (`SportBadgeRules.choice`). nil: the
    /// disc or monogram as before (the sport pages).
    package var fallback: SportBadgeFallback? = nil
    @State private var decoded: DecodedLogo?
    /// The team logo could not be had (none, no address, or the load failed).
    @State private var failed = false
    @State private var competition: DecodedLogo?
    @State private var competitionFailed = false
    /// The decoded badge's opaque pixels (#448 item 9: `PigLogoContrast.Sample`), kept by logo; the backing is decided
    /// against `surface` each draw, so a change of card colour or appearance is never judged on an old card.
    @State private var sample: PigLogoContrast.Sample?
    /// The logo that `decoded` and `failed` are about: a change of appearance keeps what is drawn until the other version
    /// is here.
    @State private var askedLogo: String?
    @Environment(\.colorScheme) private var scheme

    /// What to load: the logo and, on a light card, where its light-page version is.
    nonisolated package struct Wanted: Equatable, Sendable {
        package let logo: String?
        package let light: String?
    }

    package static func wanted(logo: String?, surface: PigLogoContrast.RGB?, ground: PigLogoContrast.Ground, league: String,
                               dark: Bool, client: APIClient?) -> Wanted {
        let light = card(surface: surface, ground: ground, league: league, dark: dark).map(PigLogoContrast.isLight) ?? false
        return Wanted(logo: logo, light: light ? logo.flatMap { client?.logoOnLight($0) } : nil)
    }

    /// The competition logo to load: only once the team logo is known to be missing.
    private var competitionToLoad: String? {
        guard let fallback, logo == nil || failed else { return nil }
        return fallback.competitionLogo
    }

    package var body: some View {
        let wanted = Self.wanted(logo: logo, surface: surface, ground: ground, league: league, dark: scheme == .dark, client: client)
        let backing = Self.backing(sample, surface: surface, ground: ground, league: league, dark: scheme == .dark)
        let choice = SportBadgeRules.choice(logo: logo, decoded: decoded != nil, failed: failed, fallback: fallback,
                                            competitionDecoded: competition != nil, competitionFailed: competitionFailed)
        Group {
            if choice == .logo, let decoded {
                if let backing {
                    Image(uiImage: decoded.image).resizable().scaledToFit()
                        .padding(size * PigLogoContrast.backingInset)
                        .frame(width: size, height: size)
                        .background(PigLogoContrast.colour(backing), in: Circle())
                } else {
                    Image(uiImage: decoded.image).resizable().scaledToFit()
                        .frame(width: size, height: size)
                }
            } else if choice == .competition, let competition, let fallback {
                // #448 (E2): as tall as a badge, up to `wide` badges wide (the F1 logo).
                Image(uiImage: competition.image).resizable().scaledToFit()
                    .frame(maxWidth: size * CGFloat(fallback.wide), maxHeight: size)
            } else if choice == .lineArt, let sport = fallback?.sport {
                SportLineArtBadge(sport: sport, size: size)
            } else if choice == .nothing {
                Color.clear.frame(width: size, height: size)
            } else if let disc {
                Text(disc.text).font(.system(size: size * 0.34, weight: .heavy)).foregroundStyle(Color.pigOnStatus)
                    .minimumScaleFactor(0.6)
                    .frame(width: size, height: size)
                    .background(Color(teamHex: disc.color) ?? Color("LeagueOther"), in: Circle())
            } else {
                Text(monogram ?? SportFrontText.monogram(name)).font(.system(size: size * 0.38, weight: .heavy)).foregroundStyle(Color.pigOnStatus)
                    .minimumScaleFactor(0.6)
                    .frame(width: size, height: size)
                    .background(Color(SportFrontText.leagueColorName(league)), in: Circle())
            }
        }
        .accessibilityHidden(true)
        .task(id: wanted) {
            if askedLogo != wanted.logo {
                decoded = nil
                sample = nil
                failed = false
                askedLogo = wanted.logo
            }
            guard let logo = wanted.logo, let client else {
                failed = true
                return
            }
            let result = await Self.load(logo, light: wanted.light, client: client)
            guard !Task.isCancelled else { return }
            guard let result else {
                failed = decoded == nil // the logo's other version, already drawn, stays
                return
            }
            // A 24 x 24 draw, once per version of a logo.
            sample = result.image.cgImage.flatMap { PigLogoContrast.sample($0) }
            decoded = result
            failed = false
        }
        .task(id: competitionToLoad) {
            competition = nil
            competitionFailed = false
            guard let path = competitionToLoad else { return }
            guard let client, let key = client.artworkKey(path) else {
                competitionFailed = true
                return
            }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: path, client: client)
            guard !Task.isCancelled else { return }
            competition = result
            competitionFailed = result == nil
        }
    }

    /// PigTV#673: a team's logo: its light-page version where one is asked for, else (or when that cannot be had) the logo
    /// as the server names it, which is drawn for a dark page and may then need its backing.
    package static func load(_ logo: String, light: String?, client: APIClient) async -> DecodedLogo? {
        for address in [light, logo].compactMap({ $0 }) {
            guard !Task.isCancelled, let key = client.artworkKey(address) else { continue }
            if let result = await ChannelArtwork.decodedLogo(key: key, logo: address, client: client) { return result }
        }
        return nil
    }

    /// #425, #459: the backing a badge (its `sample`) needs: against the card's colour under it (`surface`), else its
    /// ground in this appearance; a league-gradient card is estimated (`SportHomeCardSurface`: the raised surface, or the
    /// surface in light appearance, with the league's colour at about the strength it has beside the badge).
    package static func backing(_ sample: PigLogoContrast.Sample?, surface: PigLogoContrast.RGB?, ground: PigLogoContrast.Ground,
                        league: String, dark: Bool) -> PigLogoContrast.Backing? {
        guard let sample, let card = Self.card(surface: surface, ground: ground, league: league, dark: dark) else { return nil }
        return PigLogoContrast.backing(sample: sample, card: card)
    }

    /// The colour under a badge, as `backing` judges it; nil only for a league card whose colours are missing.
    package static func card(surface: PigLogoContrast.RGB?, ground: PigLogoContrast.Ground, league: String,
                             dark: Bool) -> PigLogoContrast.RGB? {
        surface ?? (ground == .leagueCard ? leagueCard(league, dark: dark) : PigLogoContrast.groundColour(ground, dark: dark))
    }

    /// The league-gradient card's estimate, from the catalogue's colours in that appearance (`PigLogoContrast.leagueCard`).
    package static func leagueCard(_ league: String, dark: Bool) -> PigLogoContrast.RGB? {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func rgb(_ name: String) -> PigLogoContrast.RGB? {
            // Resolved for `dark`: a catalogue colour read as it is takes the device's own appearance, whatever `compatibleWith` says.
            guard let colour = UIColor(named: name, in: .main, compatibleWith: nil)?.resolvedColor(with: traits) else { return nil }
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
            return PigLogoContrast.RGB(red: Double(red), green: Double(green), blue: Double(blue))
        }
        guard let base = rgb(dark ? "PigRaised" : "PigSurface") else { return nil }
        return PigLogoContrast.leagueCard(rgb(SportFrontText.leagueColorName(league)), base: base)
    }

    package init(
        name: String,
        logo: String?,
        league: String,
        client: APIClient?,
        size: CGFloat,
        disc: (text: String, color: String?)? = nil,
        monogram: String? = nil,
        ground: PigLogoContrast.Ground = .surface,
        surface: PigLogoContrast.RGB? = nil,
        fallback: SportBadgeFallback? = nil
    ) {
        self.name = name
        self.logo = logo
        self.league = league
        self.client = client
        self.size = size
        self.disc = disc
        self.monogram = monogram
        self.ground = ground
        self.surface = surface
        self.fallback = fallback
    }
}

/// #448 item 3 (1.20.1): what a badge with no team logo draws instead: the competition's logo (a logo-cache path, the
/// league's `cachedCompetitionLogo`) up to `wide` badges wide, else our line art for `sport` (a sport with a drawing,
/// `SportLineArtRules.sport`).
nonisolated package struct SportBadgeFallback: Equatable, Sendable {
    package var competitionLogo: String?
    package var sport: String?
    /// How many badges wide the competition's logo may be (Board E: 1.6 on a card; 1 where the slot is square).
    package var wide: Double = 1.6

    package init(competitionLogo: String? = nil, sport: String? = nil, wide: Double = 1.6) {
        self.competitionLogo = competitionLogo
        self.sport = sport
        self.wide = wide
    }
}

/// #448 item 3: the badge's one fallback chain, pure (SportHomeRulesTests): team logo, then the competition's logo,
/// then the sport's line art, never initials. Nothing while a logo that may still come is loading (no flash of the
/// next one). Without a `fallback` (the sport pages) the disc or monogram as before.
nonisolated enum SportBadgeRules {
    enum Choice: Equatable, Sendable { case logo, competition, lineArt, nothing, monogram }

    static func choice(logo: String?, decoded: Bool, failed: Bool, fallback: SportBadgeFallback?,
                       competitionDecoded: Bool, competitionFailed: Bool) -> Choice {
        if logo != nil && decoded { return .logo }
        guard let fallback else { return .monogram }
        if logo != nil && !failed { return .nothing }
        if fallback.competitionLogo != nil {
            if competitionDecoded { return .competition }
            if !competitionFailed { return .nothing }
        }
        return fallback.sport != nil ? .lineArt : .nothing
    }
}
