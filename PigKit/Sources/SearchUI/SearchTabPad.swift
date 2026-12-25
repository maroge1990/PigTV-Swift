import SwiftUI
import GuideCore
import GuideUI
import PigBase
import PigState
import RecordingsUI
import SearchCore
import SportCore
import SportUI
#if os(iOS)
import UIKit
#endif

// 1.11.0 R8: the iPad's Search tab is the Apple TV's (SearchTab.swift, build 2 D5/D8): the search field at y 100 (1.11.1 R1) under the
// tab line, then the filter pills with their counts (All · Teams · Games · Recordings · Channels), then one ranked list of
// rows, each with ONE action (Follow / Following, Watch, Record, Play), ending above the keyboard. Before typing: this
// device's recent searches, and no hint. No Jump to (1.9.0 G4). The list, the pills' counts, the ranking and each row's
// action are the TV's (`SearchTabList`); the search is the same runner (`GuideSearchPage.runner`) and the actions the same
// (`SearchActions.app`). A row opens the iPad's centred cards (a programme's, a channel's); a recording, a team and a game
// have only their action (a recording's Watch plays it, one still being made from its start, and none shows until it can
// be watched). The list ends above the keyboard and the bottom safe area (iPadOS 17's tab bar).

// MARK: Pure (tested: SearchPadLayoutTests)

/// The page's geometry in window points (the tab bar floats over the top, A3).
nonisolated struct SearchPadLayout: Equatable, Sendable {
    /// A3: the field where a page's content starts, one 44 pt line (A6's touch target).
    static let fieldTop: Double = PadMetrics.contentTop
    static let fieldHeight: Double = PadMetrics.minTarget
    /// The pills 12 below the field (A6: a visible pill is 36), the list 12 below them.
    static let pillsGap: Double = 12
    static let pillHeight: Double = PadMetrics.pill
    static let listGap: Double = 12
    /// A result row, and a recent search.
    static let row: Double = 56
    static let recentRow: Double = PadMetrics.minTarget
    /// Every row's one action is this wide (the widest word, "Following"), 36 visible in a 44 pt touch target.
    static let actionWidth: Double = 112
    static let actionVisible: Double = PadMetrics.pill
    static let actionHeight: Double = PadMetrics.minTarget
    /// Type: a row's name and its grey line (as the Guide's iPad list).
    static let titleSize: Double = 17
    static let lineSize: Double = 13
    static let fieldSize: Double = 17
    static let actionSize: Double = 15

    let metrics: PadMetrics
    let pillsTop: Double
    let listTop: Double
    /// 8 above the keyboard; else (or above a bar that ends higher) the page's margin above the bottom safe area.
    let listBottom: Double

    /// `keyboard`: how far the keyboard covers the window from its foot (0 when hidden). `bottomInset`: the window's bottom
    /// safe area without the keyboard (Codex r2: on iPadOS 17 the tab bar is at the foot; on later ones the home
    /// indicator).
    static func make(width: Double, height: Double, keyboard: Double, bottomInset: Double = 0) -> SearchPadLayout {
        let metrics = PadMetrics(width: width, height: height)
        let pillsTop = fieldTop + fieldHeight + pillsGap
        let listTop = pillsTop + pillHeight + listGap
        let foot = max(keyboard > 0 ? keyboard + PadMetrics.gap : 0, max(0, bottomInset) + metrics.margin)
        return SearchPadLayout(metrics: metrics, pillsTop: pillsTop, listTop: listTop, listBottom: height - foot)
    }

    /// How far the keyboard covers the window from its foot, both frames in the screen's coordinates (Codex r1: in a
    /// Stage Manager window the screen's height is not the window's, and a window ending above the keyboard loses nothing).
    static func keyboardOverlap(window: CGRect, keyboard: CGRect) -> Double {
        let covered = window.intersection(keyboard)
        guard !covered.isNull, !covered.isEmpty else { return 0 }
        return Double(window.maxY - covered.minY)
    }

    var listHeight: Double { max(0, listBottom - listTop) }
    /// Whole result rows shown above the keyboard (8 between rows).
    var rowsShown: Int { PadMetrics.rowsFitting(listHeight, height: Self.row) }
}

