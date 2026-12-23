import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// sport-followed-redesign (Mark, 8 Dec 2026; agreed boards "AgreedPhone", "AgreedPhoneF1", "AgreedPhoneCricket",
// "AgreedIPadP"): the follow cards at the top of the iPhone's Sport front page. One
// card per C-Z banner, in C-R's follows order, swiped sideways with the dots under them. A card: the two crests (a team
// or a national side; a driver's card has the circuit faded on the right instead), the kicker (competition, then the
// state: "34 of 112 min" for a recording partly watched), the event's name, the meta line, one rose button (and a second
// where needed), an F1 weekend's sessions or a Test's days, then the latest games as equal boxes (logo, result chip,
// corner dot). Tapping a box or a session puts it at the top of the card; the buttons act on what the top shows. No
// ladder on these cards. What everything says is the Apple TV banner's rules (`SportFrontBannerRules`), its actions
// `SportGamePress.banner`.

#if os(iOS)
struct SportFollowCards: View {
    let banners: SportBanners
    let front: SportFront
    /// Scores hidden (the page's decision, or the banners' own `spoilerFree`).
    let hidden: Bool
    let now: Date
    let app: AppModel
    let client: APIClient?
    let flow: SportRecordFlow
    /// The server has per-account follows (C-U): the empty card offers Choose teams.
    let settings: Bool
    /// 1.4.0 (D2): the catalogue's league labels (a follow's usual league is never named on its tiles).
    var labels: [String: String] = [:]
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card shown, by its follow (a list reordered by the next answer keeps it).
    @State private var currentKey: String?
    /// The event each card shows, by follow; absent: its default (the server's featured).
    @State private var chosenEvent: [String: Int] = [:]
    /// The session chosen on an event (`SportFrontBannerRules.sessionKey`); absent: the event's own words.
    @State private var chosenSession: [String: Int] = [:]

    private var current: Int {
        currentKey.flatMap { key in banners.banners.firstIndex { $0.id == key } } ?? 0
    }

    private var scoresUnavailable: Bool { banners.scoresUnavailable || front.scoresUnavailable }

    private var margin: CGFloat { PigSpacing.xl }

