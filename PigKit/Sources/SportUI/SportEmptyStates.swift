import SwiftUI
import PigBase
import PigState

// #280 (E1): what the Sport pages draw with nothing to show.

/// #280 (E1): nothing followed. With per-account follows (C-U) "Choose your sport" opens Settings › Sport; an older
/// server keeps follows in the web app, so the page says where and has no button. Every device's Sport pages draw it.
struct SportFollowEmpty: View {
    let app: AppModel
    let settings: Bool
    var title = PageWords.followTitle
    var identifier = "sport.front.empty"

    var body: some View {
        PigEmptyState(title: title, text: PageWords.followText(settings: settings),
                      action: settings ? PigStateAction(label: PageWords.followAction) { app.openSettings(.sport) } : nil,
                      identifier: identifier)
    }
}

#if os(iOS)
/// #280 (E1): a league's page with nothing to show: its one action is Open the TV Guide. It is the screen's rose button.
struct SportLeagueEmpty: View {
    let app: AppModel
    let title: String
    let text: String
    let identifier: String

    var body: some View {
        PigEmptyState(title: title, text: text,
                      action: PigStateAction(label: PageWords.openGuide, prominent: true) { app.requestedTab = "guide" },
                      identifier: identifier)
    }
}
#endif
