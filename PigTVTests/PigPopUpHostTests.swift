import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsCore
@testable import SportUI

/// 1.11.1 (item 13): the iPad's pop-up host keeps one pop-up, closes it from wherever its open has got to, hands its
/// site's binding back, runs its `onDismiss` once its close has finished, and opens a second only after the first has
/// gone. On 1.11.0 there was no host (every pop-up was its own cover or sheet), so this file did not build.
@MainActor
final class PigPopUpHostTests: XCTestCase {
    /// A host whose closes finish at the next turn of the main actor.
    private func host(hold: Double? = nil) -> PigPopUpHost {
        let host = PigPopUpHost(hold: hold)
        host.sleep = { _ in }
        return host
    }

    /// Lets the host's close (and open) timers run.
    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    private func present(_ host: PigPopUpHost, owner: UUID, key: String, log: @escaping (String) -> Void) {
        host.present(owner: owner, key: AnyHashable(key), content: AnyView(Text(key)), environment: EnvironmentValues(),
                     close: { log("close \(key)") }, onDismiss: { log("dismissed \(key)") })
    }

    func testAPopUpOpensFromItsStartOnceDrawnAndBlocksThePage() throws {
        let host = host()
        var log: [String] = []
        present(host, owner: UUID(), key: "card") { log.append($0) }
        let entry = try XCTUnwrap(host.entry)
        XCTAssertEqual(host.stage, .before, "drawn first at the start values (94 %, transparent, no blur)")
        XCTAssertTrue(host.blocksPage, "the backdrop takes the touches and the page is hidden from VoiceOver")
        host.appeared(entry.token.id)
        XCTAssertEqual(host.stage, .open)
        XCTAssertEqual(log, [])
    }

    func testATapOutsideDuringTheOpenClosesFromWhereItIsAndHandsTheBindingBack() async throws {
        let host = host()
        var log: [String] = []
        present(host, owner: UUID(), key: "card") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        host.requestClose()
        XCTAssertEqual(host.stage, .after, "closing from the open's present values (SwiftUI retargets)")
        XCTAssertFalse(host.blocksPage, "touches reach the page from the moment the close starts")
        XCTAssertEqual(log, ["close card"], "its site's binding is set back")
        XCTAssertNotNil(host.entry, "still drawn while it closes")
        await settle()
        XCTAssertNil(host.entry)
        XCTAssertEqual(log, ["close card", "dismissed card"], "onDismiss once the close has finished")
    }

    func testWhileItSavesATapOutsideLeavesItUp() throws {
        let host = host()
        var log: [String] = []
        present(host, owner: UUID(), key: "record") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        host.dismissDisabled = true
        host.requestClose()
        XCTAssertEqual(host.stage, .open)
        XCTAssertEqual(log, [])
    }

