import SwiftUI
import Observation
import GuideUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import RecordingsUI
import SportUI

extension View {
    /// The presentation layer's host, at the tab container (LibraryView): the presenter's page as a detail cover.
    package func appPresentations(_ presenter: AppPresenter, app: AppModel, browse: BrowseModel?) -> some View {
        detailCover(item: Binding(get: { presenter.presented.flatMap { $0.coversScreen || $0.presentsAsPopUp ? nil : $0 } },
                                  set: { presenter.hostSet($0) }),
                    onDismiss: { presenter.didDismiss() }) { item in
            if let browse {
                switch item {
                case .recording(let recording):
                    RecordingView(model: browse, presenter: presenter, original: recording)
                case .channelSchedule(let channel):
                    ChannelPageView(model: browse, presenter: presenter, channel: channel) {
                        app.playAfterClosingPages { app.beginPlayback(browse.asChannel(channel)) }
                    }
                case .record(let request):
                    RecordPage(model: browse, presenter: presenter, request: request) { presenter.dismiss() }
                case .watchAsk(let recording, let position):
                    // R4: Resume or Start again replaces the card with the player (the presenter closes it first).
                    WatchAskCard(title: recording.title, position: position,
                                 resume: { presenter.present(.playRecording(recording, resumeAt: position)) },
                                 startAgain: { presenter.present(.playRecording(recording, fromBeginning: true)) },
                                 close: { presenter.dismiss() })
                        .pigPopUpPresentation()
                case .watchLiveAsk(let recording):
                    // Item 11: the Recordings page's choice for one still recording; each replaces the card with the player.
                    WatchAskCard(title: recording.title, position: 0, live: true,
                                 resume: { SportGamePress.playLiveChoice(recording, fromLive: false, app: app) },
                                 startAgain: { SportGamePress.playLiveChoice(recording, fromLive: true, app: app) },
                                 close: { presenter.dismiss() })
                        .pigPopUpPresentation()
                case .search(let from):
                    AppSearchHost(app: app, browse: browse, from: from)
                case .recordingPlayer, .playRecording, .programmeCard, .channelCard:
                    EmptyView()
                }
            }
        }
        // The player's own layer: full screen on iOS too (a page is a sheet there). Hosted on a background so it never
        // shares a view with the page cover.
        .background {
            Color.clear.fullScreenCover(item: Binding(get: { presenter.presented.flatMap { $0.coversScreen && !$0.presentsAsPopUp ? $0 : nil } },
                                                      set: { presenter.hostSet($0) }),
                                        onDismiss: { presenter.didDismiss() }) { item in
                if let browse, case .search(let from) = item {
                    // iOS only (`coversScreen`): Search as a full page, as the Guide's.
                    AppSearchHost(app: app, browse: browse, from: from)
                } else if let browse, case .recordingPlayer(let recording, let noLive, let fromLive) = item {
                    RecordingPlayerScreen(recording: recording, client: browse.client, fromStart: !fromLive, fromLive: fromLive,
                                          noLive: noLive) {
                        Task { await browse.loadRecordings() }
                    }
                } else if let browse, case .playRecording(let recording, let fromBeginning, let resumeAt) = item {
                    RecordingPlayerScreen(recording: recording, client: browse.client, fromBeginning: fromBeginning, resumeAt: resumeAt,
                                          download: RecordingDownloads.shared.media(for: recording, client: browse.client)) {
                        Task { await browse.loadRecordings() }
                    }
                }
            }
        }
        // 1.11.1 (item 13): the iPad's pop-ups (Record, the Watch card, the programme and channel cards) in the pop-up
        // host over the blurred page, never a sheet or a cover; the presenter's one-at-a-time rule holds (its
        // `didDismiss` once the card has gone). 1.12.0 (item 3): the Apple TV's too, in their covers with the fade and grow.
        // #452 (1.20.1): on the Apple TV not while a full list's cover has claimed them (`appPopUpsOver`).
        .pigPopUp(item: Binding(get: { presenter.popUp(for: nil) }, set: { presenter.hostSet($0) }),
                  onDismiss: { presenter.didDismiss() }) { item in
            if let browse { AppPopUp(item: item, app: app, browse: browse, presenter: presenter) }
        }
    }

    #if os(tvOS)
    /// #452 (1.20.1, Apple TV): inside a full list's cover (All live games, Coming up): the app's pop-ups (Record, Change
    /// recording, the Watch card) present over the list while it is up, so the list stays under their backdrop and Menu
    /// on them goes back to the row that opened them (a cover cannot present over another from under it). The Undo toast
    /// (Record's Cancel recording) is drawn here too: the root's is under the list's cover.
    package func appPopUpsOver(_ presenter: AppPresenter, app: AppModel, browse: BrowseModel?) -> some View {
        modifier(AppPopUpLayer(presenter: presenter, app: app, browse: browse))
    }
    #endif
}
#if os(tvOS)
/// #452 (1.20.1): `appPopUpsOver`: claims the presenter's pop-ups while it is in the window.
private struct AppPopUpLayer: ViewModifier {
    let presenter: AppPresenter
    let app: AppModel
    let browse: BrowseModel?
    @State private var layer = UUID()

