import SwiftUI
import AVKit

struct ContentView: View {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    /// Brand 1.8 §8 (#280): the splash shows only while a saved sign-in is being restored; with none the app opens on
    /// sign-in at once. #342: when it shows, it plays its whole sequence and hands over to Home (`SplashHandoff`).
    @State private var initialRestoreFinished: Bool
    @State private var splash: SplashHandoff
    /// Links that arrive while the scene is not active (or its background clean-up still runs) wait (`LinkGate`).
    @State private var links = LinkGate()
    /// iPad offline downloads opened from the Offline screen: presented from here, above whichever screen is showing, so a
    /// sign-in that lands meanwhile never closes them or a recording playing in them (Codex round 9 of #374).
    @State private var offlineDownloads: OfflineDownloadsSession?

    init() {
        let step = LaunchStep.current()
        _initialRestoreFinished = State(initialValue: step == .firstScreen)
        _splash = State(initialValue: SplashHandoff(playing: step == .splash,
                                                    contentRise: SplashTimeline.contentRise * BrandSplashView.unit))
    }
    // Appearance is owned here (a View), not in the App/Scene: an @AppStorage
    // change re-renders a View immediately, where the Scene-level modifier only
    // took effect after a relaunch.
    @AppStorage("pigtv.appearance") private var appearance = "system"

    var body: some View {
        content
            .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
            // Keep UIKit's trait in step with SwiftUI's. Dismissing the full-
            // screen player could drop the root preferredColorScheme override on
            // the UIKit side only, leaving system-dark backgrounds under
            // light-mode text; setting the window style directly survives that.
            .onChange(of: appearance, initial: true) { syncWindowStyle() }
            .overlay(alignment: .top) {
                ProviderReminderBanner(reminders: model.providerReminders)
            }
            // #49 groundwork: the Undo toast (AppPresenter), over whatever shows.
            .overlay(alignment: .bottom) { UndoToast(presenter: model.presenter) }
            // C-K: launch (once signed in), foreground, and after playback. 1.6.2: not under the launch splash's animation
            // (the banner would slide in over it); once it has landed.
            .task(id: model.loggedIn) { await checkRemindersAfterSplash() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await checkRemindersAfterSplash() } }
            }
            .onChange(of: model.playerPresented) { _, presented in
                if presented { model.providerReminders.dismiss() }
                else { Task { await model.checkProviderReminders() } }
                guard !presented else { return }
                syncWindowStyle()
                // Presentation teardown finishes after this change; apply again.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    syncWindowStyle()
                }
            }
    }

    /// The provider reminders, once the launch splash has gone (at once when it never played or has landed).
    private func checkRemindersAfterSplash() async {
        do { try await splash.waitUntilLanded() } catch { return }
        await model.checkProviderReminders()
    }

    private func syncWindowStyle() {
        let style: UIUserInterfaceStyle = appearance == "dark" ? .dark : appearance == "light" ? .light : .unspecified
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    private var content: some View {
        ZStack {
            Group {
                if !initialRestoreFinished { Color.clear }
                else if model.loggedIn { LibraryView(model: model) }
                else if let notice = model.unreachable {
                    UnreachableView(model: model, notice: notice, offlineDownloads: $offlineDownloads).tint(Color("AccentColor"))
                }
                else { OnboardingView(model: model).tint(Color("AccentColor")) }
            }
            // #342: under the splash until it hands over, then shown as the splash's canvas fades and its tabs glide 18 pt
            // into place (no glide under Reduce Motion). 1.6.2: shown (no animation, no layout) under the still opaque
            // canvas when the splash's animation starts; the fade is the canvas's, a Core Animation one. The glide is a Core
            // Animation animation on the tabs' view's layer (`SplashHandoff.reveal`), never a SwiftUI offset: an offset
            // re-lays Home out by its new safe area, so the pig would land where the header no longer is.
            .opacity(splash.contentShown ? 1 : 0)
            // Review of #342: until the splash is gone (`homeInteractive`, after the reveal), Home takes no touch, press or
            // focus and is not read by VoiceOver; on the TV focus then moves into it. 1.6.2 (SPLASH.md suspect 1): never
            // by disabling it, which flipped every control's look (and the tab bar's) in the landing frame: touches stop
            // here, and on the TV the splash holds the focus (BrandSplashView) until it hands it to the tab bar.
            .allowsHitTesting(splash.homeInteractive)
            .accessibilityHidden(!splash.homeInteractive)
            if !splash.landed { BrandSplashView(handoff: splash) }
        }
        .modifier(SplashFocusHandoff(shown: splash.homeInteractive, focusedTabBar: splash.focusedTabBar))
        .environment(splash)
        .modifier(AppRootCover(model: model))
        #if os(iOS)
        .fullScreenCover(item: $offlineDownloads) { session in
            NavigationStack {
                RecordingDownloadsPage(client: session.client, offline: true, credential: session.credential) { offlineDownloads = nil }
            }
        }
        #endif
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        #endif
        .task {
            // A cold launch only: not replayed when the app returns to the foreground. With no saved sign-in there was
            // no splash (LaunchStep), and this returns at once. The splash holds its own length (#342) and lands on the
            // header of the tab Home opens on.
            #if DEBUG
            if await !model.restoreLaunchFixture() { await model.restore() }
            #else
            await model.restore()
            #endif
            if let browse = model.browse, model.loggedIn {
                splash.landingTitle = LibraryView.title(of: LibraryView.openingTab(sportEnabled: browse.sportEnabled))
                splash.awaitsFreshness = true // 1.6.2: the first freshness pass runs under the launch frame (keepFresh)
            }
            initialRestoreFinished = true
            splash.restoreFinished()
        }
        .onChange(of: scenePhase, initial: true) { old, phase in
            // The first call only tells the link gate the phase (the scene was not just changed).
            if old != phase, let cleanup = AppRootCover.sceneChanged(to: phase, model: model) {
                links.cleanupStarted()
                Task { @MainActor in
                    await cleanup.value
                    links.cleanupFinished(into: model)
                }
            }
            links.sceneChanged(active: phase == .active, into: model)
        }
        // #46, #216: while active and signed in, the guide is kept current and the Top Shelf exported, now and every
        // minute, whichever tab shows (returning to the foreground restarts it, so a stale guide is fixed at once).
        .task(id: scenePhase == .active ? model.browse.map(ObjectIdentifier.init) : nil) {
            guard scenePhase == .active, let browse = model.browse else { return }
            // Apple 124: removals committed but never confirmed (the app was stopped in the background) are sent now.
            browse.replayPendingRemovals()
            // #278: nothing is asked while the player is up; a pass follows its closing. The task is keyed on the scene
            // only, so opening the player restarts nothing. 1.6.2: on a cold launch the first pass runs under the splash's
            // launch frame, which waits for it; the passes after it wait for the splash to land.
            await AppRootCover.keepFresh(browse, model: model, splash: splash)
        }
        // A4.1: Top Shelf items open pigtv://play: at once while the scene is active; one that arrives before it is active
        // waits for it and for the trip to the background's clean-up, which would otherwise cancel it (LinkGate).
        .onOpenURL { url in links.receive(url, into: model) }
        .alert("PigTV", isPresented: Binding(
            // Not while the player is up: an alert under a full-screen cover can't take
            // the tvOS focus, so it could not be dismissed. It shows once the player closes.
            get: { model.error != nil && !model.playerPresented }, set: { if !$0 { model.error = nil } }
        )) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .fullScreenCover(isPresented: $model.playerPresented) {
            PlayerHost(app: model).tint(Color("AccentColor"))
                .environment(\.pigCoveredByPlayer, false) // inside the player, whileVisible work keeps running
        }
    }
}

