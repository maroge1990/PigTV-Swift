import Foundation

// C-I (server 0147–0149, flag `sportsEvents`): sport events. The server
// recognises sport per programme and groups the channels showing the same
// event; `GET /api/sports/events?hours=N` answers
// `{now, events: [{id, title, league, start, end, live, channels: [...]}]}`
// with times in **milliseconds**, live events first, channels best first.
// Decoding is tolerant: an event or channel that does not decode is dropped,
// an unknown quality is nil. The bucketing and text are pure (`SportRows`,
// tests `SportRowsTests`).

/// "UHD" | "HD" | "SD"; anything else decodes as nil.
nonisolated package enum SportQuality: String, Sendable, Equatable {
    // #265 (server 0502): FHD is its own label (before, the server counted it as HD).
    case uhd = "UHD", fhd = "FHD", hd = "HD", sd = "SD"

    /// What VoiceOver says.
    package var spoken: String {
        switch self {
        case .uhd: "Ultra HD"
        case .fhd: "Full HD"
        case .hd: "HD"
        case .sd: "Standard definition"
        }
    }

    /// C-X (#265): the label a guide or channel row carries, "UHD" / "FHD" / "HD" / "SD"; anything else is none.
    package init?(label: String?) {
        guard let label, let value = SportQuality(rawValue: label.uppercased()) else { return nil }
        self = value
    }
}

