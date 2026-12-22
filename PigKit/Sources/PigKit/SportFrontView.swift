import SwiftUI

// C-R (#21, D-39): the Sport tab. The Apple TV and an iPad in landscape draw `SportFrontTVPage` (D-43, D-44: the iPad
// follows the TV), the iPhone and an iPad in portrait `SportFrontPhonePage` (sport-followed-redesign, 8 Dec 2026); a
// sport's page is pushed on the tab's stack
// (`SportRoute`). Every play started here is recorded with origin "sport-front".

struct SportFrontView: View {
    static let origin = "sport-front"
    #if DEBUG
    @MainActor static var openedTestSport = false
    #endif
    let app: AppModel
    let browse: BrowseModel
    /// D-43: the sport pages pushed from the front page (a rail header, "Also in your sports", a follow). #214: the
    /// session's, so the tab bar can return it to the front page.
    @ObservedObject private var navigation: SportNavigation
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        _navigation = ObservedObject(wrappedValue: browse.sportNavigation)
    }

    var body: some View {
        #if os(iOS)
        // D-44 (Apple 142): the sport pages stack their panels on a screen narrower than `SportColumns.narrowBelow`
        // (an iPad in portrait); the width is the tab's, never the content's.
        GeometryReader { proxy in
            stack(layout: SportFrontBannerRules.layout(regular: sizeClass == .regular, width: proxy.size.width,
                                                       height: proxy.size.height))
                .environment(\.sportNarrow, proxy.size.width < SportColumns.narrowBelow)
                // Round 50 phase 3: the sport skeleton's shape (iPad landscape, iPad portrait, iPhone).
                .environment(\.sportShape, SportShape.of(regular: sizeClass == .regular, width: proxy.size.width,
                                                          height: proxy.size.height))
        }
        #else
        stack(layout: .tv)
        #endif
    }

    private func stack(layout: SportFrontBannerRules.Layout) -> some View {
        NavigationStack(path: $navigation.path) {
            Group {
                #if os(tvOS)
                // 1.14.0 (SPEC-sport-home.md, Mock 4): the three-column Sport home (Catch up, Live now, Coming up).
                SportHomePage(app: app, browse: browse)
                #else
                // sport-followed-redesign (8 Dec 2026): an iPad in landscape draws the Apple TV page (AgreedIPadL); the
                // iPhone its own, and an iPad in portrait the iPhone's widened (AgreedPhone, AgreedIPadP).
                if PadIdiom.isPad {
                    // 1.14.0 (Mock 4): the three-column Sport home, its sections stacked in portrait.
                    SportHomePage(app: app, browse: browse)
                } else if layout == .tv {
                    SportFrontTVPage(app: app, browse: browse) { sport in navigation.path.append(SportRoute(sport: sport)) }
                } else {
                    SportFrontPhonePage(app: app, browse: browse, wide: layout == .padPortrait) { sport in
                        navigation.path.append(SportRoute(sport: sport))
                    }
                }
                #endif
            }
            .pigTabRootBackdrop() // A19: the canvas is pinned behind the tabs on the TV
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: SportRoute.self) { route in
                #if os(iOS)
                // D-44: the iPhone's sport pages follow its front page (R5-*-iPhone), the extra content a page of its own.
                // Round 50 phase 3 (rule 29): the iPhone's sport page is the skeleton in one scrolling column.
                if sizeClass != .regular, let league = route.league {
                    SportPhoneLeaguePage(app: app, browse: browse, sport: route.sport, league: league)
                } else {
                    SportPageView(app: app, browse: browse, sport: route.sport, list: route.list)
                }
                #else
                SportPageView(app: app, browse: browse, sport: route.sport, list: route.list)
                #endif
            }
        }
        #if os(iOS)
        // 1.8.0 (A3, Mark 14 Dec: Sport screens only): no header row; the pig sits on the tab line, top-left.
        .overlay(alignment: .topLeading) { if PadIdiom.isPad { SportPadPig() } }
        #endif
        // The event page and channel picker belong to the screen (SportPresenter), with the plays' origin.
        .sportPages(app: app, browse: browse, clock: Date(), origin: Self.origin)
        #if DEBUG
        // UI tests (Apple 99): PIGTV_UI_TEST_OPEN_SPORT=<sport> opens that sport's page once the front page is up, once
        // per launch (#214: the task runs again each time the tab reappears, and coming back to Sport shows the front page).
        .task {
            guard let sport = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_SPORT"], navigation.path.isEmpty,
                  !SportFrontView.openedTestSport else { return }
            SportFrontView.openedTestSport = true
            try? await Task.sleep(for: .milliseconds(800))
            navigation.path.append(SportRoute(sport: sport))
            // D-44 (Apple 142): PIGTV_UI_TEST_OPEN_LEAGUE=<league> also pushes that league's iPhone page (#177).
            if let league = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_LEAGUE"] {
                try? await Task.sleep(for: .milliseconds(600))
                navigation.path.append(SportRoute(sport: sport, league: league))
            }
            // Round 2 M5: PIGTV_UI_TEST_OPEN_LIST=<league>|<kind>[|<event>] opens that full list.
            if let spec = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_OPEN_LIST"]?.components(separatedBy: "|"),
               spec.count >= 2, let kind = SportListRoute.Kind(rawValue: spec[1]) {
                try? await Task.sleep(for: .milliseconds(1200))
                navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: spec[0], kind: kind,
                                                                                    event: spec.count > 2 ? spec[2] : nil)))
            }
        }
        #endif
    }
}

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
    @Environment(\.colorScheme) private var scheme

    /// The competition logo to load: only once the team logo is known to be missing.
    private var competitionToLoad: String? {
        guard let fallback, logo == nil || failed else { return nil }
        return fallback.competitionLogo
    }

    package var body: some View {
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
        .task(id: logo) {
            decoded = nil
            sample = nil
            failed = false
            guard let logo, let client, let key = client.artworkKey(logo) else {
                failed = true
                return
            }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: logo, client: client)
            guard !Task.isCancelled else { return }
            // A 24 x 24 draw, once per logo.
            if let image = result?.image.cgImage { sample = PigLogoContrast.sample(image) }
            decoded = result
            failed = result == nil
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

    /// #425, #459: the backing a badge (its `sample`) needs: against the card's colour under it (`surface`), else its
    /// ground in this appearance; a league-gradient card is estimated (`SportHomeCardSurface`: the raised surface, or the
    /// surface in light appearance, with the league's colour at about the strength it has beside the badge).
    package static func backing(_ sample: PigLogoContrast.Sample?, surface: PigLogoContrast.RGB?, ground: PigLogoContrast.Ground,
                        league: String, dark: Bool) -> PigLogoContrast.Backing? {
        guard let sample else { return nil }
        if let surface { return PigLogoContrast.backing(sample: sample, card: surface) }
        if ground == .leagueCard {
            guard let card = leagueCard(league, dark: dark) else { return nil }
            return PigLogoContrast.backing(sample: sample, card: card)
        }
        return PigLogoContrast.backing(sample: sample, ground: ground, dark: dark)
    }

    /// The league-gradient card's estimate, from the catalogue's colours in that appearance (`PigLogoContrast.leagueCard`).
    package static func leagueCard(_ league: String, dark: Bool) -> PigLogoContrast.RGB? {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func rgb(_ name: String) -> PigLogoContrast.RGB? {
            guard let colour = UIColor(named: name, in: .main, compatibleWith: traits) else { return nil }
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