    var body: some View {
        if banners.banners.isEmpty {
            empty.padding(.horizontal, SportPhoneMetrics.edge)
        } else {
            VStack(spacing: PigSpacing.s) {
                ScrollView(.horizontal) {
                    // The row is as tall as its tallest card, and each card fills it.
                    HStack(alignment: .top, spacing: PigSpacing.s) {
                        ForEach(Array(banners.banners.enumerated()), id: \.element.id) { index, banner in
                            card(banner, index: index)
                                .containerRelativeFrame(.horizontal)
                                .frame(maxHeight: .infinity, alignment: .top)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $currentKey)
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("sport.front.carousel")
                if banners.banners.count > 1 { dots }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sport.front.banners")
        }
    }

    // MARK: Moving between cards

    private var dots: some View {
        let count = banners.banners.count
        return HStack(spacing: PigSpacing.xs) {
            ForEach(0..<min(count, SportPhoneMetrics.maxDots), id: \.self) { index in
                Capsule().fill(index == current ? Color.pigText : Color.pigSecondary)
                    .frame(width: index == current ? SportPhoneMetrics.dotCurrent : SportPhoneMetrics.dot,
                           height: SportPhoneMetrics.dot)
            }
        }
        .pigAnimation(value: current, moves: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SportPhoneLayout.position(current, of: count))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: go(1)
            case .decrement: go(-1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("sport.front.dots")
    }

    /// The previous (-1) or next (1) follow's card (VoiceOver's swipe on the dots).
    private func go(_ step: Int) {
        guard let next = SportFrontBannerRules.step(from: current, by: step, count: banners.banners.count) else { return }
        pigWithAnimation(moves: true, momentum: true, reduceMotion: reduceMotion) { currentKey = banners.banners[next].id }
    }

    /// The current card's parts carry the Apple TV panel's identifiers; the others are told apart by their place.
    private func identifier(_ part: String, card index: Int) -> String {
        index == current ? "sport.front.banner.\(part)" : "sport.front.follow.\(index).\(part)"
    }

    /// The card's wash: the follow's own colour, strong on the left (behind the words), fading to the right; its league's
    /// colour when it has none.
    private static func wash(_ banner: SportBanners.Banner) -> LinearGradient {
        let tint = Color(teamHex: SportFrontBannerRules.tintHex(banner.follow.color))
            ?? Color(SportFrontText.leagueColorName(banner.follow.league))
        return LinearGradient(colors: [tint, tint.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
    }

    // MARK: Actions

    private func perform(_ action: SportFrontBannerRules.Action, id: String, recordingId: Int?, team: String,
                         watched: Bool? = nil) {
        SportGamePress.banner(action, id: id, recordingId: recordingId, team: team, front: front, banners: banners, app: app,
                              presenter: presenter, flow: flow, watched: watched)
    }

    /// The long press on a box or a session: the one hold menu (D-44, #345) for C-R's card of the event.
    @ViewBuilder
    private func menu(_ id: String, team: String) -> some View {
        if let game = front.game(id) { SportCardMenu(flow: flow, game: game, team: team) }
    }

    // MARK: Nothing followed

    private var empty: some View {
        PigEmptyState(title: SportFrontBannerRules.noFollowsTitle, text: SportFrontBannerRules.noFollowsText,
                      action: settings ? PigStateAction(label: SportFrontBannerRules.chooseTeams) { app.openSettings(.sport) } : nil,
                      identifier: "sport.front.empty")
            .frame(maxWidth: .infinity)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }

    // MARK: A card

    private func card(_ banner: SportBanners.Banner, index: Int) -> some View {
        let state = SportFrontBannerRules.shown(banner, chosenEvent: chosenEvent[banner.id], chosenSessions: chosenSession,
                                                front: front, hidden: hidden || scoresUnavailable, now: now, progress: true,
                                                removing: app.browse?.recordingRemovalKeys ?? [])
        let showsCrests = banner.follow.kind == .team || banner.follow.kind == .national
        return VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            if showsCrests, let event = state.event {
                crests(banner, event).padding(.bottom, PigSpacing.s)
            }
            words(banner, state, index: index)
            if !state.buttons.isEmpty {
                buttons(banner, state, index: index).padding(.top, PigSpacing.m)
            }
            if let event = state.event, !event.sessions.isEmpty {
                sessions(banner, event, state, index: index).padding(.top, PigSpacing.s)
            }
            if !banners.fallback, !banner.events.isEmpty {
                boxes(banner, state, index: index).padding(.top, PigSpacing.s)
            }
            Spacer(minLength: 0)
        }
        .padding(PigSpacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) { backdrop(banner, state) }
        // Mark, 9 Dec 2026 (on 426: "should I see colours on the iPhone banners?"): the Apple TV banner's colour (round
        // 47), the follow's team colour on the dark base, the card drawn dark so its words read white in light mode too
        .background(Self.wash(banner))
        .background(Color.pigMediaSolidPanel)
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .opacity(index == current ? 1 : 0.6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(banner.follow.name)
        .accessibilityIdentifier("sport.front.follow.\(index)")
    }

    /// "ARS v BRE": the follow's crest, then the opponent's (its code when there is no logo).
    private func crests(_ banner: SportBanners.Banner, _ event: SportBanners.Event) -> some View {
        HStack(spacing: PigSpacing.s) {
            SportBadge(name: banner.follow.name, logo: banner.follow.cachedLogo, league: banner.follow.league, client: client,
                       size: SportPhoneMetrics.crest, ground: .media)
            Text("v").font(.footnote).foregroundStyle(Color.pigMediaText)
            SportBadge(name: event.short ?? event.name, logo: event.cachedLogo, league: banner.follow.league, client: client,
                       size: SportPhoneMetrics.crest, monogram: event.short, ground: .media)
        }
        .accessibilityHidden(true)
    }

    /// The follow's logo (a driver's: the circuit of the event shown), faded, at the card's top right.
    @ViewBuilder
    private func backdrop(_ banner: SportBanners.Banner, _ state: SportFrontBannerRules.Shown) -> some View {
        // A21: a weekend with no circuit map shows the series' logo
        let logo = banner.follow.kind == .driver ? SportFrontBannerRules.tileArt(state.event, follow: banner.follow)
            : banner.follow.cachedLogo
        if let logo, let client {
            ChannelArtwork(logo: logo, client: client, fill: true)
                .frame(width: SportPhoneMetrics.backdrop, height: SportPhoneMetrics.backdrop)
                .opacity(0.14)
                .padding(PigSpacing.s)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func words(_ banner: SportBanners.Banner, _ state: SportFrontBannerRules.Shown, index: Int) -> some View {
        if let top = state.top {
            // white on the team colour (Codex round 47: red, pink and grey lost contrast there)
            Text(top.kicker).font(.footnote.weight(.semibold)).lineLimit(1)
                .foregroundStyle(Color.pigMediaText)
                .accessibilityIdentifier(identifier("kicker", card: index))
            Text(top.title).font(.title2.weight(.bold)).lineLimit(2).pigMinimumScale(0.8, size: PigType.display)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier("title", card: index))
            if !top.meta.isEmpty {
                Text(top.meta).font(.footnote).pigFigures().foregroundStyle(Color.pigMediaText).lineLimit(2)
                    .accessibilityIdentifier(identifier("meta", card: index))
            }
        } else {
            Text(banner.follow.name).font(.title2.weight(.bold)).lineLimit(2).pigMinimumScale(0.8, size: PigType.display)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier("title", card: index))
            Text(SportFrontBannerRules.offSeasonKicker(banner) ?? PageWords.nothingSoonTitle).font(.footnote)
                .foregroundStyle(Color.pigMediaText)
                .accessibilityIdentifier(identifier("meta", card: index))
        }
    }

    /// One rose button (Watch, Record…), and for a recorded game Watched and Delete beside it (1.5.0): the same width.
    private func buttons(_ banner: SportBanners.Banner, _ state: SportFrontBannerRules.Shown, index: Int) -> some View {
        HStack(spacing: PigSpacing.s) {
            ForEach(Array(state.buttons.enumerated()), id: \.offset) { number, button in
                let press = Button {
                    if let id = state.actsOn {
                        perform(button.action, id: id, recordingId: state.recordingId, team: banner.follow.name,
                                watched: SportFrontBannerRules.watchedTarget(button))
                    }
                } label: {
                    Text(button.label).lineLimit(1).pigMinimumScale(0.8, size: PigType.body).frame(maxWidth: .infinity)
                }
                Group {
                    if number == 0 { press.pigPrimaryButton() } else { press.pigSecondaryButton() }
                }
                .controlSize(.large)
                .accessibilityLabel(SportFrontBannerRules.spoken(button))
                .accessibilityIdentifier(identifier("button.\(number)", card: index))
            }
        }
        .frame(minHeight: PigTouch.minTarget)
    }

    /// An F1 weekend's sessions or a Test's days, scrolled sideways: tapping one puts it at the top of the card.
    private func sessions(_ banner: SportBanners.Banner, _ event: SportBanners.Event, _ state: SportFrontBannerRules.Shown,
                          index card: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.s) {
                ForEach(Array(event.sessions.enumerated()), id: \.offset) { index, session in
                    let marked = state.markedSession == index
                    let dim = session.status == .scheduled && session.watch.state == .none
                    let when = SportFrontBannerRules.shortDate(SportFrontText.date(session.start), now: now)
                    Button {
                        pigWithAnimation(reduceMotion: reduceMotion) {
                            chosenSession[SportFrontBannerRules.sessionKey(banner, event)] = index
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            HStack(spacing: PigSpacing.xs) {
                                Text(session.name).font(.footnote.weight(marked ? .heavy : .bold)).lineLimit(1)
                                if session.status == .live { SportBannerChip(text: "Live") }
                            }
                            .foregroundStyle(dim ? Color.pigSecondary : Color.pigText)
                            Text(when).font(.caption).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                        .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                        .frame(minWidth: SportPhoneMetrics.sessionWidth, minHeight: PigTouch.minTarget, alignment: .leading)
                        .background(marked ? Color.pigSelection : Color.pigSurface,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            SportBannerDotView(dot: SportFrontBannerRules.dot(watch: session.watch, status: session.status, recording: nil))
                                .offset(x: PigSpacing.xxs, y: -PigSpacing.xxs)
                        }
                    }
                    .buttonStyle(SportBannerCardStyle())
                    .contextMenu { menu(session.id, team: banner.follow.name) }
                    .accessibilityLabel("\(session.name), \(when)")
                    .accessibilityValue(marked ? "Selected" : "")
                    .accessibilityIdentifier(identifier("session.\(index)", card: card))
                }
            }
            .padding(.vertical, PigSpacing.xs)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    /// The latest games as equal boxes (`SportFrontBannerRules.phoneWindow`), the "today" line after the live or last
    /// one played.
    private func boxes(_ banner: SportBanners.Banner, _ state: SportFrontBannerRules.Shown, index card: Int) -> some View {
        let window = SportFrontBannerRules.phoneWindow(banner.events, chosen: state.eventIndex)
        let today = SportFrontBannerRules.todayLineAfter(banner.events)
        return HStack(spacing: PigSpacing.s) {
            ForEach(window, id: \.self) { index in
                box(banner, banner.events[index], index: index, selected: state.eventIndex == index, card: card,
                    narrow: window.count > SportPhoneMetrics.wideBoxes)
                if today == index && index != window.last {
                    Capsule().fill(Color.pigText)
                        .frame(width: SportPhoneMetrics.todayLine.width, height: SportPhoneMetrics.todayLine.height)
                        .accessibilityHidden(true)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true) // every box as tall as the chosen one, which has the words
        // The boxes share the card's width, so their words grow only as far as a box holds whole words; the card's own
        // lines above say the same at any size.
        .dynamicTypeSize(...(window.count > SportPhoneMetrics.wideBoxes ? DynamicTypeSize.large : .xxLarge))
        .padding(.vertical, PigSpacing.xs)
    }

    private func box(_ banner: SportBanners.Banner, _ event: SportBanners.Event, index: Int, selected: Bool,
                     card: Int, narrow: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous)
        let ahead = event.status == .scheduled || event.status == .unknown
        let chip = SportFrontBannerRules.chip(event, hidden: hidden, scoresUnavailable: scoresUnavailable)
        let lines = SportFrontBannerRules.tileWords(event, follow: banner.follow, labels: labels, now: now)
        return Button {
            pigWithAnimation(reduceMotion: reduceMotion) { chosenEvent[banner.id] = index }
        } label: {
            // D2 (1.4.0): the chosen box says who and when ("at North Melbourne" over "Sat 7:40pm · Marvel Stadium")
            VStack(spacing: PigSpacing.xxs) {
                SportBannerLogo(logo: SportFrontBannerRules.tileArt(event, follow: banner.follow), client: client,
                                size: SportPhoneMetrics.boxLogo)
                if selected {
                    Text(lines.title).font(.caption.weight(.semibold)).lineLimit(1).pigMinimumScale(0.7, size: PigType.body)
                        .foregroundStyle(Color.pigMediaText)
                        .accessibilityIdentifier(identifier("event.\(index).title", card: card))
                    if !lines.details.isEmpty {
                        // Codex 1.4.0 round 2: the longest detail that fits on one line; else the cup stage over the time,
                        // each in full in the box's width (the row is as tall as it needs), no word split
                        ViewThatFits(in: .horizontal) {
                            ForEach(lines.oneLine, id: \.self) { line in
                                Text(line).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            }
                            VStack(spacing: 0) {
                                ForEach(Array((narrow ? lines.narrow : lines.stacked).enumerated()), id: \.offset) { _, line in
                                    Text(line).lineLimit(narrow ? 1 : nil).multilineTextAlignment(.center)
                                        .pigMinimumScale(narrow ? 0.55 : 1, size: PigType.body) // "Championship" whole on a 375 pt iPhone
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .font(.caption2).pigFigures().foregroundStyle(Color.pigMediaText)
                        .accessibilityIdentifier(identifier("event.\(index).detail", card: card))
                    }
                    // the chip's own room under the words: it is drawn over the box's bottom corner (Codex fix check)
                    if let chip { SportBannerChip(text: chip).hidden() }
                }
            }
                .padding(.horizontal, selected ? PigSpacing.xs : 0)
                .padding(.vertical, selected ? PigSpacing.xs : 0)
                .frame(maxWidth: .infinity, minHeight: SportPhoneMetrics.box, maxHeight: .infinity)
                // #344: the chosen box is shaded (pigSelection), never outlined; S7 (D-85): a game ahead is on the
                // resting fill, not an outline.
                .background(selected ? Color.pigSelection : ahead ? Color.pigFillSecondary : Color.pigSurface, in: shape)
                .overlay(alignment: .bottomLeading) {
                    if let chip { SportBannerChip(text: chip).offset(x: -PigSpacing.xxs, y: PigSpacing.xxs) }
                }
                .overlay(alignment: .topTrailing) {
                    SportBannerDotView(dot: SportFrontBannerRules.dot(watch: event.watch, status: event.status, recording: event.recording))
                        .offset(x: PigSpacing.xxs, y: -PigSpacing.xxs)
                }
        }
        .buttonStyle(SportBannerCardStyle())
        .contextMenu { menu(event.id, team: banner.follow.name) }
        .accessibilityLabel([lines.title, lines.detail, chip].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityIdentifier(identifier("event.\(index)", card: card))
    }
}
#endif
