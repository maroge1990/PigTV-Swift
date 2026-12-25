import Foundation

nonisolated package struct GuideProgramme: Codable, Equatable, Sendable {
    package let title: String
    package let description: String?
    package let startTime: Double
    package let endTime: Double
    /// #56 (server: guide programme fields): the broadcast is live (a LIVE badge), not "on now". nil on older servers.
    package var liveBroadcast: Bool? = nil
    /// #56: a new episode or first showing (a NEW badge). nil on older servers.
    package var isNew: Bool? = nil
    /// #56: the episode's own title ("The One Where…"), when the guide has one.
    package var subtitle: String? = nil
    /// #56: "S2 E5", as the server writes it.
    package var episode: String? = nil
    /// #56: the programme's artwork, through the server's image path (`/api/logo/<key>`).
    package var image: String? = nil
    package var start: Date { Date(timeIntervalSince1970: startTime / 1000) }
    package var end: Date { Date(timeIntervalSince1970: endTime / 1000) }
    package func isLive(at date: Date) -> Bool { start <= date && date < end }

    package enum CodingKeys: String, CodingKey {
        case title, description, startTime, endTime, subtitle, episode, image
        case liveBroadcast = "live", isNew = "new"
    }

    package init(title: String, description: String?, startTime: Double, endTime: Double, liveBroadcast: Bool? = nil,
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
    /// value of another type is nil), and so is the title (a guide may leave it out: it is then empty); the times and the
    /// description strictly, as before.
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil) ?? ""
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

nonisolated package struct GuideChannel: Codable, Identifiable, Sendable {
    package let rawID: String
    package let sourceId: Int
    package let name: String
    package let logo: String?
    package let category: String?
    package let programmes: [GuideProgramme]
    package var tvgId: String? = nil
    // Server 0097: reorder-stable identity (see Channel.stableId). Additive.
    package var stableId: String? = nil
    // C-A: persistent channel number, or nil.
    package var number: Int? = nil
    // C-G: "ok", "flaky" or nil.
    package var health: String? = nil
    // C-X (server flag `channelQuality`, #265): "UHD", "FHD", "HD", "SD" or nil, from the channel's name.
    package var quality: String? = nil
    // D-65 (#265): what the server measured the stream to be, or nil (`MeasuredQuality` never fails to decode).
    package var measured: MeasuredQuality? = nil
    // D-65 (#266): the server's name key for grouping copies, or nil.
    package var nameKey: String? = nil
    /// "sourceId:rawID", made once when the row is made (#360 G8: the grid, its store and every diff use it as a key, and
    /// a computed id built a new string on each use). Not encoded: the wire's "id" is `rawID` (CodingKeys).
    package let id: String
    package var numberText: String? { number.map { String($0) } }
    package var identityKey: String { stableId.map { "\(sourceId):s:\($0)" } ?? id }
    package enum CodingKeys: String, CodingKey {
        case rawID = "id", sourceId, name, logo, category, programmes, tvgId, stableId, number, health, quality, measured, nameKey
    }
    nonisolated package static func id(sourceId: Int, rawID: String) -> String { "\(sourceId):\(rawID)" }
    package init(rawID: String, sourceId: Int, name: String, logo: String?, category: String?,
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
    package init(from decoder: Decoder) throws {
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
    package func matches(_ item: Category) -> Bool {
        sourceId == item.sourceId && (category == item.rawID || category == item.name)
    }
    // Build 33: a forward extension merges/trims a channel's programmes in
    // place; everything else about the row (identity, logo, number…) stays.
    package func withProgrammes(_ programmes: [GuideProgramme]) -> GuideChannel {
        GuideChannel(rawID: rawID, sourceId: sourceId, name: name, logo: logo, category: category,
                    programmes: programmes, tvgId: tvgId, stableId: stableId, number: number, health: health, quality: quality,
                    measured: measured, nameKey: nameKey)
    }
}

nonisolated package struct GuidePage: Decodable, Sendable {
    package let total: Int
    package let channels: [GuideChannel]
    // A1.1: cursor paging. Absent/null on the last page.
    package var nextCursor: String? = nil
}

nonisolated package struct ScheduledRecording: Decodable, Identifiable, Equatable, Sendable {
    package let id: Int
    package let title: String
    package let channel_name: String?
    package let program_start: Double
    package let program_end: Double
    /// C-M: the guide's own end when `program_end` was rolled on (a schedule made while the game overran); nil otherwise.
    package var program_end_original: Double? = nil
    /// The schedule's guide end (C-R #353: schedules match airings by guide bounds, never by a rolled end).
    package var guideEnd: Double { program_end_original ?? program_end }
    package let status: String
    // Server 0156: missed/failed schedules carry an error message.
    package var error: String? = nil
    /// The recording this schedule is making (while `recording`), for
    /// "Watch from start" (C-L). Present on every server; decoded tolerantly.
    package var recording_id: Int? = nil
    /// C-M: the rule that made this schedule (nil for a one-off).
    package var rule_id: Int? = nil
    /// C-N: the programme's artwork (`/api/logo/<key>`), or nil.
    package var image: String? = nil
    /// #329 (C-M): on the answer to POST recordings/schedule only, true when the game (`gameId`) already had an active
    /// schedule: this row is that schedule, and nothing new was made. Absent (or not a boolean) otherwise.
    package var alreadyScheduled: Lenient<Bool>? = nil
    package var wasAlreadyScheduled: Bool { alreadyScheduled?.value == true }
    /// #345/#347: the sport game (a C-R card id) the schedule was made for, else nil; decoded leniently.
    package var gameId: Lenient<String>? = nil
    package var game: String? { gameId?.value }
    /// #329: what the app says when a schedule found the existing one, nil when it made a new one.
    package var alreadyScheduledText: String? {
        guard wasAlreadyScheduled else { return nil }
        guard let name = channel_name, !name.isEmpty else { return "Already set to record." }
        return "Already set to record on \(name)."
    }
    package var start: Date { Date(timeIntervalSince1970: program_start / 1000) }
    package var end: Date { Date(timeIntervalSince1970: program_end / 1000) }
    package var canCancel: Bool { ["scheduled", "waiting", "recording"].contains(status) }
    package var isActive: Bool { ["scheduled", "waiting", "recording"].contains(status) }
    /// #347 (C-M "Cancelling"): the server is cancelling it (from this device or another): not active, no actions,
    /// shown as "Cancelling…"; recording the same thing again waits until it has gone (or its cancel failed).
    package var isCancelling: Bool { status == "cancelling" }
    /// 1.4.2 (item 9): a Coming up row standing for a game rule still waiting for its listing (`PendingGames`), not a
    /// schedule: its id is the rule's, negated, and its actions act on the rule.
    package var isWaitingForChannel: Bool { status == Self.waitingForChannelStatus }
    package static let waitingForChannelStatus = "listing"
    package static let waitingForChannelWords = "Waiting for a channel"
    /// #681: a booking Change recording can open: active, and its channel named by the server's identity (a game still
    /// waiting for its channel has no schedule to change).
    package var canChangeRecording: Bool {
        guard isActive, source_id != nil else { return false }
        return !(channel_stable_id ?? "").isEmpty || !(channel_item_id ?? "").isEmpty
    }
    /// Server 0324 (#12, C-M): up to ten other schedules this one clashes with; nil when none.
    package var conflictsWith: [Int]? = nil
    package var statusLabel: String {
        if isCancelling { return PageWords.cancelling }
        if isWaitingForChannel { return Self.waitingForChannelWords }
        guard status == "waiting" else { return status.capitalized }
        // Server 0324: a schedule can also wait for the recording slot; its `error` says which.
        if error?.contains("recording slot") == true { return "Waiting — another recording has the slot" }
        return "Waiting — someone is watching"
    }
    /// Server 0410 (#12, D-42, C-M "Who wins a clash"): the schedules that win this one's clash (at most ten); nil or
    /// empty when it wins or has no clash. Older servers omit it.
    package var beatenBy: [Int]? = nil
    /// It lost a clash: it waits whole, and only "Record this one instead" (or cancelling the winner) lets it record.
    package var isBeaten: Bool { !(beatenBy ?? []).isEmpty }
    /// "Record this one instead" is offered only before it starts (the server answers 404 after).
    package var canChoose: Bool { isBeaten && ["scheduled", "waiting"].contains(status) }

    /// #12 (D-28): what to say about a clash, naming the other schedules found in `all`; nil when there is none.
    /// A row that wins (another lists it in `beatenBy`) says so; one that loses says why it waits (`beatenText`).
    package func clashText(in all: [ScheduledRecording]) -> String? {
        if let beaten = beatenText(in: all) { return beaten }
        guard let ids = conflictsWith, !ids.isEmpty else { return nil }
        let names = ids.map { id in all.first { $0.id == id }.map { "\($0.title) (\($0.channel_name ?? "unknown channel"))" } ?? "another recording" }
        let losers = ids.compactMap { id in all.first { $0.id == id && ($0.beatenBy ?? []).contains(self.id) } }
        guard !losers.isEmpty else { return "Clashes with \(names.joined(separator: ", ")): one will wait or be missed." }
        let waiting = losers.map(\.title).joined(separator: ", ")
        return "Clashes with \(names.joined(separator: ", ")): this one records; \(waiting) \(losers.count == 1 ? "waits" : "wait")."
    }

    /// Server 0410: the losing row's reason, the server's `error` when it has one, else named from `all`; nil unless beaten.
    package func beatenText(in all: [ScheduledRecording]) -> String? {
        guard isBeaten else { return nil }
        if let error, !error.isEmpty { return error }
        return "Clashes with \(winnerTitles(in: all).map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")), which was scheduled first."
    }

    /// The titles of the schedules that beat this one, "another recording" for one not in `all`.
    package func winnerTitles(in all: [ScheduledRecording]) -> [String] {
        (beatenBy ?? []).map { id in all.first { $0.id == id }?.title ?? "another recording" }
    }

    /// What "Record this one instead" can cost (Mark, 24 Dec 2026: the button says so; the web's words): each booking that
    /// beats this one and is still to record. Not one recording now (never stopped), nor one the list no longer has: the
    /// server can still name a winner that has finished (Codex round 1, high). Nil when there is none.
    package func chooseLossText(in all: [ScheduledRecording]) -> String? {
        let atRisk = (beatenBy ?? []).compactMap { id -> String? in
            guard let winner = all.first(where: { $0.id == id }), ["scheduled", "waiting"].contains(winner.status) else { return nil }
            return winner.channel_name.map { "\(winner.title) (\($0))" } ?? winner.title
        }
        guard !atRisk.isEmpty else { return nil }
        return "If you record this one instead, you may lose \(atRisk.joined(separator: ", "))."
    }

    /// The "Record this one instead" confirmation's message. The server names only what this one waits for now, so what else
    /// the choice could make wait is said without a name (Codex round 1, high).
    package func chooseMessage(in all: [ScheduledRecording]) -> String {
        [chooseLossText(in: all), "Other recordings at the same time may start late or be missed.", "A recording already running is never stopped."].compactMap { $0 }.joined(separator: " ")
    }
    /// The schedule's padding in minutes (the server's row; the record page's Change recording starts from them).
    package var pre_buffer_min: Lenient<Double>? = nil
    package var post_buffer_min: Lenient<Double>? = nil
    /// C-M since 0440 (#217): "event" (stops when its game ends, by the score feed) or "guide".
    package var endsWith: Lenient<String>? = nil
    package var startEarly: Int? { pre_buffer_min?.value.flatMap { $0.isFinite && $0 >= 0 ? Int($0.rounded()) : nil } }
    package var finishLate: Int? { post_buffer_min?.value.flatMap { $0.isFinite && $0 >= 0 ? Int($0.rounded()) : nil } }
    package var stopsWithEvent: Bool { endsWith?.value == "event" }
    // Existing schedule response identity; optional for old servers. Dashboard badges never guess by name.
    package var source_id: Int? = nil
    package var channel_item_id: String? = nil
    package var channel_stable_id: String? = nil
    package var channelIdentityKey: String? {
        guard let source_id else { return nil }
        if let stable = channel_stable_id, !stable.isEmpty { return "\(source_id):s:\(stable)" }
        guard let item = channel_item_id, !item.isEmpty else { return nil }
        return "\(source_id):\(item)"
    }
    // Guide cells match schedules by channel name and programme start.
    package var guideKey: String { ScheduledRecording.key(channel: channel_name ?? "", start: program_start) }
    package static func key(channel: String, start: Double) -> String { "\(channel)|\(Int64(start))" }

    package init(
        id: Int,
        title: String,
        channel_name: String?,
        program_start: Double,
        program_end: Double,
        program_end_original: Double? = nil,
        status: String,
        error: String? = nil,
        recording_id: Int? = nil,
        rule_id: Int? = nil,
        image: String? = nil,
        alreadyScheduled: Lenient<Bool>? = nil,
        gameId: Lenient<String>? = nil,
        conflictsWith: [Int]? = nil,
        beatenBy: [Int]? = nil,
        pre_buffer_min: Lenient<Double>? = nil,
        post_buffer_min: Lenient<Double>? = nil,
        endsWith: Lenient<String>? = nil,
        source_id: Int? = nil,
        channel_item_id: String? = nil,
        channel_stable_id: String? = nil
    ) {
        self.id = id
        self.title = title
        self.channel_name = channel_name
        self.program_start = program_start
        self.program_end = program_end
        self.program_end_original = program_end_original
        self.status = status
        self.error = error
        self.recording_id = recording_id
        self.rule_id = rule_id
        self.image = image
        self.alreadyScheduled = alreadyScheduled
        self.gameId = gameId
        self.conflictsWith = conflictsWith
        self.beatenBy = beatenBy
        self.pre_buffer_min = pre_buffer_min
        self.post_buffer_min = post_buffer_min
        self.endsWith = endsWith
        self.source_id = source_id
        self.channel_item_id = channel_item_id
        self.channel_stable_id = channel_stable_id
    }
}

// On-disk snapshot of the last complete guide load so the app can open with
// yesterday's data while it refreshes.
nonisolated package struct GuideCache: Codable, Sendable {
    package let savedAt: Date
    package let window: Date
    package let channels: [GuideChannel]
    // A1.1: the server's guide version at the time this snapshot completed
    // (`library/guide/version`). Decoded tolerantly so a cache file written
    // before this field existed still loads, just without a fast-path check.
    package var version: String? = nil

    package init(savedAt: Date, window: Date, channels: [GuideChannel], version: String? = nil) {
        self.savedAt = savedAt
        self.window = window
        self.channels = channels
        self.version = version
    }
}

nonisolated package struct Recording: Codable, Identifiable, Equatable, Sendable {
    package let id: Int
    package let title: String
    package let channel_name: String?
    package let started_at: Double?
    package let status: String
    package let file_size_bytes: Double?
    package let duration_sec: Double?
    package let is_partial: Int?
    package let ad_detect_status: String?
    package let compress_status: String?
    /// The server's background preparation for the Apple client: nil (old
    /// servers) | pending | preparing | ready | failed. Unknown values are
    /// kept as given and treated as "nothing to show".
    package let native_status: String?
    package let native_error: String?
    /// Server 0207: this login's saved position in seconds and whether it
    /// counts as watched.
    package var position_sec: Double? = nil
    package var watched: Bool? = nil
    /// The channel's logo URL as stored with the recording (the poster tile).
    package var channel_logo: String? = nil
    /// The schedule this recording came from (server 0207). A failed schedule
    /// and its failed recording are one failure, and one delete removes both.
    package var scheduled_id: Int? = nil
    /// C-L (server 0218): a segmented recording in progress that can be played
    /// from its start. Absent (nil) on older servers and other recordings.
    package var watch_live: Bool? = nil
    /// C-N (server 0220): the programme's artwork from the guide
    /// (`/api/logo/<key>`), or nil; the tile falls back to the channel logo.
    package var image: String? = nil
    /// #345: the Sport game (C-R card id) this recording is of, or nil (not a sport game's, or an older server).
    package var gameId: String? = nil
    /// 1.3.1 (recording 214 drew no Real Madrid logo): the server's two sides of the linked game, in the card's
    /// competitor order, with their logo-cache paths; nil when the server does not know the game (or an older server).
    package var teams: RecordingSides? = nil
    /// #448 (1.20.1, server 3.15.0, additive): the linked game's league, the same value as its C-R card's `league`
    /// ("NFL", "EPL"), and its catalogue sport ("American football"); nil when the server does not know them (no `gameId`,
    /// or an older server). The Catch up card's competition and line art come from them once the game has left the front.
    package var league: String? = nil
    package var sport: String? = nil
    /// "Watch from start" applies: still recording, and the server says so.
    package var canWatchFromStart: Bool { status == "recording" && watch_live == true }
    /// Finished, but the server is still getting it ready to play.
    package var isPreparingForPlayback: Bool {
        status == "completed" && (native_status == "pending" || native_status == "preparing")
    }
    package var started: Date? { started_at.map { Date(timeIntervalSince1970: $0 / 1000) } }

    package init(
        id: Int,
        title: String,
        channel_name: String?,
        started_at: Double?,
        status: String,
        file_size_bytes: Double?,
        duration_sec: Double?,
        is_partial: Int?,
        ad_detect_status: String?,
        compress_status: String?,
        native_status: String?,
        native_error: String?,
        position_sec: Double? = nil,
        watched: Bool? = nil,
        channel_logo: String? = nil,
        scheduled_id: Int? = nil,
        watch_live: Bool? = nil,
        image: String? = nil,
        gameId: String? = nil,
        teams: RecordingSides? = nil,
        league: String? = nil,
        sport: String? = nil
    ) {
        self.id = id
        self.title = title
        self.channel_name = channel_name
        self.started_at = started_at
        self.status = status
        self.file_size_bytes = file_size_bytes
        self.duration_sec = duration_sec
        self.is_partial = is_partial
        self.ad_detect_status = ad_detect_status
        self.compress_status = compress_status
        self.native_status = native_status
        self.native_error = native_error
        self.position_sec = position_sec
        self.watched = watched
        self.channel_logo = channel_logo
        self.scheduled_id = scheduled_id
        self.watch_live = watch_live
        self.image = image
        self.gameId = gameId
        self.teams = teams
        self.league = league
        self.sport = sport
    }
}

/// 1.3.1: a recording's `teams` (`[{ name, logo }]`, the linked game's two sides). Decoded leniently: anything else is
/// no sides, never a failed recording list.
nonisolated package struct RecordingSides: Codable, Equatable, Sendable {
    package struct Side: Codable, Equatable, Sendable {
        package let name: String
        package var logo: String? = nil
        /// #448 (1.20.1, server 3.15.0, additive): the side's team colour and alternate colour, six lower-case hex digits
        /// without "#" (as C-R `competitors[].color`), present only when known; one of another type is left out.
        package var color: String? = nil
        package var alternateColor: String? = nil
        /// Only a same-server logo-cache path (as `SportsGame.Competitor.cachedLogo`).
        package var cachedLogo: String? { FixtureText.cached(logo) }

        package enum CodingKeys: String, CodingKey { case name, logo, color, alternateColor }

        package init(name: String, logo: String? = nil, color: String? = nil, alternateColor: String? = nil) {
            self.name = name
            self.logo = logo
            self.color = color
            self.alternateColor = alternateColor
        }
    }
    package let sides: [Side]

    package init(_ sides: [Side]) { self.sides = sides }
    package init(from decoder: Decoder) throws { sides = (try? decoder.singleValueContainer().decode([Side].self)) ?? [] }
    package func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(sides)
    }
}

