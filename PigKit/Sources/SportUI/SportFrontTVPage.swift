import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// sport-followed-redesign (Mark, 8 Dec 2026; agreed boards "AgreedTV" and "AgreedSt*"): the Apple TV Sport front page,
// which an iPad in landscape draws too (D-44); the iPhone and an iPad in portrait draw `SportFrontPhonePage`. Under the
// tabs: the banner carousel, a panel per follow (C-Z, `SportBannerCarousel`; built from C-R's follows on a server without it), then "Live and starting
// soon" (`SportFrontLiveRow`) and the sport chips, each opening its sport's page. Scores hidden (the account's choice or
// the answer's) hide scores, results and the ladder; without the scores feed the page says so once. Before this, the
// D-43 page (1 Nov) drew a hero with the follows as a list and a rail per sport.

package struct SportFrontTVPage: View {
    package let app: AppModel
    package let browse: BrowseModel
    /// Pushes a sport page.
    package let open: (String) -> Void
    @ObservedObject private var model: SportFrontModel
    /// The preferences every sport page shares (whether scores are hidden).
    @ObservedObject private var f1: F1PageModel
    @StateObject private var flow = SportRecordFlow()

    package init(app: AppModel, browse: BrowseModel, open: @escaping (String) -> Void) {
        self.app = app
        self.browse = browse
        self.open = open
        _model = ObservedObject(wrappedValue: browse.sportFront)
        _f1 = ObservedObject(wrappedValue: browse.f1Page)
        // C-Z: this page draws the carousel, so the shared model asks for the banners with each answer.
        browse.sportFront.bannersWanted = true
    }

    /// How far past its sides and bottom the page may draw (#263): more than a focused card grows, and the neighbouring
    /// banners peek into it.
    package static let overdraw: CGFloat = 200
    /// Between the banners, the row and the chips. Round 47b: 24 on Apple TV (was 36), so the taller row keeps its full
    /// height on the one-screen page; touch keeps 36.
    #if os(tvOS)
    package static let sectionGap: CGFloat = PigSpacing.l
    #else
    package static let sectionGap: CGFloat = PigSpacing.xl
    #endif

    /// Scores, situations and results are hidden when either the answer or the account's preference says so (#278: the
    /// same inputs as the iPhone's front page).
    private var hidden: Bool { Self.scoresHidden(preference: f1.hidesSpoilers, front: model.front) }

    /// The page's decision, pure, for the tests.
    nonisolated package static func scoresHidden(preference: Bool, front: SportFront?) -> Bool {
        SportSpoilers.hidden(preference: preference, answer: front?.spoilerFree, page: false)
    }

    package var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible { await model.keepFresh(preferences: f1) }
        // #342: the splash lands on this page once its first answer (or error) is in, not on its placeholders.
        .splashPageReady("Sport", when: model.state != .loading)
        .task { await model.loadLabels(enabled: browse.sportFollowsEnabled) }
        .onChange(of: f1.hidesSpoilers) { Task { await model.load() } }
        .sportRecordFlow(flow, app: app)
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        #if os(tvOS)
        // Build 2 (D2, D7): no header row on the television. The tab container starts the page under the tab bar (y 140)
        // and draws the corner pig; Sport home has no Scores pill (scores live in Settings › Sport › Scores) and no
        // Search pill (Search is a tab). Every state (loading, error, content, stale) starts at y 140 (Codex on build 2).
        page(now: now).pigTabRootTop("sport")
        #else
        // An iPad in landscape: #243's header every tab draws (its date; no Scores chip since build 2, D7).
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            SportTabHeader(now: now)
            page(now: now)
        }
        #endif
    }

    @ViewBuilder
    private func page(now: Date) -> some View {
        #if os(tvOS)
        // The Apple TV page fits one screen (Mark, 8 Dec): no scroll view, so focus reaching the sport chips cannot move
        // the page (a scroll view scrolled it ~58 pt to keep the focused chip off the screen's edge, sliding the banner
        // under the header). Only with the stale notice above it, which may not fit, does the page scroll.
        if model.state.isStale {
            scrolling(now: now)
        } else {
            // Laid over the page's space from its top (build 2: the banner starts at the page's top, y 140): a stack a few
            // points taller than the space must not be centred up under the tab bar.
            Color.clear.overlay(alignment: .topLeading) {
                stack(now: now)
            }
        }
        #else
        scrolling(now: now)
        #endif
    }

    private func scrolling(now: Date) -> some View {
        ScrollView(.vertical) {
            stack(now: now)
        }
        // #339: the first row rests clear of the header's fade, and a focused card's lift fits under it.
        .contentMargins(.top, SportPageTopMask.clearance, for: .scrollContent)
        // Focused cards and the neighbouring banners draw outside the scroll's frame, except at its top (#263).
        .scrollClipDisabled()
        .mask(alignment: .top) { SportPageTopMask(overdraw: SportFrontTVPage.overdraw) }
    }

    private func stack(now: Date) -> some View {
        // #280: the four states (PageState): placeholders shaped like the page, the error with its retry ring, the
        // page with the empty banner (nothing followed), or the content (with the slim notice when its refresh failed).
        VStack(alignment: .leading, spacing: SportFrontTVPage.sectionGap) {
            switch model.state {
            case .loading:
                SportFrontPlaceholder()
            case .failed(let failure):
                PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.front.error", schedule: model.schedule)
                    .pigStateFillsPage()
            case .empty, .emptyStale, .content, .stale:
                if model.state.isStale {
                    PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.front.stale")
                }
                if let front = model.front { sections(front, now: now) }
            }
        }
        // tvOS: the page fits one screen, so only a focused chip's lift below the chips
        #if os(tvOS)
        .padding(.bottom, PigSpacing.m)
        #else
        .padding(.bottom, PigSpacing.empty)
        .padding(.horizontal, PigSpacing.xl)
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front")
    }

    @ViewBuilder
    private func sections(_ front: SportFront, now: Date) -> some View {
        let banners = model.banners ?? SportFrontBannerRules.fallback(front)
        let shown = SportSpoilers.hidden(preference: false, answer: banners.spoilerFree, page: hidden)
        // Without the scores feed the page says so once: in the banner's bar when it draws one, else above the row.
        let barSaysIt = !banners.fallback && !banners.banners.isEmpty
        // Codex round 1 (medium): a Top Shelf game link shows that game (`SportFrontModel.reveal`).
        SportBannerCarousel(banners: banners, front: front, hidden: shown, now: now, app: app, client: browse.client,
                            flow: flow, settings: browse.sportFollowsEnabled, labels: model.labels, reveal: model.reveal,
                            revealed: { model.revealed() })
        if front.scoresUnavailable && !barSaysIt { scoresNote }
        SportFrontLiveRow(front: front, labels: model.labels, hidden: shown, now: now, app: app, client: browse.client, flow: flow,
                          reveal: model.reveal, revealed: { model.revealed() })
        let chips = SportFrontBannerRules.chips(front, labels: model.labels)
        if !chips.isEmpty {
            // Rule 40: every sport button carries its live count.
            SportFrontChips(chips: chips, showsLive: true, now: now, open: open)
        }
    }

    private var scoresNote: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(SportFrontBannerRules.noScoresTitle).font(SportFrontMetrics.noteTitle)
            Text(SportFrontBannerRules.noScoresText).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sport.front.scoresUnavailable")
    }
}

