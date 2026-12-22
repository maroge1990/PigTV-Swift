import SwiftUI
import PigBase
import PigState

/// The Sport tab is the front page, whatever the server's flags say; a server without it gets the page's own
/// error or empty state.
package struct SportsLandingView: View {
  package let app: AppModel
  package let browse: BrowseModel
  package var body: some View {
    SportFrontView(app: app, browse: browse)
  }

    package init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
    }
}