nonisolated extension RecordingSides.Side {
    /// A side needs its name; a logo or colour of another type is left out (never the side, never the list).
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        logo = (try? c.decodeIfPresent(String.self, forKey: .logo)) ?? nil
        color = (try? c.decodeIfPresent(String.self, forKey: .color)) ?? nil
        alternateColor = (try? c.decodeIfPresent(String.self, forKey: .alternateColor)) ?? nil
    }
}

nonisolated package struct RecordingMarkers: Decodable, Sendable {
    package let status: String?
    package let markers: [CommercialBreak]
}

nonisolated package struct CommercialBreak: Codable, Equatable, Identifiable, Sendable {
    package let id: Int
    package let startMs: Double
    package let endMs: Double
    package let type: String
    package var valid: Bool { startMs.isFinite && endMs.isFinite && startMs >= 0 && endMs > startMs }
}

nonisolated package struct ScheduleBody: Encodable, Sendable {
    package let sourceId: Int
    package let channelItemId: String
    package let channelName: String
    package let channelLogo: String?
    package let title: String
    package let description: String?
    package let programStart: Double
    package let programEnd: Double
    /// nil: left out, so the server uses its defaults.
    package let preBufferMin: Int?
    package let postBufferMin: Int?
    /// C-M since 0440 (#217): the Sport card's game (its `id`), so the recording stops when the game ends. nil: left out.
    package var gameId: String? = nil
    /// #479 (server 1154): the channel's own identity, which decides over `channelItemId`, a position another channel may
    /// have taken since; left out when not known.
    package var stableId: String? = nil

    package init(
        sourceId: Int,
        channelItemId: String,
        channelName: String,
        channelLogo: String?,
        title: String,
        description: String?,
        programStart: Double,
        programEnd: Double,
        preBufferMin: Int?,
        postBufferMin: Int?,
        gameId: String? = nil,
        stableId: String? = nil
    ) {
        self.stableId = stableId
        self.sourceId = sourceId
        self.channelItemId = channelItemId
        self.channelName = channelName
        self.channelLogo = channelLogo
        self.title = title
        self.description = description
        self.programStart = programStart
        self.programEnd = programEnd
        self.preBufferMin = preBufferMin
        self.postBufferMin = postBufferMin
        self.gameId = gameId
    }
}

