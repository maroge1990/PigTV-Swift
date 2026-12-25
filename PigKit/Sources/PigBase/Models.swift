import Foundation

package struct ServerInfo: Decodable {
    package let name: String
    /// #47 (Apple 159): optional: /api/info's fallback (a failed feature check) may not know it, and a missing one must
    /// never stop the app restoring its sign-in.
    nonisolated package var version: String? = nil
    nonisolated package let build: String?
    package let display: String?
    package var identity: String { display ?? (version.map { "v\($0)" } ?? "PigTV") + (build.map { " · build \($0)" } ?? "") }
    package let apiVersion: Int
    package let features: Features
    /// #645: the server's lasting id: the same data, whatever address it is reached at. Nil on an older server, or when it
    /// could not say. Anyone can claim one, so it never decides where a saved sign-in is sent.
    package var serverId: String? = nil
    /// Audit R11: the admin's "Warm the next channel" setting (absent reads as off).
    package var warmingEnabled: Bool? = nil
    /// Predictive warming runs only when the server's admin turned it on (it is off by default and costs a provider
    /// connection).
    package var warmingActive: Bool { warmingEnabled == true }

    /// The flags this app decodes. A flag that is `true` on every server from `minimumBuild` on is not asked for
    /// (D-53); decoding ignores it.
    package struct Features: Decodable {
        package let playbackResolve: Bool?
        package let library: Bool?
        package let viewerConflict: Bool?
        // C-X (server 0502, #265): guide and channel rows carry `quality` ("UHD", "FHD", "HD", "SD" or null).
        package var channelQuality: Bool? = nil
        // Server 1046 (1.5.0): `PUT recordings/:id/position` with `{ watched }` alone sets only the flag, keeping the position.
        package var recordingWatchedFlag: Bool? = nil
        /// Server 1083: the move takes `stableId`, refuses an ended airing and writes nothing onto where it is.
        package var recordingMoveStableId: Bool? = nil
        // C-I (server 0147): `GET sports/events` (the Sport tab and Home's
        // "Sport now & next"). C-H's `sportCategories` is no longer read.
        package var sportsEvents: Bool? = nil
        // C-P (server 0340, #21): `GET sports/pages/f1`, the Formula 1 page; 0346 adds
        // `sports/pages/preferences` (a 404 there means device-local defaults).
        package var sportPages: Bool? = nil
        // C-Q (server 0379, #21): `GET sports/pages/nfl`, the NFL page, and `following.NFL` in the preferences.
        package var sportPageNfl: Bool? = nil
        // C-S (server 0383, #21): `GET sports/pages/cricket`, the Cricket page.
        package var sportPageCricket: Bool? = nil
        // C-U (server 0391, #193, D-41; Apple #200): per-account follows (`sports/follows`, `catalog`, `names`,
        // `suggestions`): Settings › Sport.
        package var sportFollows: Bool? = nil
        // C-O / 0446 (#49): `sports/preferences` (the score delay) answers only while the score collector (`sportFront`) or the
        // dashboard (`sportsDashboard`) is on; otherwise it is a 404.
        package var sportFront: Bool? = nil
        package var sportsDashboard: Bool? = nil
        // C-T (server 0388, #21): `GET sports/pages/league/<league>`; an array of the leagues it answers, not a boolean.
        package var sportPageLeagues: FeatureList? = nil
        // C-V (server 0428, #197, D-43): `GET sports/pages/events?league=` (tennis, golf, UFC, IndyCar, NASCAR).
        package var sportPageEvents: Bool? = nil
        // C-Z (#21): `GET sports/front/banners`, the Sport front page's banner carousel (a banner per follow).
        package var sportFrontBanners: Bool? = nil
        // C-J: `providers` = resolve carries a `provider` object.
        package var providers: Bool? = nil
        // C-AB (server 1025): per-account Guide categories: `library/categories?all=1` and `PUT me/guide-categories`
        // (Settings › TV Guide › Categories, the Guide list card's "Edit categories…").
        package var guideCategories: Bool? = nil
        // #378: `GET recordings/{id}/thumbnails` and its sprite sheets, a finished recording's scrub previews.
        package var recordingThumbnails: Bool? = nil
        // 1.16.0 (C-U `teamIds`, server 1160): follows and team rules carry ESPN team ids, and `GET sports/names/search`
        // answers (Settings › Sport's Add favourite). Without it nothing new is sent and Add favourite is not offered.
        package var sportTeamIds: Bool? = nil
        // 1.20.0 (C-AC, server 3.14.0, #437): `GET sports/upcoming`, the account's coming games to the end of each
        // followed season, paged by cursor (Upcoming loads more as it scrolls). Without it Upcoming keeps `/front`'s
        // near window.
        package var sportUpcoming: Bool? = nil
    }

    /// A flag sent as a list of names (`sportPageLeagues`); anything else reads as none, never failing `/api/info`.
    package struct FeatureList: Decodable, Equatable {
        package let items: [String]
        package init(_ items: [String]) { self.items = items }
        package init(from decoder: Decoder) throws {
            items = ((try? decoder.singleValueContainer().decode([String].self)) ?? [])
        }
    }

    /// D-53: the oldest server build this app works with (production's, 0476).
    package static let minimumBuild = 476

    package func validate() throws {
        guard apiVersion == 1, features.library == true, features.playbackResolve == true else {
            throw PigTVError.message("This PigTV server can’t be used by this app. Update PigTV on the server, then try again.")
        }
        // A build that does not parse (a development server, the fallback's null) is accepted.
        if let build, let number = Int(build), number < Self.minimumBuild {
            throw PigTVError.message("This PigTV server is too old for this app. Update the server, then try again.")
        }
    }
}

