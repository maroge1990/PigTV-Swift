import SwiftUI
import Combine

// iPhone/iPad full-screen playback support: forced landscape on iPhone and
// Picture in Picture state. Nothing here exists on tvOS.

#if os(iOS)
import AVKit

/// The orientations the app allows right now (`policy`). An iPad: everything. An iPhone (Mark, TestFlight 504): portrait,
/// except the full-screen player (landscape only) and the TV Guide tab (it may turn). The Info.plist's iPhone keys keep
/// landscape listed so those two can turn; this mask narrows it everywhere else.
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = launchMask
    static var defaultMask: UIInterfaceOrientationMask { policy(phone: isPhone, player: false, guide: false) }
    /// The mask at launch. A UI test that opens straight into a player (`PIGTV_UI_TEST_SCREEN` player…, recording-…)
    /// launches as a player is shown, in landscape: a portrait launch turned by the player reports its elements' frames
    /// in the portrait space (TouchPlayerButtonsUITests), unlike any viewer's phone, which turns as the player opens.
    private static var launchMask: UIInterfaceOrientationMask {
        #if DEBUG
        let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? ""
        if screen.hasPrefix("player") || screen.hasPrefix("recording-") { return policy(phone: isPhone, player: true, guide: false) }
        #endif
        return defaultMask
    }
    static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    /// The TV Guide tab is the one showing (`LibraryView`).
    private static var guideShowing = false
    /// A full-screen player is up (`forcesLandscapeOnPhone`).
    private static var playerShowing = false

    /// The orientations allowed. Pure (tests `OrientationLockTests`).
    nonisolated static func policy(phone: Bool, player: Bool, guide: Bool) -> UIInterfaceOrientationMask {
        guard phone else { return .all }
        if player { return .landscape }
        return guide ? .allButUpsideDown : .portrait
    }

    /// A player went full screen: turn the phone to landscape however it is held.
    static func landscape() {
        guard isPhone else { return }
        playerShowing = true
        mask = policy(phone: true, player: true, guide: guideShowing)
        apply(.landscape)
    }

    /// The player closed: back to what the page under it allows. On the TV Guide a phone held sideways stays
    /// sideways; anywhere else it turns back to portrait.
    static func release() {
        guard isPhone else { return }
        playerShowing = false
        update()
    }

    /// The TV Guide tab came into view or went out of it.
    static func guide(showing: Bool) {
        guard isPhone, showing != guideShowing else { return }
        guideShowing = showing
        // Under a full-screen player the player's landscape stands; its release applies the guide's mask.
        guard !playerShowing else { return }
        update()
    }

    /// Applies the policy: portrait only turns a sideways phone upright; the guide's mask leaves a phone held sideways
    /// sideways and turns one held upright back to portrait (after the player's forced landscape).
    private static func update() {
        mask = policy(phone: true, player: playerShowing, guide: guideShowing)
        apply(UIDevice.current.orientation.isLandscape ? mask : .portrait)
    }

    private static func apply(_ target: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        // #336: not a closure written here: under the target's default MainActor isolation `{ _ in }` would be
        // main-actor isolated, and UIKit calls the error handler on a background queue, which traps
        // (_dispatch_assert_queue_fail). A nonisolated function has no isolation to check.
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target), errorHandler: geometryUpdateFailed)
    }

    /// #336: the geometry request's error handler. UIKit may call it on any queue, so it is nonisolated and touches no
    /// UI state: a refused rotation leaves the phone as it is held, which is all that can be done.
    nonisolated static func geometryUpdateFailed(_ error: Error) {}
}

final class PigTVAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Picture in Picture reads as unsupported until the audio session's
        // category is playback, and NativePlayer sets PiP up when its view is
        // made - before playback would set the category. Setting the category
        // (not activating the session) leaves other apps' audio alone.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // Offline downloads: reconnect the background session, so a download that went on while the app was not running
        // reports in (and one that finished is moved into place).
        RecordingDownloads.shared.activate()
        return true
    }

    /// Offline downloads: iOS woke (or relaunched) the app because the downloads session has news; the session's delegate
    /// calls `completionHandler` once it has handled it all.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == RecordingDownloads.sessionIdentifier else { return completionHandler() }
        RecordingDownloads.shared.activate()
        RecordingDownloads.shared.handleBackgroundEvents(completionHandler)
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

/// Whether a Picture in Picture window is up (or about to be), so leaving the
/// app does not end the playback behind it.
@MainActor
final class PictureInPictureState {
    static let shared = PictureInPictureState()
    private(set) var active = false
    /// Auto-PiP is armed while a player is on screen and playing video.
    var armed = false
    func set(active: Bool) { self.active = active }
}

/// Start Picture in Picture from PigTV's own controls (AVPlayerViewController
/// has no API for it, so the live picture is an AVPlayerLayer view).
@MainActor
final class PiPHandle: ObservableObject {
    /// Asked each time: it reads false until the audio session category is
    /// playback (set at launch, see PigTVAppDelegate). The iPhone simulator
    /// always reports false; the iPad simulator and devices report true.
    var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    var controller: AVPictureInPictureController?
    func start() { controller?.startPictureInPicture() }
}
#endif

extension View {
    /// iPhone only: full-screen playback is landscape. Nothing on iPad or tvOS.
    @ViewBuilder
    func forcesLandscapeOnPhone() -> some View {
        #if os(iOS)
        onAppear { OrientationLock.landscape() }
            .onDisappear { OrientationLock.release() }
        #else
        self
        #endif
    }
}
