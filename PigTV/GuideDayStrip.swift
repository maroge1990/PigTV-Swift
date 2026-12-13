import SwiftUI

// Round 53 (TV-TABS-DECISIONS.md, Mark 10 Dec), Apple TV Guide:
// F3 B: a day strip of 212 × 96 chips (Now, Tonight, Tomorrow, then the weekdays, to 7 days), in place of Now / Earlier /
// Later / Jump to…. Play/Pause returns to Now. 1.4.2 (item 15 of TestFlight 1.4.1's list, Mark): no chip shows anything about
// recordings (F3's rose recording dots reversed, Now included); the marks stay on the programme cells.
// F2 A: the focused programme in a display-only 140 pt panel right of the strip (x 1270–1840): no button, no focus stop.

/// One chip of the day strip.
nonisolated struct GuideDayChip: Equatable, Identifiable, Sendable {
    enum Kind: Equatable, Sendable { case now, tonight, day }
    let kind: Kind
    /// "Now", "Tonight", "Tomorrow", "Friday".
    let title: String
    /// "12:40 pm", "From 6:00 pm", "Thu 10 Dec".
    let detail: String
    /// The time the grid moves to.
    let target: Date
    /// The span the chip stands for (whether it is the chosen one).
    let span: Range<Date>

    /// Stable across the clock's 30 s ticks (Codex round 1, M2): Now is always "now" (its span starts at the clock, so an
    /// id from it removed and reinserted the button at every tick and could drop focus); Tonight and the days start at a
    /// fixed time of their day.
    var id: String { kind == .now ? "now" : "\(kind)-\(Int(span.lowerBound.timeIntervalSince1970))" }
}

nonisolated enum GuideDayStrip {
    /// Tonight starts at 6 pm, the hour the day chips move to too (README guess: "Tonight / From 6:00 pm").
    static let eveningHour = 18
    /// The strip reaches seven days (today and six more).
    static let days = 7

    /// The chips at `now`: Now, Tonight (until 6 pm has passed), Tomorrow, then a chip per weekday up to seven days.
    static func chips(now: Date, calendar: Calendar = .current) -> [GuideDayChip] {
        let today = calendar.startOfDay(for: now)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        var chips: [GuideDayChip] = []
        let nowEnd = now < evening ? evening : tomorrow
        chips.append(GuideDayChip(kind: .now, title: "Now", detail: time(now, calendar: calendar), target: now,
                                  span: now..<nowEnd))
        if now < evening {
            chips.append(GuideDayChip(kind: .tonight, title: "Tonight", detail: "From \(time(evening, calendar: calendar))",
                                      target: evening, span: evening..<tomorrow))
        }
        for offset in 1..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day),
                  let target = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) else { continue }
            let title = offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
            chips.append(GuideDayChip(kind: .day, title: title, detail: date(day, calendar: calendar), target: target,
                                      span: day..<next))
        }
        return chips
    }

    /// The chip the grid's viewport falls in (the chosen one); the first chip before the strip's start.
    static func chosen(_ chips: [GuideDayChip], viewport: Date) -> GuideDayChip? {
        chips.first { $0.span.contains(viewport) } ?? (viewport < (chips.first?.span.lowerBound ?? viewport) ? chips.first : nil)
    }

    /// The part of a day a viewport is in, as far as the strip's choice goes (Codex round 1, M3): its evening from 6 pm,
    /// else the start of its day. The chosen chip can only change when this does (or the clock ticks).
    static func slot(of viewport: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: viewport)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) ?? day
        return viewport >= evening ? evening : day
    }

    /// Play/Pause on the Guide: back to Now (the Now chip's time).
    static func playPauseTarget(now: Date) -> Date { now }

    /// The strip's heading: "Today" and the date ("Wed 9 Dec"), or the chosen day's name and date.
    static func heading(viewport: Date, now: Date, calendar: Calendar = .current) -> (title: String, date: String) {
        let day = calendar.startOfDay(for: viewport)
        let today = calendar.startOfDay(for: now)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let title = offset == 0 ? "Today" : offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
        return (title, date(day, calendar: calendar))
    }

    static func time(_ date: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current,
                                     calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style).lowercased().replacingOccurrences(of: "\u{202F}", with: " ")
    }
    static func weekday(_ date: Date, calendar: Calendar) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }
    /// "Wed 9 Dec": weekday, day, month, in that order on every device (the mocks; the house date in a chip).
    static func date(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.weekday, .day, .month], from: date)
        return "\(calendar.shortWeekdaySymbols[(parts.weekday ?? 1) - 1]) \(parts.day ?? 1) \(calendar.shortMonthSymbols[(parts.month ?? 1) - 1])"
    }

    /// F2 A: the panel's description: what the strip's detail carries after the channel and the status word.
    static func panelDescription(_ text: GuideStripText) -> String? {
        let parts = text.detail.components(separatedBy: " · ")
        guard parts.count > 1 else { return nil }
        let words = ["On now", "Ended", PigScheduleMark.waitingWords] + [PigRecordingState.willRecord, .recording, .recorded].map(\.words)
        let rest = parts.dropFirst().filter { !words.contains($0) }
        return rest.isEmpty ? nil : rest.joined(separator: " · ")
    }
}

