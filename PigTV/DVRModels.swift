import Foundation

nonisolated struct GuideProgramme: Codable, Equatable, Sendable {
    let title: String
    let description: String?
    let startTime: Double
    let endTime: Double
    /// #56 (server: guide programme fields): the broadcast is live (a LIVE badge), not "on now". nil on older servers.
    var liveBroadcast: Bool? = nil
    /// #56: a new episode or first showing (a NEW badge). nil on older servers.
    var isNew: Bool? = nil
    /// #56: the episode's own title ("The One Where…"), when the guide has one.
    var subtitle: String? = nil
    /// #56: "S2 E5", as the server writes it.
    var episode: String? = nil
    /// #56: the programme's artwork, through the server's image path (`/api/logo/<key>`).
    var image: String? = nil
    var start: Date { Date(timeIntervalSince1970: startTime / 1000) }
    var end: Date { Date(timeIntervalSince1970: endTime / 1000) }
    func isLive(at date: Date) -> Bool { start <= date && date < end }

    enum CodingKeys: String, CodingKey {
        case title, description, startTime, endTime, subtitle, episode, image
        case liveBroadcast = "live", isNew = "new"
    }

    init(title: String, description: String?, startTime: Double, endTime: Double, liveBroadcast: Bool? = nil,
         isNew: Bool? = nil, subtitle: String? = nil, episode: String? = nil, image: String? = nil) {
        self.title = title
        self.description = description
        self.startTime = startTime
        self.endTime = endTime
        self.liveBroadcast = liveBroadcast
        self.isNew = isNew
        self.subtitle = subtitle
        self.episode = episode
        self.image = image
    }

    /// Synthesised decoding would fail the whole guide page on one odd value: the #56 fields are read leniently (a
    /// value of another type is nil), the four that were always there strictly, as before.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        startTime = try c.decode(Double.self, forKey: .startTime)
        endTime = try c.decode(Double.self, forKey: .endTime)
        liveBroadcast = (try? c.decodeIfPresent(Bool.self, forKey: .liveBroadcast)) ?? nil
        isNew = (try? c.decodeIfPresent(Bool.self, forKey: .isNew)) ?? nil
        subtitle = Self.text((try? c.decodeIfPresent(String.self, forKey: .subtitle)) ?? nil)
        episode = Self.text((try? c.decodeIfPresent(String.self, forKey: .episode)) ?? nil)
        image = Self.text((try? c.decodeIfPresent(String.self, forKey: .image)) ?? nil)
    }

    /// Trimmed, and nil when blank.
    private static func text(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
    // The small-caps "ᴸɪᴠᴇ" badge is stripped by the server at ingest (build 0099), so no client cleanup is needed.
}

