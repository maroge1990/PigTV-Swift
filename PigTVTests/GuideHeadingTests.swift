import UIKit
import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import PlayerUI
@testable import SearchCore

/// maroge1990/PigTV#372: divider channels (a decorated name, programmes titled with symbols) are drawn as slim section
/// headings in the TV Guide (Mark's option A), never take focus or play, and are left out of every channel list built from
/// the Guide's rows: the grid's layout and focus rules on the real controller, a reload that turns a row into a heading,
/// and the consumers. Only APIs the app had before #372 (so the file runs against the old code and fails there); the rule,
/// the row geometry and the store are in GuideHeadingRuleTests.
@MainActor
final class GuideHeadingTests: XCTestCase {
    private static let hour = 3_600_000.0
    private static let start = (Date().timeIntervalSince1970 * 1000 / (2 * hour)).rounded(.down) * 2 * hour - 2 * hour

    private func programmes(_ titles: [String]) -> [GuideProgramme] {
        titles.enumerated().map { index, title in
            GuideProgramme(title: title, description: nil, startTime: Self.start + Double(index) * 2 * Self.hour,
                           endTime: Self.start + Double(index + 1) * 2 * Self.hour)
        }
    }

    private func channel(_ id: String, _ name: String, _ titles: [String], number: Int? = nil) -> GuideChannel {
        GuideChannel(rawID: id, sourceId: 1, name: name, logo: nil, category: nil, programmes: programmes(titles), number: number)
    }

    private func divider(_ id: String, _ name: String = "### SPORTS ###") -> GuideChannel {
        channel(id, name, Array(repeating: "⬇️⬇️⬇️⬇️⬇️⬇️", count: 4))
    }

    private func ordinary(_ id: String, _ name: String? = nil, number: Int? = nil) -> GuideChannel {
        channel(id, name ?? "Channel \(id)", ["News at Six", "Film: The Long Road", "Late Show", "Weather"], number: number)
    }

    // MARK: The grid

    private func hostGrid(_ rows: [GuideChannel]) -> (GuideGridViewController, UIWindow) {
        let controller = GuideGridViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        controller.applyForTesting(rows: rows, revision: GuideGridRevision(programmes: 1, loadedAt: nil))
        controller.view.layoutIfNeeded()
        return (controller, window)
    }

    /// First row a heading, a heading beside the row with no programmes, two in a row, one last.
    private var headed: [GuideChannel] {
        [divider("h0", "━━ SPORTS ━━"), ordinary("a"), channel("e", "Empty", []), divider("h1", "*** NEWS ***"), ordinary("b"),
         divider("h2", "=== KIDS ==="), divider("h3", "••• JUNIOR •••"), ordinary("c"), divider("h4", "▼▼ RADIO ▼▼")]
    }

    /// #640: a jump's later page fills a row the viewer is on: focus went to the channel's tile.
    func testARowWhoseProgrammesArriveKeepsTheFocusOnAProgramme() {
        let (controller, window) = hostGrid([channel("a", "A", []), ordinary("b")])
        defer { window.isHidden = true }
        XCTAssertEqual(controller.refocusTarget(in: 0, start: -1).item, 1, "the placeholder")
        controller.applyForTesting(rows: [ordinary("a"), ordinary("b")], revision: GuideGridRevision(programmes: 2, loadedAt: nil))
        XCTAssertGreaterThan(controller.refocusTarget(in: 0, start: -1).item, 0)
        XCTAssertEqual(controller.refocusTarget(in: 0, start: nil).item, 0, "the tile stays the tile")
        XCTAssertEqual(controller.refocusTarget(in: 0, start: Date().timeIntervalSince1970 * 1000).item, 0, "a programme that has gone")
    }

