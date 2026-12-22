import Foundation

// D-65 / D-67 (#265, #266): a channel's measured quality and the badge every channel list and player shows.
// The server adds `measured: {label: "4K"|"1080"|"720"|"SD", fps: Int}` to a channel it has measured (C-I event
// channels, C-O/C-R card channels, guide rows, the record page's options); without it the name-derived `quality`
// (UHD/FHD/HD/SD) is the fallback, drawn dashed. Pure; tested in `MeasuredQualityTests`.

/// What the server measured a channel's stream to be. Decoding never fails: an unreadable value has no `label`
/// (and counts as unmeasured), so a malformed `measured` never drops the channel that carries it.
nonisolated package struct MeasuredQuality: Codable, Hashable, Sendable {
    nonisolated package enum Label: String, Codable, Hashable, Sendable, CaseIterable {
        case uhd = "4K", fhd = "1080", hd = "720", sd = "SD"

        /// Best first: 4K, 1080, 720, SD.
        package var rank: Int {
            switch self {
            case .uhd: 0
            case .fhd: 1
            case .hd: 2
            case .sd: 3
            }
        }

        /// The server's label, any case; anything else is none.
        package init?(server: String) {
            let text = server.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard let value = Label.allCases.first(where: { $0.rawValue == text }) else { return nil }
            self = value
        }
    }

    package var label: Label?
    /// Frames per second, rounded; nil when absent or not positive.
    package var fps: Int?

    package init(label: Label?, fps: Int? = nil) {
        self.label = label
        self.fps = fps.flatMap { $0 > 0 ? $0 : nil }
    }

    package enum CodingKeys: String, CodingKey { case label, fps }

    package init(from decoder: Decoder) {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { label = nil; fps = nil; return }
        label = ((try? c.decodeIfPresent(String.self, forKey: .label)) ?? nil).flatMap(Label.init(server:))
        let whole = (try? c.decodeIfPresent(Int.self, forKey: .fps)) ?? nil
        let fraction = ((try? c.decodeIfPresent(Double.self, forKey: .fps)) ?? nil).flatMap { $0.isFinite ? Int($0.rounded()) : nil }
        fps = (whole ?? fraction).flatMap { $0 > 0 ? $0 : nil }
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(label?.rawValue, forKey: .label)
        try c.encodeIfPresent(fps, forKey: .fps)
    }

    /// Itself when it has a label; nil otherwise.
    package var known: MeasuredQuality? { label == nil ? nil : self }
}

/// One quality badge (or picker chip): the measured label and frame rate ("4K · 50"), or, unmeasured, the label taken
/// from the channel's name ("4K", "1080", "HD", "SD"), drawn dashed.
nonisolated package struct QualityChip: Hashable, Sendable {
    /// 0 = 4K … 3 = SD (the name's UHD/FHD/HD/SD map onto the same tiers).
    package let tier: Int
    package let measured: Bool
    package let fps: Int?
    package let text: String
    package let spoken: String

    /// 4K that was measured: the accent fill.
    package var accent: Bool { measured && tier == 0 }

    /// The badge for a channel: measured when known, else from the name; nil when neither exists.
    package static func make(measured: MeasuredQuality?, quality: SportQuality?) -> QualityChip? {
        if let measured, let label = measured.label {
            let text = measured.fps.map { "\(label.rawValue) · \($0)" } ?? label.rawValue
            let words: String
            switch label {
            case .uhd: words = "4K"
            case .fhd: words = "1080p"
            case .hd: words = "720p"
            case .sd: words = "Standard definition"
            }
            return QualityChip(tier: label.rank, measured: true, fps: measured.fps, text: text,
                               spoken: measured.fps.map { "\(words), \($0) frames per second" } ?? words)
        }
        guard let quality else { return nil }
        switch quality {
        case .uhd: return QualityChip(tier: 0, measured: false, fps: nil, text: "4K", spoken: quality.spoken)
        case .fhd: return QualityChip(tier: 1, measured: false, fps: nil, text: "1080", spoken: quality.spoken)
        case .hd: return QualityChip(tier: 2, measured: false, fps: nil, text: "HD", spoken: quality.spoken)
        case .sd: return QualityChip(tier: 3, measured: false, fps: nil, text: "SD", spoken: quality.spoken)
        }
    }

    /// Best first: the tier (4K > 1080 > 720 > SD), then measured before name-only, then the higher frame rate.
    package static func isBetter(_ a: QualityChip?, than b: QualityChip?) -> Bool {
        guard let a else { return false }
        guard let b else { return true }
        if a.tier != b.tier { return a.tier < b.tier }
        if a.measured != b.measured { return a.measured }
        return (a.fps ?? 0) > (b.fps ?? 0)
    }

    package init(tier: Int, measured: Bool, fps: Int?, text: String, spoken: String) {
        self.tier = tier
        self.measured = measured
        self.fps = fps
        self.text = text
        self.spoken = spoken
    }
}