package struct User: Decodable, Equatable {
    package let id: Int
    package let username: String
    package let role: String

    package init(id: Int, username: String, role: String) {
        self.id = id
        self.username = username
        self.role = role
    }
}

package struct LoginResponse: Decodable {
    package let token: String
    package let user: User
}

nonisolated package struct Category: Decodable, Hashable, Identifiable, Sendable {
    package let rawID: String
    package let sourceId: Int
    package let name: String
    package let channelCount: Int
    /// C-H: an admin marked this category as sport (false when absent).
    package var sport = false
    /// C-AB (`library/categories?all=1`): the account hides it from its Guide (false when absent: the plain list leaves
    /// hidden ones out).
    package var hidden = false
    package var id: String { "\(sourceId):\(rawID)" }
    package enum CodingKeys: String, CodingKey {
        case rawID = "id", sourceId, name, channelCount, sport, hidden
    }
    package init(rawID: String, sourceId: Int, name: String, channelCount: Int, sport: Bool = false, hidden: Bool = false) {
        self.rawID = rawID; self.sourceId = sourceId; self.name = name; self.channelCount = channelCount
        self.sport = sport
        self.hidden = hidden
    }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = try c.decode(String.self, forKey: .rawID)
        sourceId = try c.decode(Int.self, forKey: .sourceId)
        name = try c.decode(String.self, forKey: .name)
        channelCount = (try? c.decode(Int.self, forKey: .channelCount)) ?? 0
        sport = (try? c.decode(Bool.self, forKey: .sport)) ?? false
        hidden = (try? c.decode(Bool.self, forKey: .hidden)) ?? false
    }
}

package struct Programme: Decodable, Equatable {
    package let title: String
    package let startTime: Double
    package let endTime: Double
    package var start: Date { Date(timeIntervalSince1970: startTime / 1_000) }
    package var end: Date { Date(timeIntervalSince1970: endTime / 1_000) }
    package func progress(at date: Date) -> Double {
        guard endTime > startTime else { return 0 }
        return min(1, max(0, (date.timeIntervalSince1970 * 1_000 - startTime) / (endTime - startTime)))
    }
}