    #if os(tvOS)
    /// #642: the grid went back to now after a long watch, but the focus to a programme of hours later, off the screen:
    /// whether the player's close is handled before the move, with it or after it, and when today's rows replace
    /// another day's.
    func testTheFocusGoesToNowWithTheGrid() throws {
        let now = Date()
        let origin = GuideNavigation.rounded(now).addingTimeInterval(-GuideNavigation.leadIn)
        let model = BrowseModel(client: try APIClient(address: ServerAddress("http://tv.local:3000"), token: "t"))
        /// Two-hour programmes from `first` hours after the loaded day begins: the second is on now when it is 0.
        func row(_ first: Double) -> GuideChannel {
            let programmes = (0..<8).map { index in
                let start = origin.timeIntervalSince1970 * 1000 + (first + Double(index) * 2) * Self.hour
                return GuideProgramme(title: "P\(index)", description: nil, startTime: start, endTime: start + 2 * Self.hour)
            }
            return GuideChannel(rawID: "a", sourceId: 1, name: "A", logo: nil, category: nil, programmes: programmes, number: nil)
        }
        func grid(_ rows: [GuideChannel], version: Int = 1, request: GuideGridRequest?, restore: Int) -> GuideGridView {
            GuideGridView(rows: rows, rowsVersion: version, model: model, origin: origin, loadedDuration: 24 * 3600, clock: now,
                          scheduled: [:], recording: [], request: request, resetToken: 0, focusRestoreToken: restore,
                          actions: GuideGridActions(select: { _, _ in }, play: { _ in }, focusChanged: { _, _ in },
                                                    viewportChanged: { _ in }))
        }
        let later = GuideGridRequest(viewport: origin.addingTimeInterval(8 * 3600))
        let back = GuideGridRequest(viewport: GuideNavigation.rounded(now), focus: false)
        /// Focus on the programme eight hours in, as left by the viewer; the steps after it, then the cell focus goes to.
        func after(_ steps: (GuideGridViewController) -> Void) throws -> IndexPath {
            let controller = GuideGridViewController()
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            controller.loadViewIfNeeded()
            controller.view.layoutIfNeeded()
            controller.update(from: grid([row(0)], request: nil, restore: 0))
            controller.update(from: grid([row(0)], request: later, restore: 0))
            XCTAssertEqual(controller.pendingFocusForTesting?.item, 5)
            controller.reportFocusForTesting(section: 0, item: 5)
            steps(controller)
            return try XCTUnwrap(controller.pendingFocusForTesting)
        }
        XCTAssertEqual(try after { $0.update(from: grid([row(0)], request: later, restore: 1)) }.item, 5, "a short break")
        XCTAssertEqual(try after {
            $0.update(from: grid([row(0)], request: later, restore: 1))
            $0.update(from: grid([row(0)], request: back, restore: 1))
        }.item, 2, "the player's close first")
        XCTAssertEqual(try after {
            $0.update(from: grid([row(0)], request: back, restore: 0))
            $0.update(from: grid([row(0)], request: back, restore: 1))
        }.item, 2, "the move first")
        XCTAssertEqual(try after { $0.update(from: grid([row(0)], request: back, restore: 1)) }.item, 2, "together")
        XCTAssertEqual(try after {
            $0.revisionForTesting = GuideGridRevision(programmes: 2, loadedAt: nil)
            $0.update(from: grid([row(8)], version: 2, request: back, restore: 0))
            $0.revisionForTesting = GuideGridRevision(programmes: 3, loadedAt: nil)
            $0.update(from: grid([row(0)], version: 3, request: back, restore: 1))
        }.item, 2, "today's rows after another day's")
        XCTAssertEqual(try after {
            $0.revisionForTesting = GuideGridRevision(programmes: 2, loadedAt: nil)
            $0.update(from: grid([row(49)], version: 2, request: back, restore: 0))
            $0.reportFocusForTesting(section: 0, item: 1)
            $0.revisionForTesting = GuideGridRevision(programmes: 3, loadedAt: nil)
            $0.update(from: grid([row(0)], version: 3, request: back, restore: 1))
        }.item, 2, "today's rows after a day with none of the same programmes")
    }
    #endif

