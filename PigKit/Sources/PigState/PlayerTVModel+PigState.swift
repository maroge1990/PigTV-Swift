import Foundation
import PigBase
import PlayerCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: Quality list (1.12.0 item 5; Q7 B, Q9 C, S17)

/// The live sport card's Quality button and the list that rises above it: the game's feeds, quality first ("4K · 50 fps",
/// "HD 1080", "Quality unknown") with the channel's name (no number) under it, ✓ on the feed playing. The words are the
/// app's one feed label (`FeedQualityLabel`, as the Record pop-up's list) and the iPad's circle (`qualityCircle`). Pure.
nonisolated package enum PlayerQualityList {
    package struct Row: Equatable, Sendable {
        package let title: String
        package let detail: String
        /// The feed playing (✓, S11); never the word "Playing" (Fable review 1, B0 panel 8).
        package let checked: Bool

        package init(title: String, detail: String, checked: Bool) {
            self.title = title
            self.detail = detail
            self.checked = checked
        }
    }

    /// The disc's words: the feed playing now ("4K", "HD", "SD"; "–" before anything is known).
    package static func disc(measured: MeasuredQuality?, channelName: String, decodedHeight: CGFloat) -> String {
        PadPlayerCard.qualityCircle(measured: measured, channelName: channelName, decodedHeight: decodedHeight)
    }

    /// A feed's row: its quality, else "Quality unknown"; its channel's name under it. Codex R1 #8: `server`, the
    /// server's label for the feed, as the Record pop-up's list reads it (measured first, then it, then the name).
    package static func row(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String, playing: Bool) -> Row {
        let words = FeedQualityLabel.lines(measured: measured, server: server, channelName: channelName)
        return Row(title: words.title, detail: words.detail, checked: playing)
    }

    /// Select on a row (Codex R1 #8): the feed already playing (one the automatic step-down reached, chosen now by the
    /// viewer) is kept for its game here; true when another feed must play. 1.12.0 Codex V1: another feed is not kept
    /// here: only once its switch is accepted (`AppModel.switchFeed`, then `keep`), so one refused because its airing of
    /// the game has ended never becomes the feed the next Watch plays.
    package static func choose(_ channelID: String, playing: String, forEvents eventIDs: [String],
                       in kept: inout [String: String]) -> Bool {
        guard channelID != playing else {
            keep(channelID, forEvents: eventIDs, in: &kept)
            return false
        }
        return true
    }

    /// 1.12.0 Codex R2 #5: the player's notice for a feed chosen after its airing of the game has ended (nothing plays).
    package static func notAiring(_ channelName: String) -> String { "The game isn’t on \(channelName) now" }

    /// Q7 B (Mark 15 Dec 2026): a feed chosen here is kept for its game in `AppModel.chosenFeeds` (event id → channel id;
    /// `SportFeeds.pick` plays it next time), under every id the game is known by (the play's event id, the Sport front
    /// game's and its event's).
    package static func keep(_ channelID: String, forEvents eventIDs: [String], in kept: inout [String: String]) {
        for id in eventIDs where !id.isEmpty { kept[id] = channelID }
    }

    /// The feeds offered: the game's channels in their order (best first); a play outside them (a server fallback, #348)
    /// is listed first, so the feed playing always has its ✓ (as the iPad's `qualityFeeds`).
    package static func feeds<Feed>(_ gameChannels: [Feed], playing: Feed, id: (Feed) -> String) -> [Feed] {
        let playingID = id(playing)
        return gameChannels.contains { id($0) == playingID } ? gameChannels : [playing] + gameChannels
    }

    /// 1.18.1 (#399 item 4, Q6 A: a single feed is not a choice): whether the Quality button is a choice (it takes focus
    /// and opens the list): more than one feed (`feeds`). A single feed shows its quality only, as the Record pop-up's
    /// Quality row (`FeedQualityLabel.isChoice`). Apple TV and iPad.
    package static func isChoice<Feed>(_ feeds: [Feed]) -> Bool { feeds.count > 1 }

    /// The row the list opens on: the feed playing, else the first.
    package static func openingRow(_ ids: [String], playing: String) -> Int { ids.firstIndex(of: playing) ?? 0 }

    /// Up (-1) or Down (+1) in the list, stopping at its ends.
    package static func step(_ cursor: Int, by delta: Int, count: Int) -> Int { min(max(0, cursor + delta), max(0, count - 1)) }

    /// The rows drawn: at most `PlayerQualityLayout.maxRows`, the cursor's always among them.
    package static func window(cursor: Int, count: Int, visible: Int = PlayerQualityLayout.maxRows) -> Range<Int> {
        guard count > visible else { return 0..<max(0, count) }
        let first = min(max(0, cursor - visible / 2), count - visible)
        return first..<(first + visible)
    }
}
