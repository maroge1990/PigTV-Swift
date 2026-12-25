import PigBase
import PigState
import SportCore
import SwiftUI

extension View {
    /// PigTV#626: a "Remind me" whose game is starting asks here, over whatever is on screen; PigTV#623: and the app
    /// says here what failed after its page had gone (`AppModel.say`).
    func watchReminderAlert(_ app: AppModel) -> some View {
        background(WatchReminderLayer(app: app).accessibilityHidden(true))
    }
}

/// What the window shows: the question first (it is about now), else the oldest notice.
private enum ShownAlert: Equatable {
    case question(WatchReminder)
    case notice(AppNotice)

    @MainActor init?(_ app: AppModel) {
        if let asked = app.askedWatch { self = .question(asked) } else if let notice = app.notices.first { self = .notice(notice) } else { return nil }
    }
}

/// Reads the question by itself, so asking redraws nothing else.
private struct WatchReminderLayer: View {
    let app: AppModel
    var body: some View { WatchReminderAlert(app: app, shown: ShownAlert(app)) }
}

/// The question, the system's own alert in a window of its own: a page's `.alert` cannot show over a page, a pop-up or a
/// player presented above it, and one in each of those would compete with their own (a recording that needs the stream
/// asks at the same moment, a game's start). Closed by an answer, or when `shown` changes (the airing ended, the app left).
private struct WatchReminderAlert: UIViewRepresentable {
    let app: AppModel
    let shown: ShownAlert?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SceneView {
        let view = SceneView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SceneView, context: Context) {
        let coordinator = context.coordinator, app = app
        view.attached = { [weak view] in if let view { coordinator.show(ShownAlert(app), app: app, over: view) } }
        // Not during the view update: a window's presentation runs layout. Read again then: it may have gone meanwhile.
        Task { [weak view] in if let view { coordinator.show(ShownAlert(app), app: app, over: view) } }
    }

    static func dismantleUIView(_ view: SceneView, coordinator: Coordinator) {
        view.attached = nil
        coordinator.end()
    }

    /// Remembers its window: a full-screen cover takes the page under it out of the window.
    final class SceneView: UIView {
        private(set) weak var lastWindow: UIWindow?
        var attached: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, window !== lastWindow else { return }
            lastWindow = window
            Task { [weak self] in self?.attached?() }
        }
    }

    @MainActor final class Coordinator {
        private var shown: ShownAlert?
        private var window: UIWindow?
        private weak var under: UIWindow?
        private var ended = false

        func show(_ next: ShownAlert?, app: AppModel, over view: SceneView) {
            guard !ended, next != shown else { return }
            close()
            guard let next, let under = view.lastWindow, let scene = under.windowScene else { return }
            shown = next
            self.under = under
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert
            window.backgroundColor = .clear
            window.overrideUserInterfaceStyle = under.traitCollection.userInterfaceStyle
            window.tintColor = UIColor(named: "AccentColor")
            window.rootViewController = UIViewController()
            self.window = window
            let alert = switch next {
            case .question(let asked): question(asked, app: app)
            case .notice(let notice): self.notice(notice, app: app)
            }
            window.makeKeyAndVisible()
            window.rootViewController?.present(alert, animated: true)
        }

        private func notice(_ notice: AppNotice, app: AppModel) -> UIAlertController {
            let alert = UIAlertController(title: notice.title, message: notice.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
                self?.close()
                app.dismissNotice(notice)
            })
            return alert
        }

        private func question(_ asked: WatchReminder, app: AppModel) -> UIAlertController {
            let alert = UIAlertController(title: asked.title, message: asked.message, preferredStyle: .alert)
            let watch = UIAlertAction(title: WatchReminder.watch, style: .default) { [weak self] _ in
                self?.close()
                app.answerWatchReminder(asked, watch: true)
            }
            alert.addAction(watch)
            alert.addAction(UIAlertAction(title: WatchReminder.notNow, style: .cancel) { [weak self] _ in
                self?.close()
                app.answerWatchReminder(asked, watch: false)
            })
            alert.preferredAction = watch
            return alert
        }

        /// The view has gone: nothing asked later shows from it.
        func end() {
            ended = true
            close()
        }

        /// Takes the question off the screen and gives the keys (the Apple TV's focus) back to the app's window.
        func close() {
            shown = nil
            guard let window else { return }
            self.window = nil
            let hadKeys = window.isKeyWindow
            window.isHidden = true
            window.windowScene = nil
            if hadKeys { under?.makeKey() }
        }
    }
}

#if DEBUG
/// PIGTV_UI_TEST_REMIND=<seconds>: a "Remind me" set on a game that starts then, on the guide's fourth channel.
enum WatchReminderFixture {
    static func start(_ app: AppModel) {
        guard let seconds = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_REMIND"].flatMap(Double.init),
              let row = app.browse.flatMap({ $0.guide.count > 3 ? $0.guide[3] : nil }) else { return }
        let start = (Date().timeIntervalSince1970 + seconds) * 1000
        // PIGTV_UI_TEST_REMIND_OVER=recording: with a recording's player open, as the app presents it.
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_REMIND_OVER"] == "recording",
           let recording = app.browse?.recordings.first(where: { $0.status == "completed" }) {
            app.presenter.present(.recordingPlayer(recording))
        }
        app.remindWhenStarts(SportEvent(id: "reminder", title: "Packers v Bears", league: "NFL", startTime: start,
                                        endTime: start + 3 * 3_600_000,
                                        channels: [SportEventChannel(sourceId: row.sourceId, rawID: row.rawID, name: row.name)]))
    }
}
#endif
