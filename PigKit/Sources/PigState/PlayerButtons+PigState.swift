import Foundation
import PigBase

/// Codex review of 406: Start over's eligibility while the live player is open. The app's minute refresh rests under the
/// player (#278), so a recording that starts after tune-in would never show Start over. The live player asks again
/// through the recordings path every page uses (`loadRecordingsIfStale`, deduplicated, `/recordings` and the scheduled
/// list): when the info opens, and at a programme boundary, never more often than `minimumGap`; no timer of its own.
/// One per play (`PlaybackModel.startOverRefresh`). Pure (tests `PlayerButtonsTests`).
nonisolated package struct StartOverRefresh: Equatable, Sendable {
    package static let minimumGap: TimeInterval = 60
    private var lastAsked: Date?
    /// #308: `lastAsked` before the latest ask, for `declined()`.
    private var askedBefore: Date?
    /// The programme on air when last looked at (its start, ms); nil before the first look.
    private var programmeStart: Double?
    private var looked = false
    /// Codex sign-off of 407/408: when a programme boundary was seen whose recordings have not been read yet. It stays
    /// until a recordings load that began at or after it (in flight or done) is known (`loadBegan`).
    private(set) package var boundaryAt: Date?

    package init() {}

    /// What to ask for: `stale`, the usual minute-old check (the info opened); `since(date)`, a load that began at or after
    /// the boundary.
    package enum Ask: Equatable, Sendable { case stale, since(Date) }

    /// What to ask for now, or nil. `infoOpened`: the info (Apple TV) or the controls (touch) just opened;
    /// `programmeStart`: the programme on air now; `loadBegan`: when the shared recordings load last began. The first
    /// look only notes the programme (the opening info asks). A boundary is kept until a load that began after it is
    /// known, and asked for (at most once a minute) until then.
    mutating package func due(now: Date, programmeStart: Double?, infoOpened: Bool, loadBegan: Date? = nil) -> Ask? {
        // A load since the kept boundary settles it; then a new boundary (a later programme) is kept in its turn.
        if let boundary = boundaryAt, let loadBegan, loadBegan >= boundary { boundaryAt = nil }
        if looked && programmeStart != self.programmeStart && boundaryAt == nil { boundaryAt = now }
        self.programmeStart = programmeStart
        looked = true
        guard boundaryAt != nil || infoOpened else { return nil }
        if let lastAsked, now.timeIntervalSince(lastAsked) < Self.minimumGap { return nil }
        askedBefore = lastAsked
        lastAsked = now
        return boundaryAt.map { .since($0) } ?? .stale
    }

    /// #308 (Codex sign-off of 410+411): the latest ask started no load (an older one was in flight): it does not use up
    /// the minute, so the boundary is asked for again at the next look once that load is over, not a minute later.
    mutating package func declined() { lastAsked = askedBefore }
}