nonisolated struct GuideChannel: Codable, Identifiable, Sendable {
    let rawID: String
    let sourceId: Int
    let name: String
    let logo: String?
    let category: String?
    let programmes: [GuideProgramme]
    var tvgId: String? = nil
    // Server 0097: reorder-stable identity (see Channel.stableId). Additive.
    var stableId: String? = nil
    // C-A: persistent channel number, or nil.
    var number: Int? = nil
    // C-G: "ok", "flaky" or nil.
    var health: String? = nil
    // C-X (server flag `channelQuality`, #265): "UHD", "FHD", "HD", "SD" or nil, from the channel's name.
    var quality: String? = nil
    // D-65 (#265): what the server measured the stream to be, or nil (`MeasuredQuality` never fails to decode).
    var measured: MeasuredQuality? = nil
    // D-65 (#266): the server's name key for grouping copies, or nil.
    var nameKey: String? = nil
    /// "sourceId:rawID", made once when the row is made (#360 G8: the grid, its store and every diff use it as a key, and
    /// a computed id built a new string on each use). Not encoded: the wire's "id" is `rawID` (CodingKeys).
    let id: String
    var numberText: String? { number.map { String($0) } }
    var identityKey: String { stableId.map { "\(sourceId):s:\($0)" } ?? id }
    enum CodingKeys: String, CodingKey {
        case rawID = "id", sourceId, name, logo, category, programmes, tvgId, stableId, number, health, quality, measured, nameKey
    }
    nonisolated static func id(sourceId: Int, rawID: String) -> String { "\(sourceId):\(rawID)" }
    init(rawID: String, sourceId: Int, name: String, logo: String?, category: String?,
         programmes: [GuideProgramme], tvgId: String? = nil, stableId: String? = nil,
         number: Int? = nil, health: String? = nil, quality: String? = nil, measured: MeasuredQuality? = nil,
         nameKey: String? = nil) {
        self.rawID = rawID; self.sourceId = sourceId; self.name = name; self.logo = logo
        self.category = category; self.programmes = programmes; self.tvgId = tvgId; self.stableId = stableId
        self.number = number; self.health = health; self.quality = quality; self.measured = measured; self.nameKey = nameKey
        self.id = Self.id(sourceId: sourceId, rawID: rawID)
    }
    /// What the synthesised decoding did (the same keys, required and optional alike), plus the stored `id`. Encoding is
    /// still synthesised from CodingKeys, so the wire format and the saved guide cache are unchanged.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rawID: try c.decode(String.self, forKey: .rawID),
                  sourceId: try c.decode(Int.self, forKey: .sourceId),
                  name: try c.decode(String.self, forKey: .name),
                  logo: try c.decodeIfPresent(String.self, forKey: .logo),
                  category: try c.decodeIfPresent(String.self, forKey: .category),
                  programmes: try c.decode([GuideProgramme].self, forKey: .programmes),
                  tvgId: try c.decodeIfPresent(String.self, forKey: .tvgId),
                  stableId: try c.decodeIfPresent(String.self, forKey: .stableId),
                  number: try c.decodeIfPresent(Int.self, forKey: .number),
                  health: try c.decodeIfPresent(String.self, forKey: .health),
                  quality: try c.decodeIfPresent(String.self, forKey: .quality),
                  measured: try c.decodeIfPresent(MeasuredQuality.self, forKey: .measured),
                  nameKey: try c.decodeIfPresent(String.self, forKey: .nameKey))
    }
    // The server strips the small-caps badge from names at ingest (0099).
    // Library categories are keyed by ID; guide rows carry the category as the
    // server stored it, which may be the ID or the display name.
    func matches(_ item: Category) -> Bool {
        sourceId == item.sourceId && (category == item.rawID || category == item.name)
    }
    // Build 33: a forward extension merges/trims a channel's programmes in
    // place; everything else about the row (identity, logo, number…) stays.
    func withProgrammes(_ programmes: [GuideProgramme]) -> GuideChannel {
        GuideChannel(rawID: rawID, sourceId: sourceId, name: name, logo: logo, category: category,
                    programmes: programmes, tvgId: tvgId, stableId: stableId, number: number, health: health, quality: quality,
                    measured: measured, nameKey: nameKey)
    }
}

nonisolated struct GuidePage: Decodable, Sendable {
    let total: Int
    let channels: [GuideChannel]
    // A1.1: cursor paging. Absent/null on the last page.
    var nextCursor: String? = nil
}

