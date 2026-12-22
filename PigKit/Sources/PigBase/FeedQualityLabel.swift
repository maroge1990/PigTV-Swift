import Foundation

// 1.12.0 (item 12, S17 "Quality, not channel", Mark 15 Dec 06:08Z): wherever a feed is chosen it reads quality first
// ("4K · 50 fps", "HD 1080", "HD 720", "SD", "Quality unknown") with the channel's name under it, no channel numbers.
// The words are the 1.11.1 Quality list's (`PadPlayerCard.feedDetail`, `qualityListRow`); this adds the server's quality
// label as the fallback before the name's, and the rows of a ✓ list of feeds (the Record pop-up's Quality page, Q6 A).
// Pure and nonisolated: the player's Quality list may use the same label (`FeedQualityLabelTests`).

nonisolated package enum FeedQualityLabel {
    /// What a feed with no known quality says.
    package static let unknown = "Quality unknown"

    /// A feed's quality in words: measured ("4K · 50 fps", "HD 1080", "HD 720", "SD"), else the server's label for the
    /// channel ("4K", "HD 1080", "HD", "SD"), else what the channel's name says ("4K", "HD", "SD"); nil when none says.
    package static func quality(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String) -> String? {
        if measured?.known != nil { return detail(measured: measured, channelName: channelName) }
        if let server { return words(server) }
        return nameQuality(channelName)
    }

    /// The player's Quality row words (`PadPlayerCard.feedDetail`): measured ("4K · 50 fps", "HD 1080", "HD 720", "SD"),
    /// else what the name says. Here, not in PadPlayerModel, so the contract checks build it without the player's views.
    package static func detail(measured: MeasuredQuality?, channelName: String) -> String? {
        if let known = measured?.known, let label = known.label {
            let words: String
            switch label {
            case .uhd: words = "4K"
            case .fhd: words = "HD 1080"
            case .hd: words = "HD 720"
            case .sd: words = "SD"
            }
            return known.fps.map { "\(words) · \($0) fps" } ?? words
        }
        return nameQuality(channelName)
    }

    /// The quality a channel's name gives ("Fox Sports 4K", "Kayo UHD", "Seven HD"), as a word: nil when it says none.
    package static func nameQuality(_ name: String) -> String? {
        let words = name.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.contains("4K") || words.contains("UHD") { return "4K" }
        if words.contains("HD") || words.contains("FHD") { return "HD" }
        if words.contains("SD") { return "SD" }
        return nil
    }

    /// The server's label (not measured) as the Quality list's words; plain "HD" is not claimed as 720.
    package static func words(_ quality: SportQuality) -> String {
        switch quality {
        case .uhd: "4K"
        case .fhd: "HD 1080"
        case .hd: "HD"
        case .sd: "SD"
        }
    }

    /// A feed's two lines: the quality (or "Quality unknown") over the channel's name.
    package static func lines(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String) -> (title: String, detail: String) {
        (quality(measured: measured, server: server, channelName: channelName) ?? unknown, channelName)
    }

    // MARK: The ✓ list (the Record pop-up's Quality page)

    /// One feed to choose: its quality, its channel's name and its guide start (milliseconds).
    package struct Feed: Equatable, Sendable {
        package var measured: MeasuredQuality?
        package var server: SportQuality?
        package var channelName: String
        package var start: Double

        package init(
            measured: MeasuredQuality? = nil,
            server: SportQuality? = nil,
            channelName: String,
            start: Double
        ) {
            self.measured = measured
            self.server = server
            self.channelName = channelName
            self.start = start
        }
    }

    /// A row of the list: the feed it chooses (`copy`, an index of the feeds), every feed it stands for (copies that
    /// read the same and start together fold into one row), its two lines, and whether it starts at another time than
    /// the best feed (only then does it show its start).
    package struct Row: Equatable, Sendable, Identifiable {
        package let copy: Int
        package let indices: [Int]
        package let title: String
        package let channel: String
        package let startsDifferently: Bool
        package var id: Int { copy }

        package init(copy: Int, indices: [Int], title: String, channel: String, startsDifferently: Bool) {
            self.copy = copy
            self.indices = indices
            self.title = title
            self.channel = channel
            self.startsDifferently = startsDifferently
        }
    }

    /// The rows, best first: the feeds' own order (the server's, best first), one row per feed (no channel numbers).
    package static func rows(_ feeds: [Feed]) -> [Row] {
        guard let best = feeds.first else { return [] }
        var rows: [Row] = []
        for (index, feed) in feeds.enumerated() {
            let text = Self.lines(measured: feed.measured, server: feed.server, channelName: feed.channelName)
            let differs = feed.start != best.start
            if let same = rows.firstIndex(where: {
                $0.title == text.title && $0.channel == text.detail && feeds[$0.copy].start == feed.start
            }) {
                let row = rows[same]
                rows[same] = Row(copy: row.copy, indices: row.indices + [index], title: row.title, channel: row.channel,
                                 startsDifferently: row.startsDifferently)
                continue
            }
            rows.append(Row(copy: index, indices: [index], title: text.title, channel: text.detail, startsDifferently: differs))
        }
        return rows
    }

    /// The row the ✓ is on: the one standing for the chosen feed (the best, row 0, until another is chosen).
    package static func tickedRow(_ rows: [Row], chosen: Int) -> Int? {
        rows.firstIndex { $0.indices.contains(chosen) }
    }

    /// Whether the Quality row is a choice (it opens the list): more than one row to choose. A single feed shows its
    /// quality and takes no focus.
    package static func isChoice(_ rows: [Row]) -> Bool { rows.count > 1 }

    /// A row's start, when it differs ("Starts 7:55 am"); `time` is the start as the app formats it.
    package static func startsText(_ time: String) -> String { "Starts \(time)" }
}
