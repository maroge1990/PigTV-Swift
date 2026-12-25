import SwiftUI
import ImageIO
import CryptoKit
import UniformTypeIdentifiers
import os
import PigBase
import PigShared
import SportCore

// Build 32 (Mark: "the logos are very pixelated when blown up to that size
// … it's worse than nothing right now"). The Top Shelf's 16:9 items were
// channel logos, mostly the server's 320 px thumbnails, stretched by tvOS to
// fill a 1816×1024 image. Now the app renders its own card per channel and
// programme and the extension shows those files:
//
//  - Size: Apple's Top Shelf guidance for sectioned 16:9 (`.hdtv`) items is
//    908×512 at 1x (852×480 focused safe area); cards are drawn at 908×512
//    points with scale 2, so 1816×1024 px PNGs (tvOS scales down for 1080p).
//  - Design: a dark PigTV card (a subtle gradient with a faint wash of the
//    logo's dominant colour, like Home's hero); the logo centred in the
//    upper part at no more than its native pixel size (1 logo px = 1 card
//    px; never upscaled, so a small logo stays small and sharp); a dark
//    logo with a transparent background sits on a light plate so it can be
//    seen; the programme title in bold (up to 2 lines); a small LIVE and
//    time line; a thin pink progress bar, the only pink.
//  - Logos: the server's full-size `/api/logo/<key>?size=full` for logo-cache
//    paths (an older server ignores the query and sends its thumbnail),
//    else the plain URL, else the in-memory thumbnail.
//  - Files: `<group>/Library/Caches/topshelf/<channel>-<content hash>.png`.
//    The name changes with the content, so tvOS never shows a cached copy of
//    an older card; an existing file is reused without rendering; files no
//    longer referenced are deleted after the snapshot is written.
//  - One card for the programme on now (with progress at render time) and
//    one for the next (drawn as it will look when it is on), or a channel
//    card when there is no programme data. The extension picks the card for
//    the current time, else falls back to the logo URL.

/// Pure sizing for the card (tested).
nonisolated package enum TopShelfCardLayout {
    /// The card in points (Apple's 16:9 Top Shelf size at 1x).
    package static let size = CGSize(width: 908, height: 512)
    /// Render scale: 1816×1024 px files.
    package static let scale: CGFloat = 2
    /// The largest the logo may be drawn, in points.
    /// Mark, 22 Dec 2026 ("Same size, no tile"): every channel's logo fills this one box, so a small one (most are 190 px
    /// wide) no longer looks lost beside a big one.
    package static let logoBox = CGSize(width: 360, height: 150)
    /// A small logo is enlarged to fill the box, at most this many times its own size (past that it blurs).
    package static let logoMost: CGFloat = 3
    /// Bumped whenever the design changes, so every card is redrawn.
    /// 2: D-85 (S1 live marker, S6 solid text): every cached card is drawn again.
    /// 3: every logo at one size.
    package static let version = 4

    /// The logo's drawn size in points: its native pixel size at the render
    /// scale (one logo pixel per card pixel), fitted to `box` keeping its
    /// aspect ratio, enlarged at most `logoMost` times.
    package static func logoSize(pixelSize: CGSize, box: CGSize = logoBox, scale: CGFloat = scale) -> CGSize {
        guard pixelSize.width > 0, pixelSize.height > 0, scale > 0 else { return .zero }
        let native = CGSize(width: pixelSize.width / scale, height: pixelSize.height / scale)
        let fit = min(logoMost, box.width / native.width, box.height / native.height)
        return CGSize(width: native.width * fit, height: native.height * fit)
    }

    /// Progress through a programme, 0…1 (nil outside it).
    package static func progress(start: Date, end: Date, at date: Date) -> Double? {
        guard end > start, date >= start, date < end else { return nil }
        return date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }

    /// #232: a live game's carousel card in points (1920×1080 px at `scale`, Apple's carousel image size).
    package static let gameSize = CGSize(width: 960, height: 540)
    /// #232: a team's badge on the game card, in points.
    package static let gameBadge: CGFloat = 180

    /// #232: a game card's file name: the game plus a hash of everything drawn.
    package static func gameFileName(id: String, content: String) -> String {
        let game = id.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined().prefix(40)
        let digest = SHA256.hash(data: Data("game-v\(version)|\(content)".utf8))
        return "game-\(game)-\(digest.prefix(6).map { String(format: "%02x", $0) }.joined()).png"
    }

    /// A card's file name: the channel plus a hash of everything drawn, so
    /// different content never reuses a name (tvOS caches images by URL).
    package static func fileName(sourceId: Int, id: String, content: String) -> String {
        let channel = "\(sourceId)_\(id)".map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined().prefix(48)
        let digest = SHA256.hash(data: Data("v\(version)|\(content)".utf8))
        return "\(channel)-\(digest.prefix(6).map { String(format: "%02x", $0) }.joined()).png"
    }
}