nonisolated struct ScheduledRecording: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let channel_name: String?
    let program_start: Double
    let program_end: Double
    /// C-M: the guide's own end when `program_end` was rolled on (a schedule made while the game overran); nil otherwise.
    var program_end_original: Double? = nil
    /// The schedule's guide end (C-R #353: schedules match airings by guide bounds, never by a rolled end).
    var guideEnd: Double { program_end_original ?? program_end }
    let status: String
    // Server 0156: missed/failed schedules carry an error message.
    var error: String? = nil
    /// The recording this schedule is making (while `recording`), for
    /// "Watch from start" (C-L). Present on every server; decoded tolerantly.
    var recording_id: Int? = nil
    /// C-M: the rule that made this schedule (nil for a one-off).
    var rule_id: Int? = nil
    /// C-N: the programme's artwork (`/api/logo/<key>`), or nil.
    var image: String? = nil
    /// #329 (C-M): on the answer to POST recordings/schedule only, true when the game (`gameId`) already had an active
    /// schedule: this row is that schedule, and nothing new was made. Absent (or not a boolean) otherwise.
    var alreadyScheduled: Lenient<Bool>? = nil
    var wasAlreadyScheduled: Bool { alreadyScheduled?.value == true }
    /// #345/#347: the sport game (a C-R card id) the schedule was made for, else nil; decoded leniently.
    var gameId: Lenient<String>? = nil
    var game: String? { gameId?.value }
    /// #329: what the app says when a schedule found the existing one, nil when it made a new one.
    var alreadyScheduledText: String? {
        guard wasAlreadyScheduled else { return nil }
        guard let name = channel_name, !name.isEmpty else { return "Already set to record." }
        return "Already set to record on \(name)."
    }
    var start: Date { Date(timeIntervalSince1970: program_start / 1000) }
    var end: Date { Date(timeIntervalSince1970: program_end / 1000) }
    var canCancel: Bool { ["scheduled", "waiting", "recording"].contains(status) }
    var isActive: Bool { ["scheduled", "waiting", "recording"].contains(status) }
    /// #347 (C-M "Cancelling"): the server is cancelling it (from this device or another): not active, no actions,
    /// shown as "Cancelling…"; recording the same thing again waits until it has gone (or its cancel failed).
    var isCancelling: Bool { status == "cancelling" }
    /// 1.4.2 (item 9): a Coming up row standing for a game rule still waiting for its listing (`PendingGames`), not a
    /// schedule: its id is the rule's, negated, and its actions act on the rule.
    var isWaitingForChannel: Bool { status == Self.waitingForChannelStatus }
    static let waitingForChannelStatus = "listing"
    static let waitingForChannelWords = "Waiting for a channel"
    /// Server 0324 (#12, C-M): up to ten other schedules this one clashes with; nil when none.
    var conflictsWith: [Int]? = nil
    var statusLabel: String {
        if isCancelling { return PageWords.cancelling }
        if isWaitingForChannel { return Self.waitingForChannelWords }
        guard status == "waiting" else { return status.capitalized }
        // Server 0324: a schedule can also wait for the recording slot; its `error` says which.
        if error?.contains("recording slot") == true { return "Waiting — another recording has the slot" }
        return "Waiting — someone is watching"
    }
    /// Server 0410 (#12, D-42, C-M "Who wins a clash"): the schedules that win this one's clash (at most ten); nil or
    /// empty when it wins or has no clash. Older servers omit it.
    var beatenBy: [Int]? = nil
    /// It lost a clash: it waits whole, and only "Record this one instead" (or cancelling the winner) lets it record.
    var isBeaten: Bool { !(beatenBy ?? []).isEmpty }
    /// "Record this one instead" is offered only before it starts (the server answers 404 after).
    var canChoose: Bool { isBeaten && ["scheduled", "waiting"].contains(status) }

    /// #12 (D-28): what to say about a clash, naming the other schedules found in `all`; nil when there is none.
    /// A row that wins (another lists it in `beatenBy`) says so; one that loses says why it waits (`beatenText`).
    func clashText(in all: [ScheduledRecording]) -> String? {
        if let beaten = beatenText(in: all) { return beaten }
        guard let ids = conflictsWith, !ids.isEmpty else { return nil }
        let names = ids.map { id in all.first { $0.id == id }.map { "\($0.title) (\($0.channel_name ?? "unknown channel"))" } ?? "another recording" }
        let losers = ids.compactMap { id in all.first { $0.id == id && ($0.beatenBy ?? []).contains(self.id) } }
        guard !losers.isEmpty else { return "Clashes with \(names.joined(separator: ", ")): one will wait or be missed." }
        let waiting = losers.map(\.title).joined(separator: ", ")
        return "Clashes with \(names.joined(separator: ", ")): this one records; \(waiting) \(losers.count == 1 ? "waits" : "wait")."
    }

    /// Server 0410: the losing row's reason, the server's `error` when it has one, else named from `all`; nil unless beaten.
    func beatenText(in all: [ScheduledRecording]) -> String? {
        guard isBeaten else { return nil }
        if let error, !error.isEmpty { return error }
        return "Clashes with \(winnerTitles(in: all).map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")), which was scheduled first."
    }

    /// The titles of the schedules that beat this one, "another recording" for one not in `all`.
    func winnerTitles(in all: [ScheduledRecording]) -> [String] {
        (beatenBy ?? []).map { id in all.first { $0.id == id }?.title ?? "another recording" }
    }

    /// The "Record this one instead" confirmation's message.
    func chooseMessage(in all: [ScheduledRecording]) -> String {
        "\(winnerTitles(in: all).joined(separator: ", ")) will wait instead. A recording already running is never stopped."
    }
    /// The schedule's padding in minutes (the server's row; the record page's Change recording starts from them).
    var pre_buffer_min: Lenient<Double>? = nil
    var post_buffer_min: Lenient<Double>? = nil
    /// C-M since 0440 (#217): "event" (stops when its game ends, by the score feed) or "guide".
    var endsWith: Lenient<String>? = nil
    var startEarly: Int? { pre_buffer_min?.value.flatMap { $0.isFinite && $0 >= 0 ? Int($0.rounded()) : nil } }
    var finishLate: Int? { post_buffer_min?.value.flatMap { $0.isFinite && $0 >= 0 ? Int($0.rounded()) : nil } }
    var stopsWithEvent: Bool { endsWith?.value == "event" }
    // Existing schedule response identity; optional for old servers. Dashboard badges never guess by name.
    var source_id: Int? = nil
    var channel_item_id: String? = nil
    var channel_stable_id: String? = nil
    var channelIdentityKey: String? {
        guard let source_id else { return nil }
        if let stable = channel_stable_id, !stable.isEmpty { return "\(source_id):s:\(stable)" }
        guard let item = channel_item_id, !item.isEmpty else { return nil }
        return "\(source_id):\(item)"
    }
    // Guide cells match schedules by channel name and programme start.
    var guideKey: String { ScheduledRecording.key(channel: channel_name ?? "", start: program_start) }
    static func key(channel: String, start: Double) -> String { "\(channel)|\(Int64(start))" }
}