/// C-M since 0444: `PUT recordings/scheduled/:id`, changing an existing schedule's padding. A field left out (nil) is
/// unchanged; Start early cannot change once it records (409).
nonisolated package struct ScheduleChangeBody: Encodable, Equatable, Sendable {
    package var preBufferMin: Int? = nil
    package var postBufferMin: Int? = nil

    package init(preBufferMin: Int? = nil, postBufferMin: Int? = nil) {
        self.preBufferMin = preBufferMin
        self.postBufferMin = postBufferMin
    }
}

/// #329 (C-M, "Record on B instead"): `POST recordings/scheduled/:id/move`, the target as `POST recordings/schedule`
/// takes it. The schedule (not started) moves atomically, keeping its id, game and padding; the answer is the row as
/// `GET recordings/scheduled` lists it. 400 a bad target, 404 unknown, 409 recording, finished, or the target is taken.
nonisolated package struct ScheduleMoveBody: Encodable, Equatable, Sendable {
    package let sourceId: Int
    package let channelItemId: String
    /// Server 1080: the channel's C-I stableId, so a lineup reorder never moves the recording onto another feed.
    package var stableId: String? = nil
    package let channelName: String
    package let channelLogo: String?
    package let programStart: Double
    package let programEnd: Double

    package init(
        sourceId: Int,
        channelItemId: String,
        stableId: String? = nil,
        channelName: String,
        channelLogo: String?,
        programStart: Double,
        programEnd: Double
    ) {
        self.sourceId = sourceId
        self.channelItemId = channelItemId
        self.stableId = stableId
        self.channelName = channelName
        self.channelLogo = channelLogo
        self.programStart = programStart
        self.programEnd = programEnd
    }
}