package struct Channel: Decodable, Identifiable, Equatable {
    package let rawID: String
    package let sourceId: Int
    package let name: String
    package let logo: String?
    package let category: String?
    package let now: Programme?
    package let next: Programme?
    // Server 0097: identity that survives a provider M3U reorder (the plain
    // `id` is position-based and does not). Additive; may be nil on older
    // servers. Prefer it as a durable local key across launches.
    package var stableId: String? = nil
    // C-A: the channel's persistent number.
    // Absent/null on older servers and for an unnumbered channel.
    package var number: Int? = nil
    // `library/recent`: a watched channel that no longer exists in the
    // playlist comes back with `unavailable: true` (and no logo or EPG).
    package var unavailable: Bool? = nil
    // D-65/D-67 (#265): what the server measured the stream to be, or nil (`MeasuredQuality` never fails to decode).
    package var measured: MeasuredQuality? = nil
    /// 1.12.0 Codex R1 #8: a Sport feed's quality as the server labels it (`SportEventChannel.quality`), carried into the
    /// player so its Quality list reads as the Record pop-up's; not decoded (a guide channel has none).
    package var serverQuality: SportQuality? = nil
    package var id: String { "\(sourceId):\(rawID)" }
    /// The number as shown ("504"), never locale-grouped.
    package var numberText: String? { number.map { String($0) } }
    // Durable local key: the reorder-stable identity when the server sends
    // one, else the position-based id. Also equal for every listing of a
    // channel that appears in several categories.
    package var identityKey: String { stableId.map { Self.identityKey(sourceId: sourceId, stableId: $0) } ?? id }
    package static func identityKey(sourceId: Int, stableId: String) -> String { "\(sourceId):s:\(stableId)" }
    /// #646: the same channel, wherever each was listed: by the stable identity when both have one, else by the position.
    package func isSame(as other: Channel) -> Bool {
        guard stableId != nil, other.stableId != nil else { return id == other.id }
        return identityKey == other.identityKey
    }
    /// #646: the same listing of the same channel: a position that another channel has taken since is not.
    package func isSameListing(as other: Channel) -> Bool { id == other.id && isSame(as: other) }
    /// #646: the same rule for a guide row.
    package func isSame(as row: GuideChannel) -> Bool {
        guard stableId != nil, row.stableId != nil else { return id == row.id }
        return identityKey == row.identityKey
    }
    package enum CodingKeys: String, CodingKey {
        case rawID = "id", sourceId, name, logo, category, now, next, stableId, number, unavailable, measured
    }

    package init(
        rawID: String,
        sourceId: Int,
        name: String,
        logo: String?,
        category: String?,
        now: Programme?,
        next: Programme?,
        stableId: String? = nil,
        number: Int? = nil,
        unavailable: Bool? = nil,
        measured: MeasuredQuality? = nil,
        serverQuality: SportQuality? = nil
    ) {
        self.rawID = rawID
        self.sourceId = sourceId
        self.name = name
        self.logo = logo
        self.category = category
        self.now = now
        self.next = next
        self.stableId = stableId
        self.number = number
        self.unavailable = unavailable
        self.measured = measured
        self.serverQuality = serverQuality
    }
}

package struct PlaybackDecision: Decodable {
    package let strategy: String
    package let url: String
    package let container: String?
    package let sessionId: String?
    package let videoMode: String?
    /// The server's analysis of the source (`info` in the resolve answer):
    /// frame rate and HDR range, used for the TV's display mode. Optional and
    /// decoded tolerantly, so an odd or missing `info` never fails a resolve.
    package var info: ResolveStreamInfo? = nil
    /// C-J: which provider serves this play. Absent on an older server.
    package var provider: ResolveProvider? = nil
    /// R11: this play adopted a stream the app warmed earlier. Absent (nil)
    /// on an older server or when nothing was warm.
    package var warm: Bool? = nil
    /// #348: the requested channel was the provider's placeholder and the server played `to` instead. Absent on an
    /// older server or an ordinary play; decoded tolerantly (a malformed one is absent).
    package var fallback: ResolveFallback? = nil

    package enum CodingKeys: String, CodingKey { case strategy, url, container, sessionId, videoMode, info, provider, warm, fallback }

    package init(strategy: String, url: String, container: String? = nil, sessionId: String? = nil,
         videoMode: String? = nil, info: ResolveStreamInfo? = nil, provider: ResolveProvider? = nil,
         warm: Bool? = nil) {
        self.warm = warm
        self.provider = provider
        self.strategy = strategy
        self.url = url
        self.container = container
        self.sessionId = sessionId
        self.videoMode = videoMode
        self.info = info
    }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        strategy = try values.decode(String.self, forKey: .strategy)
        url = try values.decode(String.self, forKey: .url)
        container = try values.decodeIfPresent(String.self, forKey: .container)
        sessionId = try values.decodeIfPresent(String.self, forKey: .sessionId)
        videoMode = try values.decodeIfPresent(String.self, forKey: .videoMode)
        info = (try? values.decodeIfPresent(ResolveStreamInfo.self, forKey: .info)) ?? nil
        provider = (try? values.decodeIfPresent(ResolveProvider.self, forKey: .provider)) ?? nil
        warm = (try? values.decodeIfPresent(Bool.self, forKey: .warm)) ?? nil
        fallback = (try? values.decodeIfPresent(ResolveFallback.self, forKey: .fallback)) ?? nil
    }
}

