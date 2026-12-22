import SwiftUI

// D-66 (#57): Search from any tab. Every page header (PigPageHeader) carries a magnifier that opens the same Search page
// (GuideSearchPage) through the app's presentation layer, above every tab. The page has its own
// stack, so a result's programme or channel page is pushed on it and Back returns to the results. The TV Guide keeps its own Search (its tools
// and header), pushed on its own stack. Touch only (Codex R1 #9; the Apple TV has none since 1.12.0 item 11): the day and
// hour panel sits beside Search, and its button closes the page and moves the Guide there (the presenter's pending time).

private struct PigOpenSearchKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    /// What the page header's magnifier does: opens Search. Set at the tab container (LibraryView) once signed in; nil
    /// hides the magnifier (before sign-in, and on the TV Guide, whose Search is in its own tools).
    package var pigOpenSearch: (@MainActor () -> Void)? {
        get { self[PigOpenSearchKey.self] }
        set { self[PigOpenSearchKey.self] = newValue }
    }
}

/// The page header's magnifier: an icon, "Search" to VoiceOver. Nothing when there is no Search to open.
package struct PigHeaderSearchButton: View {
    @Environment(\.pigOpenSearch) private var openSearch

    package var body: some View {
        if let openSearch {
            Button { openSearch() } label: {
                Label("Search", systemImage: "magnifyingglass").labelStyle(.iconOnly)
            }
            .pigSecondaryButton()
            .accessibilityIdentifier("page.header.search")
        }
    }

    package init() {}
}