/// A field decoded leniently: a value of another type is nil, never a failed list.
nonisolated package struct Lenient<Value: Decodable & Sendable & Equatable>: Decodable, Sendable, Equatable {
    package let value: Value?
    package init(_ value: Value?) { self.value = value }
    package init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Value.self) }
}

/// C-M: a recording rule ("record every game of", "record this series").
nonisolated package struct RecordingRule: Decodable, Identifiable, Equatable, Sendable {
    package let id: Int
    package let kind: String
    package let match: String
    package var sourceId: Int? = nil
    package var channelId: String? = nil
    package var channelName: String? = nil
    package var newOnly: Bool? = nil
    package var enabled: Bool? = nil
    package var upcoming: Int? = nil
    /// Only in POST's answer: how many it scheduled at once.
    package var scheduled: Int? = nil
    /// Server 0414 (C-M `team`, "Record every game"): the team's catalogue sport, and who set the rule.
    package var sport: String? = nil
    package var createdByName: String? = nil
    /// C-M `game` (#234): the C-R card id of its one game. Server 1042 (#380, additive): that game's start and end (ms),
    /// nil when not known or from an older server.
    package var gameId: String? = nil
    package var gameStart: Double? = nil
    package var gameEnd: Double? = nil
    /// Server 1043 (#380): the server's word that the game rule waits for its listing (on, nothing scheduled, never
    /// acted, the game known, to come and not cancelled); nil from an older server (then nothing is shown as waiting).
    package var waiting: Bool? = nil
    /// 1.16.0 (server `sportTeamIds`): a team rule's ESPN team (it books the games whose competitor has this id); nil:
    /// matched by name, as before, or an older server.
    package var espnId: String? = nil
    /// Server 1099 (C-U, additive): a team rule that books nothing now, its maker following none of its sport's
    /// competitions. An app shows such a rule as no rule (Record on asks, and the server hands it over, on); nil from an
    /// older server (not dormant).
    package var dormant: Bool? = nil
    /// Server 1100 (C-U, additive): the league of a team rule's `espnId`, set only when the rule books by that id. Outside
    /// Football, Cricket and Rugby union an id is its league's only, so a card's rule needs both to agree.
    package var espnLeague: String? = nil
    /// #450 (server 3.15.0, C-M additive): a team rule's soonest catalogue game from now in the competitions it books
    /// from, and whether any active schedule (any rule's, or a viewer's) records it; nil from an older server or with
    /// no game known.
    package var nextGame: NextGame? = nil

    /// #450: `nextGame` as the server sends it (`{ gameId, start (ms), booked }`). Decoded leniently: a field of another
    /// type is nil (never a failed rules list).
    nonisolated package struct NextGame: Decodable, Equatable, Sendable {
        package var gameId: String?
        /// Its start, ms since 1970.
        package var start: Double?
        package var booked: Bool

        package init(gameId: String?, start: Double?, booked: Bool) {
            self.gameId = gameId
            self.start = start
            self.booked = booked
        }

        private enum CodingKeys: String, CodingKey { case gameId, start, booked }

        package init(from decoder: Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            let id: String? = try? container?.decodeIfPresent(String.self, forKey: .gameId)
            let ms: Double? = try? container?.decodeIfPresent(Double.self, forKey: .start)
            let isBooked: Bool? = try? container?.decodeIfPresent(Bool.self, forKey: .booked)
            gameId = id
            start = ms
            booked = isBooked ?? false
        }
    }

    package var isOn: Bool { enabled != false }
    /// 1.16.0 (Q2): what a team rule covers: the account's followed competitions of its sport ("Your football
    /// competitions"), never "All competitions". Nil for other kinds. 1.20.0 (#440): the sport keeps its own capitals
    /// ("Your Australian Football competitions"), never lowercased.
    package var coverage: String? {
        guard kind == "team" else { return nil }
        return Self.coverage(sport: sport)
    }
    package static func coverage(sport: String?) -> String {
        guard let sport = sport?.trimmingCharacters(in: .whitespaces), !sport.isEmpty else { return "Your competitions" }
        return "Your \(sport) competitions"
    }
    package var summary: String {
        switch kind {
        case "series": "Series: \(match)\(channelName.map { " on \($0)" } ?? "")\(newOnly == true ? " (new episodes only)" : "")"
        case "team": "Every \(match) game\(sport.map { $0.isEmpty ? "" : " (\($0))" } ?? "")"
        default: "Every game: \(match)"
        }
    }
    /// Who set it, for Recordings (C-M `createdByName`); nil when the server does not say.
    package var setBy: String? {
        guard let name = createdByName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        return "Set by \(name)"
    }
    package var detail: String {
        guard isOn else { return "Off" }
        let n = upcoming ?? 0
        return n == 1 ? "1 recording scheduled" : "\(n) recordings scheduled"
    }

    package init(
        id: Int,
        kind: String,
        match: String,
        sourceId: Int? = nil,
        channelId: String? = nil,
        channelName: String? = nil,
        newOnly: Bool? = nil,
        enabled: Bool? = nil,
        upcoming: Int? = nil,
        scheduled: Int? = nil,
        sport: String? = nil,
        createdByName: String? = nil,
        gameId: String? = nil,
        gameStart: Double? = nil,
        gameEnd: Double? = nil,
        waiting: Bool? = nil,
        espnId: String? = nil,
        dormant: Bool? = nil,
        espnLeague: String? = nil,
        nextGame: NextGame? = nil
    ) {
        self.id = id
        self.kind = kind
        self.match = match
        self.sourceId = sourceId
        self.channelId = channelId
        self.channelName = channelName
        self.newOnly = newOnly
        self.enabled = enabled
        self.upcoming = upcoming
        self.scheduled = scheduled
        self.sport = sport
        self.createdByName = createdByName
        self.gameId = gameId
        self.gameStart = gameStart
        self.gameEnd = gameEnd
        self.waiting = waiting
        self.espnId = espnId
        self.dormant = dormant
        self.espnLeague = espnLeague
        self.nextGame = nextGame
    }
}