/// What a logo looks like, for the card's wash and plate.
nonisolated package struct TopShelfLogoLook: Equatable, Sendable {
    /// Saturation-weighted average colour of its visible pixels (0…1 RGB).
    package var tint: [Double]?
    /// Mean brightness (HSB value: the brightest channel) of its visible
    /// pixels, so a deep red or blue mark does not count as dark.
    package var luminance: Double
    /// Whether any part is transparent (a mark on a clear background).
    package var transparent: Bool

    /// A dark mark on a clear background would vanish on the dark card.
    package var needsPlate: Bool { transparent && luminance < 0.3 }

    package static func analyse(_ image: CGImage) -> TopShelfLogoLook {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return TopShelfLogoLook(tint: nil, luminance: 0.5, transparent: false) }
        var weighted = [0.0, 0.0, 0.0], weights = 0.0, luminance = 0.0, visible = 0.0
        var transparent = false
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            if alpha < 0.9 { transparent = true }
            guard alpha > 0.5 else { continue }
            let rgb = (0..<3).map { Double(pixels[index + $0]) / 255 / alpha }
            let high = rgb.max() ?? 0, low = rgb.min() ?? 0
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = saturation * high + 0.02
            for channel in 0..<3 { weighted[channel] += rgb[channel] * weight }
            weights += weight
            luminance += high
            visible += 1
        }
        guard visible > 0 else { return TopShelfLogoLook(tint: nil, luminance: 0.5, transparent: true) }
        let tint = weighted.map { min(1, $0 / weights) }
        let saturated = (tint.max() ?? 0) - (tint.min() ?? 0) > 0.12
        return TopShelfLogoLook(tint: saturated ? tint : nil, luminance: luminance / visible, transparent: transparent)
    }
}

/// What one card shows.
nonisolated package struct TopShelfCardContent: Equatable, Sendable {
    package var channel: String
    /// The programme (nil: a channel card).
    package var title: String?
    /// S1 (D-85): the red dot and "On now" are drawn before this line when set.
    package var live: Bool
    /// "7:30 – 9:00 pm" (empty on a channel card).
    package var line: String
    /// Pink bar, 0…1 (nil: none).
    package var progress: Double?

    /// Everything drawn except the logo image (for the file name).
    package var key: String {
        [channel, title ?? "-", live ? "live" : "-", line, progress.map { String(Int(($0 * 20).rounded())) } ?? "-"]
            .joined(separator: "|")
    }
}

