import SwiftUI
import PigBase
import PigState
import PlayerUI
import SportCore

// C-R (#21, D-39): the Sport tab: `SportHomePage` on every device (Mark, 22 Dec 2026: no device has sport pages). Every
// play started here is recorded with origin "sport-front".

struct SportFrontView: View {
    static let origin = "sport-front"
    let app: AppModel
    let browse: BrowseModel

    var body: some View {
        NavigationStack {
            SportHomePage(app: app, browse: browse)
                .pigTabRootBackdrop() // A19: the canvas is pinned behind the tabs on the TV
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
        }
        #if os(iOS)
        // 1.8.0 (A3, Mark 14 Dec: Sport screens only): no header row on the iPad; the pig sits on the tab line, top-left.
        .overlay(alignment: .topLeading) { if PadIdiom.isPad { SportPadPig() } }
        #endif
        // The event page and channel picker belong to the screen (SportPresenter), with the plays' origin.
        .sportPages(app: app, browse: browse, clock: Date(), origin: Self.origin)
    }
}
