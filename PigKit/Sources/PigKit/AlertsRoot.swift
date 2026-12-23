import SwiftUI
import PigState

/// C-AD: what the app's root does for alerts.
struct AlertsRoot: ViewModifier {
    let model: AppModel
    @Binding var links: LinkGate
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            // At each sign-in this device registers again (if its alerts are on) and reads the account's switches.
            .task(id: model.browse.map(ObjectIdentifier.init)) {
                guard let client = model.alertsClient, let user = model.user?.username else { return }
                await AlertCenter.shared.signedIn(client, user: user)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await AlertCenter.shared.refresh() } }
            }
            // A tapped alert goes the way a link does (`LinkGate`).
            .onChange(of: AlertCenter.shared.pendingTap, initial: true) {
                if let tap = AlertCenter.shared.takeTap() { links.receive(tap.url, into: model) }
            }
    }
}
