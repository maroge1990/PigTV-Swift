import SwiftUI

// D-44 (Apple 106): the TV Guide's chrome above the grid (R5-Guide-TV, -iPad): a slim focus strip that reads the focused
// programme, then one row of filter chips and the tools (Now, Earlier, Later, Search). The grid itself and its
// focus model are unchanged (GuideGridView).

/// One filter chip: its filter id (the stored `pigtv.guide.filter`) and title.
nonisolated struct GuideChip: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
}

/// The chips the data has. Pure; tested (GuideChromeTests).
/// D-44: an iPhone (compact width) lists what is on now when upright and
/// becomes the grid when turned sideways (compact height), every model alike;
/// the iPad and the Apple TV always show the grid.
nonisolated enum GuideLayout {
    static func usesOnNowList(compactWidth: Bool, compactHeight: Bool) -> Bool {
        compactWidth && !compactHeight
    }
}

nonisolated enum GuideChips {
    /// Every category an admin marked as sport (C-H), as one chip.
    static let sport = "sport"

    /// 1.2.0 (the Apple TV): every sport category is the Sport row. iPhone and iPad keep the earlier rule.
    #if os(tvOS)
    static let groupsSport = true
    #else
    static let groupsSport = false
    #endif

    /// All, Favourites, Sport (when the data has a sport category), then the other categories in the account's order. The
    /// Sport row stands for every sport category, so none of them is listed again (TV Guide categories, 12 Dec: the
    /// duplicate listing is gone).
    static func make(categories: [Category]) -> [GuideChip] {
        let sport = categories.filter(\.sport)
        var chips = [GuideChip(id: "all", title: "All"), GuideChip(id: "favourites", title: "Favourites")]
        if !sport.isEmpty { chips.append(GuideChip(id: Self.sport, title: "Sport")) }
        #if os(tvOS)
        return chips + categories.filter { !$0.sport }.map { GuideChip(id: $0.id, title: $0.name) }
        #else
        // iPhone and iPad as before 1.2.0: a lone sport category is the Sport chip; several stay listed after it.
        let listed = sport.count == 1 ? categories.filter { !$0.sport } : categories
        return chips + listed.map { GuideChip(id: $0.id, title: $0.name) }
        #endif
    }

    /// The categories a filter shows (nil: no category filter, as for All and Favourites).
    static func categories(for filter: String, in categories: [Category]) -> [Category]? {
        // A stored filter naming one sport category (it has no row of its own) shows the Sport row's channels.
        if filter == sport || (groupsSport && categories.contains(where: { $0.sport && $0.id == filter })) {
            return categories.filter(\.sport)
        }
        return categories.first { $0.id == filter }.map { [$0] }
    }

    /// Whether `chip` is the selected one: a stored filter naming a sport category (no row of its own) selects Sport.
    static func isSelected(_ chip: GuideChip, filter: String, in categories: [Category]) -> Bool {
        if chip.id == filter { return true }
        let sport = categories.filter(\.sport)
        guard chip.id == Self.sport else { return false }
        return groupsSport ? sport.contains { $0.id == filter } : sport.count == 1 && sport[0].id == filter
    }
}

/// What the focus strip says about the focused programme (or channel tile). Pure; tested (GuideChromeTests).
nonisolated package struct GuideStripText: Equatable, Sendable {
    package let title: String
    /// "9:30 pm – 5:30 am", or "Tomorrow 9:30 pm – 10:00 pm"; nil when nothing is focused.
    package let times: String?
    /// After the times: channel and number, the status word, the description.
    package let detail: String
    /// A recording is scheduled or running: the rose mark, always beside a word in `detail`.
    package let recording: Bool
    /// D-85: the rose recording mark beside the title: a ring when set to record, filled while it records.
    package var mark: PigRecordingState? = nil

    /// `status`: the programme's own schedule status (`ScheduleMarks.statusByKey`, Codex round 1 M4): the mark and the
    /// word come from it through PigScheduleMark, as the grid's cells (466), never from the channel or the clock.
    package static func make(channel: String?, number: Int?, programme: GuideProgramme?, current: GuideProgramme? = nil,
                     status: String?, now: Date,
                     calendar: Calendar = .current) -> GuideStripText {
        guard let channel else { return GuideStripText(title: "Choose a programme", times: nil, detail: "", recording: false) }
        let channelText = [channel, number.map { String($0) }].compactMap { $0 }.joined(separator: " ")
        guard let programme else {
            // The channel tile: what is on it now.
            guard let current else {
                return GuideStripText(title: channel, times: nil, detail: "No programme information", recording: false)
            }
            return GuideStripText(title: channel, times: current.timeRange,
                                  detail: ["On now", current.title].joined(separator: " · "), recording: false)
        }
        let live = programme.isLive(at: now)
        var times = programme.timeRange
        if !calendar.isDate(programme.start, inSameDayAs: now) {
            times = "\(DetailText.day(programme.start, now: now, calendar: calendar)) \(times)"
        }
        let word = PigScheduleMark.words(status: status) ?? (live ? "On now" : programme.end <= now ? "Ended" : nil)
        let description = programme.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = [channelText, word, description?.isEmpty == false ? description : nil]
            .compactMap { $0 }.joined(separator: " · ")
        let mark = PigScheduleMark.state(status: status)
        return GuideStripText(title: programme.title, times: times, detail: detail, recording: mark != nil, mark: mark)
    }
}

/// The slim strip above the grid: title (with the rose recording mark and a word when it records), times, channel, status and a
/// short description on one line, then Details.
struct GuideFocusStrip<Trailing: View>: View {
    let text: GuideStripText
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Self.spacing) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.s) {
                    if let mark = text.mark {
                        PigRecordingMark(state: mark, size: Self.dot).accessibilityHidden(true)
                    }
                    Text(text.title).font(Self.titleFont).lineLimit(1).truncationMode(.tail)
                }
                if text.times != nil || !text.detail.isEmpty {
                    detailLine.font(Self.detailFont).foregroundStyle(Color.pigSecondary).lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.title)
            .accessibilityValue([text.times, text.detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityIdentifier("guide.strip")
            trailing
        }
        .padding(.horizontal, Self.padding)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    private var detailLine: Text {
        guard let times = text.times else { return Text(text.detail) }
        return Text(times).pigFigures() + Text(" · \(text.detail)")
    }

    #if os(tvOS)
    static var height: CGFloat { 110 }
    static var padding: CGFloat { 28 }
    static var spacing: CGFloat { PigSpacing.l }
    static var dot: CGFloat { 12 }
    static var titleFont: Font { .system(size: PigType.sectionTitle, weight: .heavy) }
    static var detailFont: Font { .system(size: PigType.secondary) }
    #else
    static var height: CGFloat { 64 }
    static var padding: CGFloat { 16 }
    static var spacing: CGFloat { PigSpacing.m }
    static var dot: CGFloat { 9 }
    static var titleFont: Font { .headline.weight(.heavy) }
    static var detailFont: Font { .caption }
    #endif
}

/// A tool beside the chips (Now, Earlier, Later, Search): the chip look without a selection.
struct GuideToolLabel: View {
    let title: String
    let systemImage: String
    var trailingIcon = false
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            if !trailingIcon { Image(systemName: systemImage).accessibilityHidden(true) }
            Text(title).fixedSize()
            if trailingIcon { Image(systemName: systemImage).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