/// #280 (E1): a league's page with nothing to show: its one action is Open the TV Guide. Under the Sport banner (Apple TV,
/// iPad) the banner's own rose button is the screen's primary, so this one is secondary; the iPhone's league page has none.
struct SportLeagueEmpty: View {
    let app: AppModel
    let title: String
    let text: String
    let identifier: String
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var prominent: Bool { sizeClass == .compact }
    #else
    private var prominent: Bool { false }
    #endif

    var body: some View {
        PigEmptyState(title: title, text: text,
                      action: PigStateAction(label: PageWords.openGuide, prominent: prominent) { app.requestedTab = "guide" },
                      identifier: identifier)
    }
}

/// #280 (E1): nothing followed. With per-account follows (C-U) "Choose your sport" opens Settings › Sport; an older
/// server keeps follows in the web app, so the page says where and has no button. Every device's Sport pages draw it.
struct SportFollowEmpty: View {
    let app: AppModel
    let settings: Bool
    var title = PageWords.followTitle
    var identifier = "sport.front.empty"

    var body: some View {
        PigEmptyState(title: title, text: PageWords.followText(settings: settings),
                      action: settings ? PigStateAction(label: PageWords.followAction) { app.openSettings(.sport) } : nil,
                      identifier: identifier)
    }
}
