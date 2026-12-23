import SwiftUI

// D-66 (#57): Search from every page. The iPhone's page header (PigPageHeader) carries a magnifier that opens Search over
// the tabs (`LibraryView`); on the iPad and the Apple TV Search is a tab.

private struct PigOpenSearchKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    /// What the page header's magnifier does: opens Search. Set at the tab container (LibraryView) once signed in; nil
    /// hides the magnifier (before sign-in).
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
}