/// One chip of a channel row: the copies (same name, same chip) folded into it, in the server's order.
nonisolated package struct ChannelChoice<Copy>: Identifiable {
    package let chip: QualityChip?
    /// Every folded copy's index in the server's (best-first) list, ascending.
    package let indices: [Int]
    /// The copy a choice acts on: the first in the server's order.
    package let copy: Copy
    /// The copy's airing (ms), when the caller gave one: copies fold only when it is the same.
    package var start: Double? = nil
    package var end: Double? = nil
    package var id: String {
        (chip.map { "\($0.measured ? "m" : "n")|\($0.text)" } ?? "none") + "|\(start.map { String(Int64($0)) } ?? "")|\(end.map { String(Int64($0)) } ?? "")"
    }

    package init(chip: QualityChip?, indices: [Int], copy: Copy, start: Double? = nil, end: Double? = nil) {
        self.chip = chip
        self.indices = indices
        self.copy = copy
        self.start = start
        self.end = end
    }
}

/// One row of a channel picker: every copy of one channel name, its chips best first.
nonisolated package struct ChannelNameGroup<Copy>: Identifiable {
    package let name: String
    package let key: String
    /// Never empty; best first.
    package let choices: [ChannelChoice<Copy>]
    package var id: String { key }
    package var best: ChannelChoice<Copy> { choices[0] }
    /// More than one chip: the row offers a choice; otherwise the row itself acts.
    package var choosesQuality: Bool { choices.count > 1 }
    /// Every copy's index in the server's list.
    package var indices: [Int] { choices.flatMap(\.indices).sorted() }
    /// A chip whose copy starts at another time than the row's (its best copy's): it shows its start.
    package func startsDifferently(_ choice: ChannelChoice<Copy>) -> Bool {
        choice.start != nil && choice.start != best.start
    }

    package init(name: String, key: String, choices: [ChannelChoice<Copy>]) {
        self.name = name
        self.key = key
        self.choices = choices
    }
}

extension ChannelChoice: Equatable where Copy: Equatable {}
extension ChannelChoice: Sendable where Copy: Sendable {}
extension ChannelNameGroup: Equatable where Copy: Equatable {}
extension ChannelNameGroup: Sendable where Copy: Sendable {}

extension SportEventChannel {
    /// D-65: this channel's badge (measured, else from the name).
    nonisolated package var chip: QualityChip? { QualityChip.make(measured: measured, quality: quality) }
}

/// D-67: the players' quality tag: the playing channel's measured badge when known, else the decoded picture height.
nonisolated package enum PlayerQualityTag {
    package static func chip(measured: MeasuredQuality?) -> QualityChip? {
        measured?.known.flatMap { QualityChip.make(measured: $0, quality: nil) }
    }

    /// The decoded height's tag ("1080p"), or nil before the first frame is sized.
    package static func decoded(height: CGFloat) -> String? {
        let height = max(height, 0)
        if height >= 2000 { return "4K" }
        if height >= 1400 { return "1440p" }
        if height >= 1030 { return "1080p" }
        if height >= 700 { return "720p" }
        if height >= 560 { return "576p" }
        if height > 0 { return "SD" }
        return nil
    }
}

/// D-65: which ends of a sideways chip row fade, as the cue that more chips are out of sight. Nothing fades when every
/// chip fits; the leading end fades once the row is scrolled, the trailing end while chips lie beyond it. Pure
/// (`ChannelGroupingTests`).
nonisolated package enum ChipFade {
    nonisolated package struct Edges: Equatable, Sendable {
        package var leading = false
        package var trailing = false
    }

    /// `content`: the chips' width; `visible`: the row's; `offset`: how far the row is scrolled (points).
    package static func edges(content: Double, visible: Double, offset: Double) -> Edges {
        guard visible > 0, content > visible + 1 else { return Edges() }
        return Edges(leading: offset > 1, trailing: offset + visible < content - 1)
    }
}