// On-disk snapshot of the last complete guide load so the app can open with
// yesterday's data while it refreshes.
nonisolated struct GuideCache: Codable, Sendable {
    let savedAt: Date
    let window: Date
    let channels: [GuideChannel]
    // A1.1: the server's guide version at the time this snapshot completed
    // (`library/guide/version`). Decoded tolerantly so a cache file written
    // before this field existed still loads, just without a fast-path check.
    var version: String? = nil
}

nonisolated struct Recording: Codable, Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let channel_name: String?
    let started_at: Double?
    let status: String
    let file_size_bytes: Double?
    let duration_sec: Double?
    let is_partial: Int?
    let ad_detect_status: String?
    let compress_status: String?
    /// The server's background preparation for the Apple client: nil (old
    /// servers) | pending | preparing | ready | failed. Unknown values are
    /// kept as given and treated as "nothing to show".
    let native_status: String?
    let native_error: String?
    /// Server 0207: this login's saved position in seconds and whether it
    /// counts as watched.
    var position_sec: Double? = nil
    var watched: Bool? = nil
    /// The channel's logo URL as stored with the recording (the poster tile).
    var channel_logo: String? = nil
    /// The schedule this recording came from (server 0207). A failed schedule
    /// and its failed recording are one failure, and one delete removes both.
    var scheduled_id: Int? = nil
    /// C-L (server 0218): a segmented recording in progress that can be played
    /// from its start. Absent (nil) on older servers and other recordings.
    var watch_live: Bool? = nil
    /// C-N (server 0220): the programme's artwork from the guide
    /// (`/api/logo/<key>`), or nil; the tile falls back to the channel logo.
    var image: String? = nil
    /// #345: the Sport game (C-R card id) this recording is of, or nil (not a sport game's, or an older server).
    var gameId: String? = nil
    /// 1.3.1 (recording 214 drew no Real Madrid logo): the server's two sides of the linked game, in the card's
    /// competitor order, with their logo-cache paths; nil when the server does not know the game (or an older server).
    var teams: RecordingSides? = nil
    /// #448 (1.20.1, server 3.15.0, additive): the linked game's league, the same value as its C-R card's `league`
    /// ("NFL", "EPL"), and its catalogue sport ("American football"); nil when the server does not know them (no `gameId`,
    /// or an older server). The Catch up card's competition and line art come from them once the game has left the front.
    var league: String? = nil
    var sport: String? = nil
    /// "Watch from start" applies: still recording, and the server says so.
    var canWatchFromStart: Bool { status == "recording" && watch_live == true }
    /// Finished, but the server is still getting it ready to play.
    var isPreparingForPlayback: Bool {
        status == "completed" && (native_status == "pending" || native_status == "preparing")
    }
    var started: Date? { started_at.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

/// 1.3.1: a recording's `teams` (`[{ name, logo }]`, the linked game's two sides). Decoded leniently: anything else is
/// no sides, never a failed recording list.
nonisolated struct RecordingSides: Codable, Equatable, Sendable {
    struct Side: Codable, Equatable, Sendable {
        let name: String
        var logo: String? = nil
        /// #448 (1.20.1, server 3.15.0, additive): the side's team colour and alternate colour, six lower-case hex digits
        /// without "#" (as C-R `competitors[].color`), present only when known; one of another type is left out.
        var color: String? = nil
        var alternateColor: String? = nil
        /// Only a same-server logo-cache path (as `SportsGame.Competitor.cachedLogo`).
        var cachedLogo: String? { FixtureText.cached(logo) }

        enum CodingKeys: String, CodingKey { case name, logo, color, alternateColor }
    }
    let sides: [Side]

    init(_ sides: [Side]) { self.sides = sides }
    init(from decoder: Decoder) throws { sides = (try? decoder.singleValueContainer().decode([Side].self)) ?? [] }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(sides)
    }
}