/// The card itself (also shown by the topshelf-cards fixture).
package struct TopShelfCardView: View {
    package let content: TopShelfCardContent
    package let logo: UIImage?
    package let look: TopShelfLogoLook?

    private var tint: Color {
        guard let rgb = look?.tint else { return Color.pigAccent }
        return Color(artworkRGB: rgb)
    }

    package var body: some View {
        ZStack {
            LinearGradient(colors: [Color.pigMediaSolidPanel, Color.pigMediaCanvas], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [tint.opacity(look?.tint == nil && logo != nil ? 0.16 : 0.34), .clear],
                           center: UnitPoint(x: 0.5, y: 0.22), startRadius: 10, endRadius: 560)
            LinearGradient(colors: [.clear, Color.pigMediaCanvas.opacity(0.45)], startPoint: .center, endPoint: .bottom)
            VStack(spacing: 0) {
                logoArea.frame(maxWidth: .infinity).frame(height: 268)
                Spacer(minLength: 0)
                text.padding(.horizontal, PigSpacing.section).padding(.bottom, PigSpacing.xl)
            }
        }
        .frame(width: TopShelfCardLayout.size.width, height: TopShelfCardLayout.size.height)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var logoArea: some View {
        if let logo {
            let size = TopShelfCardLayout.logoSize(pixelSize: CGSize(width: logo.size.width * logo.scale,
                                                                     height: logo.size.height * logo.scale))
            Image(uiImage: logo)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
                .padding(look?.needsPlate == true ? PigSpacing.m : 0)
                .background {
                    if look?.needsPlate == true {
                        RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.pigMediaText.opacity(0.92))
                    }
                }
                .shadow(color: Color.pigShadow.opacity(0.35), radius: 18, y: 8)
                .padding(.top, PigSpacing.xl)
        } else {
            // No logo: the pig, small and quiet, and the channel's name.
            VStack(spacing: PigSpacing.m) {
                PigBrandMark(width: 84, height: 68).opacity(0.85)
                if content.title != nil {
                    Text(content.channel).font(.system(size: PigType.sectionTitle, weight: .semibold)).foregroundStyle(Color.pigMediaText)
                        .lineLimit(1)
                }
            }
            .padding(.top, PigSpacing.xl)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text(content.title ?? content.channel)
                .font(.system(size: PigType.pageTitle, weight: .bold))
                .foregroundStyle(Color.pigMediaText)
                .lineLimit(2)
                .pigMinimumScale(0.8, size: PigType.pageTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: PigSpacing.s) {
                if content.live {
                    // S1 (D-85): the red dot and words in the live-text red, no badge. "On now", whatever is on (Mark, 25 Dec
                    // 2026): the word Live is for a live broadcast.
                    PigLiveLabel(text: "On now", font: .system(size: PigType.body, weight: .semibold), identifier: "topshelf.live")
                }
                if !content.line.isEmpty {
                    Text(content.line)
                        .font(.system(size: PigType.body, weight: .medium))
                        .foregroundStyle(Color.pigMediaText)
                        .lineLimit(1)
                }
            }
            if let progress = content.progress {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.pigMediaText.opacity(0.18))
                        Capsule().fill(Color.pigAccent)
                            .frame(width: max(6, geometry.size.width * min(1, max(0, progress))))
                    }
                }
                .frame(height: 6)
            }
        }
    }
}

/// #232 (D-66): what a live game's carousel card shows: both teams' badges and names (or the game's title). No score
/// and no clock: the Top Shelf's text carries them, so Hide scores clears a score without a redraw and the card is
/// drawn once per game.
nonisolated package struct TopShelfGameCardContent: Equatable, Sendable {
    package var title: String
    package var sides: [TopShelfSnapshot.Game.Side]?

    package init(_ game: TopShelfSnapshot.Game) {
        title = game.title
        sides = game.sides?.count == 2 ? game.sides : nil
    }

    /// Everything drawn except the logo images (for the file name).
    package var key: String {
        ([title] + (sides ?? []).flatMap { [$0.name, $0.code, $0.logo ?? "-"] }).joined(separator: "|")
    }
}