    func testASecondPopUpClosesTheFirstThenOpensNeverStacked() async throws {
        let host = host()
        var log: [String] = []
        present(host, owner: UUID(), key: "programme") { log.append($0) }
        let first = try XCTUnwrap(host.entry)
        host.appeared(first.token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        XCTAssertTrue(host.entry === first, "the first stays until its close has finished")
        XCTAssertEqual(host.stage, .after)
        XCTAssertEqual(log, ["close programme"])
        await settle()
        let second = try XCTUnwrap(host.entry)
        XCTAssertEqual(second.key, AnyHashable("record"))
        XCTAssertEqual(host.stage, .before, "the second opens from its own start")
        XCTAssertEqual(log, ["close programme", "dismissed programme"])
    }

    // MARK: A pop-up over a full list (#452, 1.20.1)

    private func presentList(_ host: PigPopUpHost, owner: UUID, key: String = "comingUp", log: @escaping (String) -> Void) {
        host.present(owner: owner, key: AnyHashable(key), content: AnyView(Text(key)), environment: EnvironmentValues(),
                     close: { log("close \(key)") }, onDismiss: { log("dismissed \(key)") }, staysUnder: true)
    }

    /// #452: Record from a Coming up row opens over the list, which stays up under it (never closed, its view kept: the
    /// same entry); closing Record (a tap outside, Escape) leaves the list up again, open, unchanged. Fails on 1.20.0:
    /// one slot, so Record closed the list first (`close comingUp`) and the list was gone once Record had closed.
    func testRecordFromAListOpensOverItAndTheListStaysUp() async throws {
        let host = host()
        var log: [String] = []
        presentList(host, owner: UUID()) { log.append($0) }
        let list = try XCTUnwrap(host.entry)
        host.appeared(list.token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        let record = try XCTUnwrap(host.entry)
        XCTAssertEqual(record.key, AnyHashable("record"), "Record opens at once, over the list")
        XCTAssertTrue(host.under === list, "the list stays, under it")
        XCTAssertEqual(host.stack.map(\.key), [AnyHashable("comingUp"), AnyHashable("record")])
        XCTAssertEqual(host.stage, .before, "Record opens from its own start")
        XCTAssertEqual(host.backdropStage, .open, "the page stays blurred under both")
        XCTAssertEqual(log, [], "the list was not closed")
        host.appeared(record.token.id)
        host.requestClose()
        XCTAssertEqual(log, ["close record"], "a tap outside closes Record only")
        XCTAssertTrue(host.blocksPage, "the list still covers the page while Record closes")
        await settle()
        XCTAssertTrue(host.entry === list, "the list is up again, the same one")
        XCTAssertNil(host.under)
        XCTAssertEqual(host.stage, .open, "open as it was, no second opening")
        XCTAssertEqual(log, ["close record", "dismissed record"])
    }

    /// #452: the list's own site letting it go (its page refreshed to nothing, an outside play) closes Record first, its
    /// binding told, then the list; both dismissals run once.
    func testTheListGoingClosesWhatIsOverItThenTheList() async throws {
        let host = host()
        let listOwner = UUID()
        var log: [String] = []
        presentList(host, owner: listOwner) { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        host.dismiss(owner: listOwner)
        XCTAssertEqual(log, ["close record"])
        await settle()
        XCTAssertNil(host.entry, "both gone")
        XCTAssertNil(host.under)
        XCTAssertEqual(log, ["close record", "dismissed record", "dismissed comingUp"])
    }

    /// #452 (Codex R2, high): a refresh leaves All live games with no game while Record is up over it, saving. The list's
    /// site no longer lets it go then (`SportListAutoClose`): Record stays up with its saving guard, the list stays under
    /// it (empty), and once Record has closed the list closes too. A second time games came back before Record closed:
    /// the list stays. Fails on 749: the refresh set the list's binding back at once, so the flow closed Record first,
    /// its binding told (`close record` with the save still running), past `dismissDisabled`.
    func testAListEmptiedUnderRecordStaysUntilRecordHasClosed() async throws {
        let host = host()
        let listOwner = UUID()
        var log: [String] = []
        presentList(host, owner: listOwner, key: "live") { log.append($0) }
        let list = try XCTUnwrap(host.entry)
        host.appeared(list.token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        let record = try XCTUnwrap(host.entry)
        host.appeared(record.token.id)
        host.dismissDisabled = true // Record is saving
        var rule = SportListAutoClose()

        // The refresh empties the list with Record over it: nothing closes.
        if rule.refreshCloses(covered: true) { host.dismiss(owner: listOwner) }
        XCTAssertTrue(rule.waiting)
        XCTAssertEqual(log, [], "Record stays up while it saves, and the list under it")
        XCTAssertTrue(host.entry === record)
        XCTAssertTrue(host.under === list)
        host.requestClose()
        XCTAssertTrue(host.entry === record, "its saving guard still holds")

        // The save ends and Record closes: the list is up again, then closes as it is still empty.
        host.dismissDisabled = false
        host.requestClose()
        await settle()
        XCTAssertTrue(host.entry === list, "the list is up again once Record has gone")
        if rule.uncovered(stillEmpty: true) { host.dismiss(owner: listOwner) }
        await settle()
        XCTAssertNil(host.entry)
        XCTAssertEqual(log, ["close record", "dismissed record", "dismissed live"])

        // Nothing over the list: it closes at once, as before.
        var bare = SportListAutoClose()
        XCTAssertTrue(bare.refreshCloses(covered: false))
        XCTAssertFalse(bare.waiting)
        // Games came back before the pop-up over it closed: the list stays.
        XCTAssertFalse(bare.refreshCloses(covered: true))
        XCTAssertFalse(bare.uncovered(stillEmpty: false))
        XCTAssertFalse(bare.uncovered(stillEmpty: true), "asked once: a later uncover never closes it")
        // A new opening clears the wait.
        _ = bare.refreshCloses(covered: true)
        bare.reset()
        XCTAssertFalse(bare.uncovered(stillEmpty: true))

        // The home's refresh goes through the rule, never straight to `list = nil`.
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(home.contains("if autoClose.refreshCloses(covered: listCovered(sportPageUp: presenter?.presented != nil)) { list = nil }"))
        XCTAssertFalse(home.contains("case .close: list = nil"))
    }

    /// #452: one level only: a pop-up replacing the one over the list (Record's swap to another card) closes that one
    /// and opens over the list, which stays; a list never stacks on a list, nor a pop-up on one that is not a list.
    func testOneLevelOnlyAndOnlyOverAList() async throws {
        let host = host()
        var log: [String] = []
        presentList(host, owner: UUID()) { log.append($0) }
        let list = try XCTUnwrap(host.entry)
        host.appeared(list.token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        present(host, owner: UUID(), key: "watch") { log.append($0) }
        XCTAssertEqual(log, ["close record"], "the top one closes; the list stays")
        await settle()
        XCTAssertEqual(host.entry?.key, AnyHashable("watch"), "the next opens over the list")
        XCTAssertTrue(host.under === list)
        XCTAssertEqual(log, ["close record", "dismissed record"])

        var flow = PigPopUpFlow()
        let first = PigPopUpFlow.Token(id: UUID(), owner: UUID(), staysUnder: true)
        _ = flow.present(first)
        let second = PigPopUpFlow.Token(id: UUID(), owner: UUID(), staysUnder: true)
        XCTAssertFalse(flow.opensOver(second), "a list never opens over a list")
        XCTAssertFalse(flow.opensOver(PigPopUpFlow.Token(id: UUID(), owner: first.owner)), "nor the list's own next one")
        var plain = PigPopUpFlow()
        _ = plain.present(PigPopUpFlow.Token(id: UUID(), owner: UUID()))
        XCTAssertFalse(plain.opensOver(PigPopUpFlow.Token(id: UUID(), owner: UUID())), "never stacked over a card")
    }

    // MARK: The real tab bar (#402, 1.20.1)

    /// #402: the iPad's real tab bar is hidden (the system's own `setTabBarHidden`) from a pop-up's open until the last one
    /// starts to close: it stays hidden while a pop-up over a list (#452) comes and goes, and while one replaces another.
    /// Fails on 1.20.0: there was no `coversTabBar` (the bar stayed under the scrim, #402's 1.19.0 state).
    func testTheTabBarIsHiddenWhileAnyPopUpIsUpAndBackAsTheLastCloses() async throws {
        XCTAssertFalse(PigPopUpHost.coversTabBar(shown: false, closing: false, under: false, queued: false))
        XCTAssertTrue(PigPopUpHost.coversTabBar(shown: true, closing: false, under: false, queued: false))
        XCTAssertFalse(PigPopUpHost.coversTabBar(shown: true, closing: true, under: false, queued: false),
                       "back as the last one starts to close")
        XCTAssertTrue(PigPopUpHost.coversTabBar(shown: true, closing: true, under: true, queued: false))
        XCTAssertTrue(PigPopUpHost.coversTabBar(shown: true, closing: true, under: false, queued: true))

        let host = host()
        var log: [String] = []
        XCTAssertFalse(host.coversTabBar, "nothing up")
        presentList(host, owner: UUID()) { log.append($0) }
        XCTAssertTrue(host.coversTabBar, "hidden from the open")
        let list = try XCTUnwrap(host.entry)
        host.appeared(list.token.id)
        present(host, owner: UUID(), key: "record") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        host.requestClose()
        XCTAssertTrue(host.coversTabBar, "Record over the list closing: the list is still up")
        await settle()
        XCTAssertTrue(host.entry === list)
        XCTAssertTrue(host.coversTabBar, "the list again")
        host.requestClose()
        XCTAssertFalse(host.coversTabBar, "the last one closing: the bar comes back with it")
        await settle()
        XCTAssertFalse(host.coversTabBar)

        present(host, owner: UUID(), key: "programme") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        present(host, owner: UUID(), key: "channel") { log.append($0) }
        XCTAssertEqual(host.stage, .after, "the programme card closing for the channel card")
        XCTAssertTrue(host.coversTabBar, "never back between a pop-up and the one replacing it")
        guard let source = SourceFiles.textIfAvailable("PigPopUpHost.swift") else { return }
        XCTAssertTrue(source.contains(".onChange(of: host.coversTabBar) { _, covers in host.tabBar.cover(covers) }"))
        XCTAssertTrue(source.contains("tabs.setTabBarHidden(true, animated: true)"), "the system's own hide, no picture")
    }

    /// A view controller as `PigPopUpTabBarRule.first` walks it.
    private final class FakeController {
        let name: String
        var children: [FakeController]
        var presented: FakeController?
        init(_ name: String, children: [FakeController] = [], presented: FakeController? = nil) {
            self.name = name
            self.children = children
            self.presented = presented
        }
    }

    private func firstTabs(_ roots: [FakeController]) -> String? {
        PigPopUpTabBarRule.first(in: roots, children: { $0.children }, presented: { $0.presented }) {
            $0.name.hasPrefix("tabs")
        }?.name
    }

    /// #402 (1.21.0): the tab bar controller is found under any window's root (not only the key window's), down its
    /// children and what each presents, a node before its children and those before what it presents; a presentation
    /// that loops ends at the limit. Fails on 1.20.1: there was no `PigPopUpTabBarRule` (the walk was the key window's
    /// root and its children only, so the second window and the presented container below were missed).
    func testTheTabBarControllerIsFoundInAnyWindowAndWhatItPresents() {
        XCTAssertNil(firstTabs([]))
        let keyRoot = FakeController("key", children: [FakeController("page")])
        XCTAssertEqual(firstTabs([keyRoot, FakeController("other", children: [FakeController("tabs.second-window")])]),
                       "tabs.second-window", "a window that is not the key window")
        let container = FakeController("container", children: [FakeController("tabs.presented")])
        XCTAssertEqual(firstTabs([FakeController("root", presented: container)]), "tabs.presented", "under a presentation")
        let both = FakeController("root", children: [FakeController("hosting", children: [FakeController("tabs.child")])],
                                  presented: FakeController("tabs.over"))
        XCTAssertEqual(firstTabs([both]), "tabs.child", "the TabView's own before what it presents")
        let loop = FakeController("loop")
        loop.presented = loop
        XCTAssertNil(firstTabs([loop]), "a loop ends at the limit")
    }

    /// The real bar as `PigPopUpTabBar` drives it, by `PigPopUpTabBarRule.step`.
    private struct FakeBar {
        var hidden = false
        var hid = false
        var hides = 0
        var shows = 0

        @discardableResult
        mutating func cover(_ covers: Bool, found: Bool = true) -> PigPopUpTabBarRule.Step {
            let step = PigPopUpTabBarRule.step(covers: covers, found: found, barHidden: hidden, hid: hid)
            switch step {
            case .hide: hidden = true; hid = true; hides += 1
            case .show: hidden = false; hid = false; shows += 1
            case .none: break
            }
            return step
        }
    }

    /// #402 (1.21.0): through a list, Record over it and both closing, the bar is hidden once and shown once (a repeated
    /// ask changes nothing); hidden again if it came back while a pop-up is still up; a bar hidden by something else is
    /// never shown by the host; and a cover looks again while the controller is not found, or to check a hide held, a
    /// bounded number of times. Fails on 1.20.1: there was no `PigPopUpTabBarRule` (one look at the key window, never
    /// again, so a miss on the iPad left the bar up).
    func testTheBarIsHiddenOnceAndShownOnceAcrossNestedPopUps() async throws {
        let host = host()
        var bar = FakeBar()
        var covers = host.coversTabBar
        let changed = {
            // As the root's onChange: only a change asks.
            if host.coversTabBar != covers {
                covers = host.coversTabBar
                bar.cover(covers)
            }
        }
        var log: [String] = []
        presentList(host, owner: UUID()) { log.append($0) }
        changed()
        let list = try XCTUnwrap(host.entry)
        host.appeared(list.token.id)
        changed()
        present(host, owner: UUID(), key: "record") { log.append($0) }
        changed()
        host.appeared(try XCTUnwrap(host.entry).token.id)
        changed()
        host.requestClose()
        changed()
        await settle()
        changed()
        XCTAssertEqual(bar.hides, 1, "one hide for the list and Record over it")
        XCTAssertTrue(bar.hidden, "still hidden with the list up again")
        host.requestClose()
        changed()
        await settle()
        changed()
        XCTAssertEqual([bar.hides, bar.shows], [1, 1], "shown once as the last one closes")
        XCTAssertFalse(bar.hidden)
        XCTAssertEqual(bar.cover(false), .none, "never shown twice")

        var again = FakeBar()
        again.cover(true)
        XCTAssertEqual(again.cover(true), .none, "a repeated ask changes nothing")
        again.hidden = false
        XCTAssertEqual(again.cover(true), .hide, "back while a pop-up is up (the TabView's update): hidden again")
        XCTAssertEqual(again.cover(false), .show)

        var other = FakeBar(hidden: true)
        XCTAssertEqual(other.cover(true), .none, "already hidden by something else (the slim Guide)")
        XCTAssertEqual(other.cover(false), .none, "and left hidden: the host shows only a bar it hid")

        var missing = FakeBar()
        XCTAssertEqual(missing.cover(true, found: false), .none)
        XCTAssertTrue(PigPopUpTabBarRule.checksAgain(covers: true, found: false, step: .none, attempt: 0), "not found: again")
        XCTAssertTrue(PigPopUpTabBarRule.checksAgain(covers: true, found: true, step: .hide, attempt: 0), "a hide is checked")
        XCTAssertFalse(PigPopUpTabBarRule.checksAgain(covers: true, found: true, step: .none, attempt: 1), "it held")
        XCTAssertFalse(PigPopUpTabBarRule.checksAgain(covers: false, found: false, step: .none, attempt: 0), "nothing up")
        XCTAssertFalse(PigPopUpTabBarRule.checksAgain(covers: true, found: false, step: .none,
                                                      attempt: PigPopUpTabBarRule.attempts), "bounded")
        guard let source = SourceFiles.textIfAvailable("PigPopUpHost.swift") else { return }
        XCTAssertTrue(source.contains("if let tabs = current as? UITabBarController"), "found up a page's responder chain")
        XCTAssertTrue(source.contains(".background { if let host { PigPopUpTabAnchor(tabBar: host.tabBar) } }"), "every covered page anchors")
    }

    /// Codex R1 and fix check (1.21.0, #402): a pop-up host finds, hides and shows only the tab bar in its own window. A
    /// controller is the host's only while it is shown in the host's window; before the host's anchor has given it a
    /// window none is, not even the key window's (another scene's), so the cover waits and is applied when the anchor
    /// attaches. Each host keeps its own hide, so closing one leaves the other's bar hidden. Fails on build 775: no
    /// `belongs` (the controller was taken from the key window of any foreground scene before the anchor attached).
    func testEachHostHidesAndShowsOnlyItsOwnWindowsBar() throws {
        let one = FakeController("window.one", children: [FakeController("root", children: [FakeController("tabs.one")])])
        let two = FakeController("window.two", children: [FakeController("root", children: [FakeController("tabs.two")])])
        XCTAssertEqual(firstTabs([one]), "tabs.one", "walked from the host's own window only")
        XCTAssertTrue(PigPopUpTabBarRule.belongs(one, to: one))
        XCTAssertFalse(PigPopUpTabBarRule.belongs(two, to: one), "another window's bar")
        XCTAssertFalse(PigPopUpTabBarRule.belongs(two, to: nil), "no window yet: not even the key window's bar")
        XCTAssertFalse(PigPopUpTabBarRule.belongs(nil, to: one), "a controller in no window")

        var waiting = FakeBar()
        XCTAssertEqual(waiting.cover(true, found: false), .none, "no window yet: nothing hidden")
        XCTAssertTrue(PigPopUpTabBarRule.checksAgain(covers: true, found: false, step: .none, attempt: 0))
        XCTAssertEqual(waiting.cover(true), .hide, "the anchor attached: the cover asked for is applied")

        var first = FakeBar()
        var second = FakeBar()
        XCTAssertEqual(first.cover(true), .hide)
        XCTAssertEqual(second.cover(true), .hide, "the second window's own bar, hidden by its own host")
        XCTAssertEqual(first.cover(false), .show, "the first closes: its bar back")
        XCTAssertTrue(second.hidden, "the other pop-up is still up: its bar stays hidden")
        XCTAssertEqual(second.cover(false), .show)

        let source = try SourceFiles.text("PigPopUpHost.swift")
        XCTAssertTrue(source.contains("let tabBar = PigPopUpTabBar()"), "one per host")
        XCTAssertFalse(source.contains("private static var hid"), "no process-wide hide")
        XCTAssertFalse(source.contains("private static weak var anchored"), "no process-wide anchor")
        XCTAssertFalse(source.contains("$0.keyWindow"), "no key-window fallback")
        XCTAssertTrue(source.contains("if changed && wanted && !hid"), "a waiting cover is applied as the anchor attaches")
        XCTAssertTrue(source.contains(".onDisappear { host.tabBar.release() }"), "a host that leaves shows the bar it hid")
    }

    /// #402 (1.21.0): while a pop-up is up the page's canvas is behind the blurred page and up under the status bar, and
    /// the scrim ignores the safe area, so no grey strip of the window shows at the top. Fails on 1.20.1: no canvas
    /// behind the page.
    func testTheTopStripUnderThePopUpIsThePageNotTheWindow() throws {
        let source = try SourceFiles.text("PigPopUpHost.swift")
        XCTAssertTrue(source.contains(".background { if host.entry != nil { Color.pigCanvas.ignoresSafeArea() } }"))
        XCTAssertTrue(source.contains("Color.pigMediaCanvas.opacity(PigPopUpMotion.dim(reduceTransparency: reduceTransparency)).ignoresSafeArea()"),
                      "the scrim under the status bar too")
    }

    // MARK: Appearance (#453, 1.20.1)

    /// #453: Dark to Light with Live now or Coming up up on the iPad: the pop-up is drawn in the site's copy of its
    /// environment, refreshed only when the site draws again, so it stayed dark until the page refreshed. Now it takes the
    /// host's appearance as it is (the rest stays the site's), and on the Apple TV the cover's backdrop captures the page
    /// again on a change of appearance. Fails on 1.20.0: no `drawnEnvironment` (the stored copy was drawn as it was) and
    /// no recapture.
    func testAHostedPopUpIsDrawnInTheAppearanceTheAppHasNow() {
        var site = EnvironmentValues()
        site.colorScheme = .dark
        site.layoutDirection = .rightToLeft
        let drawn = PigPopUpHost.drawnEnvironment(site, colorScheme: .light)
        XCTAssertEqual(drawn.colorScheme, .light, "the host's appearance now, not the site's copy")
        XCTAssertEqual(drawn.layoutDirection, .rightToLeft, "the rest is still the site's")
        XCTAssertEqual(PigPopUpHost.drawnEnvironment(site, colorScheme: .dark).colorScheme, .dark)
        XCTAssertEqual(PigPopUpMotion.recaptureWait(layers: 1), .milliseconds(400))
        XCTAssertEqual(PigPopUpMotion.recaptureWait(layers: 2), .milliseconds(800), "a cover over a list waits for the list's")
        XCTAssertNil(PigPopUpCoverState().captureLayers, "nothing taken again for a capture that was not a cover's")
        guard let host = SourceFiles.textIfAvailable("PigPopUpHost.swift"),
              let backdrop = SourceFiles.textIfAvailable("PigPopUp.swift") else { return }
        XCTAssertTrue(host.contains(".environment(\\.self, PigPopUpHost.drawnEnvironment(entry.environment, colorScheme: colorScheme))"),
                      "the host's layer draws with it")
        XCTAssertTrue(host.contains("cover.captureLayers = PigPopUpCapture.layerCount()"), "the TV cover notes its layers")
        XCTAssertTrue(backdrop.contains(".onChange(of: colorScheme) { _, _ in cover?.recapture() }"),
                      "the TV backdrop captures the page again")
    }

    func testTheSameSiteAgainOnlyRefreshesItsContent() throws {
        let host = host()
        let owner = UUID()
        var log: [String] = []
        present(host, owner: owner, key: "card") { log.append($0) }
        let entry = try XCTUnwrap(host.entry)
        present(host, owner: owner, key: "card") { log.append($0) }
        host.update(owner: owner, key: AnyHashable("card"), content: AnyView(EmptyView()), environment: EnvironmentValues())
        XCTAssertTrue(host.entry === entry, "no close and reopen for a site drawing again")
        XCTAssertEqual(log, [])
    }

    func testASiteClosingAPopUpThatWasStillWaitingRunsItsOnDismiss() async throws {
        let host = host()
        let waiting = UUID()
        var log: [String] = []
        present(host, owner: UUID(), key: "first") { log.append($0) }
        present(host, owner: waiting, key: "second") { log.append($0) }
        host.dismiss(owner: waiting)
        XCTAssertEqual(log, ["close first", "dismissed second"], "the app presenter's didDismiss never waits for ever")
        await settle()
        XCTAssertNil(host.entry, "nothing opens after the first")
    }

    func testAHeldOpeningStopsPartWay() throws {
        let host = host(hold: 100)
        present(host, owner: UUID(), key: "card") { _ in }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        XCTAssertEqual(host.stage, .held(milliseconds: 100))
    }

    private func recording(_ id: Int) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(id),"title":"Show \#(id)","status":"completed"}"#.utf8))
    }

    /// Codex round 1 (high): A closing, the app presenter's B waiting, C takes B's place. Before, B's onDismiss ran but
    /// the presenter's binding still held B, so its next close set `closing` with nothing left to clear it: the presenter
    /// never opened anything again. Now B's binding is set back (it still held B) and its dismissal completes once.
    func testAThirdPopUpReplacingThePresentersWaitingOneLeavesThePresenterFree() async throws {
        let host = host()
        let presenter = AppPresenter()
        // As AppPresenter's site binds it (`appPresentations`).
        let binding = Binding<AppPresentation?>(get: { presenter.presented }, set: { presenter.hostSet($0) })
        var log: [String] = []
        present(host, owner: UUID(), key: "A") { log.append($0) }
        host.appeared(try XCTUnwrap(host.entry).token.id)
        let b = AppPresentation.watchAsk(try recording(1), position: 30)
        presenter.present(b)
        let site = UUID()
        var dismissals = 0
        host.present(owner: site, key: AnyHashable(b.id), content: AnyView(EmptyView()), environment: EnvironmentValues(),
                     close: PigPopUpCancel.item(binding, id: b.id),
                     onDismiss: { dismissals += 1; presenter.didDismiss() })
        XCTAssertEqual(log, ["close A"], "A closes; B waits")
        present(host, owner: UUID(), key: "C") { log.append($0) }
        XCTAssertNil(presenter.presented, "B's binding is set back: it will not show")
        XCTAssertFalse(presenter.closing, "and its dismissal has completed")
        XCTAssertEqual(dismissals, 1)
        host.dismiss(owner: site) // the site's binding going back, a render later
        await settle()
        XCTAssertEqual(dismissals, 1, "exactly once")
        XCTAssertEqual(host.entry?.key, AnyHashable("C"), "C opens once A has gone")
        let next = AppPresentation.watchAsk(try recording(2), position: 30)
        presenter.present(next)
        XCTAssertEqual(presenter.presented?.id, next.id, "the presenter opens the next at once, not wedged")
    }

    /// Codex round 2: Watch on recording A (its action kept for after the card), then B and C tapped while A fades out.
    /// Before, dropping B ran the site's one onDismiss, which took A's Watch and started it while A was still closing.
    /// Now a dropped request only acknowledges; the kept action runs once A, the card it was chosen on, has gone.
    func testADroppedRequestNeverRunsTheShownCardsAction() async throws {
        let host = host()
        let owner = UUID() // RecordingsView's one `pigPopUp(item: $padCard, afterClose:)`
        var padAfter: (() -> Void)?
        var log: [String] = []
        let afterClose = {
            guard let after = padAfter else { return }
            padAfter = nil
            after()
        }
        func show(_ key: String) {
            host.present(owner: owner, key: AnyHashable(key), content: AnyView(EmptyView()),
                         environment: EnvironmentValues(), close: {}, onDismiss: { log.append("dismissed \(key)") },
                         afterClose: afterClose)
        }
        show("A")
        host.appeared(try XCTUnwrap(host.entry).token.id)
        padAfter = { log.append("watch A") } // afterCard: keep the action, set the binding back
        host.dismiss(owner: owner)
        show("B")
        show("C")
        XCTAssertEqual(log, ["dismissed B"], "B is acknowledged, A's Watch waits for A")
        XCTAssertNotNil(padAfter)
        await settle()
        XCTAssertEqual(log, ["dismissed B", "dismissed A", "watch A"], "A's Watch once A has gone, once")
        XCTAssertEqual(host.entry?.key, AnyHashable("C"))
    }

    /// A late cancel (a waiting one dropped, a close as it closes) never clears a newer request from the binding.
    func testACancelClearsOnlyItsOwnRequest() {
        let site = Site()
        let binding = Binding<Identified?>(get: { site.held.map(Identified.init) }, set: { site.held = $0?.id })
        let stale = PigPopUpCancel.item(binding, id: "first")
        site.held = "second"
        stale()
        XCTAssertEqual(site.held, "second", "the site moved on: left alone")
        PigPopUpCancel.item(binding, id: "second")()
        XCTAssertNil(site.held)
        PigPopUpCancel.flag(Binding(get: { site.flag }, set: { site.flag = $0 }))()
        XCTAssertFalse(site.flag)
    }

    private struct Identified: Identifiable { let id: String }

    private final class Site: @unchecked Sendable {
        var held: String? = "first"
        var flag = true
    }

    func testRecordWatchAndTheCardsAreTheIPadsPopUps() throws {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":1,"title":"Show","status":"completed"}"#.utf8))
        XCTAssertTrue(AppPresentation.watchAsk(recording, position: 30).isPadPopUp)
        XCTAssertFalse(AppPresentation.recording(recording).isPadPopUp, "a page")
        XCTAssertFalse(AppPresentation.playRecording(recording).isPadPopUp, "a player")
        XCTAssertFalse(AppPresentation.search(from: "Sport").isPadPopUp, "a page")
        let savedIdiom = PadIdiom.isPad
        defer { PadIdiom.isPad = savedIdiom }
        let ask = AppPresentation.watchAsk(recording, position: 30), live = AppPresentation.watchLiveAsk(recording)
        #if os(tvOS)
        // 1.12.0 (item 3): the TV presents Record and the Watch card through pigPopUp (its cover with the fade and grow).
        XCTAssertFalse(ask.hostedPopUp, "the TV's are covers")
        XCTAssertTrue(ask.presentsAsPopUp)
        XCTAssertFalse(AppPresentation.recording(recording).presentsAsPopUp, "a page")
        XCTAssertFalse(AppPresentation.playRecording(recording).presentsAsPopUp, "a player")
        #else
        // The iPad's cards and the iPhone's sheets are the same host's.
        for pad in [true, false] {
            PadIdiom.isPad = pad
            XCTAssertTrue(ask.hostedPopUp && ask.presentsAsPopUp && live.presentsAsPopUp, "iPad \(pad)")
            XCTAssertFalse(AppPresentation.recording(recording).presentsAsPopUp, "a page")
            XCTAssertFalse(AppPresentation.playRecording(recording).presentsAsPopUp, "a player")
        }
        #endif
    }
}
