import SwiftUI
import GuideCore
import GuideUI
import PigBase
import PigState
import PlayerUI
import RecordingsUI
import SearchCore
import SportCore
import SportUI

// The iPhone's Search (iPhone design spec, section 7; Mark, 22 Dec 2026): opened from a page's round Search button, the
// field and Done over the results grouped by kind. No filter and no hint. A row has no buttons: a tap plays or opens it, a
// hold offers the rest. The search, and what a row does, are the iPad's (`SearchTouchModel`).

#if os(iOS)
nonisolated enum SearchPhoneMetrics {
    static let margin: CGFloat = 16
    static let field: CGFloat = 44
    static let fieldWords: CGFloat = 17
    static let done: CGFloat = 16
    static let heading: CGFloat = 19
    static let count: CGFloat = 15
    static let sectionGap: CGFloat = 22
    static let row: CGFloat = 66
    static let gap: CGFloat = 8
    static let corner: CGFloat = 14
    static let padding: CGFloat = 14
    static let artWidth: CGFloat = 34
    static let badge: CGFloat = 30
    /// Two sides, one over the other.
    static let sideBadge: CGFloat = 23
    static let badgeGap: CGFloat = 3
    static let tile = CGSize(width: 34, height: 26)
    static let title: CGFloat = 16
    static let line: CGFloat = 13.5
    static let mark: CGFloat = 11
}
#endif

/// The page's groups and words. Pure; tested (SearchPhoneTests).
nonisolated enum SearchPhoneRules {
    static let order: [LibrarySearchSection] = [.games, .teams, .recordings, .programmes, .channels]

    struct Group: Identifiable {
        let section: LibrarySearchSection
        let title: String
        let count: Int
        /// The heading's count: "20+" where the server's answer stops at its limit.
        let shown: String
        /// The first few, or every one once expanded.
        let items: [SearchTabItem]
        let offersAll: Bool
        var id: String { section.rawValue }
    }

    static func groups(_ results: LibrarySearchResults, expanded: Set<LibrarySearchSection> = []) -> [Group] {
        let items = SearchTabList.items(results)
        return order.compactMap { section in
            let all = items.filter { $0.section == section }
            guard !all.isEmpty else { return nil }
            let open = expanded.contains(section)
            return Group(section: section, title: title(section), count: all.count,
                         shown: "\(all.count)\(SearchTabList.more(section, in: results) ? "+" : "")",
                         items: Array(all.prefix(LibrarySearchLayout.visible(all.count, expanded: open))),
                         offersAll: LibrarySearchLayout.offersShowAll(all.count, expanded: open))
        }
    }

    static func title(_ section: LibrarySearchSection) -> String {
        switch section {
        case .games: "Games"
        case .teams: "Teams"
        case .recordings: "Recordings"
        case .programmes: "Programmes"
        case .channels: "Channels"
        }
    }

    /// "Today 7:30 pm", "Sun 2:30 am" within the week, else "Sat 13 Mar".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        guard (0..<7).contains(days) else { return day(date, calendar: calendar) }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
        weekday.timeZone = calendar.timeZone
        return "\(days == 0 ? "Today" : date.formatted(weekday)) \(time)"
    }

    /// "Sat 13 Mar".
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated), rest = Date.FormatStyle.dateTime.day().month(.abbreviated)
        weekday.timeZone = calendar.timeZone
        rest.timeZone = calendar.timeZone
        return "\(date.formatted(weekday)) \(date.formatted(rest))"
    }

    static func recordingLine(_ recording: Recording, calendar: Calendar = .current) -> String {
        if recording.status == "recording" { return "Recording now" }
        return ["Recorded", recording.started.map { day($0, calendar: calendar) }].compactMap { $0 }.joined(separator: " · ")
    }

    static func programmeLine(_ hit: GuideSearchHit, now: Date, calendar: Calendar = .current) -> String {
        let start = hit.programme.isLive(at: now) ? "On now" : when(hit.programme.start, now: now, calendar: calendar)
        return "\(start) · \(hit.channel.name)"
    }

    enum Tap: Equatable, Sendable {
        case perform(SearchTabAction)
        /// Its sheet: a programme's, a channel's, or a team's Follow.
        case open
        case nothing
    }

    /// A game plays or opens Record, a recording plays, a channel plays; a programme as in the Guide; a team never
    /// follows or unfollows on a tap alone.
    static func tap(_ item: SearchTabItem, action: SearchTabAction?, now: Date) -> Tap {
        switch item {
        case .team: action == nil ? .nothing : .open
        case .programme(let hit): GuideTapRule.tap(hit.programme, now: now) == .watch ? .perform(.watch) : .open
        case .game, .recording, .channel: action.map { .perform($0) } ?? .nothing
        }
    }
}