/// C-K: a short, non-blocking licence reminder over whatever is showing. An
/// overlay, not a cover, so it never joins the focus chain of a presentation;
/// on tvOS it cannot take focus at all (it goes away by itself after 15 s).
struct ProviderReminderBanner: View {
    @ObservedObject var reminders: ProviderReminderModel

    var body: some View {
        if let message = reminders.message {
            HStack(alignment: .center, spacing: PigSpacing.l) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.system(size: bannerIcon)).accessibilityHidden(true)
                Text(message).font(.system(size: bannerText, weight: .medium))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                #if !os(tvOS)
                Button("OK") { reminders.dismiss() }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("providerReminder.dismiss")
                #endif
            }
            .padding(.horizontal, PigSpacing.xl).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: 1100)
            .reminderBackground()
            .padding(.top, bannerTop).padding(.horizontal, PigSpacing.m)
            .pigSlide(from: .top)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("providerReminder")
            #if os(tvOS)
            .focusable(false)
            #endif
        }
    }

    private var bannerIcon: CGFloat { tv ? 34 : 20 }
    private var bannerText: CGFloat { tv ? 28 : 15 }
    private var bannerTop: CGFloat { tv ? 40 : 8 }
    private var tv: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }
}

private extension View {
    /// The provider reminder floats over the content, so on iOS it is Liquid Glass; tvOS keeps its material.
    @ViewBuilder func reminderBackground() -> some View {
        #if os(tvOS)
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #else
        glassEffect(in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #endif
    }
}

/// The next automatic retry of the Offline screen (pure, `OfflineRetryTests`): every 20 seconds from the last attempt.
nonisolated package enum RetryCountdown {
    package static let period: TimeInterval = 20
    /// The ring advances once a second (its clock, not a transition).
    package static let tick: TimeInterval = 1

    /// Whole seconds until the next attempt (20 … 0).
    package static func remaining(from start: Date, now: Date) -> Int {
        let left = period - now.timeIntervalSince(start)
        return max(0, Int(left.rounded(.up)))
    }

    /// How much of the ring is still drawn: 1 at the attempt, 0 when the next one is due.
    package static func fraction(from start: Date, now: Date) -> Double {
        min(1, max(0, (period - now.timeIntervalSince(start)) / period))
    }

    package static func text(_ seconds: Int) -> String { "Trying again in \(seconds) second\(seconds == 1 ? "" : "s")" }
}

/// Offline (D-44 batch 6, R5-Offline-*): the pig inside a ring that empties over the 20 seconds to the next automatic
/// retry, the server's address, Try now (the rose primary) and Use a different server.
/// The Downloads page opened from the Offline screen (iPad and iPhone).
struct OfflineDownloadsSession: Identifiable {
    let id = UUID()
    let client: APIClient
    let credential: String?
}

struct UnreachableView: View {
    let model: AppModel
    /// The title and sentence (the server could not be reached, or it answered that it could not sign in yet).
    let notice: OfflineNotice
    @State private var showSignIn = false
    /// When the countdown to the next attempt began (the last attempt, or this screen opening).
    @State private var started = Date()
    /// iPad offline downloads, presented by `ContentView` (the automatic retry waits while they are open).
    @Binding var offlineDownloads: OfflineDownloadsSession?
    private var downloadsOpen: Bool { offlineDownloads != nil }