/// #348: the resolve answer's `fallback` (server CLIENT-CONTRACT, POST /api/playback/resolve): the channel asked for was
/// the provider's placeholder on every copy and the server played the live game's next channel, `to`; the rest of the
/// answer is that channel's. The client reads `reason`, `from.name`, and `to`'s `sourceId`, `id`, `stableId` and `name`.
/// Only `to.sourceId`, `to.id` and both names are required; anything else odd is ignored.
nonisolated package struct ResolveFallback: Decodable, Equatable, Sendable {
    nonisolated package struct Side: Decodable, Equatable, Sendable {
        package var sourceId: Int?
        package var id: String?
        package var stableId: String?
        package var name: String

        package init(sourceId: Int?, id: String?, stableId: String? = nil, name: String) {
            self.sourceId = sourceId; self.id = id; self.stableId = stableId; self.name = name
        }

        package enum CodingKeys: String, CodingKey { case sourceId, id, stableId, name }

        package init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let name = ((try? values.decodeIfPresent(String.self, forKey: .name)) ?? nil)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { throw PigTVError.decoding }
            self.name = String(name.prefix(80))
            sourceId = (try? values.decodeIfPresent(Int.self, forKey: .sourceId)) ?? nil
            id = (try? values.decodeIfPresent(String.self, forKey: .id)) ?? nil
            stableId = (try? values.decodeIfPresent(String.self, forKey: .stableId)) ?? nil
        }
    }

    /// "placeholder" today; another reason still names the channel played.
    package var reason: String?
    package var from: Side
    package var to: Side

    package init(reason: String?, from: Side, to: Side) { self.reason = reason; self.from = from; self.to = to }

    package enum CodingKeys: String, CodingKey { case reason, from, to }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        reason = (try? values.decodeIfPresent(String.self, forKey: .reason)) ?? nil
        from = try values.decode(Side.self, forKey: .from)
        to = try values.decode(Side.self, forKey: .to)
        guard to.sourceId != nil, let id = to.id, !id.isEmpty else { throw PigTVError.decoding }
    }

    /// The channel played (`Channel.id`'s form, "sourceId:id").
    package var toChannelID: String { "\(to.sourceId ?? 0):\(to.id ?? "")" }

    /// The player's short notice: "Sportsnet Event has nothing on · Playing Sportsnet One" (another reason: "Playing
    /// Sportsnet One").
    package var notice: String {
        reason == nil || reason == "placeholder" ? "\(from.name) has nothing on · Playing \(to.name)" : "Playing \(to.name)"
    }
}

/// C-J: the resolve answer's `provider`. Decoded tolerantly (a malformed
/// object is simply absent); only a name is required to be worth showing.
nonisolated package struct ResolveProvider: Decodable, Equatable, Sendable {
    package var id: Int?
    package var name: String
    /// "primary" or "backup".
    package var role: String?
    /// "primary", "sibling" or "backup".
    package var via: String?
    /// True when this play was moved off the primary provider.
    package var failover: Bool

    package init(id: Int? = nil, name: String, role: String? = nil, via: String? = nil, failover: Bool = false) {
        self.id = id; self.name = name; self.role = role; self.via = via; self.failover = failover
    }

    package enum CodingKeys: String, CodingKey { case id, name, role, via, failover }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let name = ((try? values.decodeIfPresent(String.self, forKey: .name)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { throw PigTVError.decoding }
        self.name = String(name.prefix(60))
        id = (try? values.decodeIfPresent(Int.self, forKey: .id)) ?? nil
        role = (try? values.decodeIfPresent(String.self, forKey: .role)) ?? nil
        via = (try? values.decodeIfPresent(String.self, forKey: .via)) ?? nil
        failover = ((try? values.decodeIfPresent(Bool.self, forKey: .failover)) ?? nil) ?? false
    }

    package var isBackup: Bool { role == "backup" }

    /// "Trex (backup)" for a backup, the bare name for the primary.
    package var label: String { isBackup ? "\(name) (backup)" : name }
}

/// C-K: one provider whose licence is due (or past). `expiresAt` is epoch ms.
nonisolated package struct ProviderReminder: Decodable, Equatable, Sendable {
    package var id: Int?
    package var name: String
    package var expiresAt: Double
    package var daysLeft: Double?

    package var expiry: Date { Date(timeIntervalSince1970: expiresAt / 1000) }

    /// Decodes an array, dropping items that are malformed instead of failing
    /// the whole answer.
    package static func list(from data: Data) throws -> [ProviderReminder] {
        struct Lossy: Decodable {
            let item: ProviderReminder?
            init(from decoder: Decoder) throws { item = try? ProviderReminder(from: decoder) }
        }
        return try JSONDecoder().decode([Lossy].self, from: data).compactMap(\.item)
    }

    package enum CodingKeys: String, CodingKey { case id, name, expiresAt, daysLeft }

    package init(id: Int? = nil, name: String, expiresAt: Double, daysLeft: Double? = nil) {
        self.id = id; self.name = name; self.expiresAt = expiresAt; self.daysLeft = daysLeft
    }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let name = try values.decode(String.self, forKey: .name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PigTVError.decoding }
        self.name = String(name.prefix(60))
        expiresAt = try values.decode(Double.self, forKey: .expiresAt)
        guard expiresAt.isFinite else { throw PigTVError.decoding }
        id = (try? values.decodeIfPresent(Int.self, forKey: .id)) ?? nil
        daysLeft = (try? values.decodeIfPresent(Double.self, forKey: .daysLeft)) ?? nil
    }
}

