import XCTest
@testable import PigBase
@testable import PigState

/// PigTV#623: a failure that comes after its page has gone is said over whatever is on screen, once no pop-up is open,
/// and only in the session it happened in. Before, it was dropped without a word.
@MainActor
final class AppNoticeTests: XCTestCase {
    private func app() throws -> (AppModel, BrowseModel) {
        let client = APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t")
        let app = AppModel()
        let browse = BrowseModel(client: client)
        app.configureClientForTesting(client, browse: browse)
        return (app, browse)
    }

    private func recording() throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":1,"title":"Show","status":"completed"}"#.utf8))
    }

    func testItWaitsForThePopUpThenShowsUntilOK() throws {
        let (app, browse) = try app()
        app.presenter.present(.recording(try recording()))
        app.say("Not set to record", "Swans v Cats.", for: browse)
        XCTAssertEqual(app.notices, [], "never over the pop-up the viewer opened")
        XCTAssertNotNil(app.presenter.presented, "which stays")
        app.presenter.hostSet(nil)
        app.presenter.didDismiss()
        XCTAssertEqual(app.notices.map(\.message), ["Swans v Cats."])
        app.say("Not set to record", "Swans v Cats.", for: browse)
        app.say("Not set to record", "Lions v Hawks.", for: browse)
        XCTAssertEqual(app.notices.map(\.message), ["Swans v Cats.", "Lions v Hawks."], "each once, in turn")
        app.dismissNotice(try XCTUnwrap(app.notices.first))
        XCTAssertEqual(app.notices.map(\.message), ["Lions v Hawks."])
    }

    func testWhatNoLongerHoldsIsNotSaid() throws {
        let (app, browse) = try app()
        var recorded = false
        app.presenter.present(.recording(try recording()))
        app.say("Not set to record", "Swans v Cats.", for: browse, unless: { recorded })
        recorded = true // the viewer set it again in the pop-up
        app.presenter.hostSet(nil)
        app.presenter.didDismiss()
        XCTAssertEqual(app.notices, [])
    }

    func testAnotherSessionHearsNothing() throws {
        let (app, browse) = try app()
        app.say("Not set to record", "Swans v Cats.", for: BrowseModel(client: browse.client))
        XCTAssertEqual(app.notices, [], "not this session's")
        browse.retirePrivateCaches()
        app.say("Not set to record", "Swans v Cats.", for: browse)
        XCTAssertEqual(app.notices, [], "signed out")
    }
}