nonisolated extension RecordingSides.Side {
    /// A side needs its name; a logo or colour of another type is left out (never the side, never the list).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        logo = (try? c.decodeIfPresent(String.self, forKey: .logo)) ?? nil
        color = (try? c.decodeIfPresent(String.self, forKey: .color)) ?? nil
        alternateColor = (try? c.decodeIfPresent(String.self, forKey: .alternateColor)) ?? nil
    }
}

nonisolated struct RecordingMarkers: Decodable, Sendable {
    let status: String?
    let markers: [CommercialBreak]
}

nonisolated struct CommercialBreak: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let startMs: Double
    let endMs: Double
    let type: String
    var valid: Bool { startMs.isFinite && endMs.isFinite && startMs >= 0 && endMs > startMs }
}

nonisolated struct ScheduleBody: Encodable, Sendable {
    let sourceId: Int
    let channelItemId: String
    let channelName: String
    let channelLogo: String?
    let title: String
    let description: String?
    let programStart: Double
    let programEnd: Double
    /// nil: left out, so the server uses its defaults.
    let preBufferMin: Int?
    let postBufferMin: Int?
    /// C-M since 0440 (#217): the Sport card's game (its `id`), so the recording stops when the game ends. nil: left out.
    var gameId: String? = nil
}

/// C-M since 0444: `PUT recordings/scheduled/:id`, changing an existing schedule's padding. A field left out (nil) is
/// unchanged; Start early cannot change once it records (409).
nonisolated struct ScheduleChangeBody: Encodable, Equatable, Sendable {
    var preBufferMin: Int? = nil
    var postBufferMin: Int? = nil
}

/// #329 (C-M, "Record on B instead"): `POST recordings/scheduled/:id/move`, the target as `POST recordings/schedule`
/// takes it. The schedule (not started) moves atomically, keeping its id, game and padding; the answer is the row as
/// `GET recordings/scheduled` lists it. 400 a bad target, 404 unknown, 409 recording, finished, or the target is taken.
nonisolated struct ScheduleMoveBody: Encodable, Equatable, Sendable {
    let sourceId: Int
    let channelItemId: String
    /// Server 1080: the channel's C-I stableId, so a lineup reorder never moves the recording onto another feed.
    var stableId: String? = nil
    let channelName: String
    let channelLogo: String?
    let programStart: Double
    let programEnd: Double
}

/// A field decoded leniently: a value of another type is nil, never a failed list.
nonisolated struct Lenient<Value: Decodable & Sendable & Equatable>: Decodable, Sendable, Equatable {
    let value: Value?
    init(_ value: Value?) { self.value = value }
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Value.self) }
}