    var body: some View {
        if showSignIn {
            OnboardingView(model: model)
        } else {
            ZStack {
                PigPageBackground()
                VStack(spacing: OfflineMetrics.spacing) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: OfflineMetrics.spacing) {
                            RetryRing(fraction: model.authBusy ? 1 : RetryCountdown.fraction(from: started, now: context.date))
                            Text(notice.title).font(OfflineType.title).multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                            Text(model.authBusy ? "Trying again…" : RetryCountdown.text(RetryCountdown.remaining(from: started, now: context.date)))
                                .font(OfflineType.countdown).pigFigures()
                                .foregroundStyle(Color.pigSecondary)
                                .accessibilityIdentifier("offline.countdown")
                        }
                    }
                    Text(notice.message).font(OfflineType.message).multilineTextAlignment(.center).foregroundStyle(Color.pigSecondary)
                        .frame(maxWidth: OfflineMetrics.messageWidth)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.serverText).font(OfflineType.address).fontDesign(.monospaced).foregroundStyle(Color.pigSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                        .background(Color.pigRaised, in: Capsule())
                    actions.padding(.top, OfflineMetrics.actionsGap)
                }
                .padding(OfflineMetrics.padding)
            }
            .task(id: started) {
                // The automatic retry, 20 s after the last attempt; each attempt starts the ring again.
                do { try await Task.sleep(for: .seconds(RetryCountdown.period)) } catch { return }
                if downloadsOpen { started = Date() } else { await attempt() }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        let tryNow = Button(PageWords.tryAgain, systemImage: "arrow.clockwise") { Task { await attempt() } }
            .pigPrimaryButton()
            .disabled(model.authBusy)
            .accessibilityIdentifier("offline.tryNow")
        let other = Button("Use a different server", systemImage: "server.rack") {
            model.signInAtServer = true
            showSignIn = true
        }
        .accessibilityIdentifier("offline.otherServer")
        #if os(iOS)
        let address = try? ServerAddress(model.serverText)
        let credential = model.savedCredentialFingerprint()
        let hasDownloads = RecordingDownloads.shared.manifestUnreadable
            || (address.map { !RecordingDownloads.shared.list(server: $0, credential: credential).isEmpty } ?? false)
        let watch = Button("Watch downloads", systemImage: "arrow.down.circle") {
            guard let address else { return }
            // No token: the offline page asks the server nothing.
            offlineDownloads = OfflineDownloadsSession(client: APIClient(address: address), credential: model.savedCredentialFingerprint())
        }
            .accessibilityIdentifier("offline.downloads")
        Group {
            if UIDevice.current.userInterfaceIdiom == .phone {
                VStack(spacing: PigSpacing.m) {
                    tryNow.frame(maxWidth: .infinity)
                    if hasDownloads { watch.pigSecondaryButton().frame(maxWidth: .infinity) }
                    other.pigSecondaryButton().frame(maxWidth: .infinity)
                }
            } else {
                HStack(spacing: PigSpacing.m) {
                    tryNow
                    if hasDownloads { watch.pigSecondaryButton() }
                    other.pigSecondaryButton()
                }
            }
        }
        #else
        DetailActions { tryNow; other }
        #endif
    }

    private func attempt() async {
        if !model.authBusy { await model.restore() }
        started = Date()
    }
}