#if os(iOS)
package struct SearchPhonePage: View {
    @State private var search: SearchTouchModel
    @State private var runner: LibrarySearchRunner
    @State private var expanded: Set<LibrarySearchSection> = []
    @State private var team: SearchPhoneTeam?
    @FocusState private var typing: Bool
    private let close: () -> Void

    private typealias M = SearchPhoneMetrics
    private var browse: BrowseModel { search.browse }

    package init(app: AppModel, browse: BrowseModel, close: @escaping () -> Void) {
        self.init(SearchTouchModel(app: app, browse: browse), close: close)
    }

    init(_ search: SearchTouchModel, close: @escaping () -> Void) {
        _search = State(initialValue: search)
        _runner = State(initialValue: search.runner)
        self.close = close
    }

    package var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: PigSpacing.m) {
                field
                Button("Done") {
                    typing = false
                    close()
                }
                .font(.system(size: M.done, weight: .semibold))
                .foregroundStyle(Color.pigAccentText)
                .frame(minHeight: M.field)
                .contentShape(Rectangle())
                .buttonStyle(PigPressStyle())
                .accessibilityIdentifier("search.done")
            }
            .padding(.horizontal, M.margin)
            .padding(.vertical, PigSpacing.s)
            page
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            // The colour takes the touches the page behind must not.
            Color.pigCanvas.ignoresSafeArea()
            PigPageBackground()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("search.phone")
        .onAppear {
            typing = true
            search.questions.closed = false
        }
        // An Unfollow still checking for a "Record every game" finishes without its question, and the recording stays.
        .onDisappear { search.questions.closed = true }
        .searchTouch(search)
        .onChange(of: search.query) { expanded = [] }
        // The same search again when what it found may have changed: the rows stay until the new ones are here.
        .onChange(of: browse.guideProgrammesVersion) { runner.recheck(search.query) }
        .onChange(of: browse.recordings.map { "\($0.id) \($0.status)" }) { runner.recheck(search.query) }
        #if DEBUG
        .task {
            if let prefill = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SEARCH"], search.query.isEmpty { search.query = prefill }
        }
        #endif
        .pigPopUp(item: $team) { found in
            SearchPhoneTeamSheet(search: search, team: found.team).pigPopUpPresentation(width: .narrow)
        }
    }

    private var field: some View {
        HStack(spacing: PigSpacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            TextField("Search", text: $search.query)
                .font(.system(size: M.fieldWords))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($typing)
                .onSubmit { search.remember() }
                .accessibilityIdentifier("search.field")
            if !search.query.isEmpty {
                Button { search.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.pigSecondary)
                        .frame(width: M.field, height: M.field)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .accessibilityIdentifier("search.clear")
            }
        }
        .padding(.leading, PigSpacing.l)
        .frame(maxWidth: .infinity, minHeight: M.field, maxHeight: M.field, alignment: .leading)
        .background(Color.pigSurface, in: Capsule())
    }

    @ViewBuilder
    private var page: some View {
        let _ = runner.busy // a press on an ended row checks again: redrawn at once, and also when that fails
        let results = runner.results(for: search.query)
        let state = PageState.search(query: search.query, searched: results?.query, found: results.map { !$0.isEmpty } ?? false,
                                     guide: runner.usesGuide ? browse.guideState : .content,
                                     serverFailed: results?.serverFailed ?? false)
        if search.trimmed.count < LibrarySearchRunner.minimumLength {
            scroll("search.recent") { recentSearches }
        } else if state == .loading {
            SearchResultsPlaceholder().padding(.horizontal, M.margin)
        } else if let failure = state.failure {
            GuideSearchPage.failure(failure, runner: runner, query: search.query, model: browse)
        } else if state == .empty {
            PigEmptyState(title: PageWords.searchNothingTitle(runner.searched ?? search.trimmed), text: "",
                          action: PigStateAction(label: PageWords.clearSearch, prominent: false) {
                              search.query = ""
                              typing = true
                          },
                          identifier: "search.empty")
        } else if let results {
            scroll("search.list") { list(results) }
        }
    }

    private func scroll(_ identifier: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, M.margin)
                .padding(.vertical, PigSpacing.s)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Before typing

    @ViewBuilder
    private var recentSearches: some View {
        if !search.recent.isEmpty {
            VStack(alignment: .leading, spacing: M.gap) {
                HStack {
                    heading("Recent searches")
                    Spacer(minLength: PigSpacing.m)
                    Button("Clear") {
                        RecentSearches().clear()
                        search.recent = []
                    }
                    .font(.system(size: M.count, weight: .semibold))
                    .foregroundStyle(Color.pigAccentText)
                    .frame(minWidth: M.field, minHeight: M.field, alignment: .trailing)
                    .contentShape(Rectangle())
                    .buttonStyle(PigPressStyle())
                    .accessibilityIdentifier("search.recent.clear")
                }
                ForEach(search.recent, id: \.self) { text in
                    Button(text) { search.query = text }
                        .buttonStyle(PigSheetRowStyle())
                        .accessibilityLabel("Search again for \(text)")
                }
            }
        }
    }

    // MARK: Results

    private func heading(_ title: String, count: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(title).font(.system(size: M.heading, weight: .bold))
            if let count {
                Text(count).font(.system(size: M.count)).foregroundStyle(Color.pigSecondary).pigFigures()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func list(_ results: LibrarySearchResults) -> some View {
        let now = Date()
        return LazyVStack(alignment: .leading, spacing: M.sectionGap) {
            if results.serverFailed || !search.followNotes.lines.isEmpty {
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    ForEach(search.followNotes.lines, id: \.self) { line in
                        Text(line).accessibilityIdentifier("search.followFailure")
                    }
                    if results.serverFailed { Text(PageWords.searchGuideOnly).accessibilityIdentifier("search.guideOnly") }
                }
                .font(.system(size: M.line)).foregroundStyle(Color.pigSecondary)
            }
            ForEach(SearchPhoneRules.groups(results, expanded: expanded)) { group in
                VStack(alignment: .leading, spacing: M.gap) {
                    heading(group.title, count: group.shown)
                        .accessibilityIdentifier("search.group.\(group.id)")
                    ForEach(group.items) { row($0, now: now) }
                    if group.offersAll {
                        Button("Show all \(group.count)") { expanded.insert(group.section) }
                            .font(.system(size: M.count, weight: .semibold))
                            .foregroundStyle(Color.pigAccentText)
                            .frame(maxWidth: .infinity, minHeight: M.field)
                            .contentShape(Rectangle())
                            .buttonStyle(PigPressStyle())
                            .accessibilityLabel("Show all \(group.count) \(group.title.lowercased())")
                            .accessibilityIdentifier("search.showAll.\(group.id)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ found: SearchTabItem, now: Date) -> some View {
        let item = search.current(found)
        let look = SearchPhoneLook(item, search: search, now: now)
        let button = Button { tap(item) } label: { SearchPhoneRow(look: look, client: browse.client) }
            .buttonStyle(PigPressStyle())
            .accessibilityLabel(look.spoken)
            .accessibilityIdentifier("search.row.\(item.id)")
        switch item {
        case .game(let event):
            button.pigHoldMenu(look.title, offers: { offers(event) }) { gameMenu(item, event) }
        case .programme, .channel:
            button.pigOnHold("Show details") { open(item) }
        case .team:
            button.pigOnHold { open(item) }
        case .recording:
            button
        }
    }

    private func offers(_ event: SportEvent) -> Bool {
        let offered = event.end > Date()
        if offered { typing = false }
        return offered
    }

    @ViewBuilder
    private func gameMenu(_ item: SearchTabItem, _ event: SportEvent) -> some View {
        let now = Date()
        if SearchTabList.isLive(event, now: now) { PigHoldButton("Watch") { search.perform(item, .watch) } }
        if event.end > now { PigHoldButton("Record") { search.perform(item, .record) } }
    }

    private func tap(_ found: SearchTabItem) {
        if search.moved(found) != nil { return open(found) }
        let item = search.current(found)
        let now = Date()
        typing = false
        switch SearchPhoneRules.tap(item, action: search.rowAction(item, now: now), now: now) {
        case .perform(let action): search.perform(item, action)
        case .open: open(item)
        case .nothing: break
        }
    }

    private func open(_ found: SearchTabItem) {
        let item = search.moved(found).map { .channel($0) } ?? search.current(found)
        typing = false
        if case .team(let found) = item {
            if search.canToggle(item) { team = SearchPhoneTeam(team: found) }
        } else {
            search.open(item)
        }
    }
}

// MARK: A team

private struct SearchPhoneTeam: Identifiable {
    let team: LibrarySearchTeam
    var id: String { SearchTabItem.team(team).ownID }
}

private struct SearchPhoneTeamSheet: View {
    let search: SearchTouchModel
    let team: LibrarySearchTeam
    @Environment(\.pigPopUpDismiss) private var dismiss

    var body: some View {
        let followed = search.isFollowed(.team(team))
        VStack(alignment: .leading, spacing: PigSheetRowMetrics.gap) {
            PigSheetTitle(team.name)
            Button(followed ? "Unfollow" : "Follow") {
                dismiss?()
                search.toggleFollow(team)
            }
            .buttonStyle(PigSheetRowStyle())
            .accessibilityIdentifier("search.team.follow")
        }
        .padding(PigSheetMetrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.team")
    }
}

// MARK: The row

/// What a result's row shows.
struct SearchPhoneLook {
    struct Side {
        let name: String
        let logo: String?
        var monogram: String? = nil
    }

    enum Art {
        /// One badge, or a game's two.
        case badges([Side])
        case competition(String)
        case tile(logo: String?, name: String)
        case none
    }

    enum Trailing {
        case live(String)
        case words(String)
    }

    var art: Art = .none
    let title: String
    var followed = false
    var line = ""
    var league = ""
    var mark: PigRecordingState?
    var trailing: Trailing?

    var spoken: String {
        let end: String? = switch trailing {
        case .live(let words): words == "Live" ? "Live" : "Live, \(words)"
        case .words(let words): words
        case nil: nil
        }
        return [title, followed ? "Following" : nil, line, end, mark?.words].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    @MainActor init(_ item: SearchTabItem, search: SearchTouchModel, now: Date) {
        let browse = search.browse
        title = item.name
        switch item {
        case .game(let event):
            let row = SportSearchGameRow.row(event, browse: browse, now: now)
            switch row.art {
            case .badges(let sides): art = .badges(sides.map { Side(name: $0.name, logo: $0.logo, monogram: $0.monogram) })
            case .logo(let logo): art = .competition(logo)
            case .none: break
            }
            followed = row.followed
            line = row.competition
            league = row.league
            mark = row.mark
            if row.live {
                var clock = "Live"
                if let game = row.game, let front = browse.sportFront.front {
                    let hidden = SportSpoilers.hidden(preference: browse.hideScores.hidesSpoilers, answer: front.spoilerFree, page: false)
                    clock = SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now)
                }
                trailing = .live(clock)
            } else {
                trailing = .words(SearchPhoneRules.when(event.start, now: now))
            }
        case .team(let team):
            art = .badges([Side(name: team.name, logo: team.cachedLogo)])
            followed = search.isFollowed(item)
            line = ["Team", team.league].filter { !$0.isEmpty }.joined(separator: " · ")
            league = team.league
        case .recording(let recording):
            if let sides = recording.teams?.sides, sides.count == 2 {
                art = .badges(sides.map { Side(name: $0.name, logo: $0.cachedLogo) })
            } else {
                art = .tile(logo: recording.channel_logo, name: recording.channel_name ?? recording.title)
            }
            league = recording.league ?? ""
            line = SearchPhoneRules.recordingLine(recording)
            if recording.status == "recording" {
                mark = .recording
            } else if let seconds = recording.duration_sec, seconds > 0 {
                trailing = .words(DetailText.duration(seconds))
            }
        case .programme(let hit):
            art = .tile(logo: browse.logo(for: hit.channel), name: hit.channel.name)
            line = SearchPhoneRules.programmeLine(hit, now: now)
            mark = PigScheduleMark.state(status: browse.activeSchedule(channel: hit.channel, programme: hit.programme)?.status)
        case .channel(let channel):
            art = .tile(logo: browse.logo(for: channel), name: channel.name)
            let programmes = browse.guideChannel(id: channel.id)?.programmes ?? channel.programmes
            line = OnNowRow.make(programmes: programmes, now: now).current.map(\.title) ?? ""
        }
    }
}

private struct SearchPhoneRow: View {
    let look: SearchPhoneLook
    let client: APIClient?

    private typealias M = SearchPhoneMetrics

    var body: some View {
        HStack(spacing: PigSpacing.m) {
            art.frame(width: M.artWidth)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(look.title).font(.system(size: M.title, weight: .semibold)).lineLimit(1)
                    if look.followed {
                        Image(systemName: "star.fill").font(.system(size: M.title * 0.6)).foregroundStyle(Color.pigAccentText)
                    }
                }
                if !look.line.isEmpty {
                    Text(look.line).font(.system(size: M.line)).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: PigSpacing.xs) {
                if let mark = look.mark { PigRecordingMark(state: mark, size: M.mark) }
                switch look.trailing {
                case .live(let words):
                    Circle().fill(Color.pigDanger).frame(width: 6, height: 6)
                    Text(words).foregroundStyle(Color.pigLiveText)
                case .words(let words):
                    Text(words)
                case nil:
                    EmptyView()
                }
            }
            .font(.system(size: M.line, weight: .semibold))
            .pigFigures()
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.horizontal, M.padding)
        .frame(maxWidth: .infinity, minHeight: M.row, maxHeight: M.row)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: M.corner, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var art: some View {
        switch look.art {
        case .badges(let sides):
            VStack(spacing: SearchPhoneMetrics.badgeGap) {
                ForEach(sides.indices, id: \.self) { index in
                    SportBadge(name: sides[index].name, logo: sides[index].logo, league: look.league, client: client,
                               size: sides.count == 1 ? M.badge : M.sideBadge, monogram: sides[index].monogram, ground: .surface)
                }
            }
        case .competition(let logo):
            SportCompetitionLogo(logo: logo, client: client, height: M.badge, maxWidth: M.artWidth)
        case .tile(let logo, let name):
            ChannelLogoTile(logo: logo, client: client, name: name, size: M.tile)
        case .none:
            Color.clear.frame(height: 1)
        }
    }
}
#endif
