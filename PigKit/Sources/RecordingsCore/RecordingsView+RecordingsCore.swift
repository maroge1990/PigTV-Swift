import Combine
import SwiftUI
import PigBase
import SportCore

/// 1.12.0 (fix 4): the Recordings tab's way back to its home page, as `SportNavigation.showFront()` is Sport's. The page's path and
/// filter are its own @State (they survived a tab switch), so the tab bar (`LibraryView.tabSelected`) bumps a counter and
/// the page, which observes it, resets itself. A counter, not a flag: a second request while on the home page still fires.
@MainActor
final package class RecordingsNavigation: ObservableObject {
    @Published private(set) package var homeRequests = 0
    package func showHome() { homeRequests += 1 }
    /// 1.17.0 (Mock 16, brief default): Recorded's filter lasts for the app's session (a relaunch resets it); the tab's
    /// home request keeps it.
    @Published package var recordedFilter = RecordedRules.Filter()
    /// 1.18.0 (item 5): the section the strip has chosen (Recorded, Scheduled, Recurring) on the Apple TV and iPad; the
    /// tab's home request goes back to Recorded.
    @Published package var section: RecordedRules.Section = RecordingsNavigation.initialSection

    /// The offline fixture can open on Scheduled or Recurring (PIGTV_UI_TEST_RECORDINGS_SECTION, DEBUG only).
    private static var initialSection: RecordedRules.Section {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_SECTION"],
           let section = RecordedRules.Section(rawValue: value) { return section }
        #endif
        return .recorded
    }

    package init() {}
}