/// The few `info` fields the client reads. Every field is optional and a
/// field of an unexpected type is simply nil.
nonisolated package struct ResolveStreamInfo: Decodable, Equatable, Sendable {
    /// ffprobe's rate as text: "25/1", "30000/1001", "50".
    package var fps: String?
    /// "PQ" / "HLG" for an HDR source, null otherwise.
    package var videoRange: String?
    /// Codec name ("h264", "hevc").
    package var video: String?
    package var width: Int?
    package var height: Int?

    package enum CodingKeys: String, CodingKey { case fps, videoRange, video, width, height }

    package init(fps: String? = nil, videoRange: String? = nil, video: String? = nil, width: Int? = nil, height: Int? = nil) {
        self.fps = fps
        self.videoRange = videoRange
        self.video = video
        self.width = width
        self.height = height
    }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        fps = (try? values.decodeIfPresent(String.self, forKey: .fps)) ?? nil
        if fps == nil, let number = (try? values.decodeIfPresent(Double.self, forKey: .fps)) ?? nil {
            fps = String(number)
        }
        videoRange = (try? values.decodeIfPresent(String.self, forKey: .videoRange)) ?? nil
        video = (try? values.decodeIfPresent(String.self, forKey: .video)) ?? nil
        width = (try? values.decodeIfPresent(Int.self, forKey: .width)) ?? nil
        height = (try? values.decodeIfPresent(Int.self, forKey: .height)) ?? nil
    }
}

package struct PlaybackTerminalStatus: Decodable {
    package let status: String
}

package struct PairStart: Decodable {
    package let code: String
    package let expiresAt: Double
    package let expiresInSec: Int
    package var expiry: Date { Date(timeIntervalSince1970: expiresAt / 1_000) }

    package init(code: String, expiresAt: Double, expiresInSec: Int) {
        self.code = code
        self.expiresAt = expiresAt
        self.expiresInSec = expiresInSec
    }
}

package struct PairPoll: Decodable {
    package let status: String
    package let token: String?
}

