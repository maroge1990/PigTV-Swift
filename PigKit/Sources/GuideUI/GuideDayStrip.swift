import SwiftUI
import PigBase
import PigState
import PlayerCore
import SportCore
import SportUI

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
        // A programme the guide sends without a title is under its channel's name: the panel is only empty with no focus.
        let named = programme.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : programme.title
        let line = [episode == nil ? nil : named, channelText.isEmpty ? nil : channelText]
            .compactMap { $0 }.joined(separator: " \u{00B7} ")
        let description = programme.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        return GuidePanelContent(line: line, title: episode ?? named ?? (channel?.isEmpty == false ? channel : nil) ?? channelText,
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

    var body: some View {
        // C8: under the Category row, four chips wide; later days scroll in.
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
        // Nothing focused yet: no empty grey block (the space stays).
        .opacity(content.title.isEmpty ? 0 : 1)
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
