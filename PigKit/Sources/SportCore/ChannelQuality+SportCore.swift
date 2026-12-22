import Foundation
import PigBase

nonisolated package enum ChannelGrouping {
    /// The name with its quality words removed (UHD, FHD, HD, SD, HDR, 4K, 1080p50, 720p, 50fps, superscript ᵁᴴᴰ …),
    /// spaces collapsed, case and region prefix kept: "Sky Sports F1 UHD" → "Sky Sports F1". The server's
    /// `channelMeasurements.nameKey` rule (and the web's SportView.baseName), before lower-casing; a name that is only
    /// quality words stays as it was.
    package static func baseName(_ name: String) -> String {
        let range = { (text: String) in NSRange(text.startIndex..., in: text) }
        var text = superscriptTags.stringByReplacingMatches(in: name, range: range(name), withTemplate: " ")
        text = qualityWords.stringByReplacingMatches(in: text, range: range(text), withTemplate: " ")
        let folded = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return folded.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : folded
    }

    /// The key copies share a row by: the server's `nameKey` when it sent one, else the same rule here (`baseName`,
    /// lower case), so "Sky Sports F1 UHD" and "Sky Sports F1 HD" share a row.
    package static func key(_ name: String, serverKey: String? = nil) -> String {
        if let serverKey = serverKey?.trimmingCharacters(in: .whitespacesAndNewlines), !serverKey.isEmpty { return serverKey }
        return baseName(name).lowercased()
    }

    // ICU patterns of the server's QUALITY_WORDS and SUPERSCRIPT_TAGS (`[([]` is written `[(\[]`: ICU nests sets).
    nonisolated(unsafe) private static let qualityWords = try! NSRegularExpression(
        pattern: #"[\s\-_|]*[(\[]?\b(?:u?hd|fhd|sd|hdr(?:10)?|[48]k|\d{3,4}[pi](?:\s?\d{2})?|\d{2}\s?fps)\b[)\]]?"#,
        options: [.caseInsensitive])
    nonisolated(unsafe) private static let superscriptTags = try! NSRegularExpression(pattern: "ᵁᴴᴰ|ᶠᴴᴰ|ᴴᴰ|ˢᴰ")

    /// D-65: one row per channel name (in the order the server lists the names, best first); within it one chip per
    /// quality and frame rate, best first; copies with the same name and chip fold into one chip, which acts on the
    /// first of them in the server's order. Display only: what a copy does is unchanged.
    /// `serverKey`: the copy's `nameKey` from the server, when it sent one. A row's name is its first (best) copy's name
    /// without the quality words.
    /// `airing`: the copy's start and end (ms); copies with the same name and chip fold only when it is the same too, so
    /// a later airing of the channel stays its own chip (it can be watched or recorded on its own times).
    package static func group<Copy>(_ copies: [Copy], name: (Copy) -> String, serverKey: (Copy) -> String? = { _ in nil },
                            airing: (Copy) -> (start: Double, end: Double)? = { _ in nil },
                            chip: (Copy) -> QualityChip?) -> [ChannelNameGroup<Copy>] {
        var order: [String] = []
        var names: [String: String] = [:]
        var folds: [String: [(chip: QualityChip?, indices: [Int], copy: Copy, start: Double?, end: Double?)]] = [:]
        for (index, copy) in copies.enumerated() {
            let display = name(copy)
            let key = key(display, serverKey: serverKey(copy))
            if names[key] == nil { order.append(key); names[key] = baseName(display) }
            let badge = chip(copy)
            let times = airing(copy)
            if let at = folds[key, default: []].firstIndex(where: {
                $0.chip == badge && $0.start == times?.start && $0.end == times?.end
            }) {
                folds[key]![at].indices.append(index)
            } else {
                folds[key, default: []].append((badge, [index], copy, times?.start, times?.end))
            }
        }
        return order.map { key in
            // A stable sort: equal chips with different airings keep the server's order.
            let sorted = folds[key, default: []].enumerated().sorted { a, b in
                if QualityChip.isBetter(a.element.chip, than: b.element.chip) { return true }
                if QualityChip.isBetter(b.element.chip, than: a.element.chip) { return false }
                return a.offset < b.offset
            }.map(\.element)
            return ChannelNameGroup(name: names[key] ?? key, key: key,
                                    choices: sorted.map { ChannelChoice(chip: $0.chip, indices: $0.indices, copy: $0.copy,
                                                                                start: $0.start, end: $0.end) })
        }
    }

    /// Channels grouped on their own airing times (`startTime`/`endTime`, nil when absent).
    package static func group(_ channels: [SportEventChannel]) -> [ChannelNameGroup<SportEventChannel>] {
        group(channels, name: \.name, serverKey: \.nameKey,
              airing: { channel in channel.startTime.flatMap { start in channel.endTime.map { (start: start, end: $0) } } }, chip: \.chip)
    }

    /// An event's channels, grouped: each copy on its own airing of the event (#20, `SportEvent.airing(on:)`).
    package static func group(_ event: SportEvent) -> [ChannelNameGroup<SportEventChannel>] {
        group(event.channels, name: \.name, serverKey: \.nameKey, airing: { event.airing(on: $0) }, chip: \.chip)
    }
}

/// D-65, iPhone: what a tap on a channel row (or one of its chips) does: play a copy that is on or about to start,
/// record on it before the game (no choice sheet: Watch at <time> is in the row's touch and hold), nothing once it ended.
nonisolated package enum PhoneChannelTap: Equatable, Sendable {
    case play, record, none

    package static func of(_ action: SportRows.ChannelAction) -> PhoneChannelTap {
        switch action {
        case .play: .play
        case .wait: .record
        case .ended: .none
        }
    }
}
