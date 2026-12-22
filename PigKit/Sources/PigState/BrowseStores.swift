import Foundation
import Observation
import GuideCore
import PigBase
import SportCore

@MainActor
extension ChangeSuppressing {
    /// Assigns only when the value differs, so a repeated flag or an equal
    /// refresh publishes nothing.
    package func change<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, to value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}

/// The guide: its channels and programmes, the window it covers and the
/// paging state. Changes a lot while a load pages in.
@MainActor @Observable
final package class GuideStore: ChangeSuppressing {
    package var guide: [GuideChannel] = [] { didSet { guideIndex = nil; headings = nil } }
    // Channel id → position in `guide`, built lazily after each change. The
    // full guide is ~18 000 channels, so per-render `first(where:)` scans in
    // the guide header and player channel list were measurable work.
    @ObservationIgnored private var guideIndex: [String: Int]?
    /// #372 (Codex review of 404): the ids of the guide's divider channels (GuideHeading), found once after each change,
    /// so the lists that leave them out (zapping, Search, the Top Shelf) never read programme titles on a press.
    @ObservationIgnored private var headings: Set<String>?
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

    package var headingIDs: Set<String> {
        if let headings { return headings }
        let found = Set(guide.lazy.filter(GuideHeading.isHeading).map(\.id))
        headings = found
        return found
    }

    package func channel(id: String) -> GuideChannel? {
        if guideIndex == nil {
            guideIndex = Dictionary(guide.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return guideIndex?[id].map { guide[$0] }
    }
}

/// Favourites. Nothing draws the load's busy state, so it is a plain property: a load that finds nothing new publishes
/// nothing. The error is published: the Guide's Favourites chip shows it (#355).
@MainActor @Observable
final package class LibraryStore: ChangeSuppressing {
    package var favourites: [Channel] = []
    /// The favourites' first answer (or failure) has come (#342: the Guide's Favourites chip waits for it).
    package var favouritesAnswered = false
    @ObservationIgnored package var favouritesBusy = false
    package var favouritesError: String?
}

/// The transient result of a schedule, cancel or delete.
@MainActor @Observable
final package class ActionState: ChangeSuppressing {
    package var mutationBusy = false
    package var actionMessage: String?
    package var actionError: String?
}
