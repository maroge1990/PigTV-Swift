import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import RecordingsCore

// Build 32: the Top Shelf's rendered cards: sizing (every logo at one size),
// file names, the full-size logo URL and the files' lifecycle.
@MainActor
final class TopShelfCardTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Mark, 22 Dec 2026: every logo at one size, a small one enlarged at most 3 times.
    func testEveryLogoFillsOneBoxEnlargedAtMostThreeTimes() {
        let box = TopShelfCardLayout.logoBox
        XCTAssertEqual(box, CGSize(width: 360, height: 150))
        // Small (a usual 190 px wide logo): 95 x 40 pt of its own, enlarged 3 times.
        XCTAssertEqual(TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 190, height: 80)), CGSize(width: 285, height: 120))
        // Enlarged only as far as the box: 160 x 100 px is 80 x 50 pt, 3 times to the box's height exactly.
        XCTAssertEqual(TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 160, height: 100)), CGSize(width: 240, height: 150))
        XCTAssertEqual(TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 400, height: 100)).width, box.width, accuracy: 0.01)
        // Large: reduced to the box, aspect kept.
        let large = TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 1200, height: 540))
        XCTAssertEqual(large.height, box.height, accuracy: 0.01)
        XCTAssertEqual(large.width / large.height, 1200.0 / 540.0, accuracy: 0.001)
        let banner = TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 3000, height: 300))
        XCTAssertEqual(banner.width, box.width, accuracy: 0.01)
        XCTAssertEqual(banner.width / banner.height, 10, accuracy: 0.001)
        let tall = TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 200, height: 800))
        XCTAssertEqual(tall, CGSize(width: 37.5, height: 150))
        // Never more than 3 times its own size, whatever the box.
        let roomy = TopShelfCardLayout.logoSize(pixelSize: CGSize(width: 300, height: 100), box: CGSize(width: 5000, height: 5000))
        XCTAssertEqual(roomy, CGSize(width: 450, height: 150))
        XCTAssertEqual(TopShelfCardLayout.logoSize(pixelSize: .zero), .zero)
        // The card is Apple's 16:9 Top Shelf size, rendered at 2x.
        XCTAssertEqual(TopShelfCardLayout.size, CGSize(width: 908, height: 512))
        XCTAssertEqual(TopShelfCardLayout.scale, 2)
    }

    func testProgressAndFileNames() {
        let end = now.addingTimeInterval(3600)
        XCTAssertEqual(TopShelfCardLayout.progress(start: now, end: end, at: now.addingTimeInterval(900)) ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertNil(TopShelfCardLayout.progress(start: now, end: end, at: end))
        XCTAssertNil(TopShelfCardLayout.progress(start: end, end: now, at: now))
        let a = TopShelfCardLayout.fileName(sourceId: 1, id: "fox/footy:504", content: "x")
        XCTAssertEqual(a, TopShelfCardLayout.fileName(sourceId: 1, id: "fox/footy:504", content: "x"), "stable")
        XCTAssertNotEqual(a, TopShelfCardLayout.fileName(sourceId: 1, id: "fox/footy:504", content: "y"), "content changes the name")
        XCTAssertTrue(a.hasPrefix("1_fox_footy_504-") && a.hasSuffix(".png"), a)
        XCTAssertNotNil(TopShelfCards.fileURL(a, in: URL(fileURLWithPath: "/tmp")))
        XCTAssertNil(TopShelfCards.fileURL("../x.png", in: URL(fileURLWithPath: "/tmp")), "never a path")
    }

    func testFullSizeLogoOnlyForTheServersLogoCache() {
        let base = URL(string: "http://tv.local:3000")
        XCTAssertEqual(BrowseModel.fullSizeLogo("/api/logo/abc", relativeTo: base), "http://tv.local:3000/api/logo/abc?size=full")
        XCTAssertEqual(BrowseModel.fullSizeLogo("http://tv.local:3000/api/logo/abc?size=thumb", relativeTo: base),
                       "http://tv.local:3000/api/logo/abc?size=full")
        XCTAssertNil(BrowseModel.fullSizeLogo("https://cdn.example/fox.png", relativeTo: base))
        XCTAssertNil(BrowseModel.fullSizeLogo("/api/proxy/image?url=x", relativeTo: base))
    }

    /// PigTV#673: a light-page logo is asked for full size too, and the plain logo stands in when it cannot be had.
    func testALightPageLogoFallsBackToThePlainOne() {
        let base = URL(string: "http://tv.local:3000")
        XCTAssertEqual(BrowseModel.logoCandidates("/api/logo/den?on=light", relativeTo: base),
                       ["http://tv.local:3000/api/logo/den?on=light&size=full",
                        "http://tv.local:3000/api/logo/den?size=full", "/api/logo/den"])
        XCTAssertEqual(BrowseModel.logoCandidates("/api/logo/fox", relativeTo: base),
                       ["http://tv.local:3000/api/logo/fox?size=full", "/api/logo/fox"], "a channel's logo as before")
        XCTAssertEqual(BrowseModel.logoCandidates("https://cdn.example/fox.png", relativeTo: base), ["https://cdn.example/fox.png"])
    }

    func testDecodingNeverEnlargesAndLooksAreAnalysed() throws {
        let small = image(CGSize(width: 120, height: 60), colour: UIColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
        let decoded = try XCTUnwrap(BrowseModel.decodeLogo(try XCTUnwrap(png(small))))
        XCTAssertEqual(decoded.size.width * decoded.scale, 120)
        XCTAssertEqual(decoded.size.height * decoded.scale, 60)
        let red = TopShelfLogoLook.analyse(try XCTUnwrap(small.cgImage))
        XCTAssertFalse(red.transparent)
        XCTAssertFalse(red.needsPlate)
        XCTAssertGreaterThan(try XCTUnwrap(red.tint)[0], 0.6)
        // A dark mark on a clear background gets a light plate.
        let dark = image(CGSize(width: 100, height: 100), colour: UIColor(white: 0.05, alpha: 1), inset: 30)
        let look = TopShelfLogoLook.analyse(try XCTUnwrap(dark.cgImage))
        XCTAssertTrue(look.transparent)
        XCTAssertTrue(look.needsPlate)
    }

    func testCardsAreWrittenReusedChosenByTimeAndPruned() async throws {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("cards-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: container) }
        let logoURL = URL(string: "http://tv.local:3000/api/logo/fox")
        let entry = TopShelfSnapshot.Entry(id: "fox", sourceId: 1, name: "Fox Footy", number: nil, logo: logoURL, programmes: [
            .init(title: "AFL Live", start: now.addingTimeInterval(-600), end: now.addingTimeInterval(3000)),
            .init(title: "AFL 360", start: now.addingTimeInterval(3000), end: now.addingTimeInterval(6600))])
        let bare = TopShelfSnapshot.Entry(id: "tcm", sourceId: 1, name: "TCM", number: nil, logo: nil, programmes: [])
        let snapshot = TopShelfSnapshot(kind: "favourites", channels: [entry, bare], savedAt: now)
        var loads = 0
        let loader: TopShelfCardExport.LogoLoader = { _ in
            loads += 1
            return self.image(CGSize(width: 160, height: 72), colour: .systemGreen)
        }
        let rendered = await TopShelfCardExport.render(snapshot, logoSources: ["1:fox": "/api/logo/fox"], loader: loader,
                                                       container: container, now: now)
        XCTAssertEqual(loads, 1, "one logo load per channel")
        let cards = try XCTUnwrap(rendered.channels[0].cards)
        XCTAssertEqual(cards.count, 3, "now, next, and the channel alone")
        XCTAssertNil(cards[2].start)
        XCTAssertEqual(rendered.channels[1].cards?.count, 1, "a channel card without programme data")
        XCTAssertNil(rendered.channels[1].cards?[0].start)
        let directory = try XCTUnwrap(TopShelfCards.directory(in: container))
        XCTAssertEqual(Array(directory.pathComponents.suffix(3)), ["Library", "Caches", "topshelf"])
        // Each file is a 1816×1024 PNG.
        let file = try XCTUnwrap(TopShelfCards.fileURL(cards[0].file, in: container))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 1816)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 1024)
        // The extension's choice: the card for the programme on then, the
        // channel card, else the logo URL.
        XCTAssertEqual(rendered.channels[0].imageURL(at: now, container: container), file)
        XCTAssertEqual(rendered.channels[0].imageURL(at: now.addingTimeInterval(4000), container: container),
                       TopShelfCards.fileURL(cards[1].file, in: container))
        // #649: once both have ended, the channel's own card (before: the logo, stretched to the card's shape).
        XCTAssertEqual(rendered.channels[0].imageURL(at: now.addingTimeInterval(9000), container: container),
                       TopShelfCards.fileURL(cards[2].file, in: container))
        XCTAssertNotNil(rendered.channels[1].imageURL(at: now.addingTimeInterval(9000), container: container))
        XCTAssertEqual(TopShelfCards.renderedCount(for: rendered, in: container), 4)
        // A second run with the same content renders nothing new.
        let again = await TopShelfCardExport.render(snapshot, logoSources: ["1:fox": "/api/logo/fox"], loader: loader,
                                                    container: container, now: now)
        XCTAssertEqual(again, rendered)
        XCTAssertEqual(loads, 1, "existing cards are reused")
        // The snapshot round-trips its cards; older snapshots have none.
        XCTAssertEqual(TopShelfSnapshot.decode(try rendered.encoded()), rendered)
        // Stale files go; referenced ones stay.
        XCTAssertTrue(TopShelfCards.write(Data("old".utf8), named: "1_old-000000.png", in: container))
        let keep = Set(rendered.channels.flatMap { $0.cards ?? [] }.map(\.file))
        XCTAssertEqual(TopShelfCards.prune(keeping: keep, in: container), 1)
        XCTAssertEqual(TopShelfCards.renderedCount(for: rendered, in: container), 4)
        // A missing file falls back to the logo URL.
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(rendered.channels[0].imageURL(at: now, container: container), logoURL)
        // Sign-out removes them all.
        TopShelfCards.removeAll(in: container)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertEqual(TopShelfCards.renderedCount(for: rendered, in: container), 0)
    }

    // MARK: Helpers

    private func image(_ size: CGSize, colour: UIColor, inset: CGFloat = 0) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            colour.setFill()
            UIRectFill(CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset))
        }
    }

    private func png(_ image: UIImage) -> Data? { image.pngData() }

    // MARK: A2 (build 48): nothing the signed-out session still has in flight is published

    private func a2Container() throws -> URL {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("a2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        return container
    }

    private func a2Snapshot(_ name: String) -> TopShelfSnapshot {
        let entry = TopShelfSnapshot.Entry(id: "fox", sourceId: 1, name: name, number: nil,
                                           logo: URL(string: "http://tv.local:3000/api/logo/fox"), programmes: [
            .init(title: "AFL Live", start: now.addingTimeInterval(-600), end: now.addingTimeInterval(3000))])
        return TopShelfSnapshot(kind: "favourites", channels: [entry], savedAt: now)
    }

    private func a2Files(_ container: URL) -> [String] {
        let snapshot = TopShelfSnapshot.fileURL(in: container).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let cards = (TopShelfCards.directory(in: container)).flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        return (snapshot ? ["snapshot"] : []) + cards
    }

    func testSignOutWhileACardWaitsForItsLogoPublishesNothing() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        var release: CheckedContinuation<Void, Never>?
        var asked = false
        let loader: TopShelfCardExport.LogoLoader = { _ in
            asked = true
            await withCheckedContinuation { release = $0 }
            return self.image(CGSize(width: 160, height: 72), colour: .systemGreen)
        }
        TopShelfCardExport.schedule(a2Snapshot("Old Account"), logoSources: ["1:fox": "/api/logo/fox"], loader: loader,
                                    container: container, generation: TopShelfPublication.shared.current)
        for _ in 0..<5000 where release == nil { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertTrue(asked && release != nil, "the render is waiting for the logo")
        TopShelfExport.clear(container: container) // sign-out
        release?.resume()
        await TopShelfCardExport.finish()
        await TopShelfPublication.shared.idle()
        XCTAssertEqual(a2Files(container), [], "no snapshot and no card of the signed-out account")
    }

    /// PigTV#673 (review): a run replaced while it loads a logo writes no card: drawn without its logo under its final name,
    /// it would not be drawn again.
    func testARunCancelledDuringALogoLoadWritesNoCard() async throws {
        final class Gate { var held: CheckedContinuation<Void, Never>? }
        let channels = a2Snapshot("Fox")
        var games = a2Snapshot("Fox")
        games.channels = []
        games.games = [TopShelfSnapshot.Game(id: "g", title: "G", league: "NFL", clock: "Q1", sides: [
            .init(name: "Broncos", code: "DEN", logo: "/api/logo/den?on=light"), .init(name: "Jets", code: "NYJ", logo: nil),
        ], scores: nil, recording: false, channel: nil)]
        for snapshot in [channels, games] {
            let container = try a2Container()
            defer { try? FileManager.default.removeItem(at: container) }
            let gate = Gate(), generation = TopShelfPublication.shared.current
            let run = Task { @MainActor in
                await TopShelfCardExport.render(snapshot, logoSources: ["1:fox": "/api/logo/fox"], loader: { _ in
                    await withCheckedContinuation { gate.held = $0 }
                    return nil // as a load that was cancelled
                }, container: container, generation: generation)
            }
            for _ in 0..<5000 where gate.held == nil { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertNotNil(gate.held, "the render is waiting for the logo")
            run.cancel()
            gate.held?.resume()
            _ = await run.value
            await TopShelfPublication.shared.idle()
            XCTAssertEqual(a2Files(container), [])
        }
    }

    /// #313 item 1: the background export waits on `TopShelfCardExport.finish()` while it holds a background task, so the
    /// run must not finish before the snapshot is on disk. Before, the save went on in a detached task after the run had
    /// finished, and the app could be suspended between the two.
    func testARunIsFinishedOnlyOnceItsSnapshotIsWritten() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        TopShelfCardExport.schedule(a2Snapshot("Written"), logoSources: [:], loader: { _ in nil },
                                    container: container, generation: TopShelfPublication.shared.current)
        await TopShelfCardExport.finish()
        XCTAssertEqual(TopShelfSnapshot.read(container: container)?.channels.first?.name, "Written",
                       "on disk when the run says it has finished")
    }

    /// #313 (Codex medium): a run replaced while `finish()` waits on it (a guide load exports again mid-render) does not
    /// end the wait: the background hold lasts until the replacement's snapshot is written.
    func testFinishWaitsForARunThatReplacedTheOneItWasWaitingOn() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        final class Gates { var first: CheckedContinuation<Void, Never>?; var second: CheckedContinuation<Void, Never>?; var done = false }
        let gates = Gates()
        let generation = TopShelfPublication.shared.current
        TopShelfCardExport.schedule(a2Snapshot("First"), logoSources: ["1:fox": "/api/logo/fox"], loader: { _ in
            await withCheckedContinuation { gates.first = $0 }; return nil
        }, container: container, generation: generation)
        for _ in 0..<5000 where gates.first == nil { try await Task.sleep(nanoseconds: 2_000_000) }
        let waiting = Task { @MainActor in await TopShelfCardExport.finish(); gates.done = true }
        try await Task.sleep(nanoseconds: 20_000_000)
        TopShelfCardExport.schedule(a2Snapshot("Second"), logoSources: ["1:fox": "/api/logo/fox"], loader: { _ in
            await withCheckedContinuation { gates.second = $0 }; return nil
        }, container: container, generation: generation)
        for _ in 0..<5000 where gates.second == nil { try await Task.sleep(nanoseconds: 2_000_000) }
        gates.first?.resume() // the replaced run ends without saving
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(gates.done, "still held while the replacement renders")
        gates.second?.resume()
        await waiting.value
        XCTAssertEqual(TopShelfSnapshot.read(container: container)?.channels.first?.name, "Second", "released once it is written")
    }

    func testFinishEndsWhenTheSessionSignsOut() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        var gate: CheckedContinuation<Void, Never>?
        TopShelfCardExport.schedule(a2Snapshot("Old"), logoSources: ["1:fox": "/api/logo/fox"], loader: { _ in
            await withCheckedContinuation { gate = $0 }; return nil
        }, container: container, generation: TopShelfPublication.shared.current)
        for _ in 0..<5000 where gate == nil { try await Task.sleep(nanoseconds: 2_000_000) }
        let waiting = Task { @MainActor in await TopShelfCardExport.finish() }
        try await Task.sleep(nanoseconds: 20_000_000)
        TopShelfExport.clear(container: container) // sign-out
        gate?.resume()
        await waiting.value
        await TopShelfPublication.shared.idle()
        XCTAssertEqual(a2Files(container), [])
    }

    func testASaveFromARetiredSessionIsDropped() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        let old = TopShelfPublication.shared.current
        TopShelfExport.clear(container: container)
        TopShelfExport.save(a2Snapshot("Late Guide"), generation: old, container: container) // a late guide/favourites export
        try await Task.sleep(nanoseconds: 200_000_000) // time for a detached write to reach the file queue
        await TopShelfPublication.shared.idle()
        XCTAssertEqual(a2Files(container), [])
        // The next session publishes as usual.
        TopShelfExport.save(a2Snapshot("New Account"), generation: TopShelfPublication.shared.current, container: container)
        for _ in 0..<750 where a2Files(container).isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        await TopShelfPublication.shared.idle()
        XCTAssertEqual(a2Files(container), ["snapshot"])
        XCTAssertEqual(TopShelfSnapshot.read(container: container)?.channels.first?.name, "New Account")
    }

    func testAClearRightAfterASaveLeavesNothing() async throws {
        let container = try a2Container()
        defer { try? FileManager.default.removeItem(at: container) }
        TopShelfExport.lastWritten = nil
        TopShelfExport.save(a2Snapshot("Old Account"), generation: TopShelfPublication.shared.current, container: container)
        TopShelfExport.clear(container: container)
        for _ in 0..<20 { await TopShelfPublication.shared.idle(); try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(a2Files(container), [], "the clear runs after the save it follows, never before")
    }

    // MARK: A2-R (build 52): the clear is ordered before the next session's export, not by a generation

    /// Waits for `condition` by yielding (a bounded number of times), never for a time.
    private func waitFor(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<100_000 where !condition() { await Task.yield() }
        XCTAssertTrue(condition(), what)
    }

    func testAClearHeldBeforeItIsQueuedNeverRemovesTheNextSessionsSnapshotOrCards() async throws {
        let container = try a2Container()
        let gate = A2RGate()
        TopShelfPublication.beforeQueueing = { label in await gate.pass(label) }
        defer {
            TopShelfPublication.beforeQueueing = nil
            gate.release()
            try? FileManager.default.removeItem(at: container)
        }
        TopShelfExport.lastWritten = nil
        // Sign-out. Its removal is either queued already or (a clear that queues from a detached
        // task) held at the barrier before it is queued - the order the review found.
        let beforeClear = TopShelfPublication.shared.queuedCount
        TopShelfExport.clear(container: container)
        await waitFor("the clear is queued or held") { TopShelfPublication.shared.queuedCount > beforeClear || gate.isHeld }

        // The next session signs in at once: the same generation the clear left behind.
        let generation = TopShelfPublication.shared.current
        let card = "a2r-new-session.png"
        let cardWritten = await TopShelfPublication.shared.run(ifCurrent: generation, label: "card") {
            TopShelfCards.write(Data([1, 2, 3]), named: card, in: container)
        }
        XCTAssertEqual(cardWritten, true)
        var snapshot = a2Snapshot("New Account")
        snapshot.channels[0].cards = [TopShelfSnapshot.Card(file: card, start: nil, end: nil)]
        let beforeSave = TopShelfPublication.shared.queuedCount
        TopShelfExport.save(snapshot, generation: generation, container: container)
        await waitFor("the save is queued") { TopShelfPublication.shared.queuedCount > beforeSave }
        await TopShelfPublication.shared.idle()
        XCTAssertNotNil(TopShelfSnapshot.read(container: container), "published")

        // Whatever was held now goes on the queue, and everything queued runs.
        let held = gate.isHeld
        let beforeRelease = TopShelfPublication.shared.queuedCount
        gate.release()
        if held { await waitFor("the held clear is queued") { TopShelfPublication.shared.queuedCount > beforeRelease } }
        await TopShelfPublication.shared.idle()

        XCTAssertEqual(TopShelfSnapshot.read(container: container)?.channels.first?.name, "New Account",
                       "the next session's snapshot is not removed by the earlier sign-out")
        XCTAssertTrue(TopShelfCards.exists(card, in: container), "nor its card")
        XCTAssertTrue(snapshot.sameContent(as: TopShelfExport.lastWritten), "what is remembered as written is on disk")
    }
}

/// A2-R: holds the sign-out clear's queueing (label "clear") until released; everything else passes.
private final class A2RGate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Void, Never>?
    private var released = false

    var isHeld: Bool { lock.withLock { waiting != nil } }

    func pass(_ label: String) async {
        guard label == "clear" else { return }
        await withCheckedContinuation { continuation in
            let go = lock.withLock { () -> Bool in
                if released { return true }
                waiting = continuation
                return false
            }
            if go { continuation.resume() }
        }
    }

    func release() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { waiting = nil }
            return waiting
        }
        continuation?.resume()
    }
}