/// C-M: a recording rule ("record every game of", "record this series").
nonisolated struct RecordingRule: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let kind: String
    let match: String
    var sourceId: Int? = nil
    var channelId: String? = nil
    var channelName: String? = nil
    var newOnly: Bool? = nil
    var enabled: Bool? = nil
    var upcoming: Int? = nil
    /// Only in POST's answer: how many it scheduled at once.
    var scheduled: Int? = nil
    /// Server 0414 (C-M `team`, "Record every game"): the team's catalogue sport, and who set the rule.
    var sport: String? = nil
    var createdByName: String? = nil
    /// C-M `game` (#234): the C-R card id of its one game. Server 1042 (#380, additive): that game's start and end (ms),
    /// nil when not known or from an older server.
    var gameId: String? = nil
    var gameStart: Double? = nil
    var gameEnd: Double? = nil
    /// Server 1043 (#380): the server's word that the game rule waits for its listing (on, nothing scheduled, never
    /// acted, the game known, to come and not cancelled); nil from an older server (then nothing is shown as waiting).
    var waiting: Bool? = nil
    /// 1.16.0 (server `sportTeamIds`): a team rule's ESPN team (it books the games whose competitor has this id); nil:
    /// matched by name, as before, or an older server.
    var espnId: String? = nil
    /// Server 1099 (C-U, additive): a team rule that books nothing now, its maker following none of its sport's
    /// competitions. An app shows such a rule as no rule (Record on asks, and the server hands it over, on); nil from an
    /// older server (not dormant).
    var dormant: Bool? = nil
    /// Server 1100 (C-U, additive): the league of a team rule's `espnId`, set only when the rule books by that id. Outside
    /// Football, Cricket and Rugby union an id is its league's only, so a card's rule needs both to agree.
    var espnLeague: String? = nil
    /// #450 (server 3.15.0, C-M additive): a team rule's soonest catalogue game from now in the competitions it books
    /// from, and whether any active schedule (any rule's, or a viewer's) records it; nil from an older server or with
    /// no game known.
    var nextGame: NextGame? = nil

    /// #450: `nextGame` as the server sends it (`{ gameId, start (ms), booked }`). Decoded leniently: a field of another
    /// type is nil (never a failed rules list).
    nonisolated struct NextGame: Decodable, Equatable, Sendable {
        var gameId: String?
        /// Its start, ms since 1970.
        var start: Double?
        var booked: Bool

        init(gameId: String?, start: Double?, booked: Bool) {
            self.gameId = gameId
            self.start = start
            self.booked = booked
        }

        private enum CodingKeys: String, CodingKey { case gameId, start, booked }

        init(from decoder: Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            let id: String? = try? container?.decodeIfPresent(String.self, forKey: .gameId)
            let ms: Double? = try? container?.decodeIfPresent(Double.self, forKey: .start)
            let isBooked: Bool? = try? container?.decodeIfPresent(Bool.self, forKey: .booked)
            gameId = id
            start = ms
            booked = isBooked ?? false
        }
    }

    var isOn: Bool { enabled != false }
    /// 1.16.0 (Q2): what a team rule covers: the account's followed competitions of its sport ("Your football
    /// competitions"), never "All competitions". Nil for other kinds. 1.20.0 (#440): the sport keeps its own capitals
    /// ("Your Australian Football competitions"), never lowercased.
    var coverage: String? {
        guard kind == "team" else { return nil }
        return Self.coverage(sport: sport)
    }
    static func coverage(sport: String?) -> String {
        guard let sport = sport?.trimmingCharacters(in: .whitespaces), !sport.isEmpty else { return "Your competitions" }
        return "Your \(sport) competitions"
    }
    var summary: String {
        switch kind {
        case "series": "Series: \(match)\(channelName.map { " on \($0)" } ?? "")\(newOnly == true ? " (new episodes only)" : "")"
        case "team": "Every \(match) game\(sport.map { $0.isEmpty ? "" : " (\($0))" } ?? "")"
        default: "Every game: \(match)"
        }
    }
    /// Who set it, for Recordings (C-M `createdByName`); nil when the server does not say.
    var setBy: String? {
        guard let name = createdByName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        return "Set by \(name)"
    }
    var detail: String {
        guard isOn else { return "Off" }
        let n = upcoming ?? 0
        return n == 1 ? "1 recording scheduled" : "\(n) recordings scheduled"
    }
}

nonisolated struct RuleBody: Encodable, Sendable {
    let kind: String
    let match: String
    var sourceId: Int? = nil
    var channelId: String? = nil
    var channelName: String? = nil
    var preBufferMin: Int? = nil
    var postBufferMin: Int? = nil
    /// C-M `series`: skip airings the guide flags as previously shown ("Record every new episode").
    var newOnly: Bool? = nil
    /// C-M `team` (0414): the team's catalogue sport (required for that kind).
    var sport: String? = nil
    /// C-M `game` (0465, #234): the C-R card id of the one game to record once it is listed.
    var gameId: String? = nil
    /// 1.16.0 (C-M `team`, server `sportTeamIds` only): the followed team's ESPN id and its catalogue league; an older
    /// server is never sent them (nil fields are left out of the body).
    var espnId: String? = nil
    var league: String? = nil
}

nonisolated struct RuleEnabledBody: Encodable, Sendable { let enabled: Bool }

nonisolated enum RuleChoices {
    /// "Record every game" choices for a Sport event: its league (when it is a
    /// real one) and the two sides of an "A v B" title. Pure; tested.
    static func sport(title: String, league: String) -> [String] {
        var out: [String] = []
        let leagueName = league.trimmingCharacters(in: .whitespaces)
        if !leagueName.isEmpty, leagueName.lowercased() != "sport" { out.append(leagueName) }
        var body = title
        if let colon = body.range(of: ": ") { body = String(body[colon.upperBound...]) }
        for separator in [" vs. ", " vs ", " v. ", " v ", " @ "] {
            let parts = body.components(separatedBy: separator)
            guard parts.count == 2 else { continue }
            for side in parts {
                let name = side.components(separatedBy: " - ").first?.trimmingCharacters(in: .whitespaces) ?? ""
                if name.count >= 3, !out.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { out.append(name) }
            }
            break
        }
        return out
    }
}

nonisolated struct FavouriteBody: Encodable, Sendable {
    let sourceId: Int
    let itemId: String
    let itemType = "channel"
}