package struct LoginBody: Encodable {
    package let username: String
    package let password: String

    package init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

package struct PairBody: Encodable {
    package let name: String
    package let platform: String

    package init(name: String, platform: String) {
        self.name = name
        self.platform = platform
    }
}

package struct ResolveBody: Encodable {
    package let sourceId: Int
    package let channelId: String
    package let capabilities: [String: Bool]
    package var force = false
    /// Build 27: re-encode only the audio (absent unless true).
    package var audioEncode: Bool? = nil
    /// #348: the C-I event id of the game the play came from (a Sport card, Watch another channel, the hero); absent
    /// otherwise. The server uses it only when that event is live and lists the channel.
    package var eventId: String? = nil
    /// #646 (server 1136, #377): the channel's own identity, which decides over `channelId`, a position another channel may
    /// have taken since; absent when the app does not know it.
    package var stableId: String? = nil

    package init(
        sourceId: Int,
        channelId: String,
        capabilities: [String: Bool],
        force: Bool = false,
        audioEncode: Bool? = nil,
        eventId: String? = nil,
        stableId: String? = nil
    ) {
        self.stableId = stableId
        self.sourceId = sourceId
        self.channelId = channelId
        self.capabilities = capabilities
        self.force = force
        self.audioEncode = audioEncode
        self.eventId = eventId
    }
}

/// R11: the 200 answer of `POST playback/warm` (a 204 means nothing was warmed).
nonisolated package struct WarmResult: Decodable, Equatable, Sendable {
    package let warm: Bool
    package var refreshed: Bool? = nil
}

package enum PigTVError: LocalizedError, Equatable {
    case invalidServerURL
    case unauthorised
    case forbidden
    case http(Int)
    case decoding
    case recordingConflict(RecordingConflict)
    case viewerConflict(message: String)
    case rateLimited(retryAfterSec: Int)
    case recordingPreparationFailed(reason: String?)
    case message(String)
    /// #147: a sentence the server wrote to be shown, with the HTTP status it came with (which decides whether
    /// retrying can help).
    case serverMessage(String, status: Int)
    /// C-M (#347, server 0876+): POST recordings/schedule refused with 409 and a `code`: "cancelling" (the airing's
    /// recording is still being cancelled) or "slotTaken" (the slot is another game's schedule), with that schedule's id.
    case scheduleRefused(code: String, scheduleId: Int?)

    package var errorDescription: String? {
        switch self {
        case .invalidServerURL: return "Type the server’s address and its port only, as the PigTV web app shows it."
        case .unauthorised: return "Your sign-in wasn’t accepted. Sign in or pair this device again."
        case .forbidden: return "Your account can’t do this. Ask whoever runs your server."
        case .http: return "Your server didn’t answer as expected. Try again in a moment."
        case .viewerConflict(let message): return message
        case .rateLimited(let seconds): return "Too many attempts — try again in \(max(1, Int(ceil(Double(seconds) / 60)))) minutes."
        case .recordingPreparationFailed(let reason):
            return reason == "file-missing" ? "The recording file is missing from the server's storage." : "The server could not prepare this recording."
        case .recordingConflict: return "Watching this would stop a recording in progress. Choose whether to stop it."
        case .decoding: return "Your server didn’t answer as expected. Check that PigTV on the server is up to date."
        case .message(let message): return message
        case .serverMessage(let message, _): return message
        case .scheduleRefused(let code, _):
            return code == "cancelling" ? PageWords.cancellingEarlierText : PageWords.slotTakenText
        }
    }
}


/// What to show the person for an error, or nil when there is nothing to say (16 Oct). A request cancelled because the
/// view or task that asked for it went away is not a failure: URLError's text for it is literally "cancelled", which
/// reached the app-wide alert on tvOS and could not be dismissed under a full-screen cover. Every catch that shows an
/// error goes through this.
nonisolated package enum UserMessage {
    package static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let url = error as? URLError, url.code == .cancelled { return true }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    /// #280: what reaches the screen is a sentence written for people: the app's own words for its errors, or a
    /// sentence the server wrote to be shown. Never the system's description, an error domain, a code or a status.
    package static func text(for error: Error) -> String? { text(for: error, otherwise: somethingFailed) }

    /// The same, with `plain` (what could not be done) for an error that carries no sentence of its own.
    package static func text(for error: Error, otherwise plain: String) -> String? {
        if isCancellation(error) { return nil }
        if let pig = error as? PigTVError { return pig.errorDescription ?? plain }
        if error is URLError || (error as NSError).domain == NSURLErrorDomain { return unreachable }
        return plain
    }

    /// The server could not be reached (any network failure).
    package static let unreachable = "This device can’t reach your server. Check that it’s on your home network or connected to it, then try again."
    /// An error with no words of its own.
    package static let somethingFailed = "That didn’t work. Try again in a moment."
}

// Immutable API data must also support Error equality outside the UI actor.
nonisolated package struct RecordingConflict: Decodable, Equatable, Sendable {
    package let type: String
    package let scheduleId: Int
    package let title: String
    package let channelName: String
    package let endsAt: Double

    package init(type: String, scheduleId: Int, title: String, channelName: String, endsAt: Double) {
        self.type = type
        self.scheduleId = scheduleId
        self.title = title
        self.channelName = channelName
        self.endsAt = endsAt
    }
}

package struct RecordingPrompt: Decodable, Equatable, Identifiable {
    package let scheduleId: Int
    package let title: String
    package let channelName: String
    package let startsAt: Double
    package let programEnd: Double
    package var id: Int { scheduleId }

    package init(scheduleId: Int, title: String, channelName: String, startsAt: Double, programEnd: Double) {
        self.scheduleId = scheduleId
        self.title = title
        self.channelName = channelName
        self.startsAt = startsAt
        self.programEnd = programEnd
    }
}

package struct ServerErrorResponse: Decodable {
    package let error: String?
    package let conflict: PlaybackConflict?
    package let retryAfterSec: Int?
    package let reason: String?
    /// C-M (#347): a refused schedule's reason and the schedule it is about.
    package var code: String? = nil
    package var scheduleId: Int? = nil
}

package struct DeclineBody: Encodable {
    package let scheduleId: Int

    package init(scheduleId: Int) {
        self.scheduleId = scheduleId
    }
}

package struct ActionResult: Decodable {
    package let success: Bool
}

// Viewer and recording conflicts share an envelope, but not the required fields.
package struct PlaybackConflict: Decodable {
    package let type: String
    package let message: String?
    package let scheduleId: Int?
    package let title: String?
    package let channelName: String?
    package let endsAt: Double?

    package var recording: RecordingConflict? {
        guard type == "recording-in-progress", let scheduleId, let title, let channelName, let endsAt else { return nil }
        return RecordingConflict(type: type, scheduleId: scheduleId, title: title, channelName: channelName, endsAt: endsAt)
    }
}

package struct RecordingPreparing: Decodable {
    package let status: String
    package let retryAfterSec: Double?
}

// A deliberately narrow diagnostics payload: never include arbitrary error text or URLs.
package struct PlaybackEvent: Encodable {
    package let event: String
    package var strategy: String?
    package var container: String?
    package var videoMode: String?
    package var hlsDelivery = true
    package var codeName: String?
    package var code: Int?
    package var message: String?
    package var path: String?
    package var currentTime: Double?
    package var bufferedEnd: Double?
    package var resolveMs: Double?
    package var totalMs: Double?
    package var watchedSec: Double?
    package var stalls: Int?
    // A4.2, play-end only: dropped frames over the item and the last access
    // log event's observed bitrate (bits per second). The server's
    // client-event route logs named fields and ignores others.
    package var droppedFrames: Int?
    package var observedBitrate: Double?
    // R11, play-start: true when the resolve adopted a warmed stream (absent
    // otherwise, so the server can compare warm and cold start times).
    package var warm: Bool?
    // #6, start-timeout only: how long nothing played.
    package var waitedSec: Double?
    // D-39 (Apple 89): which tab the play was started from ("sport-front", "tv", "guide"); absent when unknown. The
    // server's client-event route ignores fields it does not log.
    package var origin: String?
    // #36 (Apple 174, server 0487), play-start only: where the start went, ms since the play began.
    package var phases: StartPhases?
    // #36 (Apple 400, server 0908), play-start only: the press to the play's first picture in whole ms (ZapClock), on the
    // play-start that reports that picture, whichever item delivered it; absent on every play-start after it.
    package var zapMs: Int?
    // #268, av-desync only (Labs › Sync marker button): the player's rate (0.97 while it builds its hold, else 1), how
    // far behind the live edge it plays (seekable end − current time, s) and whether it is still catching up (#7).
    package var rate: Double?
    package var behindLive: Double?
    package var catchingUp: Bool?

    nonisolated package init(
        event: String,
        strategy: String? = nil,
        container: String? = nil,
        videoMode: String? = nil,
        hlsDelivery: Bool = true,
        codeName: String? = nil,
        code: Int? = nil,
        message: String? = nil,
        path: String? = nil,
        currentTime: Double? = nil,
        bufferedEnd: Double? = nil,
        resolveMs: Double? = nil,
        totalMs: Double? = nil,
        watchedSec: Double? = nil,
        stalls: Int? = nil,
        droppedFrames: Int? = nil,
        observedBitrate: Double? = nil,
        warm: Bool? = nil,
        waitedSec: Double? = nil,
        origin: String? = nil,
        phases: StartPhases? = nil,
        zapMs: Int? = nil,
        rate: Double? = nil,
        behindLive: Double? = nil,
        catchingUp: Bool? = nil
    ) {
        self.event = event
        self.strategy = strategy
        self.container = container
        self.videoMode = videoMode
        self.hlsDelivery = hlsDelivery
        self.codeName = codeName
        self.code = code
        self.message = message
        self.path = path
        self.currentTime = currentTime
        self.bufferedEnd = bufferedEnd
        self.resolveMs = resolveMs
        self.totalMs = totalMs
        self.watchedSec = watchedSec
        self.stalls = stalls
        self.droppedFrames = droppedFrames
        self.observedBitrate = observedBitrate
        self.warm = warm
        self.waitedSec = waitedSec
        self.origin = origin
        self.phases = phases
        self.zapMs = zapMs
        self.rate = rate
        self.behindLive = behindLive
        self.catchingUp = catchingUp
    }
}

/// #268: the "Sound out of step" press (Labs › Sync marker button). One `av-desync` event with what the player knows at
/// that moment; at most one every `minimumGap` seconds, the rest ignored. Pure.
nonisolated package enum SyncMarker {
    package static let event = "av-desync"
    package static let minimumGap: TimeInterval = 10
    package static let label = "Sound out of step"
    package static let confirmation = "Noted"

    /// What the player knows at the press.
    package struct State: Equatable, Sendable {
        package var currentTime: Double?
        /// The end of the seekable range (the live edge).
        package var seekableEnd: Double?
        package var watchedSec: Double
        package var stalls: Int
        package var rate: Double
        package var catchingUp: Bool

        package init(
            currentTime: Double? = nil,
            seekableEnd: Double? = nil,
            watchedSec: Double,
            stalls: Int,
            rate: Double,
            catchingUp: Bool
        ) {
            self.currentTime = currentTime
            self.seekableEnd = seekableEnd
            self.watchedSec = watchedSec
            self.stalls = stalls
            self.rate = rate
            self.catchingUp = catchingUp
        }
    }

    package static func event(_ state: State) -> PlaybackEvent {
        var event = PlaybackEvent(event: Self.event)
        let current = state.currentTime.flatMap { $0.isFinite ? $0 : nil }
        let end = state.seekableEnd.flatMap { $0.isFinite ? $0 : nil }
        event.currentTime = current
        event.bufferedEnd = end
        event.watchedSec = state.watchedSec.isFinite ? max(0, state.watchedSec) : nil
        event.stalls = state.stalls
        event.rate = state.rate.isFinite ? state.rate : nil
        if let current, let end { event.behindLive = max(0, end - current) }
        event.catchingUp = state.catchingUp
        return event
    }

    /// One press per `minimumGap`: a press is accepted when none was accepted in the `minimumGap` seconds before it.
    package struct Gate: Equatable, Sendable {
        private(set) package var last: Date?

        mutating package func accept(at now: Date) -> Bool {
            if let last, now >= last, now.timeIntervalSince(last) < SyncMarker.minimumGap { return false }
            last = now
            return true
        }

        package init(last: Date? = nil) {
            self.last = last
        }
    }
}

/// #36: a play's start, step by step (ms since the play began; each optional): the server's answer, the item ready to
/// play (playlist and first segments fetched), the television's display-mode switch done (only when one happened), the
/// first picture.
nonisolated package struct StartPhases: Encodable, Equatable, Sendable {
    package var resolveMs: Double?
    package var readyMs: Double?
    package var modeMs: Double?
    package var frameMs: Double?

    package init(resolveMs: Double? = nil, readyMs: Double? = nil, modeMs: Double? = nil, frameMs: Double? = nil) {
        self.resolveMs = resolveMs
        self.readyMs = readyMs
        self.modeMs = modeMs
        self.frameMs = frameMs
    }
}

/// #36 (Apple 400): `zapMs`, the whole wait the viewer sees: from the press (Watch, a channel change, Try again) to the
/// play's first picture, the release of the previous channel and the resolve included (`totalMs` starts at the resolve).
/// Exactly one per play, on the play-start that reports the first picture, whichever item delivers it (a fallback or
/// recovery before any picture is still the viewer's wait); none after the play has played; none for a play that never
/// plays. Times are a monotonic clock's seconds (`now()`, the system uptime), so a wall-clock change cannot skew it.
/// Pure.
nonisolated package struct ZapClock: Equatable, Sendable {
    private(set) package var pressedAt: TimeInterval?
    private(set) package var reported = false

    /// The monotonic clock (seconds since the device started).
    package static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// The request to play: starts the clock, or restarts it (Try again) while the play has not played yet.
    mutating package func pressed(at time: TimeInterval) {
        guard !reported else { return }
        pressedAt = time
    }

    /// The play's first picture: whole ms since the press, once; nil after that or without a press.
    mutating package func playing(at time: TimeInterval) -> Int? {
        guard !reported, let pressedAt else { return nil }
        reported = true
        let ms = (time - pressedAt) * 1000
        return ms.isFinite ? max(0, Int(ms.rounded())) : nil
    }

    package init(pressedAt: TimeInterval? = nil, reported: Bool = false) {
        self.pressedAt = pressedAt
        self.reported = reported
    }
}
