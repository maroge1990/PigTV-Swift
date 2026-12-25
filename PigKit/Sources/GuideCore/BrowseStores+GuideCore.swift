import Foundation
import Observation
import PigBase
import SportCore

/// The guide: its channels and programmes, the window it covers and the
/// paging state. Changes a lot while a load pages in.
@MainActor @Observable
final package class GuideStore: ChangeSuppressing {
    package var guide: [GuideChannel] = [] { didSet { guideIndex = nil; identityIndex = nil; headings = nil } }
    // Channel id → position in `guide`, built lazily after each change. The
    // full guide is ~18 000 channels, so per-render `first(where:)` scans in
    // the guide header and player channel list were measurable work.
    @ObservationIgnored private var guideIndex: [String: Int]?
    /// #646: the same by `identityKey` (the first listing), for a channel no longer at the position it was listed at.
    @ObservationIgnored private var identityIndex: [String: Int]?
    /// #372 (Codex review of 404): the ids of the guide's divider channels (GuideHeading), found once after each change,
    /// so the lists that leave them out (zapping, Search, the Top Shelf) never read programme titles on a press.
    @ObservationIgnored private var headings: (ids: Set<String>, channels: ChannelSet)?
    package var guideBusy = false
    package var guideError: String?
    package var guideHasMore = false
    /// Later pages are being fetched now (the first page's load, or the paging after it). `guideHasMore` is only the
    /// cursor a retry resumes from: it stays when paging stopped on a failure (#342, Codex sign-off of 325).
    package var guidePaging = false
    package var window = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 1800) * 1800)
    package var guideTotal = 0
    package var guideLoadedAt: Date?
    package var fromCache = false
    // Build 33: how far ahead programme data actually reaches (initially
    // `window + GuideNavigation.loadedDuration`, then pushed forward as
    // `extendGuideForward()` merges in more slices). GuideGridLayout draws
    // content this wide; GuideView compares the viewport against it instead
    // of always assuming exactly one day is loaded.
    package var guideLoadedUntil = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 1800) * 1800)
        .addingTimeInterval(GuideNavigation.loadedDuration)
    // True once a forward slice came back with no programmes at all (the
    // provider's guide has ended): stops further extension attempts.
    package var guideEnded = false
    // Bumped whenever programmes are merged into (or trimmed from) existing
    // rows in place: `guide.count`/first/last id do not change, so this is
    // what tells GuideView's row-filter memoisation to recompute.
    package var guideProgrammesVersion = 0
    /// #280 (one retry clock): the app's next freshness pass (AppFreshness), which is what retries a guide that failed;
    /// published only while it has failed, for the error's countdown.
    package var schedule: RefreshSchedule?

    /// The section headings, by row id.
    package var headingIDs: Set<String> { foundHeadings.ids }
    /// #646: the same, to look up a channel that is not a row of this guide (a favourite, a link, a search's answer).
    package var headingChannels: ChannelSet { foundHeadings.channels }
    private var foundHeadings: (ids: Set<String>, channels: ChannelSet) {
        if let headings { return headings }
        let found = guide.filter(GuideHeading.isHeading)
        let made = (ids: Set(found.map(\.id)), channels: ChannelSet(found))
        headings = made
        return made
    }

    package func channel(id: String) -> GuideChannel? {
        let guide = guide // read even when nothing is found: the view that asked is drawn again when the guide changes
        if guideIndex == nil {
            guideIndex = Dictionary(guide.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return guideIndex?[id].map { guide[$0] }
    }

    package func channel(identityKey: String) -> GuideChannel? {
        let guide = guide // as above
        if identityIndex == nil {
            identityIndex = Dictionary(guide.enumerated().map { ($1.identityKey, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return identityIndex?[identityKey].map { guide[$0] }
    }

    package init() {}
}
