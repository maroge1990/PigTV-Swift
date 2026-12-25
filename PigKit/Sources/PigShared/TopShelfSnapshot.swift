import Foundation
import os

// A4.1: shared by the app and its extensions (the Top Shelf). The app writes a small snapshot of up to 12 channels into the App
// Group container whenever the guide or favourites load; extensions only
// read it and never touch the network. Nothing secret goes in: channel
// identity, name, number, an absolute logo URL (served unauthenticated by
// the server's /api/logo route, or the provider's own URL) and a day of programme
// titles and times.

nonisolated public struct TopShelfSnapshot: Codable, Equatable, Sendable {
    public static let appGroup = AppGroupStorage.appGroup
    public static let fileName = "topshelf-snapshot.json"
    public static let limit = 12
    /// #649: how far ahead a channel's programmes are kept.
    public static let programmeSpan: TimeInterval = 24 * 3600

    /// "favourites" or "channels" (the first rows of the lineup).
    public var kind: String
    public var channels: [Entry]
    public var savedAt: Date
    /// #232 (D-66): the live games, for the carousel the Top Shelf shows instead of the channels while any is live. Nil
    /// (absent in older snapshots) or empty: nothing live, the channels as before. Scores are written only when the
    /// household shows them and nobody is recording the game.
    public var games: [Game]? = nil
    /// When the Sport front page answer the games came from was received; the extension shows them only while it is
    /// recent (`liveGames(at:)`), since a game's clock and score are as they were then.
    public var gamesAt: Date? = nil

    /// #232: at most this many games on the carousel.
    public static let gameLimit = 10
    /// #232: how long after its answer a live game stays on the Top Shelf without a newer one (the app writes every
    /// minute while it is open, and once as it goes to the background).
    public static let gamesMaxAge: TimeInterval = 15 * 60

    nonisolated public struct Entry: Codable, Equatable, Sendable {
        public var id: String
        public var sourceId: Int
        public var name: String
        public var number: Int?
        public var logo: URL?
        /// Now, then what follows for about a day (`programmeSpan`), in order; any may be missing.
        public var programmes: [Slot]
        /// Build 32 (tvOS): card images the app rendered for this channel,
        /// in the App Group's `Library/Caches/topshelf/`. Absent in older
        /// snapshots and when rendering failed (the logo URL is used then).
        public var cards: [Card]? = nil
        /// #646: the channel's own identity, for the play link: `id` is a position in the provider's list, which another
        /// channel may have by the time it is pressed. Absent in older snapshots and from an older server.
        public var stableId: String? = nil

        /// The item's title: the channel name. Build 29 dropped the "503 · "
        /// prefix (Mark: channel numbers are not important to him); the number
        /// is still saved for the play link.
        public var title: String { name }

        /// What is on at `date` among the saved slots.
        public func programme(at date: Date) -> Slot? {
            programmes.first { $0.start <= date && date < $0.end }
        }

        public var playURL: URL { PigTVLink.playURL(sourceId: sourceId, id: id, name: name, number: number, stableId: stableId) }

        /// The card for `date`: the one drawn for the programme on then, or
        /// the channel's own card (no programme) when there is one.
        public func card(at date: Date) -> Card? {
            cards?.first { card in
                guard let start = card.start, let end = card.end else { return false }
                return start <= date && date < end
            } ?? cards?.first { $0.start == nil }
        }

        /// What the Top Shelf item shows: the rendered card's file URL when
        /// one applies and exists, else the logo's URL (the pre-build-32
        /// behaviour).
        public func imageURL(at date: Date, container: URL? = AppGroupStorage.containerURL) -> URL? {
            if let card = card(at: date), let url = TopShelfCards.fileURL(card.file, in: container),
               FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            return logo
        }

        public init(
            id: String,
            sourceId: Int,
            name: String,
            number: Int? = nil,
            logo: URL? = nil,
            programmes: [Slot],
            cards: [Card]? = nil,
            stableId: String? = nil
        ) {
            self.stableId = stableId
            self.id = id
            self.sourceId = sourceId
            self.name = name
            self.number = number
            self.logo = logo
            self.programmes = programmes
            self.cards = cards
        }
    }

    /// A rendered card (build 32): its file name in the cards directory and
    /// the programme it shows (both nil for a channel-only card).
    nonisolated public struct Card: Codable, Equatable, Sendable {
        public var file: String
        public var start: Date?
        public var end: Date?

        public init(file: String, start: Date? = nil, end: Date? = nil) {
            self.file = file
            self.start = start
            self.end = end
        }
    }

    nonisolated public struct Slot: Codable, Equatable, Sendable {
        public var title: String
        public var start: Date
        public var end: Date

        public init(title: String, start: Date, end: Date) {
            self.title = title
            self.start = start
            self.end = end
        }
    }

    /// #232 (D-66): one live game on the Top Shelf carousel, as the app drew it from the Sport front page's answer.
    /// Nothing secret: names, a same-server logo path, the league, the clock, the channel's identity for the play link.
    nonisolated public struct Game: Codable, Equatable, Sendable {
        public var id: String
        /// The game's own title ("Mexico City Grand Prix"), shown when it has no two sides.
        public var title: String
        /// The league as the app names it ("NFL", "Premier League").
        public var league: String
        /// Where the game is up to ("Q4 2:14", "2nd half 67'", "On air · starts 3:10 pm").
        public var clock: String
        /// Both competitors in the server's order; nil for a game without two (a race).
        public var sides: [Side]?
        /// One per side, only when the household shows scores and nobody is recording the game (D-66); else nil.
        public var scores: [String]?
        /// Someone in the household is recording it: "Recording" shows in place of the score.
        public var recording: Bool
        /// The game's best channel (the server's first), for Play; nil without one (Play then opens the game).
        public var channel: Channel?
        /// The card image the app rendered (a file name in the cards directory), else nil.
        public var image: String? = nil

        nonisolated public struct Side: Codable, Equatable, Sendable {
            public var name: String
            /// The team's short code ("GB"), drawn in its badge when there is no logo.
            public var code: String
            /// A same-server logo path ("/api/logo/…"), for the app's render only.
            public var logo: String?

            public init(name: String, code: String, logo: String? = nil) {
                self.name = name
                self.code = code
                self.logo = logo
            }
        }

        nonisolated public struct Channel: Codable, Equatable, Sendable {
            public var sourceId: Int
            public var id: String
            public var name: String
            public var number: Int?
            /// #646: as `Entry.stableId`.
            public var stableId: String? = nil

            public init(sourceId: Int, id: String, name: String, number: Int? = nil, stableId: String? = nil) {
                self.stableId = stableId
                self.sourceId = sourceId
                self.id = id
                self.name = name
                self.number = number
            }
        }

        /// "Green Bay Packers v Chicago Bears", or the game's title.
        public var matchup: String {
            guard let sides, sides.count == 2 else { return title }
            return "\(sides[0].name) v \(sides[1].name)"
        }

        /// The score between the names when it may be shown ("Green Bay Packers 21 – 17 Chicago Bears"), else the matchup.
        public var headline: String {
            guard !recording, let sides, sides.count == 2, let scores, scores.count == 2 else { return matchup }
            return "\(sides[0].name) \(scores[0]) – \(scores[1]) \(sides[1].name)"
        }

        /// The line over the title: the league, where the game is up to, and "Recording" for a game being recorded.
        public var context: String {
            ([league, clock] + (recording ? ["Recording"] : [])).filter { !$0.isEmpty }.joined(separator: " · ")
        }

        /// Play: the best channel; without one, the game.
        public var playURL: URL {
            guard let channel else { return gameURL }
            return PigTVLink.playURL(sourceId: channel.sourceId, id: channel.id, name: channel.name, number: channel.number,
                                     stableId: channel.stableId)
        }

        /// The game's card in the app.
        public var gameURL: URL { PigTVLink.gameURL(id: id) }

        /// The rendered card's file URL when it exists.
        public func imageURL(container: URL? = AppGroupStorage.containerURL) -> URL? {
            guard let image, let url = TopShelfCards.fileURL(image, in: container),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }

        /// The same game with no score (Hide scores switched on: the saved file must not keep one).
        public var withoutScores: Game {
            var game = self
            game.scores = nil
            return game
        }

        public init(
            id: String,
            title: String,
            league: String,
            clock: String,
            sides: [Side]? = nil,
            scores: [String]? = nil,
            recording: Bool,
            channel: Channel? = nil,
            image: String? = nil
        ) {
            self.id = id
            self.title = title
            self.league = league
            self.clock = clock
            self.sides = sides
            self.scores = scores
            self.recording = recording
            self.channel = channel
            self.image = image
        }
    }

    public var sectionTitle: String { kind == "favourites" ? "Favourites" : "Channels" }

    /// #232: the games the Top Shelf shows now: the saved ones while their answer is recent, at most `gameLimit`; none
    /// once it is older than `gamesMaxAge` (the channels show again).
    public func liveGames(at now: Date) -> [Game] {
        guard let games, !games.isEmpty, let gamesAt else { return [] }
        let age = now.timeIntervalSince(gamesAt)
        guard age < Self.gamesMaxAge, age > -60 else { return [] }
        return Array(games.prefix(Self.gameLimit))
    }

    /// #232: this snapshot with every game's score removed (Hide scores switched on).
    public var withoutScores: TopShelfSnapshot {
        var snapshot = self
        snapshot.games = games?.map(\.withoutScores)
        return snapshot
    }

    /// Equal apart from when it was saved (so an unchanged list is not rewritten).
    public func sameContent(as other: TopShelfSnapshot?) -> Bool {
        guard let other else { return false }
        return kind == other.kind && channels == other.channels && games == other.games && gamesAt == other.gamesAt
    }

    // MARK: Storage

    /// The App Group container, or nil when this process is not entitled to
    /// it (a device build whose provisioning lacks the group).
    public static var containerURL: URL? { AppGroupStorage.containerURL }

    /// The snapshot's path inside a container directory (the App Group's by
    /// default; tests pass a temporary one): `<container>/Library/Caches/`.
    public static func fileURL(in container: URL?) -> URL? {
        AppGroupStorage.fileURL(fileName, in: container)
    }

    public static var fileURL: URL? { fileURL(in: containerURL) }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) -> TopShelfSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        do { return try decoder.decode(TopShelfSnapshot.self, from: data) }
        catch {
            TopShelfLog.logger.error("snapshot: decode failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Reads the snapshot, logging each step (Console: subsystem
    /// au.markrogers.PigTV.TopShelf) so a device shows why nothing appears.
    public static func read(container: URL? = containerURL) -> TopShelfSnapshot? {
        guard let url = fileURL(in: container) else {
            TopShelfLog.logger.error("read: no App Group container for \(appGroup, privacy: .public) (entitlement or provisioning missing)")
            return nil
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            TopShelfLog.logger.notice("read: no snapshot at \(url.path, privacy: .public) (the app has not written one)")
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            let snapshot = decode(data)
            TopShelfLog.logger.notice("read: \(data.count) bytes, \(snapshot?.channels.count ?? -1) channels")
            return snapshot
        } catch {
            TopShelfLog.logger.error("read: \(url.path, privacy: .public) unreadable: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Writes atomically; false when the App Group container is unavailable
    /// (for example before the group is registered for a device build).
    @discardableResult
    public func write(container: URL? = TopShelfSnapshot.containerURL) -> Bool {
        guard let url = Self.fileURL(in: container) else {
            TopShelfLog.logger.error("write: no App Group container for \(Self.appGroup, privacy: .public) (entitlement or provisioning missing)")
            return false
        }
        do {
            try AppGroupStorage.createDirectory(for: url)
            try encoded().write(to: url, options: .atomic)
            TopShelfLog.logger.notice("write: \(channels.count) \(kind, privacy: .public) channels to \(url.path, privacy: .public)")
            return true
        } catch {
            TopShelfLog.logger.error("write: failed at \(url.path, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    public init(kind: String, channels: [Entry], savedAt: Date, games: [Game]? = nil, gamesAt: Date? = nil) {
        self.kind = kind
        self.channels = channels
        self.savedAt = savedAt
        self.games = games
        self.gamesAt = gamesAt
    }
}

/// Where the app and its extensions keep shared files. Build 29: on tvOS
/// the root of an App Group container is not writable (the device refused
/// the snapshot with NSCocoaErrorDomain 513 / POSIX 1 "Operation not
/// permitted"); an app may only write under `Library/Caches` inside it (tvOS
/// has no persistent Documents). Caches can be purged by the system, which
/// is fine: the snapshot and the channel directory are rewritten whenever
/// the guide or favourites load. iOS uses the same place so both platforms
/// share one path.
nonisolated public enum AppGroupStorage {
    public static let appGroup = "group.au.markrogers.PigTV"

    /// The App Group container, or nil when this process is not entitled to it.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    /// `<container>/Library/Caches`, the writable directory inside a container.
    public static func directory(in container: URL?) -> URL? {
        container?.appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)
    }

    /// A shared file's path: `<container>/Library/Caches/<name>`.
    public static func fileURL(_ name: String, in container: URL?) -> URL? {
        directory(in: container)?.appendingPathComponent(name, isDirectory: false)
    }

    /// Creates the file's directory if needed (writers call this; a reader
    /// only looks, so a missing directory reads as "nothing written").
    public static func createDirectory(for file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
}

/// Build 32: the Top Shelf card images, `<container>/Library/Caches/topshelf/`.
/// The app renders and writes them (TopShelfCards.swift); the extension
/// only hands their file URLs to tvOS.
nonisolated public enum TopShelfCards {
    public static let directoryName = "topshelf"

    public static func directory(in container: URL?) -> URL? {
        AppGroupStorage.directory(in: container)?.appendingPathComponent(directoryName, isDirectory: true)
    }

    public static func fileURL(_ name: String, in container: URL?) -> URL? {
        // Only plain file names (the app makes them); never a path.
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        return directory(in: container)?.appendingPathComponent(name, isDirectory: false)
    }

    /// Writes one card atomically, creating the directory.
    @discardableResult
    public static func write(_ data: Data, named name: String, in container: URL?) -> Bool {
        guard let url = fileURL(name, in: container) else { return false }
        do {
            try AppGroupStorage.createDirectory(for: url)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            TopShelfLog.logger.error("cards: write failed at \(url.path, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    public static func exists(_ name: String, in container: URL?) -> Bool {
        fileURL(name, in: container).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Deletes every card not in `keeping`; returns how many were removed.
    @discardableResult
    public static func prune(keeping: Set<String>, in container: URL?) -> Int {
        guard let directory = directory(in: container),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return 0 }
        var removed = 0
        for name in names where !keeping.contains(name) {
            if (try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))) != nil { removed += 1 }
        }
        return removed
    }

    /// Sign-out: every card goes.
    public static func removeAll(in container: URL?) {
        guard let directory = directory(in: container) else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    /// Cards the snapshot refers to that exist on disk.
    public static func renderedCount(for snapshot: TopShelfSnapshot?, in container: URL?) -> Int {
        (snapshot?.channels ?? []).flatMap { $0.cards ?? [] }.filter { exists($0.file, in: container) }.count
    }
}

/// Top Shelf diagnostics, in both the app and the extension. On a device:
/// Console.app → the Apple TV → filter "subsystem:au.markrogers.PigTV.TopShelf"
/// (the category is the process's bundle identifier).
nonisolated public enum TopShelfLog {
    public static let subsystem = "au.markrogers.PigTV.TopShelf"
    public static let logger = Logger(subsystem: subsystem, category: Bundle.main.bundleIdentifier ?? "unknown")
}

/// `pigtv://play?sourceId=…&id=…[&name=…&number=…&stableId=…]`: from Top Shelf items. `stableId` (#646) names the channel
/// itself, wherever the provider lists it now; a link without one (from an older snapshot) names its position.
/// Name and number let the app build a channel when
/// the guide has not loaded yet.
nonisolated public enum PigTVLink {
    public static let scheme = "pigtv"

    public struct Play: Equatable, Sendable {
        public var sourceId: Int
        public var id: String
        public var name: String?
        public var number: Int?
        public var stableId: String? = nil
        /// The channel's position in the app ("sourceId:id").
        public var channelKey: String { "\(sourceId):\(id)" }
    }

    public static func playURL(sourceId: Int, id: String, name: String? = nil, number: Int? = nil,
                               stableId: String? = nil) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "play"
        var items = [URLQueryItem(name: "sourceId", value: String(sourceId)), URLQueryItem(name: "id", value: id)]
        if let name { items.append(URLQueryItem(name: "name", value: name)) }
        if let number { items.append(URLQueryItem(name: "number", value: String(number))) }
        if let stableId { items.append(URLQueryItem(name: "stableId", value: stableId)) }
        parts.queryItems = items
        // `+` is legal in a query but read as a space by some parsers; encode it.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    /// #232: `pigtv://game?id=…`: a live game's card on the Sport front page (the Top Shelf carousel's second button).
    public static func gameURL(id: String) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "game"
        parts.queryItems = [URLQueryItem(name: "id", value: id)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    /// The game a `pigtv://game` link names, or nil.
    public static func parseGame(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == "game",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty else { return nil }
        return String(id.prefix(200))
    }

    /// `pigtv://home`: open the app on its opening tab (Home until #216, Apple 102; now Sport, or the TV Guide).
    public static let homeURL = URL(string: "\(scheme)://home")!

    public static func isHome(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme && url.host?.lowercased() == "home"
    }

    public static func parse(_ url: URL) -> Play? {
        guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == "play",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let sourceText = value("sourceId"), let sourceId = Int(sourceText), let id = value("id") else { return nil }
        let number = value("number").flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        let name = value("name").map { String($0.prefix(200)) }
        return Play(sourceId: sourceId, id: id, name: name, number: number, stableId: value("stableId"))
    }
}

// MARK: Diagnostics (build 31)

/// What the Top Shelf extension did the last time tvOS asked it for
/// content, written by the extension next to the snapshot so the app's
/// Settings can show whether tvOS is asking at all (build 31: tvOS never
/// could: the extension exited as soon as it launched; see ContentProvider).
nonisolated public struct TopShelfExtensionStatus: Codable, Equatable, Sendable {
    public static let fileName = "topshelf-extension-status.json"
    public var askedAt: Date
    /// Items returned (0 with no snapshot: the static image is shown).
    public var items: Int
    /// "returned 12 items", "no snapshot", "no App Group container"…
    public var note: String

    public static func read(container: URL? = AppGroupStorage.containerURL) -> TopShelfExtensionStatus? {
        guard let url = AppGroupStorage.fileURL(fileName, in: container), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(TopShelfExtensionStatus.self, from: data)
    }

    @discardableResult
    public func write(container: URL? = AppGroupStorage.containerURL) -> Bool {
        guard let url = AppGroupStorage.fileURL(Self.fileName, in: container) else { return false }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        do {
            try AppGroupStorage.createDirectory(for: url)
            try encoder.encode(self).write(to: url, options: .atomic)
            return true
        } catch {
            TopShelfLog.logger.error("status: write failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}

/// Settings → Diagnostics (tvOS): one line about the app's snapshot and one
/// about the extension, read from the App Group (pure apart from the reads;
/// tests pass a temporary container).
nonisolated public enum TopShelfDiagnostics {
    public struct Lines: Equatable, Sendable {
        public var snapshot: String
        public var extensionStatus: String
    }

    public static func lines(container: URL? = AppGroupStorage.containerURL,
                      format: (Date) -> String = { $0.formatted(date: .abbreviated, time: .shortened) }) -> Lines {
        guard let container, let url = TopShelfSnapshot.fileURL(in: container) else {
            return Lines(snapshot: "Not working: this copy of PigTV can't reach it. Install PigTV again.",
                         extensionStatus: "Can't tell: this copy of PigTV can't reach it")
        }
        let snapshot: String
        if let data = try? Data(contentsOf: url) {
            let written = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
            let decoded = TopShelfSnapshot.decode(data)
            let count = decoded?.channels.count
            let when = (decoded?.savedAt ?? written).map(format) ?? "at an unknown time"
            // Build 32: and how many card images it points at exist.
            let cards = TopShelfCards.renderedCount(for: decoded, in: container)
            let items = count.map { "\($0) \($0 == 1 ? "item" : "items"), \(cards) \(cards == 1 ? "picture" : "pictures")" }
            snapshot = "Updated \(when), \(items ?? "but it can't be read")"
        } else {
            snapshot = "Not updated yet"
        }
        let status = TopShelfExtensionStatus.read(container: container)
            .map { "Last asked \(format($0.askedAt)): \($0.note)" }
            ?? "Not asked yet: move to PigTV in the top row"
        return Lines(snapshot: snapshot, extensionStatus: status)
    }
}
