import XCTest
@testable import PigBase

/// Mac gate (1.18.1, Codex check of 660): focus after the Undo toast ends goes back only for the page's own toast, only
/// when its Undo still had focus, and only to an item still shown.
final class FocusAfterToastTests: XCTestCase {
    private let toast = UUID()
    private var saved: FocusAfterToast.Saved {
        .init(toast: toast, removed: "s:2", target: "s:3", order: ["s:1", "s:2", "s:3", "s:4"])
    }

    func testTheToastsEndPutsFocusOnTheNeighbour() {
        XCTAssertEqual(FocusAfterToast.target(saved, toast: toast, undone: false, hadFocus: true, shown: ["s:1", "s:3", "s:4"]), "s:3")
    }

    func testUndoPutsFocusOnTheItemItBroughtBack() {
        XCTAssertEqual(FocusAfterToast.target(saved, toast: toast, undone: true, hadFocus: true, shown: ["s:1", "s:2", "s:3", "s:4"]), "s:2")
    }

    func testAViewerWhoMovedOnKeepsTheirFocus() {
        XCTAssertNil(FocusAfterToast.target(saved, toast: toast, undone: false, hadFocus: false, shown: ["s:1", "s:3"]))
    }

    func testAnotherToastsEndChangesNothing() {
        XCTAssertNil(FocusAfterToast.target(saved, toast: UUID(), undone: false, hadFocus: true, shown: ["s:1", "s:3"]))
        XCTAssertNil(FocusAfterToast.target(nil, toast: toast, undone: false, hadFocus: true, shown: ["s:1"]))
    }

    /// Codex check of 661: Undo whose item stays hidden goes to the saved neighbour before any other; and the last item
    /// removed (no neighbour) is still focused when Undo brings it back.
    func testUndoFallsBackToTheNeighbourThenTheLastItemComesBack() {
        XCTAssertEqual(FocusAfterToast.target(saved, toast: toast, undone: true, hadFocus: true, shown: ["s:1", "s:3", "s:4"]), "s:3")
        let only = FocusAfterToast.Saved(toast: toast, removed: "r:8", target: nil, order: ["r:8"])
        XCTAssertEqual(FocusAfterToast.target(only, toast: toast, undone: true, hadFocus: true, shown: ["r:8"]), "r:8")
    }

    func testANeighbourGoneMeanwhileGivesTheNearestStillShown() {
        XCTAssertEqual(FocusAfterToast.target(saved, toast: toast, undone: false, hadFocus: true, shown: ["s:1", "s:4"]), "s:4")
        XCTAssertEqual(FocusAfterToast.target(saved, toast: toast, undone: false, hadFocus: true, shown: ["s:1"]), "s:1")
        XCTAssertNil(FocusAfterToast.target(saved, toast: toast, undone: false, hadFocus: true, shown: []))
    }
}
