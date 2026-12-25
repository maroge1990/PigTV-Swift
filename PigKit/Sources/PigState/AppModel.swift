import Foundation
import Observation
import GuideCore
import PigBase
import PigShared
import PlayerCore
import RecordingsCore
import SportCore

/// #50: @Observable, so each view is re-evaluated only by the properties its body reads (it was an ObservableObject:
/// any change re-evaluated every root that held it). Stored state that was never published is @ObservationIgnored.
@MainActor @Observable
final package class AppModel: ChangeSuppressing {
    // Review of 205 (M3): editing the form starts a new attempt, so the last one's note goes.
    package var serverText = UserDefaults.standard.string(forKey: "pigtv.server") ?? "" {
        didSet { if serverText != oldValue { formEdited() } }
    }
    package var username = "" { didSet { if username != oldValue { formEdited() } } }
    package var password = "" { didSet { if password != oldValue { formEdited() } } }
    package var error: String?
    /// #280: why the last sign-in attempt (the server check, a password, pairing or the saved sign-in) did not work, in
    /// plain words; Sign in shows it on the form (never an alert) and keeps what was typed.
    package var signInError: SignInFailure? { didSet { if signInError == nil { signInRetry = nil } } }
    /// Review of 205 (M2): what the note's "Try again" retries: the attempt the note is about (the saved sign-in, the
    /// server check, the password or pairing), nil when trying the same again cannot help (a wrong password).
    private(set) package var signInRetry: SignInFailure.Step?
    private(set) package var authBusy = false
    private(set) package var canRestore = false
    /// #647: the address the saved sign-in is for, once one was tried: the form may name another by then.
    @ObservationIgnored private var savedSignInServer: String?
    /// A saved sign-in exists but the restore could not finish: the Offline screen's title and sentence (the server could
    /// not be reached, or it answered that it could not sign in yet).
    private(set) package var unreachable: OfflineNotice?
    private(set) package var pairing: PairStart?
    private(set) package var user: User?
    private(set) package var serverInfo: ServerInfo?
    /// The Guide's categories: the account's shown ones in its order (C-AB; every one, the provider's order, before it).
    private(set) package var categories: [PigBase.Category] = []
    /// C-AB: the categories the account hides from its Guide; All leaves their channels out (Favourites, Search and Sport
    /// do not). Empty on a server without `guideCategories`.
    private(set) package var hiddenCategories: [PigBase.Category] = []
    /// The categories have been read for this session (the Guide's stored filter falls back to All only after that).
    private(set) package var categoriesLoaded = false
    /// #650: they could not be read, and none were before: the Guide says so in its place (it was an alert over the app, each
    /// time the Guide came on screen). A later read that fails keeps what is there and is asked again.
    private(set) package var categoriesFailed = false
    /// C-AB: the categories are as the server last confirmed them (false while a change made here is being saved: the
    /// Guide's stored filter falls back to All only on a confirmed list).
    private(set) package var categoriesSettled = true
    package var playback: PlaybackModel? { didSet { change(\.hasPlayback, to: playback != nil) } }
    /// #50: whether a live play is on, changed only when that does (a channel change replaces `playback` and leaves this):
    /// what a page that only cares whether the player is up reads, so a zap does not re-evaluate it.
    private(set) package var hasPlayback = false
    package var playerPresented = false {
        // #613: what a play listed goes with its player, at once: a play that replaces it before its release, or before
        // the cover has finished closing, never inherits its game or its channels.
        didSet {
            guard oldValue, !playerPresented else { return }
            // #687: the closing player is on screen until its cover has gone, and keeps its game and its channels.
            if let currentPlayback {
                currentPlayback.closedWith = PlayContext(channelID: currentPlayback.channel.id, sportPlay: sportPlay, zapList: zapList)
            }
            forgetPlayLists()
            coverClosedAt = .now
        }
    }
    /// #301: recording players on screen (each has its own cover); counted so one closing as another opens cannot clear it.
    private(set) package var recordingPlayers = 0
    /// True while any full-screen player (live or a recording) covers the pages: they ask for nothing then (#278, #301).
    package var pagesCovered: Bool { playerPresented || recordingPlayers > 0 }
    package func recordingPlayer(presented: Bool) { recordingPlayers = max(0, recordingPlayers + (presented ? 1 : -1)) }
    /// C-K: the licence reminder banner (shown by ContentView).
    package let providerReminders = ProviderReminderModel()
    /// #49 groundwork (Apple 105): the app-level presentation layer and its Undo toast (hosted by LibraryView and ContentView).
    package let presenter = AppPresenter()
    /// What `pigtv://home` asks for (Top Shelf snapshots written before #216 still carry it): the Sport tab.
    nonisolated package static let homeLinkTab = "sport"
    /// Build 31: a tab LibraryView should switch to ("guide" from the iOS
    /// player's TV Guide button, "sport" from a pigtv://home link);
    /// LibraryView applies it and clears it.
    package var requestedTab: String?
    /// #280: a Settings page to open with it (the Sport page's empty state, "Choose your sport"); the Settings tab
    /// applies it and clears it.
    package var requestedSettingsPage: SettingsPage?

    /// #280: the Settings tab, on `page`.
    package func openSettings(_ page: SettingsPage) {
        requestedSettingsPage = page
        requestedTab = "settings"
    }
    // The tvOS player presents these over native AVKit controls. Keeping the
    // state here lets transport-bar actions open them without resolving media.
    /// A new session (or none) starts with no recording cover counted: one torn down with its session never reports
    /// its close, and would otherwise rest the next session's pages for good (Opus review of Apple 1).
    private(set) package var browse: BrowseModel? { didSet { if browse !== oldValue { recordingPlayers = 0; bindCategories() } } }

    /// C-AB: a change on Settings › TV Guide › Categories reaches the Guide at once, for every way a session starts
    /// (restore, sign-in, pairing, fixtures); a retired session's late answer never lands (Codex round 1 on 1.2.0).
    private func bindCategories() {
        guard let browse else { return }
        browse.guideCategories.onChanged = { [weak self, weak browse] all, confirmed in
            guard let self, let browse, self.browse === browse else { return }
            self.categoriesGeneration += 1
            self.setCategories(all, confirmed: confirmed)
        }
    }
    private(set) package var playbackBusy = false
    // Channels the guide was showing when playback started: the order used
    // for channel up/down inside the player. Falls back to the whole guide.
    /// #334: setting a list (a guide play, a Top Shelf channel, the end of a play) also leaves the live games list
    /// (`sportPlay`); a play from Sport sets its own after its list.
    package var zapList: [Channel] = [] { didSet { sportPlay = nil } }

    /// #372 (Codex review of 404): the channels channel up/down, the player's list and Go to number go
    /// through: the zap list in its order without the channels the guide now draws as section headings (a row saved
    /// from the small first page can turn into one once the whole guide arrives), else the guide's own playable rows.
    /// The headings are found once per change of the guide (`BrowseModel.guideHeadings`), never per press.
    package var playerZapList: [Channel] { playable(zapList) }
    private func playable(_ zapList: [Channel]) -> [Channel] {
        let headings = browse?.guideHeadings ?? ChannelSet()
        let saved = headings.isEmpty ? zapList : zapList.filter { !headings.contains($0) }
        if !saved.isEmpty { return saved }
        return browse.map { model in model.playableChannels(model.guide) } ?? []
    }
    /// #334 (D-67): the live play began from Sport (a front card or a sport page), so the player's list shows the live
    /// games instead of the channels (`playerShowsGames`). Cleared with the play.
    private(set) package var sportPlay: SportPlay?
    /// 1.12.0 (item 12, Q7 B): a feed chosen in the player's Quality list, kept for that game (`SportEvent.id` ->
    /// `SportEventChannel.id`): its next Watch plays it while it still airs, else the best (`SportFeeds.pick`).
    package var chosenFeeds: [String: String] = [:]
    /// #334: a notice for the player's capsule from something the model refused (a game no longer on air); the player
    /// shows it and clears it.
    package var playerNotice: String?
    // Set by the player's transport-bar menu; the player screen presents the
    // channel list sheet and clears it.
    // A1.2: the channel switchPlayback(to:) most recently switched away from,
    // for "Last channel". Cleared implicitly by never being set to the current
    // channel; not touched by beginPlayback, so leaving and reopening the
    // player on the same channel keeps the previous memory.
    private(set) package var previousChannel: Channel?
    /// 1.10.0 (Codex): the Sport game and channel list `previousChannel` was playing, for the iPad's Last channel
    /// (`returnToPreviousChannelWithItsGame`). `leavingContext` is the one a switch about to happen is leaving, when
    /// the caller has already replaced `sportPlay` and `zapList`. Apple TV and iPhone never read them.
    @ObservationIgnored private var previousContext: PlayContext?
    @ObservationIgnored private var leavingContext: PlayContext?
    // C-I: "Watch <channel> when it starts" on an upcoming sport event.
    private(set) package var pendingWatch: PendingWatch?
    @ObservationIgnored private var pendingWatchTask: Task<Void, Never>?
    /// PigTV#626: a "Remind me" whose game is starting: the question on screen (`WatchReminderAlert`), until it is
    /// answered, its airing ends, or the app goes to the background.
    private(set) package var askedWatch: WatchReminder?

    @ObservationIgnored private var authRetry: (server: String, until: Date)?
    @ObservationIgnored private var client: APIClient?
    /// C-AD: the signed-in client, for `AlertCenter`.
    package var alertsClient: APIClient? { client }
    @ObservationIgnored private let keychain = KeychainStore()
    @ObservationIgnored private var pairingTask: Task<Void, Never>?
    @ObservationIgnored private var authGeneration = UUID()
    @ObservationIgnored private(set) var currentPlayback: PlaybackModel?

    package init() {
        // 1.17.0 (Codex fix check 2, medium): a delete an ended session left with no answer is sent by the one signed in
        // now, for its own account only (`replayPendingRemovals` reads its scope), whenever that flight ends.
        BrowseModel.keptForReplay = { [weak self] in self?.browse?.replayPendingRemovals() }
    }
    package var loggedIn: Bool { user != nil }

    /// #647: how long the check at launch waits for a server that does not answer, before the Offline screen (which goes on
    /// trying, with the usual time for each try: a server slow to wake still signs in). It was 35 s behind the splash.
    package static let launchTimeout: TimeInterval = 8

    /// `timeout`: how long each request may go unanswered (nil: the client's own).
    package func restore(timeout: TimeInterval? = nil) async {
        // A link that is not played by this restore is dropped, but for a server that could not be reached (#647): the Offline
        // screen's next try, within the link's minute, plays it. A tapped alert goes by its own rule, as a sign-in by hand opens
        // it too: one that names its registration is kept, for its minute, and checked then; any other is dropped.
        var keepsLink = false
        defer { if pendingAlert.map({ $0.recipient == nil }) ?? !keepsLink { pendingLink = nil } }
        guard !authBusy, !serverText.isEmpty, !loggedIn else { return }
        authBusy = true
        defer { authBusy = false }
        // Which words a refusal takes: the server's own check (too old, not a PigTV server) reads as Continue's does.
        var words = SignInFailure.Step.saved
        do {
            let address = try ServerAddress(serverText)
            guard let token = try keychain.token(for: address) else { return }
            canRestore = true
            savedSignInServer = serverText
            let candidate = APIClient(address: address, token: token)
            // #55 (Apple 161): who is signed in is asked at the same time as what the server can do (it was one after
            // the other, behind the splash); the categories are no longer waited for (below).
            let userAnswer = Task { () async throws -> User in try await candidate.request("auth/me", timeout: timeout) }
            defer { userAnswer.cancel() } // nothing left running if info fails first
            let info: ServerInfo = try await candidate.request("info", timeout: timeout)
            words = .server
            try info.validate()
            words = .saved
            // Cancelled ("Use a different server" during a try), the answer still awaited is given up too.
            let user = try await withTaskCancellationHandler { try await userAnswer.value } onCancel: { userAnswer.cancel() }
            try Task.checkCancellation()
            let authenticated = APIClient(address: address, token: token, info: info, accountID: user.id)
            watchRefusals(authenticated)
            self.client = authenticated
            self.serverInfo = info
            browse?.retirePrivateCaches()
            self.browse = BrowseModel(client: authenticated, accountID: user.id)
            self.browse?.presenter = presenter
            self.user = user
            #if os(iOS)
            RecordingDownloads.shared.signedIn(authenticated, username: user.username) // only this account's downloads, offline too
            #endif
            canRestore = false
            unreachable = nil
            signInError = nil // review of 205 (M3): a note about an earlier attempt never outlives this sign-in
            categoriesTask?.cancel()
            categoriesTask = Task { await self.loadCategories() } // #55: the tabs show without waiting for it
            // Apple 163 (161 Codex round 2, medium): a saved category filter needs the categories before the guide draws
            // its rows (else Sport shows none and a category every channel): then the restore still waits for them.
            if Self.guideFilterNeedsCategories(UserDefaults.standard.string(forKey: "pigtv.guide.filter")) { await categoriesTask?.value }
            openPendingLink()
        } catch {
            // A cancelled restore (the app went to the background) is retried
            // on the next launch; it is not "unreachable" and not an alert.
            if UserMessage.isCancellation(error) { return }
            // #54 (Apple 160): the saved sign-in is kept whatever the answer: a 401 at launch can be passing (the
            // server's database restored, a restart); Sign in offers it again, and signing in or pairing replaces it.
            // Only Sign out deletes it.
            if error as? PigTVError == .unauthorised {
                canRestore = true
                // C-AD: the saved sign-in was refused: this device's alerts stop until it is accepted again.
                pendingLink = nil
                AlertCenter.shared.signedOut()
            }
            // Review of 205 (H1): every outcome leaves for the screen that says it. Before, a refusal answered to the
            // Offline screen's retry set the sign-in note while Offline stayed up, retrying every 20 s for ever.
            switch Self.restoreOutcome(error) {
            case .offline(let notice):
                unreachable = notice
                keepsLink = true
            case .signIn:
                unreachable = nil
                noteSignInFailure(error, words: words, retry: .saved)
            }
        }
    }

    /// #650: "Use saved sign-in": for the server it was saved with, whatever address the form has now (it did nothing then).
    package func restoreSaved() async {
        if let savedSignInServer { serverText = savedSignInServer }
        await restore()
    }

    /// Where a restore that did not finish goes (pure, `SignInRestoreTests`).
    package enum RestoreOutcome: Equatable {
        /// The Offline screen, which retries every 20 s: the server could not be reached, it answered with a server error
        /// (5xx), or something else answered in its place (#647: a Wi-Fi's own sign-in page). Nothing on the sign-in form can help with any; the saved sign-in is probably fine, and the
        /// next attempt finishes once the server is back (it may be starting up or updating).
        case offline(OfflineNotice)
        /// Sign in, with the note saying why (a refused saved sign-in, a server too old or not PigTV, an account
        /// refused, too many attempts): something the person has to do.
        case signIn
    }

    package static func restoreOutcome(_ error: Error) -> RestoreOutcome {
        if let url = error as? URLError {
            return .offline(OfflineNotice(title: OfflineNotice.unreachableTitle,
                                          message: url.code == .timedOut ? OfflineNotice.timedOutMessage
                                              : OfflineNotice.unreachableMessage))
        }
        if case PigTVError.http(let status) = error, (500..<600).contains(status) { return .offline(.notReady) }
        // #647: a redirect, or an answer that is not PigTV's (a web page).
        if case PigTVError.http(let status) = error, (300..<400).contains(status) { return .offline(.notPigTV) }
        if error as? PigTVError == .decoding { return .offline(.notPigTV) }
        return .signIn
    }

    /// The note for a sign-in attempt that did not work (`words`: whose wording) and what its "Try again" retries.
    private func noteSignInFailure(_ failure: Error, words: SignInFailure.Step, retry: SignInFailure.Step?) {
        signInError = SignInFailure.of(failure, step: words)
        if signInError != nil { signInRetry = retry }
    }

    /// The person changed the address, the username or the password: the last attempt's note is no longer about this.
    private func formEdited() {
        if signInError != nil { signInError = nil }
    }

    package func login() async {
        guard allowAuthAttempt(), !authBusy else { return }
        cancelPairing()
        signInError = nil
        authBusy = true
        defer { authBusy = false }
        do {
            let address = try ServerAddress(serverText)
            let candidate = APIClient(address: address)
            let info: ServerInfo = try await candidate.request("info")
            try info.validate()
            let response: LoginResponse = try await candidate.request("auth/login", method: "POST",
                body: LoginBody(username: username, password: password))
            try await accept(token: response.token, address: address, info: info, user: response.user)
        } catch { recordAuthFailure(error, step: .password) }
    }

    private func allowAuthAttempt() -> Bool {
        guard let authRetry, authRetry.server == serverText, authRetry.until > Date() else { return true }
        signInError = SignInFailure.of(PigTVError.rateLimited(retryAfterSec: Int(ceil(authRetry.until.timeIntervalSinceNow))),
                                       step: .password)
        return false
    }

    private func recordAuthFailure(_ failure: Error, step: SignInFailure.Step) {
        if case PigTVError.rateLimited(let seconds) = failure {
            authRetry = (serverText, Date().addingTimeInterval(Double(seconds)))
        }
        // #280: on the form, in plain words (was the system's text in an alert); "Try again" only where it can help.
        noteSignInFailure(failure, words: step, retry: SignInFailure.retry(after: failure, step: step))
    }

    private func accept(token: String, address: ServerAddress, info: ServerInfo, user: User? = nil) async throws {
        let probe = APIClient(address: address, token: token, info: info)
        let resolvedUser: User
        if let user { resolvedUser = user }
        else { resolvedUser = try await probe.request("auth/me") }
        try Task.checkCancellation() // given up meanwhile: nothing is saved
        let candidate = APIClient(address: address, token: token, info: info, accountID: resolvedUser.id)
        watchRefusals(candidate)
        try keychain.save(token: token, for: address)
        UserDefaults.standard.set(address.url.absoluteString, forKey: "pigtv.server")
        serverText = address.url.absoluteString
        self.client = candidate
        self.serverInfo = info
        browse?.retirePrivateCaches()
        self.browse = BrowseModel(client: candidate, accountID: resolvedUser.id)
        self.browse?.presenter = presenter
        self.user = resolvedUser
        #if os(iOS)
        RecordingDownloads.shared.signedIn(candidate, username: resolvedUser.username) // a different account's downloads are not shown
        #endif
        if pendingAlert != nil { openPendingLink() } // C-AD: only an alert waits for a sign-in by hand
        password = ""
        pairing = nil
        canRestore = false
        error = nil
        signInError = nil
        await loadCategories()
    }

    package func startPairing() {
        guard allowAuthAttempt(), !authBusy else { return }
        cancelPairing()
        signInError = nil
        let generation = authGeneration
        authBusy = true
        pairingTask = Task {
            defer { if generation == authGeneration { authBusy = false; pairing = nil } }
            do {
                let address = try ServerAddress(serverText)
                let candidate = APIClient(address: address)
                let info: ServerInfo = try await candidate.request("info")
                try info.validate()
                #if os(tvOS)
                let platform = "tvOS"
                #else
                let platform = "iOS"
                #endif
                let pair: PairStart = try await candidate.request("devices/pair/start", method: "POST",
                    body: PairBody(name: "PigTV \(platform)", platform: platform))
                try Task.checkCancellation()
                guard generation == authGeneration else { return }
                pairing = pair
                // #648: a poll that gets no answer, or a server error, is asked again until the code runs out. An approved
                // token, which the server gives once only, has its own limit: the code's time is no longer its concern.
                var token: String?
                var signIns = 0
                var signInUntil = Date.distantFuture
                while token == nil ? Date() < pair.expiry : (signIns < Self.pairingSignIns || Date() < signInUntil) {
                    // Signing in follows the approval at once; only another try waits.
                    if token == nil || signIns > 0 { try await waitForNextPoll() }
                    guard generation == authGeneration else { return }
                    if token == nil {
                        guard Date() < pair.expiry else { break }
                    } else {
                        signIns += 1
                    }
                    do {
                        if token == nil {
                            token = try await pollPairing(pair.code, with: candidate)
                            if token != nil { signInUntil = Date().addingTimeInterval(Self.pairingSignInTime) }
                            continue
                        }
                        try Task.checkCancellation()
                        guard generation == authGeneration else { return }
                        guard let token else { continue }
                        try await accept(token: token, address: address, info: info)
                        return
                    } catch {
                        guard Self.pairingGoesOn(after: error, approved: token != nil) else { throw error }
                    }
                }
                if token != nil { throw PigTVError.message(PageWords.pairingAnswerLost) }
                throw PigTVError.message("The pairing code expired. Request another code.")
            } catch {
                if generation == authGeneration, !Task.isCancelled { recordAuthFailure(error, step: .pairing) }
            }
        }
    }

    /// One poll: the approved token, or nil while the code still waits.
    private func pollPairing(_ code: String, with candidate: APIClient) async throws -> String? {
        let poll: PairPoll
        do {
            poll = try await candidate.request("devices/pair/poll", query: [URLQueryItem(name: "code", value: code)], timeout: 10)
        } catch PigTVError.decoding {
            return nil // something else answered in the server's place (a network's own sign-in page): asked again
        }
        switch poll.status {
        case "pending": return nil
        case "approved":
            guard let token = poll.token, !token.isEmpty else { throw PigTVError.decoding }
            return token
        // The token was given, and not to an answer that arrived here.
        case "claimed": throw PigTVError.message(PageWords.pairingAnswerLost)
        case "expired": throw PigTVError.message("This pairing code is no longer available. Request another code.")
        default: throw PigTVError.decoding
        }
    }

    /// #648: how often an approved sign-in is tried at least, and for how long.
    private static let pairingSignIns = 3
    private static let pairingSignInTime: TimeInterval = 60

    /// #648: whether pairing goes on after `error`: the server could not be reached, answered with a server error (5xx), or
    /// something else answered in its place (a redirect; for the sign-in, also an answer that is not PigTV's).
    package static func pairingGoesOn(after error: Error, approved: Bool = false) -> Bool {
        if UserMessage.isCancellation(error) { return false }
        if case PigTVError.http(let status) = error { return (300..<400).contains(status) || (500..<600).contains(status) }
        if approved, error as? PigTVError == .decoding { return true }
        return error is URLError
    }

    /// #648: the app is in the background (set with the scene, `AppRootCover.sceneChanged`): nothing is polled, so no answer
    /// with the one-time token is lost to the app being suspended.
    @ObservationIgnored package var pairingHeld = false

    /// Two seconds between polls. The clock runs on while the app is suspended, so a code is checked at once on return.
    private func waitForNextPoll() async throws {
        let next = ContinuousClock.now + .seconds(2)
        repeat { try await Task.sleep(for: .milliseconds(200)) } while pairingHeld || ContinuousClock.now < next
    }

    package func cancelPairing() {
        authGeneration = UUID()
        pairingTask?.cancel()
        pairingTask = nil
        pairing = nil
        authBusy = false
    }

    /// D-44 batch 6: Sign in starts at its server step (not the two tiles) after "Use a different server".
    package var signInAtServer = false
    /// Sign in's step 1: the address this session last reached.
    private(set) package var checkedServer: String?

    /// Sign in's Continue: reaches the address's `/api/info` before offering the ways to sign in.
    package func checkServer() async -> Bool {
        guard !authBusy else { return false }
        authBusy = true
        signInError = nil
        defer { authBusy = false }
        do {
            let address = try ServerAddress(serverText)
            let info: ServerInfo = try await APIClient(address: address).request("info")
            try info.validate()
            checkedServer = serverText
            signInAtServer = false
            return true
        } catch {
            noteSignInFailure(error, words: .server, retry: SignInFailure.retry(after: error, step: .server))
            return false
        }
    }

    /// #647: back from "Use a different server" to the Offline screen: what was typed goes, and the address is the saved
    /// sign-in's again, which the screen names and goes on trying.
    package func backToOffline() {
        cancelPairing()
        signInError = nil
        signInAtServer = false
        password = ""
        if let savedSignInServer { serverText = savedSignInServer }
    }

    /// #374: the saved sign-in for the server in `serverText`, as a fingerprint (never the token): the Offline screen shows
    /// downloads only while it is the one their owner signed in with.
    package func savedCredentialFingerprint() -> String? {
        guard let address = try? ServerAddress(serverText), let token = try? keychain.token(for: address) else { return nil }
        return APIClient.fingerprint(token: token)
    }

    /// Settings › Account: the downloads on this device that this account cannot see (nil: none, and on the Apple TV).
    package var unseenDownloads: RecordingDownloads.Unseen? {
        #if os(iOS)
        RecordingDownloads.shared.unseen
        #else
        nil
        #endif
    }

    package func deleteUnseenDownloads(_ asked: RecordingDownloads.Unseen) {
        if !RecordingDownloads.shared.delete(asked) {
            error = "This device couldn’t delete all of the downloads. Free some space, then try again."
        }
    }

    /// Sign out's question says that this account's downloads stay.
    package var keepsDownloadsAtSignOut: Bool {
        #if os(iOS)
        RecordingDownloads.shared.ownCount > 0
        #else
        false
        #endif
    }

    /// `chooseServer`: signed out from "Use a different server", so Sign in asks for the server first.
    package func logout(chooseServer: Bool = false) async {
        if let currentPlayback { await endPlayback(currentPlayback) }
        guard !playbackBusy else { return }
        // 1.17.0 (Codex R2 medium; DESIGN: what waits on its Undo is sent before sign-out): a delete (or several) waiting
        // on its toast is done now, while the session's model and sign-in are still there (logged first, then sent).
        presenter.commitPendingUndo()
        // Codex fix check 2 (high): no wait here (a play could start in it); a delete still on its way when the session
        // goes, and left with no answer, stays logged and is sent again by this account's session (`keptForReplay`).
        browse?.markSigningOut()
        do {
            AlertCenter.shared.signedOut() // C-AD: this account's alerts stop on this device
            if let client { try keychain.remove(for: client.address) }
            #if os(iOS)
            RecordingDownloads.shared.signOut() // the downloads stay, shown to nobody until their account is back
            #endif
            clearSession()
            if chooseServer { signInAtServer = true }
        } catch {
            browse?.markSigningOut(false)
            self.error = UserMessage.text(for: error)
        }
    }

    // MARK: A 401 mid-session (#54)

    /// The confirming call in flight (one at a time), and when the last one was made (at most one per 30 s).
    @ObservationIgnored private var refusalCheck: Task<Void, Never>?
    @ObservationIgnored private var refusalCheckedAt: Date?
    package static let refusalCheckInterval: TimeInterval = 30

    /// The signed-in session's client tells this model of each 401 its token is answered.
    private func watchRefusals(_ client: APIClient) {
        silencedPlaybacks = [] // a new session: the last one's plays are done with
        shownReleaseAlert = nil
        closedBeforeHandoff = nil
        client.unauthorisedHandler = { [weak self] refused in self?.sessionRefused(by: refused) }
    }

    /// #54: a request made with the saved token was answered 401 while signed in. One confirming `auth/me` with that
    /// token (the call a restore makes); only a second 401 leaves for Sign in. Anything else (a network error, a timeout,
    /// a 5xx, any other answer) changes nothing: the screen that asked shows its own error as before.
    private func sessionRefused(by refused: APIClient) {
        // Not while the session is ending: the stream's release on the refused token is answered 401 too.
        guard refused === client, loggedIn, refusalCheck == nil, !sessionEnding else { return }
        if let at = refusalCheckedAt, Date().timeIntervalSince(at) < Self.refusalCheckInterval { return }
        refusalCheckedAt = Date()
        let confirming = refused.confirmingClient()
        refusalCheck = Task { [weak self] in
            var refusedAgain = false
            do { let _: User = try await confirming.request("auth/me") } catch { refusedAgain = error as? PigTVError == .unauthorised }
            guard let self else { return }
            self.refusalCheck = nil
            if refusedAgain { await self.endRefusedSession(refused) }
            else if refused === self.client { self.browse?.sessionStands() } // #513
        }
    }

    /// #54 (Codex sign-off of 396): the stream release's failure this session showed, which its confirmed refusal's
    /// teardown takes down (it belongs to the session that ended: on Sign in it is moot). Reset by each new session.
    @ObservationIgnored private var shownReleaseAlert: String?

    /// #54 (Codex review of 394): a confirmed refusal is ending the session. While it is set nothing starts on it: no
    /// play, switch or zap (`beginPlayback`, `switchPlayback`), no link (`open`, dropped, never kept for the next
    /// session), no play waiting for pages to close, no new page (`AppPresenter.refusing`), and its 401s are not checked
    /// again.
    @ObservationIgnored private(set) package var sessionEnding = false
    /// #54 (Codex sign-off of 395): counts the sessions that have ended (every `clearSession`): a link held across one is
    /// dropped (`LinkGate`).
    @ObservationIgnored private(set) package var sessionGeneration = 0
    /// #54: plays of a session whose refusal is being torn down: a release they fail is not shown, whichever caller's
    /// stop (the teardown's, or the trip to the background's, sharing it) finishes first. Kept until the next sign-in.
    @ObservationIgnored private var silencedPlaybacks: [PlaybackModel] = []

    /// The state a 401 at launch leaves: signed out of this session, the saved sign-in kept (never removed here) and
    /// offered again (Sign in's "Your saved sign-in wasn’t accepted", Retry). A play is ended first, as Sign out ends it,
    /// whatever is playing when it does (one may have replaced the play this began with), and the stream's release on
    /// the refused token is best effort: its failure is not shown (no alert over Sign in).
    private func endRefusedSession(_ refused: APIClient) async {
        guard refused === client, loggedIn, !sessionEnding else { return }
        sessionEnding = true
        AlertCenter.shared.signedOut() // C-AD: at once, so nothing of this session's alerts does anything more
        browse?.keepOpenRemoval(presenter) // #513: before the session's model goes
        // Its pages, queue and waiting actions go at once, and none runs or opens until the teardown is done.
        presenter.endSession()
        presenter.refusing = true
        if let currentPlayback { silencedPlaybacks.append(currentPlayback) }
        defer {
            sessionEnding = false
            presenter.refusing = false
        }
        cancelHandoff()
        pendingLink = nil
        cancelPendingWatch()
        ReminderAlertGate.drop()
        if let shown = shownReleaseAlert, error == shown { error = nil }
        shownReleaseAlert = nil
        var ended = 0
        while let playing = currentPlayback, ended < 4 {
            if !silencedPlaybacks.contains(where: { $0 === playing }) { silencedPlaybacks.append(playing) }
            await endPlayback(playing, reportingFailure: false)
            ended += 1
        }
        guard refused === client, loggedIn else { return }
        // Whatever is left of a play is gone with the session (nothing can have started meanwhile).
        currentPlayback = nil
        playback = nil
        playbackBusy = false
        playerPresented = false
        zapList = []
        sportPlay = nil
        // The Top Shelf stays as it was, as at a launch 401 (Sign out clears it).
        browse?.keepOpenRemoval(presenter) // #513: and one offered while the play was ended
        clearSession(clearingTopShelf: false)
        canRestore = true
        savedSignInServer = serverText
        noteSignInFailure(PigTVError.unauthorised, words: .saved, retry: .saved)
    }

    private func clearSession(clearingTopShelf: Bool = true) {
        categoriesTask?.cancel() // Apple 162: an old session's categories never land in the next one
        categoriesTask = nil
        cancelPairing()
        cancelPendingWatch()
        ReminderAlertGate.drop()
        cancelHandoff()
        pendingLink = nil
        sessionGeneration &+= 1
        // #54 (Codex review of 394): the page open, the one queued and the actions waiting for them belong to this
        // session: dropped before its browse model goes, so none reopens or runs in the next one.
        presenter.endSession()
        // #362 (review of 374): an offline Guide fixture never published to the shared Top Shelf, so its sign-out neither
        // clears it nor retires its generation (`retirePrivateCaches` keeps the same rule).
        if clearingTopShelf, browse?.publishesTopShelf ?? true { TopShelfExport.clear() }
        client = nil
        serverInfo = nil
        browse?.retirePrivateCaches()
        browse = nil
        user = nil
        password = ""
        categories = []
        hiddenCategories = []
        categoriesLoaded = false
        categoriesFailed = false
        categoriesSettled = true
        categoriesReading = false
        categoriesReadAt = nil
        canRestore = false
        signInError = nil // review of 205 (M3): a note about the last session's sign-in never shows after Sign out
        unreachable = nil
    }

    /// Apple 162 (161 Codex round 1, medium): it runs after the tabs show, so its answer is published only while the
    /// session that asked is still the current one (a sign-out or another server may have come meanwhile).
    @ObservationIgnored private var categoriesTask: Task<Void, Never>?
    private func loadCategories() async {
        guard let client else { return }
        categoriesReading = true
        defer { if self.client === client { categoriesReading = false } }
        let started = categoriesGeneration
        do {
            // C-AB: every category with `hidden`, so the Guide's All can leave the hidden ones' channels out itself (the
            // feed stays whole: Favourites are filtered from it).
            let all = client.info?.features.guideCategories == true
            let answer: [PigBase.Category] = try await client.request("library/categories",
                                                              query: all ? [URLQueryItem(name: "all", value: "1")] : [])
            guard !Task.isCancelled, self.client === client else { return }
            // A change made on Settings meanwhile wins (Codex round 2 on 1.2.0): this answer may predate its save.
            guard categoriesGeneration == started else { return }
            setCategories(answer)
            categoriesReadAt = Date()
        } catch {
            guard !Task.isCancelled, self.client === client, !UserMessage.isCancellation(error) else { return }
            if !categoriesLoaded { change(\.categoriesFailed, to: true) }
        }
    }

    /// The Guide's "Try again".
    package func retryCategories() async {
        categoriesTask?.cancel()
        let task = Task { await self.loadCategories() }
        categoriesTask = task
        await task.value
    }

    /// C-AB: the account's categories (shown and hidden) as the Guide uses them. `confirmed` false: a change made here,
    /// not yet saved. Hidden categories leave the Guide (C1) on every device.
    package func setCategories(_ all: [PigBase.Category], confirmed: Bool = true) {
        categories = all.filter { !$0.hidden }
        hiddenCategories = all.filter(\.hidden)
        categoriesLoaded = true
        change(\.categoriesFailed, to: false)
        categoriesSettled = confirmed
        if confirmed, browse?.guideCategoriesEnabled == true { browse?.guideCategories.seed(all) }
    }

    /// C-AB: read the account's categories again when the last read is older than `maxAge` (the Guide coming on screen:
    /// another device of the account may have changed them). Not while a read runs, nor for an offline fixture.
    package func reloadCategoriesIfStale(maxAge: TimeInterval = 60) {
        guard client != nil, browse?.isFixture != true, !categoriesReading,
              Date().timeIntervalSince(categoriesReadAt ?? .distantPast) > maxAge else { return }
        categoriesTask?.cancel()
        categoriesTask = Task { await self.loadCategories() }
    }
    @ObservationIgnored private var categoriesReadAt: Date?
    /// A read of the categories runs (a failed first read no longer blocks the next: Codex round 1 on 1.2.0).
    @ObservationIgnored private var categoriesReading = false
    /// Moves on every change from Settings › TV Guide › Categories, so an older read never replaces it.
    @ObservationIgnored private var categoriesGeneration = 0

    /// Apple 163: a guide filter other than All and Favourites names categories (Sport, or one category).
    nonisolated package static func guideFilterNeedsCategories(_ filter: String?) -> Bool {
        guard let filter, !filter.isEmpty else { return false }
        return filter != "all" && filter != "favourites"
    }

    // MARK: Deep links (A4.1 Top Shelf)

    /// A play link that arrived before sign-in was restored (a cold launch
    /// from the Top Shelf can deliver the URL before the launch restore
    /// starts). Only a successful restore plays it, within a minute; any
    /// other outcome drops it (restore's defer), so a later manual sign-in
    /// never starts playback unexpectedly.
    @ObservationIgnored private var pendingLink: (link: PendingLink, at: Date)?

    /// A Top Shelf link waiting for sign-in: a channel to play, or (#232) a game's card to open.
    private enum PendingLink { case play(PigTVLink.Play), game(String), alert(AlertTap) }

    /// `pigtv://play?…`: plays that channel when signed in; ignored otherwise.
    package func open(_ url: URL) {
        guard !sessionEnding else { return } // #54: dropped, not kept for the next session
        // Build 31: pigtv://home showed Home. #216 (Apple 102): Home is retired; the link (still in older Top Shelf
        // snapshots) opens the opening tab: Sport, or the TV Guide where the server has no sport (LibraryView.tab(for:)).
        if PigTVLink.isHome(url) { requestedTab = Self.homeLinkTab; return }
        // #232 (D-66): the Top Shelf carousel's game button: that game's card on the Sport page.
        if let game = PigTVLink.parseGame(url) {
            if loggedIn { showGame(game) } else { pendingLink = (.game(game), Date()) }
            return
        }
        guard let link = PigTVLink.parse(url) else { return }
        if loggedIn { play(link) } else { pendingLink = (.play(link), Date()) }
    }

    /// C-AD: a tapped alert (from `LinkGate`; no link reaches this).
    package func open(_ tap: AlertTap) {
        guard !sessionEnding else { return }
        if loggedIn { follow(tap) } else { pendingLink = (.alert(tap), Date()) }
    }

    private var pendingAlert: AlertTap? {
        if case .alert(let tap) = pendingLink?.link { tap } else { nil }
    }

    private func openPendingLink() {
        guard let pending = pendingLink, Date().timeIntervalSince(pending.at) < 60 else { return }
        pendingLink = nil
        switch pending.link {
        case .play(let link): play(link)
        case .game(let id): showGame(id)
        case .alert(let tap): follow(tap)
        }
    }

    /// #232: the Sport tab's front page with the game as its hero (its card, with Watch and Record). Open pages close,
    /// and a player that is up is closed the normal way (`closePlayer`, as its own close does). A game the next
    /// answer does not have leaves the hero as the server chose it.
    package func showGame(_ id: String) {
        guard let browse else { return }
        cancelHandoff() // a Top Shelf play still waiting for pages to close loses to this newer link
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        presenter.dismiss()
        if let shownPlayback { closePlayer(shownPlayback) }
        revealGame(id, in: browse)
    }

    /// Closes the player at once and ends its play behind it (PigTV #616: the server can take up to half a minute to answer
    /// for a stream; the Apple TV showed a black screen until then).
    package func closePlayer(_ model: PlaybackModel) {
        if currentPlayback === model { playerPresented = false }
        Task { await endPlayback(model) }
    }

    /// #308: the live player's Start over: the play ends the normal way (as its own close), then `recording`, the one
    /// being made of the programme on now, plays from its start in the recording player, as the Guide's Watch from start
    /// does. The recording player is presented once the live player's cover has gone.
    /// Codex review of 406 (high): the hand-off is registered before the release starts, so a newer play (a channel
    /// switch, a Top Shelf link), the background or the session ending while the release waits on the server cancels it
    /// (`cancelHandoff`); it presents only if it is still the current hand-off, nothing plays, and the session is the same,
    /// checked after the release and again once the covers have closed. A second press while one is under way does
    /// nothing. The release itself is never cancelled with it.
    package func startOver(_ playing: PlaybackModel, recording: Recording) {
        guard currentPlayback === playing, !sessionEnding else { return }
        if let pending = startOverHandoff, pending == handoffGeneration, pendingHandoff != nil { return }
        // Codex sign-off of 408: never again for a play whose Start over release is already in flight, whoever owns the
        // hand-off now (a newer play waiting for that release must not be cancelled by a repeated press).
        if startOverRelease?.playback === playing { return }
        cancelHandoff()
        handoffGeneration &+= 1
        let generation = handoffGeneration
        startOverHandoff = generation
        let session = browse
        let release = Task { [weak self] () -> Bool in
            let released = await self?.endPlayback(playing) ?? false
            if self?.startOverRelease?.id == generation { self?.startOverRelease = nil } // before anyone waiting resumes
            return released
        }
        startOverRelease = (generation, release, playing)
        pendingHandoff = Task { [weak self] in
            await release.value
            guard let self, self.startOverStillCurrent(generation, session) else { return }
            NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
            do { try await Task.sleep(for: Self.coverCloseDelay) } catch { return }
            guard self.startOverStillCurrent(generation, session) else { return }
            self.pendingHandoff = nil
            self.startOverHandoff = nil
            self.presenter.present(.recordingPlayer(recording))
        }
    }

    /// The Start over hand-off `generation` may still present: nothing newer was asked for, nothing plays, same session.
    private func startOverStillCurrent(_ generation: Int, _ session: BrowseModel?) -> Bool {
        handoffGeneration == generation && !Task.isCancelled && !sessionEnding && currentPlayback == nil
            && session != nil && browse === session
    }

    /// The Start over hand-off under way (its `handoffGeneration`), if any.
    @ObservationIgnored private var startOverHandoff: Int?
    /// The live play's release a Start over is waiting for (its hand-off's generation), while it is in flight.
    @ObservationIgnored private var startOverRelease: (id: Int, task: Task<Bool, Never>, playback: PlaybackModel)?

    /// Codex sign-off of 407 (high): while a Start over's release is in flight the live play being torn down is not an
    /// existing play. A newer play request (any channel, a link, a Sport watch, a switch) cancels the Start over, waits
    /// for that release, then plays as asked (unless something newer, the background or the session's end, came since).
    /// True when the request was taken over here.
    /// 1.12.0 Codex V2 (R2 #6): `needsRelease` (a switch): nothing plays when the server did not confirm that release
    /// (its failure is shown, as `endPlayback` reports it), as a switch made at once stops before its resolve. Before, a
    /// switch waiting for the release played whatever its answer.
    private func afterStartOverRelease(needsRelease: Bool = false, _ play: @escaping @MainActor (AppModel) -> Void) -> Bool {
        guard let (release, leaving) = startOverRelease.map({ ($0.task, $0.playback) }) else { return false }
        cancelHandoff()
        handoffGeneration &+= 1
        let generation = handoffGeneration
        pendingHandoff = Task { [weak self] in
            let released = await release.value
            guard let self, self.handoffGeneration == generation, !Task.isCancelled, !self.sessionEnding else { return }
            self.pendingHandoff = nil
            if needsRelease && !released { return }
            if !released { self.closedBeforeHandoff = leaving } // PigTV #616: the play made now answers for it first
            play(self)
        }
        return true
    }

    func revealGame(_ id: String, in browse: BrowseModel) {
        guard self.browse === browse else { return } // signed out or switched meanwhile
        browse.sportFront.requestHero(id)
        requestedTab = "sport"
    }

    /// The channel a link names: the guide's row when loaded, else one built
    /// from the link's own fields.
    package func channel(for link: PigTVLink.Play) -> Channel {
        let named = Channel(rawID: link.id, sourceId: link.sourceId, name: link.name ?? "Channel", logo: nil,
                            category: nil, now: nil, next: nil, stableId: link.stableId, number: link.number)
        // #646: by the channel's own identity when the link has it: its position may be another channel's by now.
        if let browse, let row = browse.guideRow(id: named.id, identityKey: named.identityKey) { return browse.asChannel(row) }
        return browse?.favourites.first { $0.isSame(as: named) } ?? named
    }

    private func play(_ link: PigTVLink.Play) {
        // #372 (Codex check of 415): a link to a channel the loaded guide draws as a heading changes nothing: not the
        // zap list (nor with it the live games list), not a Start over hand-off.
        if browse?.guideHeadings.contains(self.channel(for: link)) == true { return }
        if afterStartOverRelease({ $0.play(link) }) { return }
        let channel = channel(for: link)
        // #13: a Top Shelf channel zaps through the guide, not whatever list the last play left behind.
        zapList = []
        if let shownPlayback {
            if !shownPlayback.channel.isSame(as: channel) { switchPlayback(to: channel) }
        } else {
            playOverCovers { $0.beginPlayback(channel) }
        }
    }

    /// #14: how long open pages get to close before a play started from outside them presents the player, and how
    /// long a started play may wait for its player to appear before it is given up.
    package static var coverCloseDelay: Duration = .milliseconds(700)
    /// Off in the unit-test host (PIGTV_SYNTHETIC_TESTS), where plays run with no player screen; tests set it.
    package static var playerAppearDeadline: Duration? = ProcessInfo.processInfo.environment["PIGTV_SYNTHETIC_TESTS"] == "1" ? nil : .seconds(6)

    /// #14: a play started from outside the screen (the Top Shelf, a "watch when it starts" timer) closes every open
    /// page first, since the player cannot present over a cover; it starts once they are gone.
    package func playOverCovers(_ start: @escaping @MainActor (AppModel) -> Void) {
        guard !sessionEnding else { return } // #54
        // #178: one waiting at a time: a newer link replaces it; backgrounding, signing out and any play the user
        // starts cancel it (cancelHandoff).
        cancelHandoff()
        handoffGeneration &+= 1
        let generation = handoffGeneration
        if let closingPlayback { closedBeforeHandoff = closingPlayback }
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        pendingHandoff = Task { [weak self] in
            do { try await Task.sleep(for: Self.coverCloseDelay) } catch { return }
            guard let self, self.handoffGeneration == generation, !Task.isCancelled else { return }
            self.pendingHandoff = nil
            start(self)
        }
    }

    @ObservationIgnored var pendingHandoff: Task<Void, Never>?
    /// #613: the closed play that was still being released when a play was asked for that had to wait (`playOverCovers`).
    /// Its release may end meanwhile, unconfirmed: the next play made, that one or a newer one that overtook it, answers for
    /// it before it resolves. Kept until then, until the release is confirmed, or until the session changes.
    @ObservationIgnored var closedBeforeHandoff: PlaybackModel?
    @ObservationIgnored var handoffGeneration = 0

    /// #178: a play waiting for open pages to close is dropped.
    package func cancelHandoff() {
        pendingHandoff?.cancel()
        pendingHandoff = nil
        handoffGeneration &+= 1
    }

    /// #14: the player screen appeared for this play (PlayerScreen.onAppear).
    package func playerAppeared(_ model: PlaybackModel) {
        if currentPlayback === model { playerShown = true }
    }

    /// The player screen went away for this play (PlayerScreen.onDisappear): the play ends. Except once, after a play was asked
    /// for as the closed player's cover was still going (#613): that cover can show the current play (that one, or one
    /// switched to since) for a moment before it goes, and its own opens next. It is watched until that has appeared.
    package func playerDisappeared(_ model: PlaybackModel) {
        if let closed = coverClosedAt, playerPresented, currentPlayback === model,
           closed.duration(to: .now) < Self.goingCoverTime {
            coverClosedAt = nil
            playerShown = false
            armPlayerWatchdog(model)
        } else {
            Task { await endPlayback(model) }
        }
    }

    /// #613: when the last player's cover began to go.
    @ObservationIgnored private var coverClosedAt: ContinuousClock.Instant?
    /// Well over the time a cover takes to go (about half a second).
    private static let goingCoverTime: Duration = .seconds(3)

    /// D-39: the origin of the plays started inside `withPlayOrigin` (a page's action that runs once its cover closed).
    @ObservationIgnored private var scopedPlayOrigin: String?

    /// D-39: runs `action` with plays it starts recorded as coming from `origin` (when they name none themselves).
    package func withPlayOrigin(_ origin: String?, _ action: () -> Void) {
        let saved = scopedPlayOrigin
        scopedPlayOrigin = origin ?? saved
        defer { scopedPlayOrigin = saved }
        action()
    }

    /// #36 (Apple 401): the press of a play that waits for a page to close (ZapClock's clock), so its zapMs counts the
    /// close too. Top Shelf links and "watch when it starts" have no press in the app: their clock starts at the play.
    @ObservationIgnored private var scopedPressedAt: TimeInterval?

    /// #36: runs `action` with plays it starts timed from `pressedAt` (the outermost press wins).
    package func withPlayPress(_ pressedAt: TimeInterval, _ action: () -> Void) {
        let saved = scopedPressedAt
        scopedPressedAt = saved ?? pressedAt
        defer { scopedPressedAt = saved }
        action()
    }

    /// #36: a Watch on a page: the page closes first (`presenter.dismiss(then:)`), and the play is timed from the press.
    package func playAfterClosingPages(_ play: @escaping () -> Void) {
        let pressed = ZapClock.now()
        presenter.dismiss { [weak self] in
            guard let self else { return }
            self.withPlayPress(pressed, play)
        }
    }

    /// `origin`: the tab the play starts from (D-39), sent with the play-start event.
    /// `airing` (1.12.0 Codex V1, R2 #5): a feed of a game tuned only inside its airing of the game (checked just before
    /// the resolve, `PlaybackModel.feedAiring`); carried through a play that waits for a Start over's release.
    package func beginPlayback(_ channel: Channel, origin: String? = nil, airing: FeedAiring? = nil) {
        // #372 (Codex sign-off of 405): never a channel the loaded guide draws as a section heading, whichever page asked
        // (the Guide's own Search host and its detail pages called this without the check).
        if browse?.guideHeadings.contains(channel) == true { return }
        if afterStartOverRelease({ $0.beginPlayback(channel, origin: origin, airing: airing) }) { return }
        cancelHandoff() // #178: whatever starts now wins over a play still waiting for pages to close
        guard closingPlayback != nil || (!playbackBusy && currentPlayback == nil), !sessionEnding, let client else { return }
        let closing = closingPlayback ?? closedBeforeHandoff
        let model = PlaybackModel(channel: channel, client: client, programmes: browse?.programmes(for: channel) ?? [],
                                  pressedAt: scopedPressedAt)
        model.origin = origin ?? scopedPlayOrigin
        if let airing { model.feedAiring = (start: airing.start, end: airing.end) }
        prepareFallback(model)
        // #613: the player opens at once; the closed play's stream is released before this one resolves, as in a switch.
        if let closing {
            model.replacing(closing)
            closedBeforeHandoff = nil
            if let shown = shownReleaseAlert, error == shown { error = nil } // the new player says it, with Try again
        }
        currentPlayback = model
        playback = model
        playbackBusy = true
        playerPresented = true
        // #14: a player that never appears (something still covering the screen) does not leave the app "playing"
        // with no player, refusing every later Watch: the play is ended and the reason shown.
        playerShown = false
        armPlayerWatchdog(model)
    }

    /// The play whose player is on screen (or opening). Nil while a closed player's play is only waiting for the server.
    var shownPlayback: PlaybackModel? { playerPresented ? currentPlayback : nil }
    /// #613: a play whose player was closed and whose stream is not released yet: closed while tuning, it waits for its
    /// resolve to answer, up to half a minute. It is not a play to switch from; a new one opens the player and replaces it.
    var closingPlayback: PlaybackModel? { playerPresented ? nil : currentPlayback }

    /// #14, #179: watches the play that is waiting for its player screen; a switch before it appears re-arms it for
    /// the replacement, so an unseen play is always ended.
    private func armPlayerWatchdog(_ model: PlaybackModel) {
        guard let deadline = Self.playerAppearDeadline else { return }
        Task { // holds the app model until then: the play is ended even when its window has gone
            try? await Task.sleep(for: deadline)
            guard currentPlayback === model, !playerShown else { return }
            playerPresented = false // #613: nothing is on screen, so a new play need not wait for this one's release
            await endPlayback(model)
            guard currentPlayback == nil else { return } // one was asked for meanwhile
            error = "The player could not open. Try again."
        }
    }

    /// #14: whether the current play's player screen has appeared.
    @ObservationIgnored private(set) package var playerShown = false

    // Change channel without leaving the player. The old session is released
    // first (the provider allows one stream), then the new one resolves.
    /// `airing`: as `beginPlayback`'s (1.12.0 Codex V1, R2 #5), also for a switch that waits for a Start over's release.
    /// Returns whether the switch was made, or deferred until that release.
    /// 1.12.0 Codex V2: `onSwitch` runs when the switch's play is made: at once, or for a deferred one only if it still
    /// plays after the release (nothing newer came, the release was confirmed). A Quality choice is saved there, so a
    /// deferred choice that is cancelled or dropped is never kept. Before, it was saved as soon as the switch was queued.
    @discardableResult
    package func switchPlayback(to channel: Channel, origin: String? = nil, airing: FeedAiring? = nil,
                        onSwitch: (@MainActor () -> Void)? = nil) -> Bool {
        // #372 (Codex check of 412): a switch from an active player (a Top Shelf link, Last channel) refuses a heading too,
        // before anything changes: the current play goes on.
        if browse?.guideHeadings.contains(channel) == true { return false }
        // Codex sign-off of 408: a switch waiting for a Start over's release keeps what a switch keeps: the channel it
        // leaves (Last channel), the zap list and the Sport play (its event id), put back only if it still owns the
        // hand-off when it runs (endPlayback clears them).
        if let leaving = currentPlayback, startOverRelease != nil {
            let left = leaving.channel, list = zapList, sport = sportPlay, origin = origin ?? leaving.origin
            if afterStartOverRelease(needsRelease: true, { app in
                if !left.isSameListing(as: channel) {
                    app.previousChannel = left
                    app.zapList = list
                    app.sportPlay = sport
                }
                app.beginPlayback(channel, origin: origin, airing: airing)
                app.madeSwitch(to: channel, onSwitch)
            }) { return true }
        }
        if afterStartOverRelease(needsRelease: true, { app in
            app.beginPlayback(channel, origin: origin, airing: airing)
            app.madeSwitch(to: channel, onSwitch)
        }) { return true }
        cancelHandoff() // #178
        // #613: only from a play on screen: a switch opens no player.
        guard let old = shownPlayback, let client, !old.channel.isSameListing(as: channel), !sessionEnding else { return false }
        previousChannel = old.channel
        previousContext = leavingContext ?? PlayContext(channelID: old.channel.id, sportPlay: sportPlay, zapList: zapList)
        leavingContext = nil
        let model = PlaybackModel(channel: channel, client: client, programmes: browse?.programmes(for: channel) ?? [],
                                  pressedAt: scopedPressedAt)
        // D-39: a zap inside the player keeps the play's origin; a new choice from a page names its own.
        model.origin = origin ?? scopedPlayOrigin ?? old.origin
        if let airing { model.feedAiring = (start: airing.start, end: airing.end) }
        prepareFallback(model)
        #if os(tvOS)
        // #35 (Apple 399): the TV keeps the old channel's display mode while the next one tunes (no drop to the default
        // mode and back: two HDMI resyncs); the next channel asks again only for a different mode.
        TVDisplayModeHold.shared.handOver(from: old.id, to: model.id)
        #endif
        // 1.12.0 Codex R2 #6: released first; a release the server does not confirm stops the switch before its resolve
        // (the new play shows it, with Try again).
        model.replacing(old)
        currentPlayback = model
        playback = model
        if !playerShown { armPlayerWatchdog(model) } // #179: still no player: the replacement is watched too
        onSwitch?()
        return true
    }

    /// 1.12.0 Codex V3: a deferred switch's `onSwitch` runs only when `beginPlayback` took the channel (it refuses one the
    /// guide now draws as a heading, a busy player, the session's end): its play is the one now current.
    private func madeSwitch(to channel: Channel, _ onSwitch: (@MainActor () -> Void)?) {
        guard currentPlayback?.channel.id == channel.id else { return }
        onSwitch?()
    }

    /// #348: a play of one of the current Sport game's channels names the game (`eventId`), and a `fallback` in its
    /// resolve answer takes the channel the server played from the game's list or the guide.
    private func prepareFallback(_ model: PlaybackModel) {
        model.eventID = Self.fallbackEventID(sportPlay: sportPlay, zapList: zapList, channel: model.channel)
        model.fallbackChannel = { [weak self] side in self?.fallbackChannel(side) }
    }

    /// #348: the game's C-I event id for a play from Sport on one of that game's channels; nil for any other play (a
    /// channel typed in or zapped to from the guide is not the game's), and for a game known only by an event a page
    /// built (Codex review of 320: the server filters on `eventId` exactly, so a made-up one would lose its own
    /// inference).
    package static func fallbackEventID(sportPlay: SportPlay?, zapList: [Channel], channel: Channel) -> String? {
        guard let sportPlay, zapList.contains(where: { $0.isSame(as: channel) })
        else { return nil }
        return sportPlay.serverEventID
    }

    /// #348: the channel `fallback.to` names, with its guide. The server's identity (source, id, stable id, name) is
    /// kept: it is what the next resolve, the favourite and a recording use. The game's list or the guide only add their
    /// logo, number, category and quality, and only from an entry that is the same channel: when `to` has a stable id,
    /// an entry with that stable id (Codex review of 320: a position id such as pos_11 can be reused by another channel
    /// after a reorder); without one, the same id and the same name. `to`'s stable id is kept exactly (nil stays nil:
    /// favourites and audio preferences key on it). Nil when neither has it.
    package func fallbackChannel(_ side: ResolveFallback.Side) -> (Channel, [GuideProgramme])? {
        guard let sourceId = side.sourceId, let id = side.id else { return nil }
        let key = "\(sourceId):\(id)"
        func same(_ entrySource: Int, _ entryID: String, _ entryStable: String?, _ entryName: String) -> Bool {
            guard entrySource == sourceId else { return false }
            if let stable = side.stableId { return entryStable == stable }
            return entryID == id && entryName.caseInsensitiveCompare(side.name) == .orderedSame
        }
        let listed = zapList.first { same($0.sourceId, $0.rawID, $0.stableId, $0.name) }
        let row = side.stableId != nil ? browse?.guide.first { same($0.sourceId, $0.rawID, $0.stableId, $0.name) }
            : browse?.guideChannel(id: key).flatMap { same($0.sourceId, $0.rawID, $0.stableId, $0.name) ? $0 : nil }
        let base = listed ?? row.flatMap { browse?.asChannel($0) }
        guard let base else { return nil }
        let channel = Channel(rawID: id, sourceId: sourceId, name: side.name, logo: base.logo, category: base.category,
                              now: nil, next: nil, stableId: side.stableId, number: base.number,
                              measured: base.measured)
        return (channel, row?.programmes ?? [])
    }

    // A1.2: swap back to the channel switchPlayback(to:) last switched away
    // from (the player's "Last channel" action / Select long-press).
    package func returnToPreviousChannel() {
        guard let previousChannel else { return }
        switchPlayback(to: previousChannel)
    }

    /// 1.10.0 (Codex): the iPad's Last channel puts back the Sport game and its channels with the channel, so the card,
    /// Live games and Quality describe what plays again; without a saved context it is `returnToPreviousChannel`.
    package func returnToPreviousChannelWithItsGame() {
        guard let previousChannel else { return }
        guard let context = previousContext, context.channelID == previousChannel.id, let current = currentPlayback else {
            returnToPreviousChannel()
            return
        }
        let leaving = PlayContext(channelID: current.channel.id, sportPlay: sportPlay, zapList: zapList)
        leavingContext = leaving
        zapList = context.zapList // first: its didSet clears sportPlay (Codex round 2)
        sportPlay = context.sportPlay
        switchPlayback(to: previousChannel)
        leavingContext = nil
        // A switch that did not happen (the session ending) leaves the game and list as they were.
        if currentPlayback === current {
            zapList = leaving.zapList
            sportPlay = leaving.sportPlay
        }
    }

    // C-A (iOS "Go to number"): the channel with this number, looked up in the
    // zap list first, then the whole guide.
    package func channel(number: Int) -> Channel? {
        if !zapList.isEmpty, let hit = playerZapList.first(where: { $0.number == number }) { return hit }
        guard let browse,
              let row = browse.guide.first(where: { $0.number == number && !browse.isGuideHeading(id: $0.id) }) else { return nil } // #372
        return browse.asChannel(row)
    }

    /// Parses typed digits and switches to that channel. False when the text
    /// is not a positive number or no channel has it.
    @discardableResult
    package func goToChannel(numberText: String) -> Bool {
        guard let number = Int(numberText.trimmingCharacters(in: .whitespacesAndNewlines)), number > 0,
              let channel = channel(number: number) else { return false }
        if currentPlayback?.channel.isSameListing(as: channel) != true { switchPlayback(to: channel) }
        return true
    }

    package func zap(_ step: Int) {
        guard let current = currentPlayback?.channel else { return }
        // #372: never onto a divider channel (the Guide's section headings).
        let list = playerZapList
        guard !list.isEmpty else { return }
        let index = PlayerChannels.index(of: current, in: list) ?? -1
        let next = list[((index + step) % list.count + list.count) % list.count]
        switchPlayback(to: next)
    }

    // MARK: Sport (C-I)

    /// Plays one of an event's channels (by default the feed kept for the game, else the best, first) with
    /// the event's channels as the zap list. Switches when already playing.
    /// `fromSport` (#334): the play starts from the Sport section, so the player lists the live games (the TV Guide's
    /// "Watch on" passes false: that play lists channels).
    /// `withinAiring` (1.12.0 Codex V1, R1 #11): the named channel too is tuned only inside its airing of the game (the
    /// Guide's Watch on, `playWatchOn`); "Watch when it starts" names its channel early and is not.
    package func playSportEvent(_ event: SportEvent, channel: SportEventChannel? = nil, origin: String? = nil,
                        fromSport: Bool = true, withinAiring: Bool = false) {
        guard let browse else { return }
        if afterStartOverRelease({
            $0.playSportEvent(event, channel: channel, origin: origin, fromSport: fromSport, withinAiring: withinAiring)
        }) { return }
        let channels = event.channels.map(browse.playable)
        // 1.12.0 (item 12, Q7 B): with no channel named, the feed kept for this game, else the best; the others on air
        // are the play's quiet step-down when it fails to start. A named channel (a choice) plays alone, as before.
        // Codex R1 #7: by the feeds' own airings; with none airing the game now nothing is tuned (never the first channel
        // regardless). Tuning early is the explicit "Watch when it starts" path's, which names its channel.
        let pick = channel == nil ? SportFeeds.pick(event, kept: chosenFeeds[event.id], now: Date()) : nil
        guard let chosen = (channel ?? pick?.feed).map(browse.playable) else { return }
        #if os(tvOS)
        let before = currentPlayback // the step-down goes only on the play made below
        #endif
        if pendingWatch?.eventID == event.id || askedWatch?.event.id == event.id {
            cancelPendingWatch()
            ReminderAlertGate.drop()
        }
        // 1.10.0 (Codex): the game and list the switch leaves, for the iPad's Last channel.
        if let shownPlayback, !shownPlayback.channel.isSameListing(as: chosen) {
            leavingContext = PlayContext(channelID: shownPlayback.channel.id, sportPlay: sportPlay, zapList: zapList)
        }
        zapList = channels
        // Codex R2 #5: with each feed's airing of the game, for the player's Quality choices.
        var airings: [String: FeedAiring] = [:]
        for (feed, playable) in zip(event.channels, channels) where airings[playable.id] == nil {
            airings[playable.id] = FeedAiring(start: event.start(on: feed), end: event.end(on: feed))
        }
        sportPlay = fromSport ? SportPlay(eventID: event.id, serverEventID: event.serverEventID, airings: airings) : nil
        // Codex R2 #5: the automatic choice is tuned only inside its airing of the game, checked again just before its
        // resolve (after the previous play's release, which can outlast the airing). Codex V1 (R1 #11): so is a channel
        // named with `withinAiring`. Given to the play itself, so a play deferred behind Start over keeps it.
        let bounded = pick?.feed ?? (withinAiring ? channel : nil)
        let airing = bounded.map { FeedAiring(start: event.start(on: $0), end: event.end(on: $0)) }
        if let shownPlayback {
            if !shownPlayback.channel.isSameListing(as: chosen) { switchPlayback(to: chosen, origin: origin, airing: airing) }
        } else {
            beginPlayback(chosen, origin: origin, airing: airing)
        }
        leavingContext = nil
        #if os(tvOS)
        // Only on the play just made for this choice (a refused or deferred play made none).
        if let pick, let model = currentPlayback, model !== before, model.channel.id == chosen.id {
            // Codex R1 #7: the step-down is the Apple TV's alone (Q7 B); the touch apps keep their plays as they were,
            // with no automatic step-down.
            model.stepDown = pick.stepDown.compactMap { feed -> PlaybackModel.StepDownFeed? in
                let channel = browse.playable(feed)
                guard !browse.guideHeadings.contains(channel) else { return nil } // #372: never a section heading
                return PlaybackModel.StepDownFeed(channel: channel, programmes: browse.programmes(for: channel),
                                                  start: event.start(on: feed), end: event.end(on: feed))
            }
        }
        #endif
    }

    /// 1.12.0 Codex V1 (R1 #11): the Guide's Watch on choice, played once its card has gone. It is checked again then
    /// (`WatchOn.play`: a feed whose airing of the game ended while the card closed plays nothing), and the feed is tuned
    /// only inside its airing, checked again just before its resolve. Before, the play named the channel with no airing
    /// constraint after a check made only at the press. Returns whether it played.
    @discardableResult
    package func playWatchOn(_ event: SportEvent, channel: SportEventChannel, now: Date = Date()) -> Bool {
        guard let current = WatchOn.play(event, on: channel, now: now) else { return false }
        playSportEvent(current, channel: channel, origin: "TV Guide", fromSport: false, withinAiring: true)
        return true
    }

    /// #334: the player's list shows the live games: a play from Sport, on a server with the Sport front page (C-R).
    package var playerShowsGames: Bool { listsGames(sportPlay) }
    private func listsGames(_ play: SportPlay?) -> Bool { play != nil && serverInfo?.features.sportFront == true }

    /// #687: what `playback`'s own player shows. A closing one keeps what it was closed with.
    package func sportPlay(of playback: PlaybackModel) -> SportPlay? {
        if let closed = playback.closedWith { return closed.sportPlay }
        return sportPlay
    }
    package func showsGames(for playback: PlaybackModel) -> Bool { listsGames(sportPlay(of: playback)) }
    package func zapList(of playback: PlaybackModel) -> [Channel] { playback.closedWith?.zapList ?? zapList }
    package func playerZapList(of playback: PlaybackModel) -> [Channel] { playable(zapList(of: playback)) }

    /// #334: a game chosen in the player's live games list plays on its preferred channel on air (#345: the first of
    /// its channels airing it now), with no channel picker, and the list stays the live games. The row may be from a cached answer: it is checked for a current
    /// airing at the press (`SportFrontText.playable`, as a Watch on a card is); one that is not on air is not played,
    /// and the player says so (`playerNotice`). Returns whether it played.
    @discardableResult
    package func playSportGame(_ game: PlayerGame, now: Date = Date()) -> Bool {
        guard let event = SportFrontText.playable(game.game, at: now) else {
            playerNotice = PlayerGames.notOnAir(game.title)
            return false
        }
        playSportEvent(event)
        return true
    }

    /// 1.12.0 Codex R2 #5: a feed chosen in the player's Quality list (Apple TV, iPad). Another feed plays only while it
    /// airs the game (`SportPlay.airings`): one whose airing has ended is refused at the press (the play goes on, the
    /// player says so), and the switch's own resolve checks it again after the release (`PlaybackModel.feedAiring`), so a
    /// long-running player never switches from the match to whatever now follows on the other feed. A feed with no airing
    /// known switches as before. Returns whether it switched (or will, after a Start over's release).
    /// Codex V1 (R2 #5): the airing goes with the switch itself, so one that waits for a Start over's release keeps it.
    /// Codex V2: `onSwitch` as `switchPlayback`'s (the Quality list keeps the feed there).
    @discardableResult
    package func switchFeed(to channel: Channel, now: Date = Date(), onSwitch: (@MainActor () -> Void)? = nil) -> Bool {
        let airing = sportPlay?.airings[channel.id]
        if let airing, !SportFeeds.airs(start: airing.start, end: airing.end, at: now) {
            playerNotice = PlayerQualityList.notAiring(channel.name)
            return false
        }
        return switchPlayback(to: channel, airing: airing, onSwitch: onSwitch)
    }

    /// "Watch <channel> when it starts": plays at once when the event starts
    /// within five minutes (or is on), else waits for its start while the
    /// app stays in the foreground (backgrounding or signing out cancels).
    /// `gameID`: its C-R card's id, by which it is looked up again at the start (PigTV#652, `SportStartCheck`).
    package func watchWhenStarts(_ event: SportEvent, channel: SportEventChannel? = nil, gameID: String? = nil, now: Date = Date()) {
        guard let chosen = channel ?? event.best else { return }
        // Apple 89 (Codex round 2): an airing that has ended is never waited for (it would tune what follows).
        guard SportRows.channelAction(event, on: chosen, now: now) != .ended else { return }
        cancelPendingWatch()
        ReminderAlertGate.wait(for: gameID ?? cardID(of: event), asks: false)
        // #20: when the chosen channel starts showing it, not the earliest of every channel.
        let start = event.start(on: chosen)
        if start.timeIntervalSince(now) <= SportRows.watchNowWindow {
            playSportEvent(event, channel: chosen)
            return
        }
        whenItStarts(event, on: chosen, card: startCard(gameID)) { app, event, channel, _ in
            app.pendingWatchTask = nil
            app.playFromOutside(event, channel: channel)
        }
    }

    /// PigTV#626 (Mark, 24 Dec 2026: "Ask first"): "Remind me": at the start a question with a Watch button, never a
    /// switch by itself, whatever is playing (before, it left a recording or another game for it). Nothing is asked when
    /// the game is already playing, on that channel or (PigTV#652) any other that airs it. As `watchWhenStarts`, one at a
    /// time and only while the app stays in the foreground.
    package func remindWhenStarts(_ event: SportEvent, channel: SportEventChannel? = nil, gameID: String? = nil, now: Date = Date()) {
        guard let chosen = channel ?? event.best else { return }
        guard SportRows.channelAction(event, on: chosen, now: now) != .ended else { return }
        cancelPendingWatch()
        ReminderAlertGate.wait(for: gameID ?? cardID(of: event), asks: true)
        remind(event, on: chosen, card: startCard(gameID), moves: 0)
    }

    /// The card a wait goes by, with its start as the front page has it now.
    private func startCard(_ gameID: String?) -> SportStartCheck.Card? {
        gameID.map { SportStartCheck.Card(id: $0, start: nil).read(in: browse?.sportFront.front) }
    }

    private func remind(_ event: SportEvent, on channel: SportEventChannel, card: SportStartCheck.Card?, moves: Int) {
        whenItStarts(event, on: channel, card: card, moves: moves) { app, event, channel, card in
            guard !SportStartCheck.isWatching(app.shownPlayback?.channel.id, event: event, on: channel, now: Date()) else {
                ReminderAlertGate.answered()
                app.pendingWatchTask = nil
                return
            }
            ReminderAlertGate.shown()
            let asked = WatchReminder(event: event, channel: channel, card: card)
            app.askedWatch = asked
            // The question goes with the airing: Watch could no longer play it.
            app.pendingWatchTask = Task { [weak app] in
                do { try await Task.sleep(for: .seconds(max(0, asked.ends.timeIntervalSinceNow))) } catch { return }
                guard !Task.isCancelled, let app, app.askedWatch == asked else { return }
                ReminderAlertGate.answered()
                app.cancelPendingWatch()
            }
        }
    }

    /// The question's answer. Watch plays the reminder's channel, only while it airs the game (`WatchOn.play`, checked
    /// again just before its resolve); one that no longer does plays nothing and says so. PigTV#652: the game is looked up
    /// again first (the question may have been up a while): moved, it says so and the reminder waits for its new time.
    package func answerWatchReminder(_ asked: WatchReminder, watch: Bool, now: Date = Date()) {
        guard askedWatch == asked else { return }
        cancelPendingWatch()
        ReminderAlertGate.answered()
        guard watch else { return }
        let shown = shownPlayback, page = presenter.generation
        pendingWatchTask = Task { [weak self] in
            guard let (found, card) = await self?.lookAgain(asked.event, on: asked.channel, card: asked.card, now: now) else { return }
            // Cancelled: signed out, in the background, or another watch set. Something else opened meanwhile stays.
            guard !Task.isCancelled, let self else { return }
            self.pendingWatchTask = nil
            guard self.shownPlayback == nil || self.shownPlayback === shown,
                  self.presenter.presented == nil || self.presenter.generation == page else { return }
            guard case .now(let event, let channel) = found, let current = WatchOn.play(event, on: channel, now: now) else {
                var words = PlayerQualityList.notAiring(asked.channel.name)
                if case .off = found { ReminderAlertGate.drop() }
                if case .later(let event, let channel) = found {
                    words = WatchReminder.moved
                    self.remind(event, on: channel, card: card, moves: 1)
                }
                if self.shownPlayback == nil { self.error = words } else { self.playerNotice = words }
                return
            }
            self.playFromOutside(current, channel: channel, withinAiring: true)
        }
    }

    /// #14: a play not started from the page in front: a page may be open when it comes.
    private func playFromOutside(_ event: SportEvent, channel: SportEventChannel, withinAiring: Bool = false) {
        if shownPlayback == nil {
            playOverCovers { $0.playSportEvent(event, channel: channel, withinAiring: withinAiring) }
        } else {
            playSportEvent(event, channel: channel, withinAiring: withinAiring)
        }
    }

    /// Runs `then` at the event's start on the channel, unless cancelled first (`cancelPendingWatch`). PigTV#652: the game is
    /// looked up again then: over, cancelled or postponed, nothing runs; moved later, it waits for that (three times at
    /// most); else `then` gets it as it is now.
    private func whenItStarts(_ event: SportEvent, on channel: SportEventChannel, card: SportStartCheck.Card?, moves: Int = 0,
                              then: @escaping @MainActor (AppModel, SportEvent, SportEventChannel, SportStartCheck.Card?) -> Void) {
        let pending = PendingWatch(eventID: event.id, title: event.title, channelName: channel.name, at: event.start(on: channel))
        pendingWatch = pending
        ReminderAlertGate.due(pending.at)
        pendingWatchTask = Task { [weak self] in
            let wait = max(0, pending.at.timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            // Cancelled as it woke: a newer one for the same game may be waiting, and equal to this one.
            guard !Task.isCancelled, self?.pendingWatch == pending,
                  let (found, card) = await self?.lookAgain(event, on: channel, card: card) else { return }
            guard !Task.isCancelled, let self, self.pendingWatch == pending else { return }
            self.pendingWatch = nil
            switch found {
            case .now(let event, let channel):
                then(self, event, channel, card)
            case .later(let event, let channel) where moves < SportStartCheck.maxMoves:
                self.whenItStarts(event, on: channel, card: card, moves: moves + 1, then: then)
            case .later: // moved too often: it is not waited for again
                ReminderAlertGate.wait(for: nil, asks: false)
                self.pendingWatchTask = nil
            case .off:
                ReminderAlertGate.drop()
                self.pendingWatchTask = nil
            }
        }
    }

    /// How long a reminder waits for the server before it takes the game as it was.
    package static var lookAgainLimit: Duration = .seconds(5)

    /// PigTV#652: the game as the server has it now (`SportStartCheck`): the front page's card, else the C-I events; and the
    /// card as it was read. An answer that fails or is late counts as none.
    private func lookAgain(_ event: SportEvent, on channel: SportEventChannel, card: SportStartCheck.Card?,
                           now: Date? = nil) async -> (SportStartCheck.Found, SportStartCheck.Card?) {
        guard let browse, !browse.isFixture else { return (.now(event, channel), card) }
        let client = browse.client, limit = Self.lookAgainLimit
        let answer = await withTaskGroup(of: (SportFront?, [SportEvent]?)?.self) { group in
            group.addTask {
                if let card, let front: SportFront = try? await client.decodedOffMain("sports/front"), front.game(card.id) != nil {
                    return (front, nil)
                }
                let events: SportEventsResponse? = try? await client.decodedOffMain("sports/events",
                    query: [URLQueryItem(name: "hours", value: String(SportModel.hours))])
                return (nil, events?.events)
            }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let found = SportStartCheck.check(event, on: channel, card: card, front: answer?.0, events: answer?.1, now: now ?? Date())
        return (found, card?.read(in: answer?.0))
    }

    /// Drops a watch or a reminder that is waiting, and a reminder's question on screen.
    package func cancelPendingWatch() {
        pendingWatchTask?.cancel()
        pendingWatchTask = nil
        pendingWatch = nil
        askedWatch = nil
    }

    /// `reportingFailure` false (#54, a refused session's teardown): a release the server did not confirm is not shown.
    /// 1.12.0 Codex V2 (R2 #6): returns whether the server confirmed the release (a switch waiting for it needs to know).
    @discardableResult
    package func endPlayback(_ model: PlaybackModel, reportingFailure: Bool = true) async -> Bool {
        let message = await model.stop()
        if message == nil, closedBeforeHandoff === model { closedBeforeHandoff = nil }
        if currentPlayback === model {
            currentPlayback = nil
            playback = nil
            playbackBusy = false
            playerPresented = false
            forgetPlayLists()
            // #54: decided now, not by the caller: a play of a refused session's teardown never shows its release's failure.
            if let message, reportingFailure, !silencedPlaybacks.contains(where: { $0 === model }) {
                error = message
                shownReleaseAlert = message
            }
        }
        return message == nil
    }

    private func forgetPlayLists() {
        // #13: the next play sets its own list; one that sets none zaps through the guide.
        zapList = []
        sportPlay = nil // #334: and lists channels unless it starts from Sport
        previousContext = nil // 1.10.0: a later play's Last channel tunes the channel alone, as before
    }

    /// C-K: launch, foreground and the end of playback. Never during playback.
    package func checkProviderReminders() async {
        guard loggedIn else { return }
        await providerReminders.check(client: client, playing: { [weak self] in self?.playerPresented ?? true })
    }

    package func background() async {
        // #648: a code on screen stays (it is approved in a browser, often on this very device); an attempt with none yet ends.
        if pairing == nil { cancelPairing() }
        // Returning to the foreground never starts playback by itself.
        cancelPendingWatch()
        ReminderAlertGate.wait(for: nil, asks: false) // the app can't ask now: an alert held back for it shows
        cancelHandoff() // #178: nor does a Top Shelf or timer play that was waiting for pages to close
        #if os(iOS)
        // Picture in Picture keeps playing until its window is closed (which
        // ends the playback). Auto-PiP starts as the app is left, a moment
        // before or after the background phase: wait for it, then decide.
        if let currentPlayback, PictureInPictureState.shared.armed || PictureInPictureState.shared.active {
            if !PictureInPictureState.shared.active { try? await Task.sleep(for: .seconds(1.5)) }
            if PictureInPictureState.shared.active { return }
            if let current = self.currentPlayback, current === currentPlayback { await endPlayback(current) }
            return
        }
        #endif
        if let currentPlayback { await endPlayback(currentPlayback) }
    }

    #if DEBUG
    // Test-only seam (A1.2): production code reaches `client` only through
    // login/restore/pairing, which also validate the server and touch the
    // keychain. Channel-switching tests need a client but not a real server.
    package func configureClientForTesting(_ client: APIClient, browse: BrowseModel? = nil) {
        self.client = client
        if let browse { self.browse = browse }
    }

    // Offline Home fixture (PIGTV_UI_TEST_SCREEN=home): the guide fixture
    // plus favourites, recordings, sport events and logos.
    /// `sportFront`: the server also has the Sport front page (C-R; PIGTV_UI_TEST_SCREEN=front).
    /// `cricket`: and the Cricket page (C-S).
    /// `pageLeagues`, `events`: the C-T leagues and the C-V pages (D-43 sport pages, PIGTV_UI_TEST_PAGES_JSON).
    package func injectHomeFixture(sportFront: Bool = false, cricket: Bool = false, sportFollows: Bool = false,
                           pageLeagues: [String] = [], events: Bool = false) {
        // #377: PIGTV_UI_TEST_GUIDE_FILTER starts the Guide on that filter, stored as a choice would be (a test that
        // chose a category through More left it chosen for the next test).
        if let filter = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GUIDE_FILTER"] {
            UserDefaults.standard.set(filter, forKey: "pigtv.guide.filter")
        }
        let leagues = (try? JSONSerialization.data(withJSONObject: pageLeagues)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let front = (sportFront ? #","sportFront":true,"sportPages":true,"sportPageNfl":true"# : "") + (cricket ? #","sportPageCricket":true"# : "")
            + (sportFollows ? #","sportFollows":true"# : "")
            + (pageLeagues.isEmpty ? "" : #","sportPageLeagues":"# + leagues) + (events ? #","sportPageEvents":true"# : "")
        guard let address = try? ServerAddress("http://127.0.0.1:3000"),
              let info = try? JSONDecoder().decode(ServerInfo.self, from: Data((#"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportsEvents":true,"guideCategories":true"# + front + "}}").utf8)) else { return }
        let client = APIClient(address: address, token: "fixture", info: info, accountID: 1)
        let model = BrowseModel(client: client, accountID: 1)
        model.isFixture = true
        model.fixtureRecordDefaults = RecordPlan.PadDefaults(before: 1, after: 5) // the server's shipped Settings (#358)
        model.guide = GuideFixtures.enlarged(GuideFixtures.channels(logos: true), to: GuideFixtures.requestedCount)
        if GuideFixtures.headingsRequested { model.guide = GuideFixtures.withHeadings(model.guide) } // #372
        // As far as its programmes reach, as the guide's own fixture: a day alone ended Tomorrow's jump at 10 pm today when
        // the test ran between midnight and 2 am (nothing here answers for the next day).
        model.setGuideLoadedUntilForFixture(Date().addingTimeInterval(GuideFixtures.forwardHorizon))
        model.favourites = GuideFixtures.favourites(from: model.guide).map(model.asChannel)
        model.recordings = GuideFixtures.recordings()
        // 1.14.0: PIGTV_UI_TEST_RECORDINGS_JSON (base64, the server's `GET /api/recordings` rows) adds sport recordings
        // (with a `gameId`) for the Sport home's Catch up column.
        if let extra = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_JSON"].flatMap({ Data(base64Encoded: $0) })
            .flatMap({ try? JSONDecoder().decode([Recording].self, from: $0) }) {
            model.recordings += extra
        }
        model.recordingStore.loaded = true // #280: the fixture's answer is in
        model.recordingStore.rulesLoaded = true
        GuideFixtures.preloadLogos()
        let sportFixture: [SportEvent]
        if let countStr = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SPORT_EVENTS"],
           let count = Int(countStr), count > 0 {
            sportFixture = GuideFixtures.largeSportEvents(from: model.guide, count: count)
        } else {
            sportFixture = GuideFixtures.sportEvents(from: model.guide)
        }
        model.sport.setFixture(sportFixture)
        browse = model
        setCategories(GuideFixtures.categories())
        model.guideCategories.isFixture = true
        model.guideCategories.useFixture(GuideFixtures.categories())
        serverInfo = info
        user = GuideFixtures.user()
        // 1.11.0 R9: signed in to the fixture's server, as a real sign-in leaves it (Settings › Account showed a blank
        // server on a simulator that had never signed in: the fixture never set it).
        if serverText.isEmpty { serverText = address.url.absoluteString }
    }

    // Offline player fixture (build 29, PIGTV_UI_TEST_SCREEN=player |
    // player-channels | player-tuning): the Home fixture's guide, playing its
    // third channel with a remembered last channel. `media` (a local movie
    // file) makes it ready at once; without it the player stays on the
    // tuning card (the resolve goes to a non-routable TEST-NET address).
    /// #280 (`PIGTV_UI_TEST_SIGNIN_ERROR=server|password|pairing|saved`): Sign in showing why an attempt did not work, as
    /// the form draws it (the server's address unreachable, a refused password, a pairing code that expired, a refused
    /// saved sign-in with "Try again").
    package func injectSignInError(_ kind: String) {
        func note(_ error: Error, _ step: SignInFailure.Step) {
            noteSignInFailure(error, words: step, retry: step == .saved ? .saved : SignInFailure.retry(after: error, step: step))
        }
        switch kind {
        case "server": note(URLError(.cannotConnectToHost), .server)
        case "password": note(PigTVError.unauthorised, .password)
        case "pairing": note(PigTVError.message("The pairing code expired. Request another code."), .pairing)
        case "saved":
            canRestore = true
            note(PigTVError.unauthorised, .saved)
        default: break
        }
    }

    package func injectPairingReview() {
        pairing = PairStart(code: "PIG482", expiresAt: Date().addingTimeInterval(600).timeIntervalSince1970 * 1000, expiresInSec: 600)
    }

    /// A documentation-only address that never answers (TEST-NET-1): the fixtures' unreachable server.
    nonisolated package static let unreachableFixtureServer = "http://192.0.2.1:3000"

    /// `sportFront` (#334): the server also has the Sport front page, so a play from Sport lists the live games.
    /// `measured` (D-67): every channel carries a measured quality (4K · 50, 1080 · 50, 720 · 25, SD · 25 in turn), the
    /// playing one 4K · 50.
    /// `lastChannel` false (#58, PIGTV_UI_TEST_NO_LAST): no last channel is remembered.
    package func injectPlayerFixture(media: URL?, sportFront: Bool = false, measured: Bool = false, lastChannel: Bool = true) {
        injectHomeFixture(sportFront: sportFront)
        guard let browse, browse.guide.count > 3 else { return }
        if media == nil, let address = try? ServerAddress(Self.unreachableFixtureServer) {
            let client = APIClient(address: address, token: "fixture", info: serverInfo)
            self.client = client
        } else {
            self.client = browse.client
        }
        guard let client else { return }
        let labels: [MeasuredQuality] = [.init(label: .uhd, fps: 50), .init(label: .fhd, fps: 50), .init(label: .hd, fps: 25),
                                         .init(label: .sd, fps: 25)]
        func fixture(_ index: Int) -> Channel {
            var channel = browse.asChannel(browse.guide[index])
            if measured { channel.measured = index == 2 ? labels[0] : labels[index % labels.count] }
            return channel
        }
        zapList = browse.guide.indices.map(fixture)
        let channel = fixture(2)
        previousChannel = lastChannel ? browse.asChannel(browse.guide[0]) : nil
        let model = PlaybackModel(channel: channel, client: client, programmes: browse.guide[2].programmes)
        model.fallbackChannel = { [weak self] side in self?.fallbackChannel(side) } // #348 (PIGTV_UI_TEST_FALLBACK)
        if let media { model.playFixtureMedia(media) }
        currentPlayback = model
        playback = model
        playbackBusy = true
        playerPresented = true
    }

    /// #334 (PIGTV_UI_TEST_SCREEN=player-games): the player over a play from Sport (`playing`, a game of `front`), so its
    /// list shows the live games of `front`; the household shows scores.
    package func injectPlayerGamesFixture(_ front: SportFront, playing: String) {
        guard let browse else { return }
        browse.sportFront.setFixture(front)
        browse.f1Page.setFixture(F1Page(available: false),
                                 preferences: SportPagePreferences(sports: front.sports.map(\.league)))
        sportPlay = SportPlay(eventID: playing)
    }

    // Offline guide fixture for UI iteration (PIGTV_UI_TEST_SCREEN=guide).
    package func injectGuideFixture() {
        // #362: PIGTV_UI_TEST_GUIDE_SHAPE=production is the speed tests' guide; without it nothing below changes.
        if ProductionGuideFixture.requested { injectProductionGuideFixture(); return }
        // 1.4.2: PIGTV_UI_TEST_GUIDE_FILTER here too (the Guide's filter is stored on the simulator: a suite that chose
        // News left the next Guide test on it, and the iPhone's Watch on… test long-pressed a News channel).
        if let filter = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_GUIDE_FILTER"] {
            UserDefaults.standard.set(filter, forKey: "pigtv.guide.filter")
        }
        guard let address = try? ServerAddress("http://127.0.0.1:3000") else { return }
        // #257: PIGTV_UI_TEST_WATCH_ON=1: the server has sport events, and one live event is on the first three channels.
        let watchOn = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_WATCH_ON"] == "1"
        let info = watchOn ? try? JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"3.9.0","build":"0494","apiVersion":1,"features":{"library":true,"sportsEvents":true}}"#.utf8)) : nil
        let client = info.map { APIClient(address: address, token: "fixture", info: $0) } ?? APIClient(address: address, token: "fixture")
        let model = BrowseModel(client: client)
        model.publishesTopShelf = false // #362: the synthetic line-up never reaches the shared Top Shelf snapshot
        model.guide = GuideFixtures.enlarged(GuideFixtures.channels(), to: GuideFixtures.requestedCount)
        // #372: PIGTV_UI_TEST_GUIDE_SHAPE=headings: the same channels with divider channels between them.
        if GuideFixtures.headingsRequested { model.guide = GuideFixtures.withHeadings(model.guide) }
        model.recordingStore.loaded = true // #280: the fixture's (empty) answer is in
        model.recordingStore.rulesLoaded = true
        if watchOn {
            let now = Date()
            let carrying = model.guide.filter { $0.programmes.contains { $0.start <= now && now < $0.end } }.prefix(3)
            if let first = carrying.first, let on = first.programmes.first(where: { $0.start <= now && now < $0.end }) {
                let channels = carrying.map { SportEventChannel(sourceId: $0.sourceId, rawID: $0.rawID, stableId: $0.stableId,
                                                                name: $0.name, quality: .hd) }
                model.sport.setFixture([SportEvent(id: "fixture-live", title: on.title, league: "F1", startTime: on.startTime,
                                                   endTime: on.endTime, channels: Array(channels))])
            }
        }
        model.window = GuideNavigation.rounded(Date()).addingTimeInterval(-GuideNavigation.leadIn)
        // Build 33: the fixture's synthetic programmes reach `forwardHorizon`
        // past now (well past a single loaded day), so the offline "moves
        // right past 24 h" UI test can exercise the grid's actual loaded
        // width without a real server to extend from.
        model.setGuideLoadedUntilForFixture(Date().addingTimeInterval(GuideFixtures.forwardHorizon))
        browse = model
        setCategories(GuideFixtures.categories())
        user = GuideFixtures.user()
    }

    /// #362 (GuideFixturesProduction.swift): 1,250 channels (PIGTV_UI_TEST_CHANNELS), a day of programmes, a logo each
    /// and 40 categories, served by `ProductionGuideServer` through the app's own client. Static: the rows in place as a
    /// finished load leaves them. PIGTV_UI_TEST_GUIDE_PAGED=1: nothing in place; the Guide's own first load pages it in.
    /// A fresh scratch folder per launch for the guide cache and the logos' disk store, so every launch starts cold.
    package func injectProductionGuideFixture() {
        guard let address = try? ServerAddress(ProductionGuideFixture.address) else { return }
        let count = ProductionGuideFixture.channelCount
        ProductionGuideServer.channelCount = count
        ProductionGuideServer.pageDelay = ProductionGuideFixture.pageDelay
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("pigtv-guide-perf-\(UUID().uuidString)", isDirectory: true)
        let client = APIClient(address: address, token: "fixture", session: ProductionGuideFixture.session(),
                               artworkStore: ArtworkDiskStore(directory: scratch.appendingPathComponent("artwork", isDirectory: true)))
        let model = BrowseModel(client: client, guideCacheDirectory: scratch.appendingPathComponent("guide", isDirectory: true))
        model.publishesTopShelf = false // #362: the synthetic line-up never reaches the shared Top Shelf snapshot
        model.recordingStore.loaded = true
        model.recordingStore.rulesLoaded = true
        if !ProductionGuideFixture.paged {
            let window = ProductionGuideFixture.window()
            model.window = window
            model.guide = ProductionGuideFixture.channels(count: count, window: window)
            model.setGuideLoadedUntilForFixture(window.addingTimeInterval(GuideNavigation.loadedDuration))
        }
        UserDefaults.standard.set("all", forKey: "pigtv.guide.filter")
        browse = model
        setCategories(ProductionGuideFixture.categories(count: count))
        user = GuideFixtures.user()
    }
    #endif
}

/// 1.10.0 (Codex): what a channel was playing as: its Sport game and the channel list that went with it.
package struct PlayContext: Equatable {
    package let channelID: String
    package let sportPlay: SportPlay?
    package let zapList: [Channel]
}

/// #334: a live play started from Sport: the event played (its id marks the playing game in the player's list).
nonisolated package struct SportPlay: Equatable, Sendable {
    package let eventID: String
    /// #348: the server's C-I event id of the game (the resolve's `eventId`), nil for a page-built event.
    package var serverEventID: String? = nil
    /// 1.12.0 Codex R2 #5: the game's own airing on each of its feeds (channel id), for a Quality choice
    /// (`AppModel.switchFeed`); empty for a play known only by its event id.
    package var airings: [String: FeedAiring] = [:]
}

/// 1.12.0 Codex R2 #5: when a feed airs its game (C-I's per-channel airing, else the game's).
nonisolated package struct FeedAiring: Equatable, Sendable {
    package let start: Date
    package let end: Date
}

/// An upcoming event the user asked to watch, or be reminded of, when it starts.
nonisolated package struct PendingWatch: Equatable, Sendable {
    package let eventID: String
    package let title: String
    package let channelName: String
    package let at: Date
}

/// PigTV#626: the question a "Remind me" asks at the start: the game, on the channel it was set for.
nonisolated package struct WatchReminder: Equatable, Sendable {
    package let event: SportEvent
    package let channel: SportEventChannel
    /// Its C-R card, to look it up again (PigTV#652).
    package var card: SportStartCheck.Card? = nil
    package var title: String { event.title }
    package var message: String { "Starting now on \(channel.name)" }
    package var ends: Date { event.end(on: channel) }
    package static let watch = "Watch"
    package static let notNow = "Not now"
    package static let moved = "The game now starts later. PigTV will ask you again then."
}

/// What the Offline screen says (review of 205, H1): its title and one line (N11). It retries by itself every 20 s.
nonisolated package struct OfflineNotice: Equatable, Sendable {
    package let title: String
    package let message: String

    package static let unreachableTitle = "Can’t reach PigTV"
    package static let unreachableMessage = "Check that this device is on your home network, or connected to it."
    package static let timedOutMessage = "It didn’t answer in time, so it may be asleep or busy."
    /// The server could not be reached (the fixtures' Offline screen too).
    package static let unreachable = OfflineNotice(title: unreachableTitle, message: unreachableMessage)
    /// The server answered with a server error (5xx): it is up but cannot sign this device in yet. The saved sign-in is
    /// kept and the screen keeps trying; nothing on the sign-in form would help.
    package static let notReady = OfflineNotice(title: "Your server isn’t ready yet",
                                        message: "It may be starting up or updating, and your sign-in is kept.")
    /// #647: something answered at the server's address, and it was not PigTV: often a Wi-Fi's own sign-in page.
    package static let notPigTV = OfflineNotice(title: unreachableTitle,
                                        message: "Something else answered, so this network may need you to sign in to it first.")
}

/// Brand 1.8 §8 and upgrade row 2 (maroge1990/PigTV#280): the splash shows only when there is a sign-in to restore. With
/// no saved sign-in there is nothing to load: the app opens on sign-in, with no splash. With one, the splash plays its
/// whole sequence (#342, about 3.2 s, longer only while the restore still runs) and hands over to Home's header
/// (BrandSplash.swift). Before Apple 206 every launch drew the splash and cross-faded it away.
nonisolated package enum LaunchStep: Equatable, Sendable {
    case splash, firstScreen

    /// `savedSignIn`: nil when it could not be read (the restore then says why, behind the splash).
    package static func opening(hasServerAddress: Bool, savedSignIn: Bool?) -> LaunchStep {
        hasServerAddress && savedSignIn != false ? .splash : .firstScreen
    }

    /// This launch's step, from the saved server address and the Keychain (read synchronously, before the first frame).
    @MainActor package static func current(defaults: UserDefaults = .standard) -> LaunchStep {
        #if DEBUG
        LaunchFixture.applySavedSignIn(defaults: defaults)
        #endif
        guard let text = defaults.string(forKey: "pigtv.server"), !text.isEmpty,
              let address = try? ServerAddress(text) else { return opening(hasServerAddress: false, savedSignIn: false) }
        let saved: Bool?
        do { saved = try KeychainStore().token(for: address) != nil } catch { saved = nil }
        return opening(hasServerAddress: true, savedSignIn: saved)
    }
}

#if DEBUG
/// T3 only, to watch the launch in the simulator: PIGTV_UI_TEST_LAUNCH=saved saves a sign-in to an address that never
/// answers (TEST-NET-1; or PIGTV_UI_TEST_LAUNCH_SERVER, a stub the test runs), =home does the same but the restore lands
/// on the Home fixture after PIGTV_UI_TEST_LAUNCH_DELAY seconds (default 0.5; `restoreLaunchFixture`), =none opens with
/// no saved address, and
/// =clear (a launch that draws nothing) puts back the address there was before and removes the fixture's sign-in.
@MainActor package enum LaunchFixture {
    private static let backupKey = "pigtv.server.beforeLaunchFixture"
    private static let fixtureServerKey = "pigtv.server.launchFixture"

    package static func applySavedSignIn(defaults: UserDefaults) {
        switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LAUNCH"] {
        case "saved", "home":
            // PIGTV_UI_TEST_LAUNCH_SERVER: a stub server the test runs instead (to watch a restore's answers).
            let server = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_LAUNCH_SERVER"] ?? AppModel.unreachableFixtureServer
            guard let address = try? ServerAddress(server) else { return }
            backup(defaults)
            defaults.set(server, forKey: fixtureServerKey)
            defaults.set(server, forKey: "pigtv.server")
            try? KeychainStore().save(token: "fixture", for: address)
        case "none":
            backup(defaults)
            defaults.removeObject(forKey: "pigtv.server")
        default: break
        }
    }

    package static func clear(defaults: UserDefaults = .standard) {
        if let address = try? ServerAddress(AppModel.unreachableFixtureServer) { try? KeychainStore().remove(for: address) }
        if let server = defaults.string(forKey: fixtureServerKey), let address = try? ServerAddress(server) {
            try? KeychainStore().remove(for: address)
        }
        defaults.removeObject(forKey: fixtureServerKey)
        guard let before = defaults.string(forKey: backupKey) else { return }
        if before.isEmpty { defaults.removeObject(forKey: "pigtv.server") } else { defaults.set(before, forKey: "pigtv.server") }
        defaults.removeObject(forKey: backupKey)
    }

    private static func backup(_ defaults: UserDefaults) {
        guard defaults.object(forKey: backupKey) == nil else { return }
        defaults.set(defaults.string(forKey: "pigtv.server") ?? "", forKey: backupKey)
    }
}
#endif