/// The pig mark inside the retry ring: the pink arc is the time left before the next attempt. The Offline screen draws it
/// at its own size (the defaults); a page that failed to load draws the same ring smaller (`PigErrorState`, #280).
package struct RetryRing: View {
    package let fraction: Double
    package var ring: CGFloat = OfflineMetrics.ring
    package var ringWidth: CGFloat = OfflineMetrics.ringWidth
    package var mark: CGFloat = OfflineMetrics.mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package var body: some View {
        ZStack {
            Circle().stroke(Color.pigBorder, lineWidth: ringWidth)
            Circle().trim(from: 0, to: fraction)
                .stroke(Color.pigAccent, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: RetryCountdown.tick), value: fraction) // motion: the countdown's clock, not a transition
            PigBrandMark(width: mark, height: mark * 797 / 1000)
        }
        .frame(width: ring, height: ring)
        .accessibilityHidden(true)
    }

    package init(
        fraction: Double,
        ring: CGFloat = OfflineMetrics.ring,
        ringWidth: CGFloat = OfflineMetrics.ringWidth,
        mark: CGFloat = OfflineMetrics.mark
    ) {
        self.fraction = fraction
        self.ring = ring
        self.ringWidth = ringWidth
        self.mark = mark
    }
}

nonisolated package enum OfflineMetrics {
    #if os(tvOS)
    package static let ring: CGFloat = 300
    package static let ringWidth: CGFloat = 10
    package static let mark: CGFloat = 180
    package static let spacing: CGFloat = PigSpacing.l
    package static let messageWidth: CGFloat = 1100
    package static let actionsGap: CGFloat = 16
    package static let padding: CGFloat = 96
    #else
    package static var ring: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 180 : 220 }
    package static var ringWidth: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 7 : 8 }
    package static var mark: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 96 : 120 }
    package static let spacing: CGFloat = PigSpacing.l
    package static let messageWidth: CGFloat = 560
    package static let actionsGap: CGFloat = 8
    package static let padding: CGFloat = 24
    #endif
}

nonisolated enum OfflineType {
    #if os(tvOS)
    static let title: Font = .system(size: PigType.hero, weight: .heavy)
    static let countdown: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let message: Font = .system(size: PigType.body)
    static let address: Font = .system(size: PigType.secondary)
    #else
    static let title: Font = .title.weight(.heavy)
    static let countdown: Font = .headline
    static let message: Font = .subheadline
    static let address: Font = .footnote
    #endif
}

extension View {
    /// tvOS: this button takes focus when its player state shows (PlayerScreen). Touch has no focus to claim.
    @ViewBuilder
    func playerStateFocus(_ binding: FocusState<Bool>.Binding) -> some View {
        #if os(tvOS)
        focused(binding)
        #else
        self
        #endif
    }

    /// 1.12.0 (T17, TC4): tvOS: the tuning card itself holds the focus while it shows (there is no Close player under it),
    /// so the remote stays with the card (Menu closes the player through the screen's `onExitCommand`) and nothing
    /// reaches the page or the hidden player underneath. The card draws no focus look: it is not a control. Touch: as is.
    @ViewBuilder
    func tuningCardFocus(_ binding: FocusState<Bool>.Binding) -> some View {
        #if os(tvOS)
        focusable().focused(binding)
        #else
        self
        #endif
    }
}

// Stays presented while channels change underneath it, so switching never
// dismisses and re-presents the player.
struct PlayerHost: View {
    let app: AppModel
    var body: some View {
        ZStack {
            Color.pigMediaCanvas.ignoresSafeArea()
            if let playback = app.playback {
                PlayerScreen(playback: playback, app: app).id(playback.id)
            }
        }
        // iPhone: full-screen playback is landscape (the host outlives channel switches).
        .forcesLandscapeOnPhone()
    }
}

struct PlayerScreen: View {
    @ObservedObject var playback: PlaybackModel
    let app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingGuide = false
    /// A play from Sport: which of its two lists the panel shows (Live games or the game's Other channels).
    @State private var listSection: PlayerListSection = .liveGames
    /// tvOS: the button that holds focus in the tuning, reconnecting, error and conflict states. Without a claim the
    /// focus engine could stay in the page under the player until the picture took focus (Mark, build 61).
    @FocusState private var stateFocus: Bool
    #if os(iOS)
    // C-A: iOS "Go to number" (tvOS has no digit entry).
    @State private var enteringNumber = false
    @State private var typedNumber = ""
    @State private var numberNotFound: String?
    // Build 31: PigTV's controls are the only ones (AVKit's are off); a tap
    // on the picture shows/hides them, see PlayerChromeTimer.
    @State private var chromeVisible = true
    @State private var lastInput = Date()
    /// Codex review of 406: a finger on a control or the scrub bar keeps the controls up.
    @State private var hold = PlayerControlHold()
    @StateObject private var pip = PiPHandle()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// 1.10.0 (SPEC-1.10.0 P1, P6): the iPad's card, pills, transport and open list.
    @State private var padChrome = PadPlayerChromeState()
    /// The iPad player (1.10.0) rather than the touch chrome the iPhone keeps.
    private var padPlayer: Bool { PadPlayerGate.applies(horizontal: sizeClass, vertical: verticalSizeClass) }
    #endif