nonisolated enum GuideDayStripMetrics {
    /// C8 (TV Guide categories, 12 Dec): four one-line chips under the Category button fill the band's left half (872).
    static var stripWidth: CGFloat { 4 * chipWidth + 3 * chipSpacing }
    static let chipWidth: CGFloat = 206
    static let chipHeight: CGFloat = 62
    static let chipSpacing: CGFloat = 16
    /// What a focused chip needs past its edge: the control lift's growth and the ring (10 pt). 1.4.1: the strip kept
    /// only `PigFocus.clearance` (6), so it cut the ring off the first and last chips.
    static var focusReach: CGFloat { PigFocusLift.control.maxGrowth + PigFocus.ringOutset }
    /// The strip's room at its ends: the whole gap between chips (and to the panel), which holds the reach. No more: the
    /// next chip would show in it.
    static var endRoom: CGFloat { chipSpacing }
    /// The strip's room above and below: the reach and the focus shadow.
    static var verticalRoom: CGFloat { focusReach + PigFocusLift.control.shadowRadius + PigFocusLift.control.shadowY }
    /// C8: the focused programme's panel, the band's right half (872 × 140).
    static let panelWidth: CGFloat = 872
    static let panelHeight: CGFloat = 140
}

/// C10: what the details panel says: a small grey line (the programme's title when an episode title follows, and the
/// channel), the bold line (the episode title, else the title) and two lines of description. Pure (`GuideDayStripTests`).
nonisolated struct GuidePanelContent: Equatable, Sendable {
    let line: String
    let title: String
    let description: String?
    var mark: PigRecordingState? = nil
    /// The channel's name and number (the logo tile's words when it has no logo).
    var channel: String = ""

    static func make(channel: String?, number: Int?, programme: GuideProgramme?, mark: PigRecordingState? = nil) -> GuidePanelContent {
        let channelText = [channel, number.map { String($0) }].compactMap { $0 }.joined(separator: " ")
        guard let programme else {
            return GuidePanelContent(line: channelText, title: channel ?? "", description: nil, mark: nil, channel: channelText)
        }
        let subtitle = programme.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let episode = subtitle?.isEmpty == false && subtitle != programme.title ? subtitle : nil
        let line = [episode == nil ? nil : programme.title, channelText.isEmpty ? nil : channelText]
            .compactMap { $0 }.joined(separator: " \u{00B7} ")
        let description = programme.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        return GuidePanelContent(line: line, title: episode ?? programme.title,
                                 description: description?.isEmpty == false ? description : nil, mark: mark, channel: channelText)
    }
}

#if os(tvOS)
/// F3 B: the day strip with its heading. Selecting a chip moves the grid there.
struct GuideDayStripView: View {
    let chips: [GuideDayChip]
    let chosen: GuideDayChip?
    let choose: (GuideDayChip) -> Void
    var nowFocus: FocusState<Bool>.Binding
    /// Build 2 (Codex): the Guide's Search and Jump to page (an exact day and hour), the strip's last chip, and the focus
    /// the Guide's return from it (Show guide) waits for.
    var jump: (() -> Void)? = nil
    var jumpFocus: FocusState<Bool>.Binding? = nil