nonisolated package struct RuleBody: Encodable, Sendable {
    package let kind: String
    package let match: String
    package var sourceId: Int? = nil
    package var channelId: String? = nil
    package var channelName: String? = nil
    package var preBufferMin: Int? = nil
    package var postBufferMin: Int? = nil
    /// C-M `series`: skip airings the guide flags as previously shown ("Record every new episode").
    package var newOnly: Bool? = nil
    /// C-M `team` (0414): the team's catalogue sport (required for that kind).
    package var sport: String? = nil
    /// C-M `game` (0465, #234): the C-R card id of the one game to record once it is listed.
    package var gameId: String? = nil
    /// 1.16.0 (C-M `team`, server `sportTeamIds` only): the followed team's ESPN id and its catalogue league; an older
    /// server is never sent them (nil fields are left out of the body).
    package var espnId: String? = nil
    package var league: String? = nil
    /// #479 (server 1154), `series`: the channel's own identity, which decides over `channelId`; left out when not known.
    package var stableId: String? = nil

    package init(
        kind: String,
        match: String,
        sourceId: Int? = nil,
        channelId: String? = nil,
        channelName: String? = nil,
        preBufferMin: Int? = nil,
        postBufferMin: Int? = nil,
        newOnly: Bool? = nil,
        sport: String? = nil,
        gameId: String? = nil,
        espnId: String? = nil,
        league: String? = nil,
        stableId: String? = nil
    ) {
        self.stableId = stableId
        self.kind = kind
        self.match = match
        self.sourceId = sourceId
        self.channelId = channelId
        self.channelName = channelName
        self.preBufferMin = preBufferMin
        self.postBufferMin = postBufferMin
        self.newOnly = newOnly
        self.sport = sport
        self.gameId = gameId
        self.espnId = espnId
        self.league = league
    }
}