    var body: some View {
        ZStack {
            Color.pigMediaCanvas.ignoresSafeArea()
            if playback.stopping {
                // Teardown clears ready before the server releases the stream.
                // Keep the exit background instead of returning to tuning.
                Color.clear
            } else if let message = playback.viewerConflict {
                VStack(spacing: PigSpacing.l) {
                    Text("Another device is watching").font(.title2.bold())
                    Text(message).multilineTextAlignment(.center)
                    Button("Keep watching there") { dismiss() }.pigPrimaryButton().playerStateFocus($stateFocus)
                    Button("Stop the other stream and watch here", role: .destructive) { playback.confirmViewerStop() }
                }.padding(PigSpacing.section).foregroundStyle(Color.pigMediaText)
            } else if let conflict = playback.recordingConflict {
                VStack(spacing: PigSpacing.l) {
                    Text("A recording is in progress").font(.title2.bold())
                    Text("\(conflict.title) on \(conflict.channelName)")
                    Text("Watching live TV will stop the recording. What has already been recorded will be kept.")
                    Button("Keep recording") { dismiss() }.pigPrimaryButton().playerStateFocus($stateFocus)
                    Button("Stop recording and watch", role: .destructive) { playback.confirmRecordingStop() }
                }.padding(PigSpacing.section).foregroundStyle(Color.pigMediaText)
            } else if let error = playback.error {
                VStack(spacing: PigSpacing.l) {
                    Text("Unable to play \(playback.channel.name)").font(.title2)
                    Text(error)
                    if playback.canRetry {
                        Button(PageWords.tryAgain) { playback.retry() }.pigPrimaryButton().playerStateFocus($stateFocus)
                        Button(PageWords.closePlayer) { dismiss() }
                    } else {
                        Button(PageWords.closePlayer) { dismiss() }.playerStateFocus($stateFocus)
                    }
                }.padding(PigSpacing.section).foregroundStyle(Color.pigMediaText)
            } else if playback.reconnecting {
                // Build 29: the tuning card on iOS too.
                VStack(spacing: PigSpacing.l) {
                    TuningCard(playback: playback, browse: app.browse, sportEventID: app.sportPlay?.eventID,
                               message: "Reconnecting…")
                        .tuningCardFocus($stateFocus)
                    if TuningCardContent.showsClose {
                        Button(PageWords.closePlayer) { dismiss() }.playerStateFocus($stateFocus)
                    }
                }
                .environment(\.colorScheme, .dark)
                #if os(tvOS)
                .onExitCommand { dismiss() }
                #endif
            } else {
                // #349: one layer from the resolve until the first picture. The player is installed underneath once
                // `ready` (#6: it loads there while the HDMI mode switches and the first segments arrive), and the one
                // tuning card stays above it with the same identity, so it is not rebuilt (a second "Tuning…" screen,
                // its slow hint's clock restarted) when `ready` flips. The card owns the remote (Close, Menu) until the
                // picture shows (1.12.0, T17: on Apple TV the card itself holds the focus and Menu closes; no Close).
                ZStack {
                    if playback.ready {
                        Group {
                            #if os(tvOS)
                            CustomPlayerView(playback: playback, app: app) { Task { await app.endPlayback(playback) } }
                                // #132: no remote input reaches the hidden player's actions until it shows a picture
                                // (it takes focus then).
                                .disabled(!playback.hasPlayed)
                            #else
                            touchPlayer
                                // #349: the card's Close is the only one: the player under it takes no touch until the
                                // picture shows (its controls are drawn from then, `touchPlayer`).
                                .allowsHitTesting(playback.hasPlayed)
                            #endif
                        }
                        .overlay(alignment: .top) {
                            if playback.hasPlayed, playback.buffering { BufferingPill().allowsHitTesting(false) }
                        }
                    }
                    if PlayerScreenLayers.showsTuningCard(ready: playback.ready, hasPlayed: playback.hasPlayed) {
                        ZStack {
                            Color.pigMediaCanvas.ignoresSafeArea()
                            VStack(spacing: PigSpacing.l) {
                                TuningCard(playback: playback, browse: app.browse, sportEventID: app.sportPlay?.eventID,
                                           message: "Tuning…")
                                    .tuningCardFocus($stateFocus)
                                // 1.12.0 (T17, TC4): Apple TV has no Close player here (Menu/Back closes the player);
                                // touch keeps it.
                                if TuningCardContent.showsClose {
                                    Button(PageWords.closePlayer) { dismiss() }.playerStateFocus($stateFocus)
                                }
                            }
                        }
                        .environment(\.colorScheme, .dark)
                        #if os(tvOS)
                        .onExitCommand { dismiss() }
                        #endif
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        .defaultFocus($stateFocus, true)
        .onChange(of: stateName, initial: true) { _, state in
            // The picture (CustomPlayerView) takes focus itself; every other state claims it for its button, once
            // the state's button is in the hierarchy.
            guard state != "ready", state != "stopping" else { return }
            Task { @MainActor in stateFocus = true }
        }
        #endif
        .alert("A recording needs the stream", isPresented: Binding(
            get: { playback.recordingPrompt != nil },
            set: { if !$0 { playback.recordingPrompt = nil } }
        ), presenting: playback.recordingPrompt) { prompt in
            Button("Stop playback for recording") {
                Task { await app.endPlayback(playback) }
            }
            Button("Keep watching", role: .cancel) { playback.keepWatching(prompt) }
        } message: { prompt in
            Text("\(prompt.title) on \(prompt.channelName) is due to record. Stop playback to allow it? If you keep watching, the recording will wait for the stream.")
        }
        // #348: the server played another channel of the game (the one asked for was its placeholder).
        .overlay(alignment: .top) { FallbackNotice(playback: playback) }
        .overlay(alignment: .top) {
            if let warning = playback.coordinationWarning {
                Text(warning).font(.caption).padding()
                    .background(Color.pigMediaPanel).foregroundStyle(Color.pigMediaText)
            } else if let notice = playback.pauseNotice {
                // #37 (C-W): a long pause
                Text(notice).font(.caption).padding()
                    .background(Color.pigMediaPanel).foregroundStyle(Color.pigMediaText)
                    .accessibilityIdentifier("player.pauseNotice")
            }
        }
        #if DEBUG && os(iOS)
        .onAppear {
            // Fixture (PIGTV_UI_TEST_SCREEN=player-channels, #334 player-games): open the panel.
            if ["player-channels", "player-games"].contains(ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? "") {
                // PIGTV_UI_TEST_LIST=other-channels (with PIGTV_UI_TEST_GAME_CHANNELS=1): the game's Other channels list.
                if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LIST"] == "other-channels" { listSection = .otherChannels }
                if padPlayer {
                    // 1.10.0: the iPad opens the list above its button (Quality for the game's other channels).
                    let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"]
                    padChrome.tapListButton(screen == "player-channels" ? .channels
                                            : listSection == .otherChannels ? .quality : .liveGames)
                } else {
                    showingGuide = true
                }
            }
        }
        #endif
        #if os(iOS)
        .alert("Go to channel", isPresented: $enteringNumber) {
            TextField("Channel number", text: $typedNumber)
                .keyboardType(.numberPad)
            Button("Go") {
                let text = typedNumber
                typedNumber = ""
                if !app.goToChannel(numberText: text) {
                    numberNotFound = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            Button("Cancel", role: .cancel) { typedNumber = "" }
        } message: {
            Text("Enter a channel number.")
        }
        .alert("No channel \(numberNotFound ?? "")", isPresented: Binding(
            get: { numberNotFound != nil }, set: { if !$0 { numberNotFound = nil } })) {
            Button("OK", role: .cancel) { numberNotFound = nil }
        } message: {
            Text("No channel in the guide has that number.")
        }
        #endif
        .onAppear { app.playerAppeared(playback); playback.start() }
        .onDisappear { Task { await app.endPlayback(playback) } }

    }

    /// Which of the body's states shows (tvOS focus follows it). #349: "tuning" and "starting" are one tuning card.
    private var stateName: String {
        if playback.stopping { return "stopping" }
        if playback.viewerConflict != nil { return "viewer" }
        if playback.recordingConflict != nil { return "recording" }
        if playback.error != nil { return playback.canRetry ? "error-retry" : "error" }
        if playback.reconnecting { return "reconnecting" }
        // #132: an installed player with no picture yet shows the tuning card, which claims focus (its Close
        // on touch; 1.12.0, T17: the card itself on Apple TV). #349: the same
        // card as while resolving, so the claim is made once.
        return PlayerScreenLayers.showsTuningCard(ready: playback.ready, hasPlayed: playback.hasPlayed) ? "tuning" : "ready"
    }

    #if os(iOS)
    /// The picture (AVKit, with its own controls off) and PigTV's controls
    /// over it (build 31); the channel side panel on iPad.
    private var touchPlayer: some View {
        ZStack {
            NativePlayer(player: playback.player, pip: pip, onClosed: { Task { await app.endPlayback(playback) } })
                .ignoresSafeArea()
            // A tap on the picture (anywhere not on a control) shows or hides
            // the controls.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {
                    // 1.10.0 (P1): on iPad the card, the pills and the transport show and hide together.
                    if padPlayer { padChrome.tapPicture() }
                    else { chromeVisible = PlayerChromeTimer.afterTap(visible: chromeVisible) }
                    lastInput = Date()
                }
                .accessibilityLabel("Video")
                .accessibilityHint("Shows or hides the player controls")
            if padPlayer {
                // #349: no controls under the tuning card until the picture shows.
                if padChrome.visible, playback.hasPlayed, let browse = app.browse {
                    PadLivePlayerChrome(playback: playback, app: app, browse: browse, pip: pip, state: $padChrome,
                                        close: { dismiss() }, touch: { lastInput = Date() })
                        .transition(.opacity)
                }
            }
            // #349: no controls under the tuning card (its Close is the only one) until the picture shows.
            else if chromeVisible, playback.hasPlayed, let browse = app.browse {
                TouchPlayerChrome(playback: playback, app: app, browse: browse, pip: pip,
                                  close: { dismiss() },
                                  openChannels: { section in listSection = section; showingGuide = true; lastInput = Date() },
                                  enterNumber: { enteringNumber = true; lastInput = Date() },
                                  touch: { lastInput = Date() })
                    .transition(.opacity)
            }
            // The channel list (#334: the live games for a play from Sport): the iPad's side panel, and on iPhone
            // (compact width) the same see-through panel from the bottom edge (it was the opaque system sheet).
            if showingGuide, !padPlayer {
                if sizeClass == .regular {
                    PlayerSidePanel(app: app, section: listSection) { showingGuide = false; lastInput = Date() }
                        .pigSlide(from: .leading)
                } else {
                    PlayerSidePanel(app: app, section: listSection, bottom: true) { showingGuide = false; lastInput = Date() }
                        .pigSlide(from: .bottom)
                }
            }
        }
        .environment(\.playerControlHold, hold)
        .pigAnimation(value: chromeVisible)
        .pigAnimation(value: showingGuide, moves: true)
        .pigAnimation(value: padChrome.visible) // 1.10.0: card, pills and transport fade together (standard, 0.2 s)
        .task(id: lastInput) {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                let paused = playback.player.timeControlStatus == .paused
                guard !UIAccessibility.isVoiceOverRunning else { continue }
                if padPlayer {
                    if PlayerChromeTimer.shouldHide(visible: padChrome.visible, lastInput: hold.lastInput(lastInput), now: Date(),
                                                    paused: paused, panelOpen: padChrome.panelOpen, held: hold.held) {
                        padChrome.hide()
                    }
                } else if PlayerChromeTimer.shouldHide(visible: chromeVisible, lastInput: hold.lastInput(lastInput), now: Date(),
                                                       paused: paused, panelOpen: showingGuide || enteringNumber, held: hold.held) {
                    chromeVisible = false
                }
            }
        }
    }
    #endif
}

/// #349: the player screen's tuning layer (pure, `PlayerTuningCardTests`): one tuning card from the resolve until the
/// first picture, whether or not the item is installed underneath yet.
nonisolated enum PlayerScreenLayers {
    static func showsTuningCard(ready: Bool, hasPlayed: Bool) -> Bool { !(ready && hasPlayed) }
}

#if os(iOS)
// iPhone/iPad picture (live and recordings): a bare AVPlayerLayer view (PigTV's
// controls are the only ones on screen). It replaces AVPlayerViewController (build 31) so PigTV's own
// button can start Picture in Picture: AVPlayerViewController has no API for
// that. The PiP controller starts by itself when the app is left (auto-PiP),
// closing the PiP window ends playback (`onClosed`), and expanding it returns
// to this still-presented full-screen player. Apple TV uses CustomPlayerView.
package struct NativePlayer: UIViewRepresentable {
    package let player: AVPlayer
    package var pip: PiPHandle?
    /// The PiP window was closed (not expanded): end the playback.
    package var onClosed: () -> Void = {}

    final package class LayerView: UIView {
        override package static var layerClass: AnyClass { AVPlayerLayer.self }
        package var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    package func makeCoordinator() -> Coordinator { Coordinator(onClosed: onClosed) }

    package func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        context.coordinator.attachPiP(to: view.playerLayer, handle: pip)
        return view
    }

    package func updateUIView(_ view: LayerView, context: Context) {
        context.coordinator.onClosed = onClosed
        context.coordinator.attachPiP(to: view.playerLayer, handle: pip) // early in a launch PiP may not be supported yet
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    package static func dismantleUIView(_ view: LayerView, coordinator: Coordinator) {
        coordinator.controller?.delegate = nil
        coordinator.controller = nil
        PictureInPictureState.shared.set(active: false)
        PictureInPictureState.shared.armed = false
        view.playerLayer.player?.pause()
        view.playerLayer.player = nil
    }

    @MainActor
    final package class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        package var onClosed: () -> Void
        package var controller: AVPictureInPictureController?
        private var restoring = false
        package init(onClosed: @escaping () -> Void) { self.onClosed = onClosed }

        package func attachPiP(to layer: AVPlayerLayer, handle: PiPHandle?) {
            guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
                  let made = AVPictureInPictureController(playerLayer: layer) else { return }
            made.canStartPictureInPictureAutomaticallyFromInline = true
            made.delegate = self
            controller = made
            handle?.controller = made
            PictureInPictureState.shared.armed = true
        }

        package func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
            restoring = false
            PictureInPictureState.shared.set(active: true)
        }

        package func pictureInPictureController(_ controller: AVPictureInPictureController,
                                        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            // The full-screen player was never dismissed, so it is already there.
            restoring = true
            completionHandler(true)
        }

        package func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
            PictureInPictureState.shared.set(active: false)
            if !restoring { onClosed() }
            restoring = false
        }
    }

    package init(player: AVPlayer, pip: PiPHandle? = nil, onClosed: @escaping () -> Void = {}) {
        self.player = player
        self.pip = pip
        self.onClosed = onClosed
    }
}
#endif

/// #313 item 5: the app root's wiring of the player cover and the scene phase, apart from `ContentView` (which owns its
/// own `AppModel`), so a test can host it with a model of its own (`PlayerCoverTests`).
struct AppRootCover: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        content
            // Audit F4: the pages under the player do no polling while it is up (WhileVisible).
            .environment(\.pigCoveredByPlayer, model.pagesCovered)
            .environment(\.pigRecordingPlayerCover, { [weak model] up in model?.recordingPlayer(presented: up) })
            // #378: the recording player's sport card reads the Sport data as it is when the card draws.
            .environment(\.pigRecordingSport, { [weak model] in Self.recordingSport(model?.browse) })
    }