// The viewport stays short; programme data covers a whole day around it so
// that moving through the guide never waits on the network.
nonisolated enum GuideNavigation {
    static let visibleDuration: TimeInterval = 2 * 3600
    static let step: TimeInterval = 1800
    static let loadedDuration: TimeInterval = 86400
    // Programme data starts this long before the viewport so a few steps back
    // in time do not trigger a reload.
    static let leadIn: TimeInterval = 2 * 3600
    /// #360/#361 (C1): a launch with no usable saved guide first asks for this small page (the first `previewChannels`
    /// channels, the window's first `previewDuration`: about 30 KB on the real guide), shows it, then loads the full guide.
    static let previewChannels = 50
    static let previewDuration: TimeInterval = 6 * 3600
    static func rounded(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / step) * step)
    }
    static func programme(in programmes: [GuideProgramme], at time: Date) -> GuideProgramme? {
        programmes.first { $0.start <= time && time < $0.end }
    }
    // Programmes that overlap the visible window, in start order, without
    // duplicate starts (the grid keys cells by start time).
    static func visible(_ programmes: [GuideProgramme], viewport: Date,
                        duration: TimeInterval = visibleDuration) -> [GuideProgramme] {
        let right = viewport.addingTimeInterval(duration)
        var seen = Set<Double>()
        return programmes
            .filter { $0.end > $0.start && $0.end > viewport && $0.start < right && seen.insert($0.startTime).inserted }
            .sorted { $0.start < $1.start }
    }
    // Brings a programme starting at or near the right edge at least one column
    // inside it.
    static func revealAhead(_ programme: GuideProgramme, from viewport: Date,
                            duration: TimeInterval = visibleDuration) -> Date {
        let columnEnd = Date(timeIntervalSince1970: ceil(programme.start.timeIntervalSince1970 / step) * step)
        return max(viewport.addingTimeInterval(step), columnEnd.addingTimeInterval(step - duration))
    }
    // Left navigation must reveal the beginning of a clipped programme, not
    // merely notice that its tail is already visible. Live programmes return
    // to the same half-hour baseline used by Now/initial launch.
    static func revealMovingLeft(_ programme: GuideProgramme, from viewport: Date, now: Date) -> Date {
        let baseline = rounded(now)
        if programme.isLive(at: now) { return baseline }
        if programme.start < viewport { return max(baseline, rounded(programme.start)) }
        return viewport
    }
    // A channel's programmes as the grid draws them: valid, one per start
    // time (the first listed, as `visible` keeps), in start order.
    static func ordered(_ programmes: [GuideProgramme]) -> [GuideProgramme] {
        var seen = Set<Double>()
        return programmes.filter { $0.end > $0.start && seen.insert($0.startTime).inserted }
            .sorted { $0.startTime < $1.startTime }
    }
    // The programme a Left/Right step lands on (R19). Duplicate starts and
    // programmes wholly inside the current one are skipped, so a step never
    // "lands" on the cell that is already focused.
    static func neighbour(of startTime: Double, in programmes: [GuideProgramme], forward: Bool) -> GuideProgramme? {
        let drawn = ordered(programmes)
        guard let current = drawn.first(where: { $0.startTime == startTime }) else { return nil }
        if forward {
            return drawn.first { $0.startTime > startTime && $0.endTime > current.endTime }
        }
        return drawn.last { $0.startTime < startTime }
    }
    static func needsReload(viewport: Date, loadedFrom start: Date) -> Bool {
        needsReload(viewport: viewport, loadedFrom: start, until: start.addingTimeInterval(loadedDuration))
    }
    // Build 33: the loaded window can now extend forward past a single
    // `loadedDuration` (see `needsExtension`/`extendGuideForward`), so the
    // "this is a genuinely different day, reload" check must compare against
    // how far data actually reaches (`until`), not always `start + 24 h`.
    static func needsReload(viewport: Date, loadedFrom start: Date, until: Date) -> Bool {
        viewport < start || viewport.addingTimeInterval(visibleDuration) > until
    }
    // Build 33 ("the guide hits a wall moving forward"): as the viewport's
    // right edge comes within `extendThreshold` of the end of loaded data,
    // it is time to fetch the next slice in the background — well before
    // the grid could actually run out of columns to move into.
    static let extendThreshold: TimeInterval = 6 * 3600
    static func needsExtension(viewport: Date, loadedUntil: Date, threshold: TimeInterval = extendThreshold) -> Bool {
        viewport.addingTimeInterval(visibleDuration) > loadedUntil.addingTimeInterval(-threshold)
    }
    // Merges a freshly-fetched slice into a channel's existing programmes,
    // deduplicating by start time (a slice can repeat the last programme of
    // the previous one) and keeping start order. Existing programmes are
    // never replaced, only extended.
    static func mergeProgrammes(_ existing: [GuideProgramme], adding: [GuideProgramme]) -> [GuideProgramme] {
        guard !adding.isEmpty else { return existing }
        var seen = Set(existing.map(\.startTime))
        let additions = adding.filter { seen.insert($0.startTime).inserted }
        guard !additions.isEmpty else { return existing }
        return (existing + additions).sorted { $0.startTime < $1.startTime }
    }
    // How far in the past merged programme data is kept in memory, once the
    // guide has been extended forward a few times (1 000+ channels over
    // several days otherwise grows without bound). Generous on purpose: nothing
    // navigates back this far in normal use.
    static let pastTrimMargin: TimeInterval = 24 * 3600
    static func trimmed(_ programmes: [GuideProgramme], keepFrom: Date) -> [GuideProgramme] {
        programmes.filter { $0.end > keepFrom }
    }
    /// #360 (G7, C3): a forward extension's slice (programmes by channel id) merged into every row and the past trimmed,
    /// as one pure step on value copies, so `BrowseModel.extendGuideForward` runs it off the main actor.
    static func extended(_ guide: [GuideChannel], with slice: [String: [GuideProgramme]], keepFrom: Date) -> [GuideChannel] {
        var updated = guide
        for index in updated.indices {
            var programmes = updated[index].programmes
            if let additions = slice[updated[index].id] {
                programmes = mergeProgrammes(programmes, adding: additions)
            }
            updated[index] = updated[index].withProgrammes(trimmed(programmes, keepFrom: keepFrom))
        }
        return updated
    }
    // A failed guide page (initial load or a forward extension) is retried
    // with backoff before the caller gives up: 3 attempts (the original plus
    // these 2 waits) across roughly 20 s.
    static let guidePageRetryDelays: [TimeInterval] = [8, 12]
    // A1.1: true when a cheap version check (`library/guide/version`) shows
    // the already-loaded guide is still current and its loaded window still
    // covers at least the next 12 hours, so a full re-download can be skipped.
    static func guideStillCovers(cachedVersion: String?, serverVersion: String, window: Date, now: Date) -> Bool {
        guard let cachedVersion, cachedVersion == serverVersion else { return false }
        return window.addingTimeInterval(loadedDuration) > now.addingTimeInterval(12 * 3600)
    }
}

