import SwiftUI
import GuideUI
import PigBase
import PigState
import RecordingsCore
import RecordingsUI
import SportUI

/// The app-level Search page (`AppPresentation.search`), with its own stack for the pages a result opens.
struct AppSearchHost: View {
    let app: AppModel
    let browse: BrowseModel
    /// The tab it was opened from ("‹ Sport" on the TV).
    let from: String
    @State private var path: [GuideRoute] = []
    @State private var found = SearchFound()
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Jump to moves the grid; the upright iPhone's Guide is the On now list, with no time to move (as the Guide's own).
    /// Codex R1 #9: touch keeps Jump to (1.12.0 item 11 removed it from the Apple TV only).
    private var canJump: Bool { sizeClass != .compact }
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            #if os(iOS)
            GuideSearchPage(model: browse, date: GuideNavigation.rounded(Date()), canJump: canJump, startWithJump: false,
                            openChannel: open, openProgramme: open,
                            showGuide: { date in
                                let presenter = app.presenter
                                presenter.dismiss {
                                    presenter.guideJump = date
                                    app.requestedTab = "guide"
                                }
                            },
                            pushedFrom: from, actions: .app(app, browse: browse))
                .navigationDestination(for: GuideRoute.self) { destination($0) }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { app.presenter.dismiss() } } }
            #else
            GuideSearchPage(model: browse,
                            openChannel: open, openProgramme: open,
                            pushedFrom: from, actions: .app(app, browse: browse))
                .navigationDestination(for: GuideRoute.self) { destination($0) }
            #endif
        }
        .presentationBackground { PigPageBackground() }
    }

    private func open(_ channel: GuideChannel) {
        found.keep(channel)
        path.append(.channel(channel.id))
    }

    private func open(_ channel: GuideChannel, _ programme: GuideProgramme) {
        found.keep(channel, programme)
        path.append(.programme(channel: channel.id, start: programme.startTime))
    }

    /// A page's Watch: the search closes, then the player opens (it cannot present over the page).
    private func watch(_ channel: GuideChannel) {
        app.playAfterClosingPages { app.beginPlayback(browse.asChannel(channel), origin: "Search") }
    }

    @ViewBuilder
    private func destination(_ route: GuideRoute) -> some View {
        switch route {
        case .programme(let id, let start):
            if case let (channel, programme)? = found.programme(id: id, start: start, in: browse) {
                ProgrammeDetails(model: browse, presenter: app.presenter, channel: channel, programme: programme,
                                 watch: { watch(channel) }, openSchedule: { open(channel) },
                                 openProgramme: { open(channel, $0) }, pushedFrom: "Search")
            } else {
                missingPage
            }
        case .channel(let id):
            if let channel = found.channel(id: id, in: browse) {
                ChannelPageView(model: browse, presenter: app.presenter, channel: channel, watch: { watch(channel) },
                                openProgramme: { open(channel, $0) }, pushedFrom: "Search")
            } else {
                missingPage
            }
        case .search:
            EmptyView()
        #if os(iOS)
        case .jump:
            EmptyView()
        #endif
        }
    }

    private var missingPage: some View {
        DetailPage(pushedFrom: "Search") {
            Text("This is no longer in the guide.").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
        }
    }
}