nonisolated package struct RuleEnabledBody: Encodable, Sendable { package let enabled: Bool 
    package init(enabled: Bool) {
        self.enabled = enabled
    }
}

nonisolated package enum RuleChoices {
    /// "Record every game" choices for a Sport event: its league (when it is a
    /// real one) and the two sides of an "A v B" title. Pure; tested.
    package static func sport(title: String, league: String) -> [String] {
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

nonisolated package struct FavouriteBody: Encodable, Sendable {
    package let sourceId: Int
    package let itemId: String
    package let itemType = "channel"
    /// #646: the channel's own identity, which decides over `itemId`; left out when not known.
    package var stableId: String? = nil

    package init(sourceId: Int, itemId: String, stableId: String? = nil) {
        self.stableId = stableId
        self.sourceId = sourceId
        self.itemId = itemId
    }
}


// The viewport stays short; programme data covers a whole day around it so
// that moving through the guide never waits on the network.
nonisolated package enum GuideNavigation {
    package static let visibleDuration: TimeInterval = 2 * 3600
    package static let step: TimeInterval = 1800
    package static let loadedDuration: TimeInterval = 86400
    // Programme data starts this long before the viewport so a few steps back
    // in time do not trigger a reload.
    package static let leadIn: TimeInterval = 2 * 3600
    /// #360/#361 (C1): a launch with no usable saved guide first asks for this small page (the first `previewChannels`
    /// channels, the window's first `previewDuration`: about 30 KB on the real guide), shows it, then loads the full guide.
    package static let previewChannels = 50
    package static let previewDuration: TimeInterval = 6 * 3600
    package static func rounded(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / step) * step)
    }
    package static func programme(in programmes: [GuideProgramme], at time: Date) -> GuideProgramme? {
        programmes.first { $0.start <= time && time < $0.end }
    }
    // Programmes that overlap the visible window, in start order, without
    // duplicate starts (the grid keys cells by start time).
    package static func visible(_ programmes: [GuideProgramme], viewport: Date,
                        duration: TimeInterval = visibleDuration) -> [GuideProgramme] {
        let right = viewport.addingTimeInterval(duration)
        var seen = Set<Double>()
        return programmes
            .filter { $0.end > $0.start && $0.end > viewport && $0.start < right && seen.insert($0.startTime).inserted }
            .sorted { $0.start < $1.start }
    }
    // Brings a programme starting at or near the right edge at least one column
    // inside it.
    package static func revealAhead(_ programme: GuideProgramme, from viewport: Date,
                            duration: TimeInterval = visibleDuration) -> Date {
        let columnEnd = Date(timeIntervalSince1970: ceil(programme.start.timeIntervalSince1970 / step) * step)
        return max(viewport.addingTimeInterval(step), columnEnd.addingTimeInterval(step - duration))
    }
    // Left navigation must reveal the beginning of a clipped programme, not
    // merely notice that its tail is already visible. Live programmes return
    // to the same half-hour baseline used by Now/initial launch.
    package static func revealMovingLeft(_ programme: GuideProgramme, from viewport: Date, now: Date) -> Date {
        let baseline = rounded(now)
        if programme.isLive(at: now) { return baseline }
        if programme.start < viewport { return max(baseline, rounded(programme.start)) }
        return viewport
    }
    // A channel's programmes as the grid draws them: valid, one per start
    // time (the first listed, as `visible` keeps), in start order.
    package static func ordered(_ programmes: [GuideProgramme]) -> [GuideProgramme] {
        var seen = Set<Double>()
        return programmes.filter { $0.end > $0.start && seen.insert($0.startTime).inserted }
            .sorted { $0.startTime < $1.startTime }
    }
    // The programme a Left/Right step lands on (R19). Duplicate starts and
    // programmes wholly inside the current one are skipped, so a step never
    // "lands" on the cell that is already focused.
    package static func neighbour(of startTime: Double, in programmes: [GuideProgramme], forward: Bool) -> GuideProgramme? {
        let drawn = ordered(programmes)
        guard let current = drawn.first(where: { $0.startTime == startTime }) else { return nil }
        if forward {
            return drawn.first { $0.startTime > startTime && $0.endTime > current.endTime }
        }
        return drawn.last { $0.startTime < startTime }
    }
    package static func needsReload(viewport: Date, loadedFrom start: Date) -> Bool {
        needsReload(viewport: viewport, loadedFrom: start, until: start.addingTimeInterval(loadedDuration))
    }
    // Build 33: the loaded window can now extend forward past a single
    // `loadedDuration` (see `needsExtension`/`extendGuideForward`), so the
    // "this is a genuinely different day, reload" check must compare against
    // how far data actually reaches (`until`), not always `start + 24 h`.
    package static func needsReload(viewport: Date, loadedFrom start: Date, until: Date) -> Bool {
        viewport < start || viewport.addingTimeInterval(visibleDuration) > until
    }
    // Build 33 ("the guide hits a wall moving forward"): as the viewport's
    // right edge comes within `extendThreshold` of the end of loaded data,
    // it is time to fetch the next slice in the background — well before
    // the grid could actually run out of columns to move into.
    package static let extendThreshold: TimeInterval = 6 * 3600
    package static func needsExtension(viewport: Date, loadedUntil: Date, threshold: TimeInterval = extendThreshold) -> Bool {
        viewport.addingTimeInterval(visibleDuration) > loadedUntil.addingTimeInterval(-threshold)
    }
    // Merges a freshly-fetched slice into a channel's existing programmes,
    // deduplicating by start time (a slice can repeat the last programme of
    // the previous one) and keeping start order. Existing programmes are
    // never replaced, only extended.
    package static func mergeProgrammes(_ existing: [GuideProgramme], adding: [GuideProgramme]) -> [GuideProgramme] {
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
    package static let pastTrimMargin: TimeInterval = 24 * 3600
    package static func trimmed(_ programmes: [GuideProgramme], keepFrom: Date) -> [GuideProgramme] {
        programmes.filter { $0.end > keepFrom }
    }
    /// #646: a row takes the slice's programmes of its own channel, by identity (the list may have been put in another order
    /// since the row was loaded); a channel the slice names without an identity is under its position.
    /// #360 (G7, C3): a forward extension's slice (programmes by channel identity) merged into every row and the past trimmed,
    /// as one pure step on value copies, so `BrowseModel.extendGuideForward` runs it off the main actor.
    package static func extended(_ guide: [GuideChannel], with slice: [String: [GuideProgramme]], keepFrom: Date) -> [GuideChannel] {
        var updated = guide
        for index in updated.indices {
            var programmes = updated[index].programmes
            if let additions = slice[updated[index].identityKey] ?? slice[updated[index].id] {
                programmes = mergeProgrammes(programmes, adding: additions)
            }
            updated[index] = updated[index].withProgrammes(trimmed(programmes, keepFrom: keepFrom))
        }
        return updated
    }
    // A failed guide page (initial load or a forward extension) is retried
    // with backoff before the caller gives up: 3 attempts (the original plus
    // these 2 waits) across roughly 20 s.
    package static let guidePageRetryDelays: [TimeInterval] = [8, 12]
    // A1.1: true when a cheap version check (`library/guide/version`) shows
    // the already-loaded guide is still current and its loaded window still
    // covers at least the next 12 hours, so a full re-download can be skipped.
    package static func guideStillCovers(cachedVersion: String?, serverVersion: String, window: Date, now: Date) -> Bool {
        guard let cachedVersion, cachedVersion == serverVersion else { return false }
        return window.addingTimeInterval(loadedDuration) > now.addingTimeInterval(12 * 3600)
    }
}

nonisolated package struct RecordingPlayback: Decodable, Sendable {
    package let url: String
    package let container: String?
    package let durationSec: Double?
}

/// C-L: `GET recordings/{id}/watch` - an in-progress recording from its start:
/// a master playlist URL and what the TV's display mode needs (as resolve `info`).
nonisolated package struct RecordingWatch: Decodable, Equatable, Sendable {
    package let url: String
    package var container: String? = nil
    /// Still recording (false: the programme has ended and the MP4 is being made).
    package var recording: Bool? = nil
    package var videoRange: String? = nil
    package var fps: String? = nil
    package var durationSec: Double? = nil

    package init(
        url: String,
        container: String? = nil,
        recording: Bool? = nil,
        videoRange: String? = nil,
        fps: String? = nil,
        durationSec: Double? = nil
    ) {
        self.url = url
        self.container = container
        self.recording = recording
        self.videoRange = videoRange
        self.fps = fps
        self.durationSec = durationSec
    }
}

/// What the server answered to "watch from the start".
nonisolated package enum RecordingWatchAnswer: Equatable, Sendable {
    case watch(RecordingWatch)
    /// It has finished meanwhile: play it the ordinary way.
    case finished
}

extension Recording {
    /// The Play button's label, or nil when this recording cannot be played yet
    /// (only a finished one can: the HLS recordings that played while recording
    /// went with the server's tuner model in build 39).
    nonisolated package var playLabel: String? {
        status == "completed" ? "Play recording" : nil
    }
}

/// Elapsed/remaining for the recording player's scrub bar (A4.3). `end` is
/// the seekable end (the whole file).
nonisolated package struct RecordingTimeline: Equatable, Sendable {
    package let elapsed: Double
    package let end: Double

    package init?(current: Double, end: Double) {
        guard current.isFinite, end.isFinite, end > 0 else { return nil }
        elapsed = min(max(0, current), end)
        self.end = end
    }

    package var remaining: Double { max(0, end - elapsed) }
    package var fraction: Double { min(1, max(0, elapsed / end)) }

    /// Target of a ±seconds skip, kept inside the recording.
    package static func skipTarget(current: Double, by seconds: Double, end: Double) -> Double {
        min(max(0, current + seconds), max(0, end))
    }

    /// Where a viewer's own seek lands in a finished recording: never in its last 10 s, unless it is there already (then no
    /// further on). One shorter than a minute has no such margin.
    package static func shortOfTheEnd(_ time: Double, current: Double, end: Double) -> Double {
        end < 60 ? time : min(time, max(end - 10, current))
    }

    /// "1:02:03" from an hour, else "2:03".
    package static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

nonisolated extension RecordingRule {
    /// #540: the game a `game` rule will record: on, and waiting for its listing (an older server does not say) or with
    /// something scheduled; nil for any other rule.
    package var recordsGame: String? {
        guard kind == "game", isOn, waiting != false || (upcoming ?? 0) > 0 else { return nil }
        return gameId
    }
}

/// #646: a set of channels to look others up in, by `Channel.isSame`'s rule: the stable identity when both have one, else the
/// position (which another channel may have taken since, so it decides only for a channel without an identity).
nonisolated package struct ChannelSet: Equatable, Sendable {
    /// Each channel's own key: its identity, or its position when it has none.
    private var keys = Set<String>()
    /// The positions of those that have an identity.
    private var positions = Set<String>()
    package var isEmpty: Bool { keys.isEmpty }

    package init() {}
    @MainActor package init(_ channels: some Sequence<Channel>) { for channel in channels { add(id: channel.id, identityKey: channel.identityKey) } }
    package init(_ rows: some Sequence<GuideChannel>) { for row in rows { add(id: row.id, identityKey: row.identityKey) } }

    private mutating func add(id: String, identityKey: String) {
        keys.insert(identityKey)
        if identityKey != id { positions.insert(id) }
    }

    @MainActor package func contains(_ channel: Channel) -> Bool { contains(id: channel.id, identityKey: channel.identityKey) }
    package func contains(_ row: GuideChannel) -> Bool { contains(id: row.id, identityKey: row.identityKey) }
    private func contains(id: String, identityKey: String) -> Bool {
        keys.contains(identityKey) || (identityKey == id ? positions.contains(id) : keys.contains(id))
    }
}