    var body: some View {
        // C8: under the Category row, four chips wide; later days and Jump to scroll in.
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: GuideDayStripMetrics.chipSpacing) {
                    ForEach(chips) { chip in
                        let button = Button { choose(chip) } label: { GuideDayChipLabel(chip: chip) }
                            .buttonStyle(GuideDayChipStyle(selected: chip.id == chosen?.id))
                            .accessibilityLabel(chip.title)
                            .accessibilityValue(chip.detail)
                            .accessibilityIdentifier("guide.day.\(chip.title)")
                        if chip.kind == .now { button.focused(nowFocus) } else { button }
                    }
                    if let jump { jumpChip(jump) }
                }
                .padding(.horizontal, GuideDayStripMetrics.endRoom)
                .padding(.vertical, GuideDayStripMetrics.verticalRoom)
            }
            .scrollIndicators(.hidden)
            // Four chips wide (C8: x 80-952), clipped there so later days scroll in rather than run under the panel.
            .frame(width: GuideDayStripMetrics.stripWidth + 2 * GuideDayStripMetrics.endRoom, alignment: .leading)
            .padding(.horizontal, -GuideDayStripMetrics.endRoom)
            .padding(.vertical, -GuideDayStripMetrics.verticalRoom)
            .focusSection()
        }
    }

    @ViewBuilder
    private func jumpChip(_ jump: @escaping () -> Void) -> some View {
        let button = Button(action: jump) {
            Label("Jump to", systemImage: "calendar").font(.system(size: PigType.cardTitle, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.l)
            .frame(width: GuideDayStripMetrics.chipWidth, height: GuideDayStripMetrics.chipHeight, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(GuideDayChipStyle(selected: false))
        .accessibilityLabel("Jump to")
        .accessibilityIdentifier("guide.jump")
        if let jumpFocus { button.focused(jumpFocus) } else { button }
    }
}

/// C8: one line: the day's name (1.4.2: no recording mark, so "Tomorrow" and "Wednesday" have the whole chip).
private struct GuideDayChipLabel: View {
    let chip: GuideDayChip
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Text(chip.title).font(.system(size: PigType.cardTitle, weight: .bold)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, PigSpacing.l)
        .frame(width: GuideDayStripMetrics.chipWidth, height: GuideDayStripMetrics.chipHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A day chip: the chosen one on the rose selection tint, the rest on the translucent fill; focus the shared treatment.
struct GuideDayChipStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.pigText)
            .pigTarget()
            .background(focused ? PigFocus.fill : selected ? Color.pigSelection : Color.pigFillSecondary,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// C10: the focused programme, display only (no button, never focused): the artwork slot at the left, then a small grey
/// line (title and channel), the episode title (the title when there is none) and two lines of description. The rose mark
/// top-right when it records or is set to.
struct GuideFocusPanel: View {
    let content: GuidePanelContent
    let image: String?
    let logo: String?
    let client: APIClient?
    /// The focused programme (its channel and start), so art that failed for one is tried again for the next.
    var airing: String = ""

    var body: some View {
        HStack(alignment: .top, spacing: PigSpacing.m) {
            GuidePanelArtwork(image: image, logo: logo, name: content.channel, client: client, airing: airing)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                if !content.line.isEmpty {
                    Text(content.line).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Text(content.title).font(.system(size: PigType.cardTitle, weight: .heavy)).lineLimit(1)
                if let description = content.description {
                    Text(description).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, content.mark == nil ? 0 : PigSpacing.l)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(PigSpacing.s)
        .frame(width: GuideDayStripMetrics.panelWidth, height: GuideDayStripMetrics.panelHeight, alignment: .topLeading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let mark = content.mark { PigRecordingMark(state: mark).padding(PigSpacing.m) }
        }
        // Display only: never a focus stop.
        .focusable(false)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.title)
        .accessibilityValue([content.mark?.words, content.line, content.description].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("guide.panel")
    }
}

/// C10: the panel's artwork slot (206 × 116, radius 12): 16:9 art fills it; a poster sits whole in the middle over a
/// blurred, darkened copy of itself; no art, or art that cannot be loaded (1.4.1: it left an empty box): the channel's
/// logo on its logo tile.
struct GuidePanelArtwork: View {
    let image: String?
    let logo: String?
    let name: String
    let client: APIClient?
    var airing: String = ""
    /// Artwork that could not be loaded, and for which programme (its channel and start).
    nonisolated struct Failure: Equatable, Sendable {
        let image: String
        let airing: String
    }
    /// The focused programme's artwork, when it could not be loaded.
    @State private var failed: Failure?

    /// The artwork to draw, or nil for the logo tile. Pure. 1.4.2 (1.4.1's Codex low): a failure counts only for the
    /// programme whose own request failed. Two programmes sharing one picture: focus moved from the first to the second
    /// while the first's request was still loading, and when that request failed the second showed the logo without a
    /// try of its own.
    nonisolated static func artwork(_ image: String?, airing: String = "", failed: Failure?) -> String? {
        guard let image, !image.isEmpty, failed != Failure(image: image, airing: airing) else { return nil }
        return image
    }

    var body: some View {
        ZStack {
            if let image = Self.artwork(image, airing: airing, failed: failed) {
                ChannelArtwork(logo: image, client: client, fill: true)
                    .blur(radius: 16, opaque: true)
                    .overlay(Color.pigCanvas.opacity(0.35))
                // Its own load per programme (`id`), and its failure is that programme's (the airing it was made for).
                ChannelArtwork(logo: image, client: client, whole: true, failed: { [airing] in
                    failed = Failure(image: $0, airing: airing)
                })
                .id(airing)
            } else {
                ChannelLogoTile(logo: logo, client: client, name: name, size: GuideCategoryMetrics.art)
            }
        }
        .frame(width: GuideCategoryMetrics.art.width, height: GuideCategoryMetrics.art.height)
        .clipShape(RoundedRectangle(cornerRadius: GuideCategoryMetrics.artRadius, style: .continuous))
        .accessibilityHidden(true)
        // The focus moved to another programme (two may share one picture): its art is fetched again.
        .onChange(of: [image ?? "", airing]) { failed = nil }
    }
}
#endif
