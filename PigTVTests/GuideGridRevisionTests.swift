import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState

/// #367 (review): a large guide's rows are filtered off the main actor, so the grid can be given rows from before a page
/// when the model already counts it. Their lists are kept under the guide they came from: under the model's own count they
/// stayed for the newer rows, whose channels then showed no programmes, and a later correction changed a row's cells untold.
@MainActor
final class GuideGridRevisionTests: XCTestCase {
    func testOlderRowsNeverLeaveTheirListsForNewerOnes() throws {
        let controller = GuideGridViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        let model = BrowseModel(client: try APIClient(address: ServerAddress("http://tv.local:3000"), token: "t"))
        let now = Date()
        let origin = GuideNavigation.rounded(now).addingTimeInterval(-GuideNavigation.leadIn)
        func row(_ id: String, _ count: Int) -> GuideChannel {
            GuideChannel(rawID: id, sourceId: 1, name: "Channel \(id)", logo: nil, category: nil, programmes: (0..<count).map { index in
                let start = GuideNavigation.rounded(now).timeIntervalSince1970 * 1000 + Double(index) * 1_800_000
                return GuideProgramme(title: "P\(index)", description: nil, startTime: start, endTime: start + 1_800_000)
            })
        }
        func give(_ rows: [GuideChannel], version: Int, guide: Int) {
            controller.update(from: GuideGridView(
                rows: rows, rowsVersion: version, rowsRevision: GuideGridRevision(programmes: guide, loadedAt: nil), model: model, origin: origin,
                loadedDuration: 24 * 3600, clock: now, scheduled: [:], recording: [], request: nil, resetToken: 0,
                actions: GuideGridActions(select: { _, _ in }, play: { _ in }, focusChanged: { _, _ in }, viewportChanged: { _ in })))
            controller.view.layoutIfNeeded()
        }
        let grid = try XCTUnwrap(controller.collectionView)
        func cells() -> [Int] { (0..<grid.numberOfSections).map { grid.numberOfItems(inSection: $0) } }
        give([row("a", 0), row("b", 0), row("c", 2)], version: 1, guide: 1) // a and b still to come
        XCTAssertEqual(cells(), [2, 2, 3])
        give([row("a", 3), row("b", 4), row("c", 2)], version: 2, guide: 2)
        XCTAssertEqual(cells(), [4, 5, 3])
        give([row("a", 5), row("b", 4), row("c", 2)], version: 3, guide: 3)
        XCTAssertEqual(cells(), [6, 5, 3])
    }
}