/// What a tap on a row (not its action) opens on the iPad.
nonisolated enum SearchPadOpen: Equatable, Sendable {
    /// The centred programme card (1.9.0 G1), as GuidePadSearchTab opened it.
    case programmeCard
    /// The centred channel card (G2).
    case channelCard
    /// A finished recording plays, as the TV's Select (its action) does.
    case play
    /// Codex r1: a recording still being made plays from its start in the in-progress player (Recordings' Watch from
    /// start); the finished player's endpoint answers 409 for it.
    case playFromStart
}

nonisolated extension SearchTabAction {
    /// R8 (1.5.0: the verb is Watch everywhere): the iPad's words; a recording's Play reads Watch.
    var padWord: String { self == .play ? RecordingActions.watch : word }
}

nonisolated enum SearchPadList {
    /// nil: a team (its Follow) or a game (its Watch or Record) opens nothing, as on the TV; nor does a recording, whose
    /// trailing Watch is its one playback control (Codex r2: not two controls, two VoiceOver stops, for one thing).
    static func open(_ item: SearchTabItem) -> SearchPadOpen? {
        switch item {
        case .programme: .programmeCard
        case .channel: .channelCard
        case .recording, .team, .game: nil
        }
    }

    /// How a recording plays: a finished one in its player; one being made from its start, when the server says it can be
    /// (`canWatchFromStart`); nil when it cannot be watched yet.
    static func play(_ recording: Recording) -> SearchPadOpen? {
        guard recording.status == "recording" else { return .play }
        return recording.canWatchFromStart ? .playFromStart : nil
    }

    /// The row's one action: the TV's, except that a recording which cannot be watched yet has none.
    static func action(for item: SearchTabItem, now: Date, followed: Bool = false, canFollow: Bool = false,
                       scheduled: Bool = false) -> SearchTabAction? {
        if case .recording(let recording) = item, play(recording) == nil { return nil }
        return SearchTabList.action(for: item, now: now, followed: followed, canFollow: canFollow, scheduled: scheduled)
    }
}

#if os(iOS)
// MARK: The tab