    func testHeadingsAreSlimBandsAcrossTheGridThatNeverTakeFocus() throws {
        let (controller, window) = hostGrid(headed)
        defer { window.isHidden = true }
        let collection = try XCTUnwrap(controller.collectionView)
        let width = collection.bounds.width
        let delegate = try XCTUnwrap(collection.delegate)
        // Round 53: the rows' pitch (84 on the TV, 80 on touch) and half of it for a heading.
        let r = GuideGridMetrics().rowHeight, h = GuideGridMetrics().headingHeight, g = GuideGridMetrics().gap
        XCTAssertEqual(collection.contentSize.height, 4 * r + 5 * h)
        let expectedY: [CGFloat] = [0, h, h + r, h + 2 * r, 2 * h + 2 * r, 2 * h + 3 * r, 3 * h + 3 * r, 4 * h + 3 * r, 4 * h + 4 * r]
        for (section, y) in expectedY.enumerated() {
            let item0 = try XCTUnwrap(collection.layoutAttributesForItem(at: IndexPath(item: 0, section: section)))
            let heading = [0, 3, 5, 6, 8].contains(section)
            XCTAssertEqual(item0.frame.minY, y + g / 2, "row \(section)'s top")
            XCTAssertEqual(item0.frame.height, heading ? h - g : r - g, "row \(section)'s height")
            XCTAssertEqual(collection.numberOfItems(inSection: section) == 1, heading, "row \(section): a heading is its band alone")
            if heading {
                XCTAssertEqual(item0.frame.minX, collection.contentOffset.x + g / 2, "the band starts at the channel column")
                XCTAssertEqual(item0.frame.width, width - g, "and crosses the whole grid")
                // Through the delegate as UIKit asks it (a method the delegate lacks answers UIKit's default, yes).
                let band = IndexPath(item: 0, section: section)
                XCTAssertFalse(delegate.collectionView?(collection, canFocusItemAt: band) ?? true, "row \(section) takes focus")
                XCTAssertFalse(delegate.collectionView?(collection, shouldSelectItemAt: band) ?? true, "row \(section) is selected")
                XCTAssertFalse(delegate.collectionView?(collection, shouldHighlightItemAt: band) ?? true, "row \(section) is pressed")
            } else {
                XCTAssertTrue(delegate.collectionView?(collection, canFocusItemAt: IndexPath(item: 0, section: section)) ?? true)
            }
        }
        // The band is drawn: a heading cell with its label, on screen.
        collection.layoutIfNeeded()
        let band = try XCTUnwrap(collection.cellForItem(at: IndexPath(item: 0, section: 3)))
        XCTAssertEqual(String(describing: type(of: band)), "GuideGridHeadingCell")
        XCTAssertEqual(band.accessibilityLabel, "NEWS", "the label without its decoration")
        // The placeholder beside it stays a full row.
        let placeholder = try XCTUnwrap(collection.layoutAttributesForItem(at: IndexPath(item: 1, section: 2)))
        XCTAssertEqual(placeholder.frame.height, r - g)
    }