/// One channel showing an event.
nonisolated package struct SportEventChannel: Decodable, Identifiable, Equatable, Sendable {
    package let sourceId: Int
    package let rawID: String
    package var stableId: String? = nil
    package let name: String
    package var number: Int? = nil
    package var logo: String? = nil
    package var quality: SportQuality? = nil
    /// D-65 (#265): what the server measured this stream to be; nil when it has not (the badge then falls back to `quality`).
    package var measured: MeasuredQuality? = nil
    /// D-65 (#266): the server's name key (the lower-cased name without its quality words); nil from an older server.
    package var nameKey: String? = nil
    /// #20 (server 0337): when **this** channel airs the event, in ms; nil from an older server.
    package var startTime: Double? = nil
    package var endTime: Double? = nil
    /// C-R since #353 (server 0862+, additive): an overrunning airing's own guide end (ms); `endTime` is then rolled on for
    /// Watch. Nil otherwise (or from an older server): the guide end is `endTime`. Schedules match airings by guide bounds.
    package var guideEndTime: Double? = nil

    package var id: String { "\(sourceId):\(rawID)" }
    package var identityKey: String { stableId.map { "\(sourceId):s:\($0)" } ?? id }

    package enum CodingKeys: String, CodingKey { case sourceId, rawID = "id", stableId, name, number, logo, quality, measured, nameKey, start, end, guideEnd }

    package init(sourceId: Int, rawID: String, stableId: String? = nil, name: String, number: Int? = nil,
         logo: String? = nil, quality: SportQuality? = nil, startTime: Double? = nil, endTime: Double? = nil,
         measured: MeasuredQuality? = nil, nameKey: String? = nil) {
        self.sourceId = sourceId; self.rawID = rawID; self.stableId = stableId; self.name = name
        self.number = number; self.logo = logo; self.quality = quality; self.measured = measured?.known; self.nameKey = nameKey
        self.startTime = startTime; self.endTime = endTime
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceId = try c.decode(Int.self, forKey: .sourceId)
        rawID = try c.decodeLenientString(.rawID)
        name = try c.decode(String.self, forKey: .name)
        stableId = try? c.decodeLenientString(.stableId)
        number = (try? c.decodeIfPresent(Int.self, forKey: .number)) ?? nil
        logo = ((try? c.decodeIfPresent(String.self, forKey: .logo)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        quality = ((try? c.decodeIfPresent(String.self, forKey: .quality)) ?? nil)
            .flatMap { SportQuality(rawValue: $0.uppercased()) }
        measured = ((try? c.decodeIfPresent(MeasuredQuality.self, forKey: .measured)) ?? nil)?.known
        nameKey = ((try? c.decodeIfPresent(String.self, forKey: .nameKey)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        startTime = (try? c.decodeIfPresent(Double.self, forKey: .start)) ?? nil
        endTime = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
        guideEndTime = (try? c.decodeIfPresent(Double.self, forKey: .guideEnd)) ?? nil
    }
}

/// Build 31: the server also lists replays of identifiable games
/// (`kind: "replay"`); anything else, or no `kind`, is a live event.
nonisolated package enum SportEventKind: String, Sendable, Equatable {
    case event, replay
}

/// One event, with the channels showing it (best first).
nonisolated package struct SportEvent: Decodable, Identifiable, Equatable, Sendable {
    package let id: String
    package let title: String
    package let league: String
    /// Milliseconds since 1970.
    package let startTime: Double
    package let endTime: Double
    package let channels: [SportEventChannel]
    package var kind: SportEventKind = .event
    /// #348 (Codex review of 320): the server's own C-I event id, when this event is one (decoded from C-I, or a front
    /// card's airing); nil for an event a page built itself (an F1 session, a cricket match, a fixture, a card with no
    /// airing). Only this is sent as the resolve's `eventId`: the server filters on it exactly.
    package var serverEventID: String? = nil

    package var isReplay: Bool { kind == .replay }
    package var start: Date { Date(timeIntervalSince1970: startTime / 1000) }
    package var end: Date { Date(timeIntervalSince1970: endTime / 1000) }
    package var best: SportEventChannel? { channels.first }
    package func isLive(at now: Date) -> Bool { start <= now && now < end }

    /// The event as a guide programme on one of its channels (Record).
    package var programme: GuideProgramme {
        GuideProgramme(title: title, description: nil, startTime: startTime, endTime: endTime)
    }

    /// #20: when `channel` airs this event. The event's own span covers every channel's airing merged, so Watch,
    /// Record and "Watch when it starts" on a chosen channel use the channel's times; an older server's channel
    /// (or a nonsensical pair) falls back to the event's.
    package func airing(on channel: SportEventChannel) -> (start: Double, end: Double) {
        guard let start = channel.startTime, let end = channel.endTime, end > start else { return (startTime, endTime) }
        return (start, end)
    }
    package func start(on channel: SportEventChannel) -> Date { Date(timeIntervalSince1970: airing(on: channel).start / 1000) }
    package func end(on channel: SportEventChannel) -> Date { Date(timeIntervalSince1970: airing(on: channel).end / 1000) }
    package func isLive(on channel: SportEventChannel, at now: Date) -> Bool { start(on: channel) <= now && now < end(on: channel) }
    /// The event as a guide programme on `channel` (Record), with that channel's times.
    package func programme(on channel: SportEventChannel) -> GuideProgramme {
        let airing = airing(on: channel)
        return GuideProgramme(title: title, description: nil, startTime: airing.start, endTime: airing.end)
    }

    package enum CodingKeys: String, CodingKey { case id, title, league, start, end, channels, kind }

    package init(id: String, title: String, league: String, startTime: Double, endTime: Double, channels: [SportEventChannel],
         kind: SportEventKind = .event, serverEventID: String? = nil) {
        self.id = id; self.title = title; self.league = league
        self.startTime = startTime; self.endTime = endTime; self.channels = channels; self.kind = kind
        self.serverEventID = serverEventID
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(.id)
        title = try c.decode(String.self, forKey: .title)
        let league = ((try? c.decodeIfPresent(String.self, forKey: .league)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.league = (league?.isEmpty == false ? league : nil) ?? "Sport"
        startTime = try c.decode(Double.self, forKey: .start)
        endTime = try c.decode(Double.self, forKey: .end)
        channels = ((try? c.decodeIfPresent(LossyList<SportEventChannel>.self, forKey: .channels)) ?? nil)?.items ?? []
        kind = ((try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil)
            .flatMap { SportEventKind(rawValue: $0.lowercased().trimmingCharacters(in: .whitespaces)) } ?? .event
        serverEventID = id // a C-I event
    }
}

/// The `sports/events` answer. Events with no playable channel, or that do
/// not decode, are left out.
nonisolated package struct SportEventsResponse: Decodable, Sendable {
    package let now: Double?
    package let events: [SportEvent]

    package enum CodingKeys: String, CodingKey { case now, events }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        now = (try? c.decodeIfPresent(Double.self, forKey: .now)) ?? nil
        let all = try c.decode(LossyList<SportEvent>.self, forKey: .events).items
        events = all.filter { !$0.channels.isEmpty && $0.endTime > $0.startTime }
    }
}

/// An array that skips elements that fail to decode.
nonisolated package struct LossyList<Element: Decodable & Sendable>: Decodable, Sendable {
    package let items: [Element]
    private struct Skip: Decodable {}
    package init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [Element] = []
        while !container.isAtEnd {
            if let item = try? container.decode(Element.self) { items.append(item) }
            else { _ = try? container.decode(Skip.self) }
        }
        self.items = items
    }
}

private extension KeyedDecodingContainer {
    /// A string that may arrive as a number (ids).
    nonisolated func decodeLenientString(_ key: Key) throws -> String {
        if let text = try? decode(String.self, forKey: key) { return text }
        if let number = try? decode(Int.self, forKey: key) { return String(number) }
        throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "no string or number"))
    }
}

nonisolated package enum SportRows {
    /// `SportModel.soon` looks this far ahead.
    package static let soonWindow: TimeInterval = 3600
    /// "Watch when it starts" just plays when the event is this close.
    package static let watchNowWindow: TimeInterval = 300

    /// 0…1 through the event.
    package static func progress(_ event: SportEvent, now: Date) -> Double {
        let length = event.end.timeIntervalSince(event.start)
        guard length > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(event.start) / length))
    }

    /// "12 min", "1 h 5 min", "2 h" (rounded up, so 30 s is "1 min").
    package static func span(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    /// "starts in 12 min" (or "starting now").
    package static func startsIn(_ event: SportEvent, now: Date) -> String {
        let seconds = event.start.timeIntervalSince(now)
        return seconds > 0 ? "starts in \(span(seconds))" : "starting now"
    }

    /// "ends in 40 min" (or "ended").
    package static func endsIn(_ event: SportEvent, now: Date) -> String {
        let seconds = event.end.timeIntervalSince(now)
        return seconds > 0 ? "ends in \(span(seconds))" : "ended"
    }

    /// The card's time line: "Live · ends in 40 min" ("On now · …" for a
    /// replay), "8:30 pm · in 25 min" today, or "Sat 1:30 pm" on a later
    /// day (build 32).
    package static func timing(_ event: SportEvent, now: Date, calendar: Calendar = .current) -> String {
        if event.isLive(at: now) { return "\(event.isReplay ? "On now" : "Live") · \(endsIn(event, now: now))" }
        if event.end <= now { return "Ended" }
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        guard calendar.isDate(event.start, inSameDayAs: now) else {
            var day = Date.FormatStyle(date: .omitted, time: .omitted).weekday(.abbreviated)
            day.calendar = calendar
            day.timeZone = calendar.timeZone
            return "\(event.start.formatted(day)) \(event.start.formatted(time))"
        }
        let seconds = event.start.timeIntervalSince(now)
        return "\(event.start.formatted(time)) · in \(span(seconds))"
    }

    /// Build 33: whether choosing a channel for this event plays it at
    /// once — live, or starting within `watchNowWindow` — or should offer a
    /// choice (Record / Watch when it starts) instead. One rule shared by
    /// the event page's primary action, its channel list and the long-press
    /// channel picker, so all three agree.
    /// #20: judged on `channel`'s own airing (the best channel when none is named).
    /// Apple 89 (Codex round 2): never once the channel's airing has ended, whatever follows on that channel.
    package static func playsChannelNow(_ event: SportEvent, on channel: SportEventChannel? = nil, now: Date) -> Bool {
        channelAction(event, on: channel, now: now) == .play
    }

    /// What choosing a channel does: play (on, or starting within `watchNowWindow`), wait (Record / Watch when it
    /// starts), or nothing: its airing has ended ("Not on now").
    package enum ChannelAction: Equatable, Sendable { case play, wait, ended }
    package static func channelAction(_ event: SportEvent, on channel: SportEventChannel? = nil, now: Date) -> ChannelAction {
        let start: Date, end: Date
        if let channel = channel ?? event.best {
            start = event.start(on: channel); end = event.end(on: channel)
        } else {
            start = event.start; end = event.end
        }
        if end <= now { return .ended }
        return start.timeIntervalSince(now) <= watchNowWindow ? .play : .wait
    }
}

/// 1.12.0 (item 12, Q7 B, Mark): the feed a Watch on a game plays, with no channel picker: the feed chosen for that game
/// in the player's Quality list (`kept`, a `SportEventChannel.id`) while it still airs it, else the best (the first,
/// the server's order) as before. `stepDown`: the game's other feeds that play now, best first, tried quietly in turn
/// when the one before fails to start (`PlaybackModel.stepDown`). Pure; tested (SportFeedsTests).
nonisolated package enum SportFeeds {
    package struct Pick: Equatable, Sendable {
        package let feed: SportEventChannel
        package let stepDown: [SportEventChannel]
    }

    /// 1.12.0 Codex R1 #7: only feeds airing the game now, by their own airing (no five minutes early: tuning early is
    /// the explicit "Watch when it starts" path's alone), and nil when none does: never the best regardless, which would
    /// tune whatever its channel shows first.
    package static func pick(_ event: SportEvent, kept: String?, now: Date) -> Pick? {
        let airing = event.channels.filter { event.isLive(on: $0, at: now) }
        let keptFeed = kept.flatMap { id in airing.first { $0.id == id } }
        guard let feed = keptFeed ?? airing.first else { return nil }
        return Pick(feed: feed, stepDown: airing.filter { $0.id != feed.id })
    }

    /// Whether a feed's airing (`start` up to `end`) covers `now`: a step-down feed is tuned only then, checked again
    /// just before its resolve (Codex R1 #7).
    package static func airs(start: Date, end: Date, at now: Date) -> Bool { start <= now && now < end }

    /// The first of a step-down's feeds (their airings, in order) airing the game at `now`; nil when none does.
    package static func nextAiring(_ airings: [(start: Date, end: Date)], now: Date) -> Int? {
        airings.firstIndex { airs(start: $0.start, end: $0.end, at: now) }
    }
}

/// #257 (Mark, 8 Nov): the live sport event a guide programme is, when several channels carry it (its long-press menu's
/// "Watch on…"). Pure; tested (WatchOnTests).
nonisolated package enum WatchOn {
    package static func event(in events: [SportEvent], sourceId: Int, rawID: String, stableId: String?,
                      programme: GuideProgramme, now: Date) -> SportEvent? {
        guard programme.start <= now, now < programme.end else { return nil }
        return events.first { event in
            guard !event.isReplay, onAir(event, now: now).channels.count > 1 else { return false }
            return event.channels.contains { channel in
                // 185 Codex round 1 (medium): with stable ids on both sides they decide; a reused position never matches.
                guard channel.sourceId == sourceId else { return false }
                let same = (channel.stableId != nil && stableId != nil) ? channel.stableId == stableId : channel.rawID == rawID
                guard same else { return false }
                let airing = event.airing(on: channel)
                return airing.start < programme.endTime && airing.end > programme.startTime
            }
        }
    }

    /// The event with only the channels airing it now (185 Codex round 1, high: one whose airing has ended, or not begun,
    /// would tune whatever else it shows). What the list offers, what a choice is checked against, and the zap list.
    package static func onAir(_ event: SportEvent, now: Date) -> SportEvent {
        SportEvent(id: event.id, title: event.title, league: event.league, startTime: event.startTime, endTime: event.endTime,
                   channels: event.channels.filter { event.isLive(on: $0, at: now) }, kind: event.kind,
                   serverEventID: event.serverEventID)
    }

    /// A chosen channel, checked again when it is pressed: the event to play (only its channels on air) or nil.
    package static func play(_ event: SportEvent, on channel: SportEventChannel, now: Date) -> SportEvent? {
        let current = onAir(event, now: now)
        return current.channels.contains(channel) ? current : nil
    }

    /// 1.12.0 Codex R1 #11 (S17): one choice in the list, as the shared Quality rows read (`FeedQualityLabel`): the
    /// quality first ("4K · 50 fps", "HD 1080", "Quality unknown"), the channel's name under it, no number. `channel` is
    /// the feed it plays (checked again at the press, `play`). Follow-up: drawn as two text views (`GuideWatchOnCard`),
    /// never one newline-joined label.
    package struct Choice: Equatable, Sendable, Identifiable {
        package let channel: SportEventChannel
        package let title: String
        package let detail: String
        package var id: String { channel.id }
    }

    /// The list's choices: the channels airing the event now, best first, one per row (copies that read the same and
    /// start together fold into one, as in the Record pop-up's and the player's lists).
    package static func choices(_ event: SportEvent, now: Date) -> [Choice] {
        let channels = onAir(event, now: now).channels
        let rows = FeedQualityLabel.rows(channels.map {
            FeedQualityLabel.Feed(measured: $0.measured, server: $0.quality, channelName: $0.name, start: event.airing(on: $0).start)
        })
        return rows.map { Choice(channel: channels[$0.copy], title: $0.title, detail: $0.channel) }
    }
}
