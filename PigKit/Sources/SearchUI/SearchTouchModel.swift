import SwiftUI
import Observation
import GuideCore
import GuideUI
import PigBase
import PigState
import RecordingsUI
import SearchCore
import SportCore
import SportUI

#if os(iOS)
/// What the iPad's Search tab and the iPhone's Search page share: the text and its search, what the account follows, and
/// what each result says and does.
@Observable @MainActor
final class SearchTouchModel {
    let app: AppModel
    let browse: BrowseModel
    @ObservationIgnored let runner: LibrarySearchRunner
    @ObservationIgnored let questions = SportQuestionPresenter()
    var query = ""
    var recent: [String] = []
    private(set) var followBusy: Set<String> = []
    /// What the account follows (Settings › Sport's model, kept in step with it), as the TV tab.
    var follows: SportFollows?
    var catalog = SportCatalog()
    private(set) var followNotes = SearchFollowNotes()

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        runner = GuideSearchPage.runner(for: browse)
    }

    var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var actions: SearchActions { .app(app, browse: browse) }

    /// The result as the guide and the recordings have it now: a search's answer keeps the times and states it came with.
    func current(_ item: SearchTabItem) -> SearchTabItem {
        switch item {
        case .programme(let hit):
            guard let channel = browse.guideChannel(id: hit.channel.id) else { return item }
            return .programme(GuideSearchHit(channel: channel, programme: GuideAiring.current(hit.programme, in: channel.programmes) ?? hit.programme))
        case .recording(let recording):
            // The search may be the newer of the two: what it says has finished stays so.
            guard SearchPadList.play(recording) != .play else { return item }
            return browse.recordings.first { $0.id == recording.id }.map { .recording($0) } ?? item
        case .team, .game, .channel:
            return item
        }
    }

    /// A programme the loaded guide no longer has where the search put it: something else may be on. Its channel's list tells.
    func moved(_ item: SearchTabItem) -> GuideChannel? {
        guard case .programme(let hit) = item, let channel = browse.guideChannel(id: hit.channel.id),
              GuideAiring.current(hit.programme, in: channel.programmes) == nil else { return nil }
        return channel
    }

    func remember() {
        let text = runner.searched ?? trimmed
        guard text.count >= LibrarySearchRunner.minimumLength else { return }
        recent = RecentSearches().add(text)
    }

    func isFollowed(_ item: SearchTabItem) -> Bool {
        guard case .team(let team) = item else { return false }
        return LibrarySearchFollow.isFollowed(name: team.name, league: team.league, in: follows, catalog: catalog)
            ?? team.followed
    }

    private func followToggle(_ item: SearchTabItem) -> LibrarySearchFollow.FollowChange? {
        guard case .team(let team) = item else { return nil }
        return LibrarySearchFollow.toggle(name: team.name, league: team.league, followed: isFollowed(item), follows: follows,
                                          catalog: catalog)
    }

    func canToggle(_ item: SearchTabItem) -> Bool {
        guard case .team(let team) = item else { return false }
        return followToggle(item) != nil || (browse.sportFollowsEnabled && follows == nil && !team.league.isEmpty)
    }

    private func isScheduled(_ item: SearchTabItem) -> Bool {
        guard case .programme(let hit) = item else { return false }
        return browse.activeSchedule(channel: hit.channel, programme: hit.programme) != nil
    }

    func rowAction(_ item: SearchTabItem, now: Date) -> SearchTabAction? {
        SearchPadList.action(for: item, now: now, followed: isFollowed(item), canFollow: canToggle(item),
                             scheduled: isScheduled(item))
    }

    /// Whether the row's thing is on now (the red dot: red means live).
    func isLive(_ item: SearchTabItem, now: Date) -> Bool {
        switch item {
        case .game(let event): SearchTabList.isLive(event, now: now)
        case .programme(let hit): hit.programme.isLive(at: now)
        default: false
        }
    }

    /// The grey line: kind, time, league, channel (the TV's).
    func detail(_ item: SearchTabItem, now: Date) -> String {
        let parts: [String?]
        switch item {
        case .team(let team):
            parts = ["Team", team.league]
        case .game(let event):
            let when = SearchTabList.isLive(event, now: now)
                ? "Live now"
                : "\(DetailText.day(event.start, now: now)) \(event.start.formatted(date: .omitted, time: .shortened))"
            parts = [when, event.league, event.best?.name]
        case .recording(let recording):
            parts = ["Recording", recording.started.map { DetailText.day($0, now: now) }, recording.channel_name,
                     recording.status == "recording" ? "Recording now" : nil]
        case .channel(let channel):
            let programmes = browse.guideChannel(id: channel.id)?.programmes ?? channel.programmes
            let current = OnNowRow.make(programmes: programmes, now: now).current
            parts = ["Channel", current.map { "On now: \($0.title)" }]
        case .programme(let hit):
            let when = hit.programme.isLive(at: now)
                ? "On now"
                : "\(DetailText.day(hit.programme.start, now: now)) \(hit.programme.start.formatted(date: .omitted, time: .shortened))"
            parts = ["Programme", when, hit.channel.name]
        }
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A tap on the row: its card (a recording, a team and a game have only their action).
    func open(_ item: SearchTabItem) {
        remember()
        switch item {
        case .programme(let hit):
            app.presenter.present(.programmeCard(hit.channel, hit.programme, origin: "Search"))
        case .channel(let channel):
            app.presenter.present(.channelCard(channel, origin: "Search"))
        case .recording, .team, .game:
            break
        }
    }

    /// A finished recording in its player; one being made from its start in the in-progress player (as Recordings' and
    /// the details page's Watch from start); nothing while it cannot be watched yet.
    private func play(_ recording: Recording) {
        switch SearchPadList.play(recording) {
        case .play: actions.playRecording(recording)
        case .playFromStart: app.presenter.present(.recordingPlayer(recording))
        default: break
        }
    }

    /// The action, as the TV tab's Select (checked again at the press).
    func perform(_ item: SearchTabItem, _ action: SearchTabAction) {
        switch (item, action) {
        case (.team(let team), .follow), (.team(let team), .following):
            toggleFollow(team)
        case (.game(let event), .watch):
            guard let onAir = SportCardRules.playable(event, now: Date()) else { return }
            remember()
            actions.watchGame(onAir)
        case (.game(let event), .record):
            remember()
            actions.recordGame(event)
        case (.programme(let hit), .watch):
            guard hit.programme.isLive(at: Date()) else { return }
            remember()
            actions.watchChannel(hit.channel)
        case (.programme(let hit), .record):
            remember()
            actions.recordProgramme(hit.channel, hit.programme)
        case (.channel(let channel), _):
            remember()
            actions.watchChannel(channel)
        case (.recording(let recording), _):
            guard SearchPadList.play(recording) != nil else { return }
            remember()
            play(recording)
        default:
            break
        }
    }

    func toggleFollow(_ team: LibrarySearchTeam) {
        let item = SearchTabItem.team(team)
        let key = item.ownID
        guard !followBusy.contains(key), canToggle(item) else { return }
        let wanted = !isFollowed(item)
        remember()
        followBusy.insert(key)
        followNotes.set(nil, for: key)
        let model = browse.sportFollows
        Task {
            let line = await model.setFollowed(wanted, team: team.name, league: team.league, ask: questions.ask)
            follows = model.follows
            catalog = model.catalog
            followNotes.set(line, for: key)
            followBusy.remove(key)
        }
    }
}