    /// #378: the Sport data for a recording's sport card: the front page's games, the teams known by name, and whether
    /// scores are hidden (the front page's rule; unknown hides).
    @MainActor static func recordingSport(_ browse: BrowseModel?) -> RecordingSportContext {
        guard let browse else { return RecordingSportContext() }
        let front = browse.sportFront.front
        let games = front?.games ?? []
        return RecordingSportContext(games: games, known: RecordingTeams.known(games: games, follows: front?.follows ?? []),
                                     hidesScores: SportSpoilers.hidden(preference: browse.f1Page.hidesSpoilers, answer: front?.spoilerFree, page: false))
    }

    /// The scene phase changed. `exportOnBackground` is the Top Shelf's background export (tests count it). Returns the
    /// background clean-up (`AppModel.background()`) when the scene went to the background, so links wait for it.
    @discardableResult
    static func sceneChanged(to phase: ScenePhase, model: AppModel,
                             exportOnBackground: (BrowseModel) -> Void = { AppFreshness.exportOnBackground($0) }) -> Task<Void, Never>? {
        model.warmer.setActive(phase == .active) // R11: any other phase cancels warming
        model.playback?.sceneActive = phase == .active // #239: the conflict poll rests while the app is not active
        if phase == .background {
            model.presenter.commitPendingUndo() // #49: an action waiting on its Undo is done before the app is suspended
            if let browse = model.browse { exportOnBackground(browse) } // #301: no pass wrote it while a player was up
            return Task { await model.background() }
        }
        return nil
    }

