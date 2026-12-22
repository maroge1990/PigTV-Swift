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

private extension KeyedDecodingContainer {
    /// A string that may arrive as a number (ids).
    nonisolated func decodeLenientString(_ key: Key) throws -> String {
        if let text = try? decode(String.self, forKey: key) { return text }
        if let number = try? decode(Int.self, forKey: key) { return String(number) }
        throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "no string or number"))
    }
}