extension View {
    /// Keeps `search` in step with its page: the recent searches, the follows, and the search itself.
    func searchTouch(_ search: SearchTouchModel) -> some View { modifier(SearchTouchUpkeep(search: search)) }
}

private struct SearchTouchUpkeep: ViewModifier {
    let search: SearchTouchModel
    private var browse: BrowseModel { search.browse }
    private var runner: LibrarySearchRunner { search.runner }

    func body(content: Content) -> some View {
        content
            .onAppear {
                search.recent = RecentSearches().all
                runner.resume(search.query)
            }
            .task {
                guard browse.sportFollowsEnabled else { return }
                if browse.sportFollows.follows == nil || !browse.sportFollows.canEdit { await browse.sportFollows.load() }
                search.follows = browse.sportFollows.follows
                search.catalog = browse.sportFollows.catalog
            }
            .onChange(of: browse.sportFollows.follows, initial: true) { _, now in
                if browse.sportFollowsEnabled { search.follows = now }
            }
            .onChange(of: browse.sportFollows.catalog, initial: true) { _, now in
                if browse.sportFollowsEnabled { search.catalog = now }
            }
            .sportQuestions(search.questions)
            .onChange(of: search.query) { runner.update(search.query) }
            .onChange(of: browse.guideState.showsContent) { _, ready in
                if ready && runner.usesGuide { runner.refresh(search.query) }
            }
            .onDisappear { runner.cancel() }
    }
}
#endif
