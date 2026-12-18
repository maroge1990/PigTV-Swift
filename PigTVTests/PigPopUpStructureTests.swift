import Foundation
import XCTest

/// 1.11.1 (items 13-14): on the iPad every centred pop-up is hosted in the one root overlay (`PigPopUpHost`, through
/// `pigPopUp`), never a sheet, a detent sheet or a cover of its own, and none sets its own `presentationBackground`: the
/// host's S16 backdrop is the only one. Read from the sources (as BrandRulesTests), in the code compiled for iOS
/// (`BrandRulesTests.touchCode`: the Apple TV's branches keep their covers and backdrop). What may still present is listed
/// below, each with its reason: full-screen pages and players (not pop-ups), the iPhone's own sheets ("iPhone later"),
/// and the host's cover fallback where there is no host. On 1.11.0 PadCard, the recording cards, the Guide's Category
/// list, the sport cards, the full games list and the list cards each presented a cover with a backdrop of their own,
/// and Record was a form sheet, so the counts below failed.
final class PigPopUpStructureTests: XCTestCase {
    enum Kind: String, CaseIterable {
        case background = "presentationBackground"
        case detents = "presentationDetents"
        case sheet = "sheet"
        case cover = "fullScreenCover"

        var pattern: String {
            switch self {
            case .background: #"\.presentationBackground\b"#
            case .detents: #"\.presentationDetents\b"#
            case .sheet: #"(?<![A-Za-z0-9_])sheet\((item|isPresented):"#
            case .cover: #"(?<![A-Za-z0-9_])fullScreenCover\("#
            }
        }
    }

    /// Every presentation the iOS code may still make, by file: how many, and why it is not an iPad pop-up.
    static let allowed: [String: [Kind: (count: Int, reason: String)]] = [
        "PigPopUp.swift": [.background: (1, "the Apple TV's and the iPhone's pop-up cover backdrop (PigPopUpBackground: none when hosted)")],
        "PigPopUpHost.swift": [.cover: (2, "pigPopUp's cover where there is no host: the iPhone (iPhone later) and the Apple TV")],
        "RecordPage.swift": [.background: (1, "the iPhone's Record sheet, a page background (SheetSize: none when hosted on the iPad)"),
                             .detents: (1, "the iPhone's half-height Record sheet")],
        "DetailComponents.swift": [.background: (1, "DetailPage: a full page in a sheet (none when hosted: the sport event card)"),
                                   .sheet: (3, "detailCover: the iPhone's pages, and pages on the iPad (Settings), not pop-ups")],
        "AppSearchHost.swift": [.background: (1, "the iPhone's Search page, full screen (the iPad has the Search tab)")],
        "AppPresenter.swift": [.cover: (1, "the recording players, and the iPhone's Search page")],
        "ContentView.swift": [.cover: (2, "the offline downloads page and the player")],
        "PigTVApp.swift": [.cover: (2, "the player, over the UI tests' fixture screens")],
        "RecordingDownloadsView.swift": [.cover: (1, "the recording player")],
        "RecordingsView.swift": [.cover: (1, "the recording player (recordingPlayerCover)")],
    ]

    /// The sites of the iPad's pop-ups: each presents through the host.
    static let hostedSites = ["PigPopUp.swift", "AppPresenter.swift", "RecordingsView.swift", "GuideView.swift",
                              "SportPages.swift", "SportPadPageLayout.swift", "SportFrontPadPage.swift"]

    /// The iOS code of `text`, without `//` comments.
    static func code(_ text: String) -> [String] {
        BrandRulesTests.touchCode(text).components(separatedBy: "\n").map { raw in
            raw.range(of: "//").map { String(raw[..<$0.lowerBound]) } ?? raw
        }
    }

    /// How many times each kind appears in `lines`.
    static func counts(_ lines: [String]) -> [Kind: Int] {
        var found: [Kind: Int] = [:]
        for kind in Kind.allCases {
            let regex = try! NSRegularExpression(pattern: kind.pattern)
            let total = lines.reduce(0) { sum, line in
                sum + regex.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
            }
            if total > 0 { found[kind] = total }
        }
        return found
    }