/// #232: the game card (the carousel slide's picture): the dark PigTV card with each team's badge (its logo on a light
/// disc, else its code) above its name, "v" between them.
package struct TopShelfGameCardView: View {
    package let content: TopShelfGameCardContent
    /// One per side, nil where a logo could not be loaded.
    package let logos: [UIImage?]

    package var body: some View {
        ZStack {
            LinearGradient(colors: [Color.pigMediaSolidPanel, Color.pigMediaCanvas], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color.pigAccent.opacity(0.18), .clear],
                           center: UnitPoint(x: 0.5, y: 0.3), startRadius: 10, endRadius: 520)
            LinearGradient(colors: [.clear, Color.pigMediaCanvas.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            Group {
                if let sides = content.sides, sides.count == 2 {
                    HStack(alignment: .top, spacing: PigSpacing.section) {
                        badge(sides[0], logo: logos.first ?? nil)
                        Text("v")
                            .font(.system(size: PigType.pageTitle, weight: .semibold))
                            .foregroundStyle(Color.pigMediaText)
                            .frame(height: TopShelfCardLayout.gameBadge)
                        badge(sides[1], logo: logos.count > 1 ? logos[1] : nil)
                    }
                } else {
                    VStack(spacing: PigSpacing.m) {
                        PigBrandMark(width: 84, height: 68).opacity(0.85)
                        Text(content.title)
                            .font(.system(size: PigType.pageTitle, weight: .bold))
                            .foregroundStyle(Color.pigMediaText)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, PigSpacing.section)
                }
            }
            // Above the middle: the system draws the slide's text over the lower part.
            .padding(.bottom, PigSpacing.empty * 2)
        }
        .frame(width: TopShelfCardLayout.gameSize.width, height: TopShelfCardLayout.gameSize.height)
        .environment(\.colorScheme, .dark)
    }

    private func badge(_ side: TopShelfSnapshot.Game.Side, logo: UIImage?) -> some View {
        VStack(spacing: PigSpacing.m) {
            ZStack {
                Circle().fill(Color.pigMediaText.opacity(logo == nil ? 0.14 : 0.92))
                if let logo {
                    Image(uiImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(PigSpacing.xl)
                } else {
                    Text(side.code)
                        .font(.system(size: PigType.hero, weight: .heavy))
                        .foregroundStyle(Color.pigMediaText)
                        .lineLimit(1)
                        .pigMinimumScale(0.5, size: PigType.hero)
                        .padding(.horizontal, PigSpacing.m)
                }
            }
            .frame(width: TopShelfCardLayout.gameBadge, height: TopShelfCardLayout.gameBadge)
            .shadow(color: Color.pigShadow.opacity(0.35), radius: 18, y: 8)
            Text(side.name)
                .font(.system(size: PigType.sectionTitle, weight: .semibold))
                .foregroundStyle(Color.pigMediaText)
                .lineLimit(1)
                .pigMinimumScale(0.8, size: PigType.sectionTitle)
                .frame(width: TopShelfCardLayout.gameBadge * 1.5)
        }
    }
}

/// Renders the snapshot's cards and saves the snapshot pointing at them.
@MainActor
package enum TopShelfCardExport {
    private static var task: Task<Void, Never>?
    /// #313 (Codex medium): moves with every run scheduled, so `finish()` can tell a run replaced while it waited.
    private static var revision = 0
    /// The last run's result, for the fixture screen and tests.
    private(set) package static var lastRendered: TopShelfSnapshot?

    package typealias LogoLoader = @MainActor (String) async -> UIImage?

    /// Replaces any run in progress with one for `snapshot`, published under `generation` (A2).
    package static func schedule(_ snapshot: TopShelfSnapshot, logoSources: [String: String], loader: @escaping LogoLoader,
                         container: URL? = AppGroupStorage.containerURL, generation: Int) {
        task?.cancel()
        revision += 1
        task = Task { @MainActor in
            let rendered = await render(snapshot, logoSources: logoSources, loader: loader, container: container, generation: generation)
            guard !Task.isCancelled, generation == TopShelfPublication.shared.current else { return }
            lastRendered = rendered
            // #313: the run ends once the snapshot is on disk (`finish()` waits for it).
            await TopShelfExport.save(rendered, pruneCardsIn: container, generation: generation, container: container)?.value
        }
    }

    /// A2: sign-out stops the run in progress.
    package static func cancel() {
        task?.cancel()
        task = nil
    }

    /// Waits for the current run, its snapshot written (fixtures, tests and the background export). #313 (Codex medium):
    /// a run replaced while it waits (a guide or favourites load exports again) is followed to its replacement, so the
    /// background export's hold lasts until the latest run has written; sign-out (`cancel()`) ends the wait.
    package static func finish() async {
        while let current = task {
            let waited = revision
            await current.value
            if revision == waited { return }
        }
    }

    /// The snapshot with each entry's cards, rendering only cards whose files
    /// do not exist yet.
    package static func render(_ snapshot: TopShelfSnapshot, logoSources: [String: String], loader: LogoLoader,
                       container: URL?, now: Date = Date(), generation: Int? = nil) async -> TopShelfSnapshot {
        guard container != nil else { return snapshot }
        var result = snapshot
        var logos: [String: LoadedLogo] = [:]
        for (index, entry) in snapshot.channels.enumerated() {
            if Task.isCancelled { return snapshot }
            let logoKey = entry.logo?.absoluteString ?? ""
            var cards: [TopShelfSnapshot.Card] = []
            for (content, slot) in contents(for: entry, now: now) {
                let name = TopShelfCardLayout.fileName(sourceId: entry.sourceId, id: entry.id,
                                                       content: content.key + "|" + logoKey)
                if !TopShelfCards.exists(name, in: container) {
                    let logo: LoadedLogo
                    if let loaded = logos[logoKey] {
                        logo = loaded
                    } else {
                        var image: UIImage?
                        if let source = logoSources["\(entry.sourceId):\(entry.id)"] { image = await loader(source) }
                        if Task.isCancelled { return snapshot } // a load cut short: no card without its logo under its name
                        logo = LoadedLogo(image: image, look: image?.cgImage.map(TopShelfLogoLook.analyse))
                        logos[logoKey] = logo
                    }
                    guard let png = renderPNG(content, logo: logo.image, look: logo.look) else { continue }
                    // A2: on the Top Shelf file queue, and not at all once the session is retired.
                    let written = await TopShelfPublication.shared.run(ifCurrent: generation, label: "card") {
                        TopShelfCards.write(png, named: name, in: container)
                    }
                    guard written == true else { if written == nil { return snapshot }; continue }
                    // Keep the main thread free between cards.
                    await Task.yield()
                }
                cards.append(TopShelfSnapshot.Card(file: name, start: slot?.start, end: slot?.end))
            }
            result.channels[index].cards = cards.isEmpty ? nil : cards
        }
        // #232: each live game's card (drawn once per game: no score or clock on it).
        for (index, game) in (snapshot.games ?? []).enumerated() {
            if Task.isCancelled { return snapshot }
            let content = TopShelfGameCardContent(game)
            let name = TopShelfCardLayout.gameFileName(id: game.id, content: content.key)
            if !TopShelfCards.exists(name, in: container) {
                var images: [UIImage?] = []
                for side in content.sides ?? [] {
                    guard let source = side.logo else { images.append(nil); continue }
                    if let loaded = logos[source] { images.append(loaded.image); continue }
                    let image = await loader(source)
                    if Task.isCancelled { return snapshot } // as above
                    logos[source] = LoadedLogo(image: image, look: nil)
                    images.append(image)
                }
                guard let png = renderGamePNG(content, logos: images) else { continue }
                let written = await TopShelfPublication.shared.run(ifCurrent: generation, label: "card") {
                    TopShelfCards.write(png, named: name, in: container)
                }
                guard written == true else { if written == nil { return snapshot }; continue }
                await Task.yield()
            }
            result.games?[index].image = name
        }
        return result
    }

    /// Now and next, then always the channel alone (#649): the picture once both have ended and the app has not run since,
    /// and the only one without programme data.
    package static func contents(for entry: TopShelfSnapshot.Entry, now: Date) -> [(TopShelfCardContent, TopShelfSnapshot.Slot?)] {
        let slots = entry.programmes.filter { $0.end > now }.prefix(2)
        let channelAlone = TopShelfCardContent(channel: entry.name, title: nil, live: true, line: "", progress: nil)
        return slots.map { slot -> (TopShelfCardContent, TopShelfSnapshot.Slot?) in
            let times = "\(slot.start.formatted(date: .omitted, time: .shortened)) – \(slot.end.formatted(date: .omitted, time: .shortened))"
            // The next programme is drawn as it will look while it is on.
            let progress = TopShelfCardLayout.progress(start: slot.start, end: slot.end, at: now)
            return (TopShelfCardContent(channel: entry.name, title: slot.title, live: true, line: times,
                                        progress: progress ?? 0), slot)
        } + [(channelAlone, nil)]
    }

    package static func renderPNG(_ content: TopShelfCardContent, logo: UIImage?, look: TopShelfLogoLook?) -> Data? {
        renderPNG(TopShelfCardView(content: content, logo: logo, look: look), name: content.channel)
    }

    /// #232: a live game's card.
    package static func renderGamePNG(_ content: TopShelfGameCardContent, logos: [UIImage?]) -> Data? {
        renderPNG(TopShelfGameCardView(content: content, logos: logos), name: content.title)
    }

    private static func renderPNG<Card: View>(_ card: Card, name: String) -> Data? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = TopShelfCardLayout.scale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else {
            TopShelfLog.logger.error("cards: render failed for \(name, privacy: .public)")
            return nil
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

private struct LoadedLogo {
    var image: UIImage?
    var look: TopShelfLogoLook?
}

// MARK: Logos

extension BrowseModel {
    /// Each snapshot entry's logo as the app knows it ("sourceId:id" →
    /// relative path, absolute URL or fixture key). Review of 386 (medium): never the launch's small first page's rows
    /// (`guideIsPreview`): a favourite then draws its own logo, as its entry uses its own slots.
    package func topShelfLogoSources(for snapshot: TopShelfSnapshot) -> [String: String] {
        var sources: [String: String] = [:]
        for entry in snapshot.channels {
            let key = "\(entry.sourceId):\(entry.id)"
            let identity = entry.stableId.map { Channel.identityKey(sourceId: entry.sourceId, stableId: $0) } ?? key // #646
            if !guideIsPreview, let row = guideRow(id: key, identityKey: identity), let logo = logo(for: row) { sources[key] = logo }
            else if let favourite = favourites.first(where: { $0.identityKey == identity }) ?? favourites.first(where: { $0.id == key && $0.stableId == nil }),
                    let logo = logo(for: favourite) { sources[key] = logo }
        }
        return sources
    }

    /// The server's full-size logo: `/api/logo/<key>?size=full` for its logo
    /// cache paths; nil for any other URL.
    nonisolated package static func fullSizeLogo(_ logo: String, relativeTo base: URL?) -> String? {
        guard let url = URL(string: logo, relativeTo: base)?.absoluteURL, url.path.hasPrefix("/api/logo/"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = (parts.queryItems ?? []).filter { $0.name != "size" }
        items.append(URLQueryItem(name: "size", value: "full"))
        parts.queryItems = items
        return parts.url?.absoluteString
    }

    /// Where a card's logo may be had, best first: full size, then the URL as it is. A light-page logo is asked for once,
    /// then its plain one the same way: the cards wait for each answer.
    nonisolated package static func logoCandidates(_ logo: String, relativeTo base: URL?) -> [String] {
        let plain = ArtworkKey.offLight(logo) ?? logo
        let light = plain == logo ? nil : fullSizeLogo(logo, relativeTo: base)
        return [light, fullSizeLogo(plain, relativeTo: base), plain].compactMap { $0 }
    }

    /// The logo at the best resolution available (`logoCandidates`), else the thumbnail already decoded for the guide.
    package func topShelfLogoImage(_ logo: String) async -> UIImage? {
        #if DEBUG
        if isFixture { return GuideFixtures.topShelfLogo(logo) ?? ChannelArtwork.cachedImage(for: logo, address: client.address) }
        #endif
        for candidate in Self.logoCandidates(logo, relativeTo: client.address.url) {
            guard let data = await withTimeout(seconds: 8, { [client] in try? await client.artworkData(candidate, cancellable: true) }) ?? nil
            else { continue }
            if let image = await Task.detached(priority: .utility, operation: { Self.decodeLogo(data) }).value { return image }
        }
        return [logo, ArtworkKey.offLight(logo)].compactMap { $0 }
            .compactMap { ChannelArtwork.cachedImage(for: $0, address: client.address) }.first
    }

    /// Decodes at native size (capped at 2048 px, never enlarged).
    nonisolated package static func decodeLogo(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image, scale: 1, orientation: .up)
    }
}

/// `operation`'s result, or nil if it takes longer than `seconds`.
@MainActor
private func withTimeout<T: Sendable>(seconds: Double, _ operation: @escaping @MainActor () async -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: .seconds(seconds))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}
