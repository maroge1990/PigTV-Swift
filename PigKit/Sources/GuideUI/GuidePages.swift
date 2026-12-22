import SwiftUI
import PigBase
import PigState

// D-44 (#49, Apple 108–110): the TV Guide's pages are pushed on its NavigationStack (Back pops, and the grid keeps its
// focus underneath): programme details, the channel page and Search. Routes carry stable ids (the channel's
// id and the programme's start), never offsets, and are resolved against the loaded guide when drawn.

package enum GuideRoute: Hashable {
    case programme(channel: String, start: Double)
    case channel(String)
    /// Search (1.12.0, item 11: the Apple TV's page has no jump mode).
    case search
    #if os(iOS)
    /// Codex R1 #9: the same page opened from Jump to… on touch, so focus starts on the day (the iPhone keeps Jump to).
    case jump
    #endif
}

/// #57: the channels and programmes Search opened, kept so a route resolves when the loaded guide does not have them
/// (the server's index looks further ahead than the loaded hours). The loaded guide's copy always wins: it is current.
package struct SearchFound {
    private var channels: [String: GuideChannel] = [:]
    private var programmes: [String: GuideProgramme] = [:]

    mutating package func keep(_ channel: GuideChannel, _ programme: GuideProgramme? = nil) {
        channels[channel.id] = channel
        if let programme { programmes["\(channel.id)|\(programme.startTime)"] = programme }
    }

    package func channel(id: String, in model: BrowseModel) -> GuideChannel? {
        model.guideChannel(id: id) ?? channels[id]
    }

    package func programme(id: String, start: Double, in model: BrowseModel) -> (GuideChannel, GuideProgramme)? {
        guard let channel = channel(id: id, in: model) else { return nil }
        if let programme = channel.programmes.first(where: { $0.startTime == start }) ?? programmes["\(id)|\(start)"] {
            return (channel, programme)
        }
        return nil
    }

    package init() {}
}