    func testNoIPadPopUpIsASheetOrSetsItsOwnBackground() throws {
        let names = try SourceFiles.swiftFiles()
        XCTAssertGreaterThan(names.count, 50, "the PigTV sources were not found")
        var problems: [String] = []
        for name in names {
            let found = Self.counts(Self.code(try SourceFiles.text(name)))
            let allowed = Self.allowed[name] ?? [:]
            for kind in Kind.allCases {
                let count = found[kind] ?? 0
                let expected = allowed[kind]?.count ?? 0
                if count != expected {
                    problems.append("\(name): \(count) × \(kind.rawValue), \(expected) allowed"
                                    + (allowed[kind].map { " (\($0.reason))" } ?? " (an iPad pop-up presents with pigPopUp)"))
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, "presentations outside the pop-up host:\n" + problems.joined(separator: "\n"))
        for name in Self.allowed.keys {
            XCTAssertTrue(names.contains(name), "\(name) is listed but gone")
        }
    }

    func testEveryPopUpSitePresentsThroughTheHostAndTheRootInstallsIt() throws {
        for name in Self.hostedSites {
            let code = Self.code(try SourceFiles.text(name)).joined(separator: "\n")
            XCTAssertTrue(code.contains(".pigPopUp("), "\(name) presents its pop-up outside the host")
        }
        let root = Self.code(try SourceFiles.text("LibraryView.swift")).joined(separator: "\n")
        XCTAssertTrue(root.contains(".pigPopUpHost("), "the tabs install the host")
        let card = Self.code(try SourceFiles.text("PadCard.swift")).joined(separator: "\n")
        XCTAssertTrue(card.contains(".pigPopUpCard(width: width)"), "the card grows by its width")
    }

    /// #402 (S16 on the iPad): the system's floating tab bar is drawn by UIKit outside the SwiftUI content the root's blur
    /// reaches, so it stayed sharp under a pop-up while the page blurred (only the scrim covered it). In the code compiled
    /// for iOS the root draws the bar's picture inside the content it blurs (the overlay before the blur, never after it),
    /// hides the bar itself while the picture stands in and brings it back after, by the one rule
    /// (`PigPopUpMotion.tabBarStandsIn`), with no frost. Before #402 the root blurred the TabView alone, so this failed.
    func testTheTabBarBlursWithThePageUnderAHostedPopUp() throws {
        let code = Self.code(try SourceFiles.text("PigPopUpHost.swift")).joined(separator: "\n")
        let root = try XCTUnwrap(code.range(of: "private struct PigPopUpRoot: ViewModifier"), "the host's root")
        let rootEnd = try XCTUnwrap(code.range(of: "final class PigPopUpTabBarStandIn", range: root.upperBound..<code.endIndex),
                                    "the tab bar's stand-in, after the root")
        let body = String(code[root.upperBound..<rootEnd.lowerBound])
        let picture = try XCTUnwrap(body.range(of: ".overlay { PigPopUpTabBarPicture(standIn: tabBar) }"),
                                    "the root draws the tab bar's picture")
        let blur = try XCTUnwrap(body.range(of: "$0.blur(radius:"), "the root blurs the page")
        XCTAssertLessThan(picture.lowerBound, blur.lowerBound, "the picture is inside the content the blur reaches")
        if let scrim = body.range(of: ".overlay { PigPopUpLayer(host: host) }") {
            XCTAssertLessThan(blur.lowerBound, scrim.lowerBound, "the scrim and the card stay sharp, over the blur")
        }
        XCTAssertTrue(body.contains(".onChange(of: host.entry != nil)"), "the bar stands in as a pop-up comes and goes")
        let standIn = String(code[rootEnd.lowerBound...])
        XCTAssertTrue(standIn.contains("PigPopUpMotion.tabBarStandsIn("), "the one rule decides it")
        XCTAssertTrue(standIn.contains("bar.alpha = 0"), "the bar itself is hidden while its picture stands in")
        XCTAssertTrue(standIn.contains("bar?.alpha = alpha"), "and comes back after")
        XCTAssertTrue(standIn.contains("drawHierarchy(in: bounds, afterScreenUpdates: false)"), "the picture is the bar as drawn")
        XCTAssertFalse(standIn.contains("Material"), "no frost (S16)")
        // Codex review of 1.18.1 (medium): a turn or resize with a pop-up up brings the bar back and pictures it again.
        XCTAssertTrue(body.contains(".onGeometryChange(for: CGSize.self)"), "the root follows the page's size")
        XCTAssertTrue(body.contains("tabBar.layoutChanged("), "and tells the stand-in")
        let changed = try XCTUnwrap(standIn.range(of: "func layoutChanged("), "the stand-in's layout change")
        let after = String(standIn[changed.upperBound...].prefix(900))
        XCTAssertTrue(after.contains("restore()"), "a stale picture never stays: the bar comes back")
        XCTAssertTrue(after.contains("let wanted = image != nil || relayout != nil"), "a second change waits again (round 2)")
        XCTAssertTrue(after.contains("self.update(popUpUp: true"), "and is pictured again after the new layout")
    }

    /// 1.12.0 (item 1, S16 on the Apple TV): in the code compiled for tvOS no pop-up sets its own backdrop either. The one
    /// pop-up `presentationBackground` is the helper's (`pigPopUpBackground`, PigPopUp.swift), and it draws no material;
    /// the others are pages' own page backgrounds, named here with why (RecordPage's `SheetSize` one, the third page
    /// background, is the iPhone's sheet and not compiled for tvOS). On 1.11.0 RecordPage drew `PigPopUpBackdrop` itself,
    /// the Guide's Category list set a clear background, and the helper's backdrop was the ultraThinMaterial frost.
    static let televisionBackgrounds: [String: (count: Int, reason: String)] = [
        "PigPopUp.swift": (1, "pigPopUpBackground: the one pop-up backdrop (S16)"),
        "DetailComponents.swift": (1, "DetailPage: a full page's own page background, a page, not a pop-up"),
        "AppSearchHost.swift": (1, "the Search page's own page background, a page, not a pop-up"),
    ]

    /// The tvOS code of `text`, without `//` comments.
    static func televisionCode(_ text: String) -> [String] {
        BrandRulesTests.tvOSCode(text).components(separatedBy: "\n").map { raw in
            raw.range(of: "//").map { String(raw[..<$0.lowerBound]) } ?? raw
        }
    }

    func testNoTelevisionPopUpSetsItsOwnBackdropAndTheOneBackdropIsNoFrost() throws {
        let names = try SourceFiles.swiftFiles()
        XCTAssertGreaterThan(names.count, 50, "the PigTV sources were not found")
        var problems: [String] = []
        for name in names {
            let lines = Self.televisionCode(try SourceFiles.text(name))
            let count = Self.counts(lines)[.background] ?? 0
            let allowed = Self.televisionBackgrounds[name]
            if count != (allowed?.count ?? 0) {
                problems.append("\(name): \(count) × presentationBackground on tvOS, \(allowed?.count ?? 0) allowed"
                                + (allowed.map { " (\($0.reason))" } ?? " (a pop-up uses pigPopUpBackground)"))
            }
            if name != "PigPopUp.swift", lines.contains(where: { $0.contains("PigPopUpBackdrop(") }) {
                problems.append("\(name) draws the pop-up backdrop itself (use pigPopUpBackground)")
            }
        }
        XCTAssertTrue(problems.isEmpty, "TV pop-up backdrops outside the helper:\n" + problems.joined(separator: "\n"))
        let helper = Self.televisionCode(try SourceFiles.text("PigPopUp.swift")).joined(separator: "\n")
        XCTAssertFalse(helper.contains("Material"), "the TV's pop-up backdrop is the S16 blur, never the frost")
        XCTAssertTrue(helper.contains("PigPopUpMotion.backdropLook("), "the TV's backdrop picks its look by the one rule")
    }

    /// 1.12.0 (item 3, fade and grow on the Apple TV): the TV's pop-ups present through `pigPopUp` (its cover with the
    /// motion), not a plain cover: Record and the Watch card (the app presenter), the Watch card on the Recordings pages,
    /// the Guide's Category list. The cover comes without the system's fade, closes on Menu with the close motion, keeps
    /// the pop-up up while its content says so, and the card grows. On 1.11.1 the TV presented each in a plain
    /// fullScreenCover (the Guide's own, the presenter's detail cover), so this failed.
    func testTheTelevisionsPopUpsPresentThroughTheCoverWithTheMotion() throws {
        let guide = Self.televisionCode(try SourceFiles.text("GuideView.swift")).joined(separator: "\n")
        XCTAssertTrue(guide.contains(".pigPopUp(isPresented: $categoryListOpen"), "the Category list's cover has the motion")
        XCTAssertFalse(guide.contains("fullScreenCover("), "the Guide presents no plain cover on the TV")
        XCTAssertTrue(guide.contains(".pigPopUpCard(width: .narrow)"), "the Category list's card grows")
        let presenter = Self.televisionCode(try SourceFiles.text("AppPresenter.swift")).joined(separator: "\n")
        XCTAssertTrue(presenter.contains("$0.presentsAsPopUp ? $0 : nil"), "Record and the Watch card present through pigPopUp")
        XCTAssertTrue(presenter.contains(".pigPopUpCard(width: .wide)"), "the Record card grows as the widest card")
        let host = Self.televisionCode(try SourceFiles.text("PigPopUpHost.swift")).joined(separator: "\n")
        XCTAssertTrue(host.contains("PigPopUpTVCover("), "pigPopUp's TV branch is the cover with the motion")
        XCTAssertTrue(host.contains("transaction.disablesAnimations = true"), "the cover comes and goes without the system fade")
        XCTAssertTrue(host.contains(".onExitCommand(perform: close)"), "Menu plays the close")
        XCTAssertTrue(host.contains("cover.dismissDisabled"), "Menu leaves it up while its content says so (Record saving)")
        // Codex R1 #4: the cover counts as gone only at its native onDismiss, and Menu clears the request after its close.
        XCTAssertTrue(host.contains("onDismiss: dismissed"), "the cover's native onDismiss reports it gone")
        XCTAssertTrue(host.contains("cover.flow.coverGone("), "a waiting request opens only once the old cover has gone")
        XCTAssertTrue(host.contains("run(cover.flow.menu())"), "Menu plays the close before the request is set back")
        // Codex R1 #5: the page is captured before the cover is requested, never as the cover joins the window, and an
        // incomplete draw gives no capture.
        let capture = host.range(of: "cover.capture = PigPopUpCapture.screen()")
        let request = host.range(of: "withTransaction(transaction) { shown = request }")
        XCTAssertNotNil(capture, "the cover's open captures the page")
        if let capture, let request {
            XCTAssertLessThan(capture.lowerBound, request.lowerBound, "captured before the cover is requested")
        }
        let helper = Self.televisionCode(try SourceFiles.text("PigPopUp.swift")).joined(separator: "\n")
        XCTAssertFalse(helper.contains("didMoveToWindow"), "no capture as the cover's view joins the window")
        XCTAssertTrue(helper.contains("PigPopUpMotion.keptCapture(image, drawn: drawn)"), "an incomplete draw is dropped")
    }

    /// The body of the first `closesForOutsidePlay` closure in `code` after `marker` (its own call site), to its first
    /// closing brace; nil when there is none.
    /// Codex V1: by call site. Before, the first closure of the file was read, which in the Guide is now Watch on's.
    static func outsidePlayClosure(_ code: String, after marker: String) -> String? {
        guard let site = code.range(of: marker),
              let start = code.range(of: ".closesForOutsidePlay {", range: site.upperBound..<code.endIndex) else { return nil }
        return String(code[start.upperBound...].prefix { $0 != "}" })
    }

    /// 1.12.0 (Codex R2 #8): an outside play (the close-covers notification) drops the viewer's choice kept for after a
    /// pop-up's close: the Watch card's choice (`PigPopUpDeferredChoice`, driven through the dismissal by the
    /// notification in PigPopUpDeferredChoiceTests), the Guide's Watch on feed and its Edit categories… (opened at the
    /// Category list's dismissal). The app presenter drops its `queued` card and deferred plays (AppPresenterTests).
    /// Before, only the request was set back, so the close still under way played the recording or opened Settings.
    func testAnOutsidePlayDropsTheChoiceKeptForAfterTheClose() throws {
        let watch = Self.televisionCode(try SourceFiles.text("PigPopUp.swift")).joined(separator: "\n")
        let watchClose = Self.outsidePlayClosure(watch, after: "content.pigPopUp(item: $ask")
        XCTAssertNotNil(watchClose, "the Watch card closes for an outside play")
        XCTAssertTrue(watchClose?.contains("ask = nil") == true, "the Watch card closes")
        XCTAssertTrue(watch.contains("@State private var chosen = PigPopUpDeferredChoice<"),
                      "the Watch card's choice is kept where an outside play drops it")
        XCTAssertTrue(watch.contains("guard let choice = chosen.take() else { return }"), "the dismissal takes it once")
        let guide = Self.televisionCode(try SourceFiles.text("GuideView.swift")).joined(separator: "\n")
        XCTAssertTrue(Self.outsidePlayClosure(guide, after: ".pigPopUp(item: $watchOn")?.contains("watchOnChosen = nil") == true,
                      "the Watch on feed is dropped")
        XCTAssertTrue(Self.outsidePlayClosure(guide, after: ".navigationDestination(for: GuideRoute.self)")?
                        .contains("editCategoriesPending = false") == true,
                      "Edit categories… is dropped")
        let presenter = Self.televisionCode(try SourceFiles.text("AppPresenter.swift")).joined(separator: "\n")
        XCTAssertTrue(presenter.contains("forName: .pigCloseCovers"), "the presenter hears the outside play")
    }

    /// 1.12.0 (Codex R1 #4 follow-up): a TV pop-up card with Menu of its own (the Watch/Resume card, the Guide's
    /// Category list) leaves Menu to its cover inside one (`pigPopUp`): the cover's close plays, then the request is set
    /// back (`PigPopUpMotion.CoverFlow.menu`). Before, each card's handler cleared the caller's binding at once.
    func testATelevisionPopUpCardLeavesMenuToItsCover() throws {
        // Codex V1: the Guide's Watch on card too (it cleared the request at once).
        for name in ["PigPopUp.swift", "GuideCategories.swift", "GuideWatchOnCard.swift"] {
            let code = Self.televisionCode(try SourceFiles.text(name)).joined(separator: "\n")
            XCTAssertFalse(code.contains(".onExitCommand(perform: close)"), "\(name): the card's Menu skips the cover's close")
            XCTAssertTrue(code.contains(".onExitCommand(perform: cover == nil ? close : nil)"),
                          "\(name): in a cover Menu is the cover's")
            XCTAssertTrue(code.contains("@Environment(\\.pigPopUpCover) private var cover"), "\(name) reads its cover")
        }
    }

    /// 1.12.0 (Codex R2 #11): a canvas-coloured layer at some opacity that reaches the screen's edges (`ignoresSafeArea`,
    /// a negative padding past its frame) or closes on a tap: a scrim of its own over the page. On the TV a pop-up's only
    /// scrim is the shared backdrop's (`PigPopUpBackdrop`, PigPopUp.swift; the iPad host's in PigPopUpHost.swift). The
    /// player's dims are marked `brand: scrim` (BrandRulesTests) and are not pop-ups.
    static let backdropFiles: Set<String> = ["PigPopUp.swift", "PigPopUpHost.swift"]

    /// The lines of the tvOS code of `text` (comments kept) that draw a scrim of their own, by number.
    static func ownScrims(_ text: String) -> [Int] {
        let lines = BrandRulesTests.tvOSCode(text).components(separatedBy: "\n")
        let colour = try! NSRegularExpression(pattern: #"Color\.pig(Media)?Canvas\.opacity\("#)
        let reach = [".ignoresSafeArea(", ".padding(-", ".onTapGesture("]
        var found: [Int] = []
        for (index, raw) in lines.enumerated() {
            let code = raw.range(of: "//").map { String(raw[..<$0.lowerBound]) } ?? raw
            guard colour.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil,
                  !raw.contains("brand: scrim") else { continue }
            // The layer's own modifiers: the lines after it on its chain (each starts with a dot), up to three.
            var window = code
            for next in lines.dropFirst(index + 1).prefix(3) {
                guard next.trimmingCharacters(in: .whitespaces).hasPrefix(".") else { break }
                window += "\n" + (next.range(of: "//").map { String(next[..<$0.lowerBound]) } ?? next)
            }
            if reach.contains(where: { window.contains($0) }) { found.append(index + 1) }
        }
        return found
    }

    /// 1.12.0 (Codex R2 #11): no TV pop-up draws a scrim of its own over the page; the Guide's long-press menu (an overlay
    /// on the page, not a cover) takes the shared S16 backdrop and the fade and grow, still anchored beside its programme.
    /// Before, the menu drew a 70 % canvas scrim with an opacity transition and the Category list card a 55 % one under
    /// its cover's backdrop, and the backdrop test (presentationBackground only) missed both.
    func testNoTelevisionPopUpDrawsAScrimOfItsOwn() throws {
        var problems: [String] = []
        for name in try SourceFiles.swiftFiles() where !Self.backdropFiles.contains(name) {
            for line in Self.ownScrims(try SourceFiles.text(name)) {
                problems.append("\(name):\(line) draws a scrim of its own (use the shared pop-up backdrop)")
            }
        }
        XCTAssertTrue(problems.isEmpty, "TV scrims outside the shared backdrop:\n" + problems.joined(separator: "\n"))
        let menu = Self.televisionCode(try SourceFiles.text("ProgrammeMenu.swift")).joined(separator: "\n")
        XCTAssertTrue(menu.contains(".pigPopUpOverlayBackground(cover)"), "the menu sits on the shared S16 backdrop")
        XCTAssertTrue(menu.contains("cover.capture = PigPopUpCapture.screen()"), "the backdrop blurs a capture of the page")
        XCTAssertTrue(menu.contains(".pigPopUpCard(width: .narrow)"), "the menu's card grows from 94 % about its centre")
        XCTAssertTrue(menu.contains("PigPopUpMotion.cardOpacity(cover.stage"), "the menu's card fades by the pop-up motion")
        XCTAssertTrue(menu.contains("PigPopUpMotion.closeSeconds("), "Menu plays the close before the Guide lets it go")
        XCTAssertTrue(menu.contains(".offset(x: origin.x, y: origin.y)"), "the menu stays anchored beside its programme")
        XCTAssertFalse(menu.contains(".transition(.opacity)"), "no fade of its own")
        let helper = Self.televisionCode(try SourceFiles.text("PigPopUp.swift")).joined(separator: "\n")
        XCTAssertTrue(helper.contains("background { PigPopUpBackdrop(cover: cover) }"), "the overlay's backdrop is the one backdrop")
    }

    /// 1.12.0 (Codex V1, R2 #11): every close of the Guide's long-press menu on the TV (Menu, an item that worked, an
    /// outside play) plays the shared close (the fade and the shrink to 97 %: `cover.stage = .after`, which the card's
    /// `pigPopUpCard` and fade follow), then the Guide lets it go, then the item's next step runs. Before, an item that
    /// worked called the Guide's `closeMenu()` itself and an outside play set `menu = nil`, so the overlay left at once by
    /// an opacity-only removal.
    func testEveryCloseOfTheGuideMenuPlaysTheSharedCloseFirst() throws {
        let menu = Self.televisionCode(try SourceFiles.text("ProgrammeMenu.swift")).joined(separator: "\n")
        XCTAssertFalse(menu.contains("removal: .opacity"), "no opacity-only removal")
        XCTAssertTrue(menu.contains(".transition(.identity)"), "it leaves once its close has played")
        XCTAssertTrue(menu.contains("case .closes(let then): dismiss(then: then)"), "an item that worked closes by the close")
        XCTAssertTrue(menu.contains(".closesForOutsidePlay { closer.dropPending(); dismiss() }"),
                      "an outside play drops the next step and closes by the close")
        XCTAssertTrue(menu.contains("close: { dismiss() }"), "Menu closes by the close")
        let dismiss = try XCTUnwrap(Self.declaration("private func dismiss(then:", in: menu), "the menu's one close")
        let stage = try XCTUnwrap(dismiss.range(of: "cover.stage = .after"), "the close plays")
        let wait = try XCTUnwrap(dismiss.range(of: "PigPopUpMotion.closeSeconds("), "for the close's time")
        let close = try XCTUnwrap(dismiss.range(of: "close()"), "then the Guide lets it go")
        let then = try XCTUnwrap(dismiss.range(of: "closer.finish()?()"), "then the item's next step, unless dropped")
        XCTAssertLessThan(stage.lowerBound, wait.lowerBound)
        XCTAssertLessThan(wait.lowerBound, close.lowerBound)
        XCTAssertLessThan(close.lowerBound, then.lowerBound)
        let guide = Self.televisionCode(try SourceFiles.text("GuideView.swift")).joined(separator: "\n")
        let run = try XCTUnwrap(Self.declaration("private func runMenu(", in: guide), "the Guide's menu items")
        XCTAssertFalse(run.contains("closeMenu()"), "an item never lets the menu go itself")
        XCTAssertTrue(run.contains("return .closes"), "an item that worked asks the menu to close")
        let outside = Self.outsidePlayClosure(guide, after: ".navigationDestination(for: GuideRoute.self)")
        XCTAssertFalse(outside?.contains("menu = nil") ?? true, "an outside play leaves the menu to its own close on the TV")
    }

    /// The text of the declaration that starts at `marker`, through its braces' balance (nil when it is not there).
    static func declaration(_ marker: String, in code: String) -> String? {
        guard let start = code.range(of: marker), let open = code[start.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var index = open
        while index < code.endIndex {
            if code[index] == "{" { depth += 1 }
            if code[index] == "}" {
                depth -= 1
                if depth == 0 { return String(code[start.lowerBound...index]) }
            }
            index = code.index(after: index)
        }
        return nil
    }

    /// 1.12.0 (Codex V1): the Guide's Watch on card fits its container (up to its width, never a fixed one: a narrow
    /// iPhone) and a long feed list scrolls inside it, with touch's Cancel outside the scrolling list. Before, the card
    /// was a fixed 420 pt on touch and its list could not scroll, so choices or Cancel could be off-screen.
    func testTheWatchOnCardFitsItsContainerAndScrollsItsFeedsOnly() throws {
        let card = Self.code(try SourceFiles.text("GuideWatchOnCard.swift")).joined(separator: "\n")
        XCTAssertFalse(card.contains(".frame(width:"), "no fixed width")
        XCTAssertTrue(card.contains(".frame(maxWidth: Metrics.width)"), "up to its width, narrower where the container is")
        XCTAssertTrue(card.contains("ScrollView { feeds.padding(Metrics.liftRoom) }"), "the feed list alone scrolls when it does not fit")
        let feeds = Self.declaration("private var feeds: some View", in: card)
        XCTAssertNotNil(feeds, "the feed rows are their own view")
        XCTAssertTrue(feeds?.contains("ForEach(choices)") == true, "the feeds are the rows")
        XCTAssertFalse(feeds?.contains("Cancel") == true, "Cancel is outside the scrolling list")
        XCTAssertTrue(card.contains("Button(\"Cancel\", action: close)"), "touch keeps its Cancel")
    }

    func testTheScrimScanSeesAScreenWideCanvasLayer() {
        let sample = """
        Color.pigCanvas.opacity(0.7)
            .contentShape(Rectangle())
            .onTapGesture(perform: close)
        Color.pigCanvas.opacity(GuideCategoryMetrics.scrim).padding(-2400)
        .background(Color.pigCanvas.opacity(0.35), in: shape)
        Color.pigMediaCanvas.opacity(0.2).ignoresSafeArea() // brand: scrim (the player)
        #if os(iOS)
        Color.pigCanvas.opacity(0.7).ignoresSafeArea()
        #endif
        """
        XCTAssertEqual(Self.ownScrims(sample), [1, 4])
    }

    func testTheScanSeesEachKindAndSkipsTheTelevisionsBranches() {
        let sample = """
        .sheet(item: $x) { Text("") }
        sheet(isPresented: $y, content: page)
        .fullScreenCover(isPresented: $z) { Text("") }
        .presentationBackground(.clear) // .presentationDetents in a comment
        #if os(tvOS)
        .presentationDetents([.medium])
        .fullScreenCover(item: $w) { Text("") }
        #endif
        .detailCover(item: $v) { Text("") }
        """
        XCTAssertEqual(Self.counts(Self.code(sample)), [.sheet: 2, .cover: 1, .background: 1])
    }
}