    func testAGuideWithoutHeadingsLaysOutExactlyAsBefore() throws {
        let rows = GuideFixtures.channels()
        let (controller, window) = hostGrid(rows)
        defer { window.isHidden = true }
        let collection = try XCTUnwrap(controller.collectionView)
        let layout = try XCTUnwrap(collection.collectionViewLayout as? GuideGridLayout)
        let m = layout.metrics
        XCTAssertEqual(collection.contentSize.height, GuideGridMath.rowMinY(rows.count, metrics: m))
        let all = try XCTUnwrap(layout.layoutAttributesForElements(in: CGRect(origin: .zero, size: collection.contentSize)))
        var checked = 0
        for attributes in all where attributes.representedElementCategory == .cell {
            let path = attributes.indexPath
            let expected: CGRect
            if path.item == 0 {
                expected = GuideGridMath.tileFrame(row: path.section, offsetX: collection.contentOffset.x, metrics: m)
            } else if let programme = GuideGridStore.items(of: rows[path.section]).dropFirst(path.item - 1).first,
                      !GuideGridStore.items(of: rows[path.section]).isEmpty {
                let full = GuideGridMath.programmeFrame(start: programme.start, end: programme.end, row: path.section,
                                                        origin: layout.origin, metrics: m)
                expected = try XCTUnwrap(GuideGridMath.clipped(full, offsetX: collection.contentOffset.x, metrics: m)).frame
            } else {
                let full = GuideGridMath.placeholderFrame(row: path.section, duration: layout.loadedDuration, metrics: m)
                expected = try XCTUnwrap(GuideGridMath.clipped(full, offsetX: collection.contentOffset.x, metrics: m)).frame
            }
            XCTAssertEqual(attributes.frame, expected, "\(path)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, rows.count * 2)
    }

    /// The small first page gives way to the whole guide (or a channel's programmes arrive) and a row above the screen
    /// becomes a heading: the rows on screen stay where they are.
    func testARowTurningIntoAHeadingLeavesTheScreenStill() throws {
        var rows = (0..<40).map { ordinary("c\($0)") }
        rows[2] = channel("d", "### SPORTS ###", []) // no programmes yet: an ordinary row
        let (controller, window) = hostGrid(rows)
        defer { window.isHidden = true }
        let collection = try XCTUnwrap(controller.collectionView)
        let r = GuideGridMetrics().rowHeight, h = GuideGridMetrics().headingHeight, g = GuideGridMetrics().gap
        collection.contentOffset.y = 10 * r // row 10 at the top
        collection.layoutIfNeeded()
        rows[2] = divider("d", "### SPORTS ###")
        controller.applyForTesting(rows: rows, revision: GuideGridRevision(programmes: 2, loadedAt: nil))
        collection.layoutIfNeeded()
        let band = try XCTUnwrap(collection.layoutAttributesForItem(at: IndexPath(item: 0, section: 2)))
        XCTAssertEqual(band.frame.height, h - g, "row 2 is a heading now")
        _ = r
        let tile = try XCTUnwrap(collection.layoutAttributesForItem(at: IndexPath(item: 0, section: 10)))
        XCTAssertEqual(tile.frame.minY - collection.contentOffset.y, g / 2, "row 10 is still at the top of the screen")
    }

    // MARK: The consumers

    private func browse(_ rows: [GuideChannel]) throws -> BrowseModel {
        let model = BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        model.guide = rows
        return model
    }

    func testThePlayersChannelsSkipHeadings() throws {
        let model = try browse([divider("h0"), ordinary("a", "A", number: 1), divider("h1", "━━ NEWS ━━"), ordinary("b", "B", number: 2)])
        let app = AppModel()
        app.configureClientForTesting(model.client, browse: model)
        XCTAssertEqual(app.playerChannels.map(\.name), ["A", "B"], "the player's list without a zap list")
        app.beginPlayback(model.asChannel(model.guide[1]))
        app.zapList = []
        app.zap(1)
        XCTAssertEqual(app.playback?.channel.name, "B", "channel up passes over the heading")
        app.zap(1)
        XCTAssertEqual(app.playback?.channel.name, "A", "and wraps past the heading on the first row")
    }

    func testGoToNumberNeverPlaysAHeading() throws {
        var heading = divider("h0")
        heading.number = 7
        let model = try browse([heading, ordinary("a", "A", number: 8)])
        let app = AppModel()
        app.configureClientForTesting(model.client, browse: model)
        XCTAssertNil(app.channel(number: 7))
        XCTAssertEqual(app.channel(number: 8)?.name, "A")
    }

    func testSearchAndTheTopShelfSkipHeadings() throws {
        let rows = [divider("h0", "### SPORTS ###"), ordinary("a", "Sports One"), ordinary("b", "Film Four")]
        let results = GuideSearch.run("sports", in: rows, now: Date())
        XCTAssertEqual(results.channels.map(\.id), ["1:a"])
        let symbols = GuideSearch.run("⬇️⬇️", in: rows, now: Date())
        XCTAssertTrue(symbols.programmes.isEmpty, "a heading's symbols are not programmes to find")
        let snapshot = try XCTUnwrap(try browse(rows).topShelfSnapshot(now: Date()))
        XCTAssertEqual(snapshot.channels.map(\.name), ["Sports One", "Film Four"])
    }
}