package struct SearchTabPad: View {
    package let app: AppModel
    package let browse: BrowseModel

    @State private var search: SearchTouchModel
    @State private var filter: SearchTabFilter = .all
    @State private var runner: LibrarySearchRunner
    @FocusState private var fieldFocused: Bool
    /// The keyboard's end frame in the screen's coordinates (nil when hidden), and the window this page is in, so the
    /// page measures how far the keyboard covers that window (a Stage Manager window need not reach the screen's foot).
    @State private var keyboardFrame: CGRect?
    @State private var window = SearchPadWindow()

    package init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        let search = SearchTouchModel(app: app, browse: browse)
        _search = State(initialValue: search)
        _runner = State(initialValue: search.runner)
    }

    package var body: some View {
        // The outer reader keeps the safe area (but not the keyboard's): its bottom inset is the tab bar's on iPadOS 17,
        // the home indicator's on later ones (Codex r2).
        GeometryReader { safe in
            GeometryReader { proxy in
                page(size: proxy.size, bottomInset: Double(safe.safeAreaInsets.bottom))
            }
            .background(SearchPadWindowProbe(window: window).accessibilityHidden(true))
            // The page lays itself out in the window's points (A3: the tab bar floats over its top); the keyboard too.
            .ignoresSafeArea()
        }
        // The page every tab stands on (it had none: plain black, or white with the field lost on it).
        .pigTabRootBackdrop()
        .ignoresSafeArea(.keyboard)
        .overlay(alignment: .topLeading) { SportPadPig() }
        .onAppear {
            // Keyboard below: the field is ready to type into when the tab opens.
            fieldFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardFrame = frame
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardFrame = nil }
        .searchTouch(search)
        .onChange(of: search.query) {
            if search.trimmed.count < LibrarySearchRunner.minimumLength { filter = .all }
        }
    }

    /// How far the keyboard covers this page's window from its foot: the window's frame in the screen's coordinates (the
    /// keyboard's frame is in them), measured again whenever the page lays out (a resized window too).
    private var keyboardCover: Double {
        guard let keyboardFrame else { return 0 }
        guard let host = window.window, let screen = host.windowScene?.screen else {
            // Not in a window yet: the keyboard's own height.
            return Double(keyboardFrame.height)
        }
        let frame = host.convert(host.bounds, to: screen.coordinateSpace)
        return SearchPadLayout.keyboardOverlap(window: frame, keyboard: keyboardFrame)
    }

    // MARK: Page

    private func page(size: CGSize, bottomInset: Double) -> some View {
        let layout = SearchPadLayout.make(width: size.width, height: size.height, keyboard: keyboardCover,
                                          bottomInset: bottomInset)
        return VStack(alignment: .leading, spacing: 0) {
            field
            below(layout)
                .padding(.top, CGFloat(SearchPadLayout.pillsGap))
                .frame(height: CGFloat(max(0, layout.listBottom - layout.pillsTop + SearchPadLayout.pillsGap)), alignment: .top)
        }
        .padding(.top, CGFloat(SearchPadLayout.fieldTop))
        .padding(.horizontal, CGFloat(layout.metrics.margin))
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.pad")
    }

    /// The field: magnifier, the text, and the system's clear mark once something is typed.
    private var field: some View {
        HStack(spacing: PigSpacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            TextField(runner.usesGuide ? "Channel or programme" : "Team, game, programme, channel or recording", text: $search.query)
                .font(.system(size: CGFloat(SearchPadLayout.fieldSize)))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($fieldFocused)
                .onSubmit { search.remember() }
                .accessibilityIdentifier("search.field")
            if !search.query.isEmpty {
                Button { search.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.pigSecondary)
                        .frame(width: CGFloat(PadMetrics.minTarget), height: CGFloat(PadMetrics.minTarget))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .accessibilityIdentifier("search.clear")
            }
        }
        .padding(.leading, PigSpacing.l)
        .frame(height: CGFloat(SearchPadLayout.fieldHeight))
        .frame(maxWidth: .infinity, alignment: .leading)
        // Raised: the surface is white on a light page that is nearly white.
        .background(Color.pigRaised, in: Capsule())
    }

    /// Under the field: the recent searches before typing, else the search's state, else the pills and the list.
    @ViewBuilder
    private func below(_ layout: SearchPadLayout) -> some View {
        let _ = runner.busy // a press on an ended row checks again: redrawn at once, and also when that fails
        let results = runner.results(for: search.query)
        let state = PageState.search(query: search.query, searched: results?.query, found: results.map { !$0.isEmpty } ?? false,
                                     guide: runner.usesGuide ? browse.guideState : .content,
                                     serverFailed: results?.serverFailed ?? false)
        if search.trimmed.count < LibrarySearchRunner.minimumLength {
            recentSearches
        } else if state == .loading {
            SearchResultsPlaceholder()
        } else if let failure = state.failure {
            GuideSearchPage.failure(failure, runner: runner, query: search.query, model: browse)
        } else if state == .empty {
            // The title says it; no explanatory sentence.
            PigEmptyState(title: PageWords.searchNothingTitle(runner.searched ?? search.trimmed), text: "",
                          action: PigStateAction(label: PageWords.clearSearch, prominent: false) { search.query = "" },
                          identifier: "search.empty")
        } else if let results {
            let shown = SearchTabList.effective(filter, in: results)
            VStack(alignment: .leading, spacing: CGFloat(SearchPadLayout.listGap)) {
                pills(results, shown: shown)
                ForEach(search.followNotes.lines, id: \.self) { line in
                    Text(line).font(.system(size: CGFloat(SearchPadLayout.lineSize))).foregroundStyle(Color.pigSecondary)
                        .accessibilityIdentifier("search.followFailure")
                }
                if results.serverFailed {
                    Text(PageWords.searchGuideOnly).font(.system(size: CGFloat(SearchPadLayout.lineSize)))
                        .foregroundStyle(Color.pigSecondary)
                        .accessibilityIdentifier("search.guideOnly")
                }
                list(results, shown: shown)
            }
        }
    }

    /// All · Teams · Games · Recordings · Channels, each with its count (the iPad's 36 pt pills, as the sport pages'); a
    /// kind with none is dimmed and cannot be chosen.
    private func pills(_ results: LibrarySearchResults, shown: SearchTabFilter) -> some View {
        HStack(spacing: CGFloat(PadMetrics.gap)) {
            ForEach(SearchTabFilter.allCases) { kind in
                let count = SearchTabList.count(kind, in: results)
                let enabled = SearchTabList.isFocusable(kind, count: count)
                Button { filter = kind } label: {
                    Text(SearchTabList.pillTitle(kind, in: results)).pigFigures().lineLimit(1)
                        // A6: a 36 pt pill (the style's 8 pt above and below).
                        .frame(height: CGFloat(SearchPadLayout.pillHeight) - 2 * 8)
                }
                .buttonStyle(GuideFilterStyle(selected: shown == kind))
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.55)
                .accessibilityIdentifier("search.pill.\(kind.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .frame(height: CGFloat(SearchPadLayout.pillHeight))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.pills")
    }

    private func list(_ results: LibrarySearchResults, shown: SearchTabFilter) -> some View {
        let now = Date()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: CGFloat(PadMetrics.gap)) {
                ForEach(SearchTabList.rows(results, filter: shown, now: now)) { item in
                    if case .game(let event) = item {
                        gameRow(item, event, now: now)
                    } else {
                        row(item, now: now)
                    }
                }
            }
        }
        .scrollIndicators(.automatic)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.list")
    }

    // MARK: Recent searches

    /// Before typing (D-66): this device's last searches, newest first; nothing when there are none (no hint).
    @ViewBuilder
    private var recentSearches: some View {
        if !search.recent.isEmpty {
            VStack(alignment: .leading, spacing: CGFloat(PadMetrics.gap)) {
                HStack(spacing: PigSpacing.m) {
                    Text("Recent searches").font(.system(size: CGFloat(SearchPadLayout.lineSize), weight: .bold))
                        .foregroundStyle(Color.pigSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button("Clear") {
                        RecentSearches().clear()
                        search.recent = []
                    }
                    .buttonStyle(SearchPadActionStyle())
                    .accessibilityIdentifier("search.recent.clear")
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: CGFloat(PadMetrics.gap)) {
                        ForEach(search.recent, id: \.self) { text in
                            Button { search.query = text } label: {
                                HStack(spacing: PigSpacing.m) {
                                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.pigSecondary)
                                        .accessibilityHidden(true)
                                    Text(text).font(.system(size: CGFloat(SearchPadLayout.titleSize))).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, PigSpacing.l)
                                .frame(maxWidth: .infinity, minHeight: CGFloat(SearchPadLayout.recentRow),
                                       maxHeight: CGFloat(SearchPadLayout.recentRow), alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
                            .accessibilityLabel("Search again for \(text)")
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("search.recent")
            }
        }
    }

    // MARK: Rows (as the TV tab's)

    /// One row: the name (★ and the follow tint for a followed team, a red dot when live) and its grey line, which opens
    /// the row's card where it has one; then its one action at the trailing edge, the same width on every row.
    private func row(_ item: SearchTabItem, now: Date) -> some View {
        let followed = search.isFollowed(item)
        let action = search.rowAction(item, now: now)
        let line = search.detail(item, now: now)
        let live = search.isLive(item, now: now)
        let text = HStack(spacing: PigSpacing.m) {
            if live {
                Circle().fill(Color.pigDanger).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(item.name).font(.system(size: CGFloat(SearchPadLayout.titleSize), weight: .semibold)).lineLimit(1)
                    if followed {
                        Text("★").font(.system(size: CGFloat(SearchPadLayout.titleSize))).foregroundStyle(Color.pigAccent)
                            .accessibilityHidden(true)
                    }
                }
                Text(line).font(.system(size: CGFloat(SearchPadLayout.lineSize))).foregroundStyle(Color.pigSecondary)
                    .pigFigures().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, PigSpacing.l)
        .frame(maxWidth: .infinity, minHeight: CGFloat(SearchPadLayout.row), maxHeight: CGFloat(SearchPadLayout.row),
               alignment: .leading)
        .contentShape(Rectangle())
        let label = [item.name, followed ? "followed" : nil, live ? "live" : nil, line].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return HStack(spacing: PigSpacing.s) {
            if SearchPadList.open(item) != nil {
                Button { search.open(item) } label: { text }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
            } else {
                text.accessibilityElement(children: .ignore).accessibilityLabel(label)
            }
            if let action {
                Button(action.padWord) { search.perform(item, action) }
                    .buttonStyle(SearchPadActionStyle(selected: action == .following))
                    .disabled(search.followBusy.contains(item.ownID))
                    .accessibilityLabel("\(action.padWord) \(item.name)")
                    .accessibilityIdentifier("search.action.\(item.id)")
            } else {
                // The column keeps its width, so every row's name has the same room.
                Color.clear.frame(width: CGFloat(SearchPadLayout.actionWidth), height: 1).accessibilityHidden(true)
            }
        }
        .padding(.trailing, PigSpacing.s)
        .background {
            RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.pigSurface)
            if followed {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
                    .fill(Color.pigAccent.opacity(SportSkeletonMetrics.followTint))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.row.\(item.id)")
    }

    /// 1.15.0 (Q3 A): a game is the Upcoming row with no Watch or Record button: a tap acts by context (live: watch; to
    /// come: the Record pop-up), a long press offers the other choice.
    private func gameRow(_ item: SearchTabItem, _ event: SportEvent, now: Date) -> some View {
        let row = SportSearchGameRow.row(event, browse: browse, now: now)
        let action = search.rowAction(item, now: now)
        return Button {
            if let action { search.perform(item, action) }
        } label: {
            SportScheduleRowView(row: row, style: .stacked, subtitle: SportScheduleRules.searchLine(row), client: browse.client)
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if SearchTabList.isLive(event, now: now) {
                Button("Watch") { search.perform(item, .watch) }
            }
            if event.end > now {
                Button("Record") { search.perform(item, .record) }
            }
        }
        .accessibilityLabel(SportScheduleRules.speech(row, search: true))
        .accessibilityIdentifier("search.row.\(item.id)")
    }

}

/// The window the Search page is in (not observed: read when the page lays out).
private final class SearchPadWindow {
    weak var window: UIWindow?
}

/// Tells `SearchPadWindow` which window the page is in.
private struct SearchPadWindowProbe: UIViewRepresentable {
    let window: SearchPadWindow

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.host = window
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Probe, context: Context) { view.host = window }

    final class Probe: UIView {
        weak var host: SearchPadWindow?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            host?.window = window
        }
    }
}

/// A row's one action: text only, the same width on every row, 36 visible in a 44 pt touch target. Never red (red means
/// live); Following on the rose selection tint.
private struct SearchPadActionStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: CGFloat(SearchPadLayout.actionSize), weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
            .frame(width: CGFloat(SearchPadLayout.actionWidth), height: CGFloat(SearchPadLayout.actionVisible))
            .background(selected ? Color.pigSelection : PigSecondaryButtonStyle.restFill, in: Capsule())
            .frame(height: CGFloat(SearchPadLayout.actionHeight))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
    }
}
#endif