    /// #46, #216, #278: the minute pass while active, resting while any player covers the pages. `sleep` and `pass`
    /// are the clock and the pass, `settle` the launch's wait for the guide's other pages and the Top Shelf's cards
    /// (tests inject them).
    /// 1.6.2: while the launch splash plays (`splash`, not landed), the first pass runs under its still launch frame and,
    /// once it and the work it started have finished (`settle`), tells the splash, which then plays its animation; every
    /// later pass waits until the splash has landed, so nothing loads under the animation.
    static func keepFresh(_ browse: BrowseModel, model: AppModel, splash: SplashHandoff? = nil,
                          sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                          pass: ((Bool) async -> Void)? = nil,
                          settle: (() async -> Void)? = nil) async {
        var first = true
        await AppFreshness.run(playing: { model.pagesCovered }, sleep: sleep) {
            // A later pass, or a first one after the scene came back once the launch's pass was done, waits for the landing.
            if let splash, !first || splash.freshnessFinishedAt != nil {
                do { try await splash.waitUntilLanded() } catch { return } // cancelled: the loop ends
            }
            if let pass { await pass(model.pagesCovered) } else { await AppFreshness.refresh(browse, playing: model.pagesCovered) }
            guard first else { return }
            first = false
            guard let splash, !splash.landed, splash.freshnessFinishedAt == nil else { return }
            if let settle { await settle() } else { await AppFreshness.launchSettled(browse) }
            splash.freshnessFinished()
        }
    }
}

/// Review of #342: on the TV, when Home under the splash becomes usable (the splash removed), focus is reset into it (the
/// splash held it while it played); asked on the next turn, once the overlay has left the hierarchy. 1.6.2: not when the
/// splash already moved it onto the tab bar just before the landing (`focusedTabBar`, `SplashHandoff.focusTabBar`), which
/// a reset would only move again. Touch has no focus to move.
private struct SplashFocusHandoff: ViewModifier {
    let shown: Bool
    var focusedTabBar = false
    #if os(tvOS)
    @Namespace private var scope
    @Environment(\.resetFocus) private var resetFocus
    #endif

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .focusScope(scope)
            .onChange(of: shown) { _, shown in
                guard shown, !focusedTabBar else { return }
                Task { @MainActor in
                    await Task.yield() // the splash's overlay is removed in this update; focus is asked after it
                    resetFocus(in: scope)
                }
            }
        #else
        content
        #endif
    }
}