nonisolated struct RecordingPlayback: Decodable, Sendable {
    let url: String
    let container: String?
    let durationSec: Double?
}

/// C-L: `GET recordings/{id}/watch` - an in-progress recording from its start:
/// a master playlist URL and what the TV's display mode needs (as resolve `info`).
nonisolated struct RecordingWatch: Decodable, Equatable, Sendable {
    let url: String
    var container: String? = nil
    /// Still recording (false: the programme has ended and the MP4 is being made).
    var recording: Bool? = nil
    var videoRange: String? = nil
    var fps: String? = nil
    var durationSec: Double? = nil
}

/// What the server answered to "watch from the start".
nonisolated enum RecordingWatchAnswer: Equatable, Sendable {
    case watch(RecordingWatch)
    /// It has finished meanwhile: play it the ordinary way.
    case finished
}

extension Recording {
    /// The Play button's label, or nil when this recording cannot be played yet
    /// (only a finished one can: the HLS recordings that played while recording
    /// went with the server's tuner model in build 39).
    nonisolated var playLabel: String? {
        status == "completed" ? "Play recording" : nil
    }
}

/// Elapsed/remaining for the recording player's scrub bar (A4.3). `end` is
/// the seekable end (the whole file).
nonisolated struct RecordingTimeline: Equatable, Sendable {
    let elapsed: Double
    let end: Double

    init?(current: Double, end: Double) {
        guard current.isFinite, end.isFinite, end > 0 else { return nil }
        elapsed = min(max(0, current), end)
        self.end = end
    }

    var remaining: Double { max(0, end - elapsed) }
    var fraction: Double { min(1, max(0, elapsed / end)) }

    /// Target of a ±seconds skip, kept inside the recording.
    static func skipTarget(current: Double, by seconds: Double, end: Double) -> Double {
        min(max(0, current + seconds), max(0, end))
    }

    /// "1:02:03" from an hour, else "2:03".
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