    func body(content: Content) -> some View {
        content
            .pigPopUp(item: Binding(get: { presenter.popUp(for: layer) }, set: { presenter.hostSet($0) }),
                      onDismiss: { presenter.didDismiss() }) { item in
                if let browse { AppPopUp(item: item, app: app, browse: browse, presenter: presenter) }
            }
            .overlay(alignment: .bottom) { UndoToast(presenter: presenter) }
            .onAppear { presenter.claimPopUps(layer) }
            .onDisappear { presenter.releasePopUps(layer) }
    }
}
#endif

/// 1.11.1 (item 13): an app-level pop-up on the iPad (`AppPresentation.isPadPopUp`), drawn by the pop-up host.
private struct AppPopUp: View {
    let item: AppPresentation
    let app: AppModel
    let browse: BrowseModel
    let presenter: AppPresenter

    var body: some View {
        switch item {
        case .record(let request):
            // On the iPad a card over the blurred page (RecordPage draws it in the host), no longer a form sheet.
            RecordPage(model: browse, presenter: presenter, request: request) { presenter.dismiss() }
                #if os(tvOS)
                // 1.12.0 (item 3): the TV's centred 1120 card grows as the widest card (97 %), about the screen's centre.
                .pigPopUpCard(width: .wide)
                #endif
        case .watchAsk(let recording, let position):
            // R4: Resume or Start again replaces the card with the player (the presenter closes it first).
            WatchAskCard(title: recording.title, position: position,
                         resume: { presenter.present(.playRecording(recording, resumeAt: position)) },
                         startAgain: { presenter.present(.playRecording(recording, fromBeginning: true)) },
                         close: { presenter.dismiss() })
                .pigPopUpPresentation(width: .narrow)
        case .watchLiveAsk(let recording):
            // Item 11: Watch from start or Watch from live replaces the card with the recording player.
            WatchAskCard(title: recording.title, position: 0, live: true,
                         resume: { SportGamePress.playLiveChoice(recording, fromLive: false, app: app) },
                         startAgain: { SportGamePress.playLiveChoice(recording, fromLive: true, app: app) },
                         close: { presenter.dismiss() })
                .pigPopUpPresentation(width: .narrow)
        case .programmeCard, .channelCard:
            #if os(iOS)
            // 1.9.0 (iPad, A2): the programme and channel cards, centred over the page.
            GuidePadCardHost(presentation: item, app: app, browse: browse)
            #else
            // 1.12.0 (item 8, Q1 B): the Apple TV's cards, 1120 wide over the page's backdrop; they grow as the Record
            // pop-up's 1120 card does (the widest card's 97 %).
            GuideTVCardHost(presentation: item, app: app, browse: browse)
                .pigPopUpPresentation(width: .wide)
            #endif
        default:
            EmptyView()
        }
    }
}

/// The Undo toast (D-44 R5-Undo): what was done and the Undo button, gone after 10 s
/// (AppPresenter). An overlay, never a cover. On the TV it takes focus when it appears, so Select undoes at once.
struct UndoToast: View {
    let presenter: AppPresenter
    @FocusState private var focused: Bool
    #if os(iOS)
    /// The iPhone's tab bar is at the bottom: the toast sits above it.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var bottom: CGFloat { sizeClass == .compact ? 96 : Self.bottom }
    #else
    private var bottom: CGFloat { Self.bottom }
    #endif

    #if os(tvOS)
    private static let title: Font = .system(size: PigType.body, weight: .bold)
    private static let detail: Font = .system(size: PigType.caption)
    private static let bottom: CGFloat = 64
    #else
    private static let title: Font = .subheadline.weight(.bold)
    private static let detail: Font = .caption
    private static let bottom: CGFloat = 24
    #endif

    var body: some View {
        if let pending = presenter.pendingUndo {
            HStack(spacing: PigSpacing.l) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(pending.message).font(Self.title).foregroundStyle(Color.pigText).lineLimit(2)
                    if let detail = pending.detail {
                        Text(detail).font(Self.detail).foregroundStyle(Color.pigSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Button("Undo") { presenter.undoPending() }
                    .pigPrimaryButton()
                    .focused($focused)
                    .accessibilityLabel("Undo: \(pending.message)")
                    .accessibilityIdentifier("undo.toast.undo")
            }
            .padding(.leading, PigSpacing.xl).padding(.trailing, PigSpacing.m).padding(.vertical, PigSpacing.m)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .shadow(color: Color.pigShadow.opacity(0.5), radius: 30, y: 14)
            .padding(.horizontal, PigSpacing.s)
            .padding(.bottom, bottom)
            .pigSlide(from: .bottom)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("undo.toast")
            #if os(tvOS)
            .focusSection()
            .onChange(of: focused) { _, now in presenter.undoButtonFocused = now }
            // Apple 128: a claim made while the toast slides in, with the focus engine still leaving the row that
            // went, can be dropped on a slow device (CI's runner). Claim until it takes, for at most a second.
            .task(id: pending.id) {
                for _ in 0..<10 where !focused {
                    focused = true
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            #endif
        }
    }
}
