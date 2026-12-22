import SwiftUI
import UIKit
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsUI
import SportCore
import SportUI

// A2.1: cells of the UIKit guide grid. UIKit owns position and focus; the
// visuals are SwiftUI (UIHostingConfiguration) and reproduce GuideView's
// `cellVisual` and `ChannelTile`.

/// What a programme cell draws. `programme == nil` is the "no programme
/// information" placeholder.
struct GuideGridProgrammeInfo: Equatable {
    var channelName: String
    var programme: GuideProgramme?
    /// Channel name on the now-playing cell when the tile shows a logo. Mark, 23 Dec 2026: on the small line, so the title
    /// comes first; the times stay whole, and a long name is cut before them.
    var caption: String?
    /// Codex review of 465: the airing's schedule status ("scheduled", "waiting", "recording", "completed"), nil when
    /// none. The mark and the spoken state come from it, never from the clock.
    var scheduleStatus: String?
    var scheduled: Bool { scheduleStatus != nil }
    /// maroge1990/PigTV#360 (G5): what the time changes in the drawing, not the time itself (a new clock in every cell's
    /// info rebuilt every visible cell at each 30 s tick). Finished: dimmed.
    var finished: Bool
    /// On air: the progress bar's fill (0...1, to the thousandth); nil otherwise.
    var progress: Double?
    /// The now line's distance from the cell's trailing edge (`GuideGridMath.nowInset`), whole points; nil when it isn't here.
    var nowInset: CGFloat? = nil

    /// D-85: the rose mark of a programme set to record: a ring before it starts, filled while it is on (recording).
    var recordingMark: PigRecordingState? { PigScheduleMark.state(status: scheduleStatus) }
    /// Round 53: how much darker the on-air programme's elapsed part is. Look review: in light mode the page colour made
    /// it lighter, so there it is the text colour's.
    static let elapsedShade: Double = 0.28
    static let elapsedShadeLight: Double = 0.08
    static func elapsedFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.pigCanvas.opacity(elapsedShade) : Color.pigText.opacity(elapsedShadeLight)
    }
    /// A finished programme's fill; its words stay readable (before, the whole cell was drawn at 40 %, 1.8 to 3.8:1).
    static let finishedFill: Double = 0.4
    /// What the cell says about its schedule (its accessibility value; "Waiting to record" is also drawn).
    var scheduleWords: String? { PigScheduleMark.words(status: scheduleStatus) }

    /// The on-air programme's progress at `now`, rounded to the thousandth (a step of 30 s for any programme up to 8 h).
    static func progress(of programme: GuideProgramme, at now: Date) -> Double? {
        guard programme.isLive(at: now) else { return nil }
        let length = programme.end.timeIntervalSince(programme.start)
        guard length > 0 else { return 0 }
        return (min(1, max(0, now.timeIntervalSince(programme.start) / length)) * 1000).rounded() / 1000
    }
}

struct GuideGridProgrammeView: View {
    let info: GuideGridProgrammeInfo
    let focused: Bool
    /// Clipped under the channel column, and how far the title slides.
    let clip: GuideGridMath.ClipAppearance
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let clippedLeading = clip.clipped
        let shape = UnevenRoundedRectangle(topLeadingRadius: clippedLeading ? 0 : PigRadius.compact,
                                           bottomLeadingRadius: clippedLeading ? 0 : PigRadius.compact,
                                           bottomTrailingRadius: PigRadius.compact, topTrailingRadius: PigRadius.compact)
        let finished = info.finished
        // Keep the title on screen while a long programme is clipped on the
        // left, until the visible part gets narrower than the text needs;
        // then it slides under the channel column like the cell does
        // (GuideView's `hiddenLeading`).
        let shift = clip.titleShift
        return content
            // A clipped cell narrower than the title lays out as if it were
            // 160 pt wide and lets the rest slide under the column.
            .frame(width: shift < 0 ? 136 : nil, alignment: .leading)
            .offset(x: shift)
            .padding(.horizontal, PigSpacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            // Above the cell fill and under the words: the on-air programme's elapsed part, darker (round 53; the iPad too,
            // in place of its red "Live" on every row), up to the now line's piece in this cell.
            .background(alignment: .trailing) {
                if let inset = info.nowInset {
                    ZStack(alignment: .trailing) {
                        if shadesElapsed, info.progress != nil, !focused {
                            Rectangle().fill(GuideGridProgrammeInfo.elapsedFill(scheme)).padding(.trailing, inset)
                        }
                        Rectangle().fill(Color.pigAccent).frame(width: 2).padding(.trailing, inset).offset(x: 1)
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }
            .background(focused ? PigFocus.fill : Color.guideCell(scheme).opacity(finished ? GuideGridProgrammeInfo.finishedFill : 1), in: shape)
            #if os(tvOS)
            .clipShape(Rectangle())
            // Brand 1.8: the shared focus treatment, outside the cell's clip (the cell stops clipping while focused, and
            // the ring sits in the 8 pt gap to its neighbours).
            .pigFocusWhenFocused(focused, in: shape, lift: .cell)
            #else
            .overlay { shape.stroke(focused ? Color.pigAccent : .clear, lineWidth: 3) }
            .clipShape(Rectangle())
            #endif
    }

    private var shadesElapsed: Bool {
        #if os(tvOS)
        true
        #else
        PadIdiom.isPad
        #endif
    }
    private var titleColour: Color { info.finished && !focused ? .pigSecondary : .pigText }

    @ViewBuilder private var content: some View {
        #if os(tvOS)
        if let programme = info.programme {
            // Round 53 (R53TvGuide): the title, then the line: the live dot and "Live" while on air, the channel's name when
            // its tile shows a logo, the times, "New" and the episode in grey words. The recording mark sits top-right (N9).
            VStack(alignment: .leading, spacing: GuideGridMetrics.cellLineSpacing) {
                Text(programme.title).foregroundStyle(titleColour).lineLimit(1).truncationMode(.tail)
                    .font(GuideTypography.body.weight(.semibold))
                    .padding(.trailing, info.recordingMark == nil ? 0 : PigSpacing.l)
                HStack(spacing: PigSpacing.s) {
                    let tags = ProgrammeTags(programme, onAir: info.progress != nil)
                    if tags.live { ProgrammeTagBadge(badge: .live, onAir: tags.onAir) }
                    if let caption = info.caption { Text(caption).layoutPriority(1); Text("·") }
                    Text(programme.timeRange).pigFigures().layoutPriority(2)
                    if tags.new { Text("·"); Text(ProgrammeTags.Badge.new.rawValue) }
                    if let episode = tags.episodeLine(title: programme.title) { Text("·"); Text(episode).truncationMode(.tail) }
                    if info.scheduleStatus == "waiting" { Text("·"); Text(PigScheduleMark.waitingWords) }
                }
                .font(GuideTypography.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                if let mark = info.recordingMark { PigRecordingMark(state: mark).padding(.top, PigSpacing.s) }
            }
        } else {
            Text("No programme information")
                .font(GuideTypography.body).foregroundStyle(.primary).lineLimit(1)
                .fixedSize()
        }
        #else
        if PadIdiom.isPad, let programme = info.programme {
            padContent(programme)
        } else if let programme = info.programme {
            VStack(alignment: .leading, spacing: GuideGridMetrics.cellLineSpacing) {
                HStack(spacing: PigSpacing.s) {
                    if let caption = info.caption { Text(caption).lineLimit(1).layoutPriority(1) }
                    Text(programme.start, style: .time)
                    if let mark = info.recordingMark {
                        // D-85 (rules 14, 41): rose, a ring until it records, filled only while it captures.
                        PigRecordingMark(state: mark)
                    } else if info.scheduleStatus == "waiting" {
                        Text(PigScheduleMark.waitingWords).lineLimit(1)
                    }
                    // #56: Live / New and the episode, after the time (the title keeps its lines).
                    let tags = ProgrammeTags(programme, onAir: info.progress != nil)
                    ForEach(tags.badges, id: \.self) { ProgrammeTagBadge(badge: $0, onAir: tags.onAir) }
                    if let episode = tags.episodeLine(title: programme.title) {
                        Text(episode).lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(GuideTypography.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
                Text(programme.title).font(GuideTypography.body).lineLimit(GuideGridMetrics.titleLines(caption: info.caption != nil))
                    .truncationMode(.tail)
                    .foregroundStyle(titleColour)
                if let progress = info.progress {
                    ProgressView(value: progress)
                        .tint(.pigAccent).scaleEffect(x: 1, y: 0.4).frame(height: 4)
                        .accessibilityHidden(true)
                }
            }
        } else {
            Text("No programme information")
                .font(GuideTypography.body).foregroundStyle(.primary).lineLimit(1)
                .fixedSize()
        }
        #endif
    }
}

/// The pinned channel tile: GuideView's ChannelTile with the recording and
/// unreliable-channel dots and the shared focus treatment (tvOS).
struct GuideGridTileView: View {
    let channel: GuideChannel
    let logo: String?
    let client: APIClient?
    let flaky: Bool
    let recording: Bool
    let focused: Bool
    /// #265: UHD or SD only (`BrowseModel.guideQuality`).
    var quality: SportQuality? = nil
    /// Q1 A (D-85 S4): a favourite channel takes the follow tint and a rose star after its name.
    var favourite = false

    var body: some View {
        ChannelTile(name: channel.name, logo: logo, client: client, focused: focused, favourite: favourite)
            .overlay(alignment: .bottomTrailing) {
                if let quality { GuideQualityBadge(quality: quality).padding(PigSpacing.xs) }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: PigSpacing.xs) {
                    if flaky { GuideStatusMarkView(mark: .unreliable) }
                    if recording { GuideStatusMarkView(mark: .recording) }
                }
                .padding(PigSpacing.xs)
            }
            #if os(tvOS)
            .pigFocusWhenFocused(focused, in: RoundedRectangle(cornerRadius: PigRadius.compact), lift: .cell)
            #else
            .overlay { RoundedRectangle(cornerRadius: PigRadius.compact).stroke(focused ? Color.pigAccent : .clear, lineWidth: 3) }
            #endif
    }
}

/// Brand 1.8 §4 and §14 (#280): status is a word or a symbol as well as a colour. A channel's marks in the guide differ in
/// shape (a warning triangle, a record symbol), not only in colour, and each carries its words for VoiceOver. Before
/// Apple 206 the grid drew two 12 pt dots told apart by colour alone.
nonisolated enum GuideStatusMark: CaseIterable, Sendable {
    case unreliable, recording

    var symbol: String {
        switch self {
        case .unreliable: "exclamationmark.triangle.fill"
        case .recording: "record.circle.fill"
        }
    }

    var words: String {
        switch self {
        case .unreliable: "Unreliable channel"
        case .recording: "Recording now"
        }
    }
}

struct GuideStatusMarkView: View {
    let mark: GuideStatusMark
    /// The mark's side: the dots' 12 pt footprint and a little more, so the shape reads (the grid keeps its density).
    var side: CGFloat = GuideStatusMarkMetrics.side

    /// D-85 (rules 13, 41): recording now is the rose recording mark; red means live only.
    static func colour(_ mark: GuideStatusMark) -> Color { mark == .unreliable ? .pigWarning : .pigAccent }

    var body: some View {
        Image(systemName: mark.symbol).resizable().scaledToFit()
            .frame(width: side, height: side)
            .foregroundStyle(Self.colour(mark))
            .accessibilityLabel(mark.words)
    }
}

nonisolated enum GuideStatusMarkMetrics {
    #if os(tvOS)
    static let side: CGFloat = 20
    #else
    static let side: CGFloat = 14
    #endif
}

#if os(iOS)
extension GuideGridProgrammeView {
    /// 1.9.0 (SPEC-1.9.0, iPad): as the TV's cell at the iPad's sizes: the title (15 bold), then a 13 pt line (Live for
    /// a live broadcast, the times, New, the episode); the rose recording mark top-right.
    func padContent(_ programme: GuideProgramme) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(programme.title).lineLimit(1).truncationMode(.tail)
                .font(.system(size: CGFloat(GuidePadLayout.titleSize), weight: .bold))
                .foregroundStyle(titleColour)
                .padding(.trailing, info.recordingMark == nil ? 0 : PigSpacing.l)
            HStack(spacing: PigSpacing.xs) {
                let tags = ProgrammeTags(programme, onAir: info.progress != nil)
                // As the TV: only a live broadcast says Live, not every programme on air.
                if tags.live { ProgrammeTagBadge(badge: .live, onAir: tags.onAir) }
                if let caption = info.caption { Text(caption).layoutPriority(1); Text("·") }
                Text(programme.timeRange).pigFigures().layoutPriority(2)
                if tags.new { Text("·"); Text(ProgrammeTags.Badge.new.rawValue) }
                if let episode = tags.episodeLine(title: programme.title) { Text("·"); Text(episode).truncationMode(.tail) }
                if info.scheduleStatus == "waiting" { Text("·"); Text(PigScheduleMark.waitingWords) }
            }
            .font(.system(size: CGFloat(GuidePadLayout.lineSize))).foregroundStyle(Color.pigSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let mark = info.recordingMark { PigRecordingMark(state: mark).padding(.top, PigSpacing.xs) }
        }
    }
}
#endif

final class GuideGridProgrammeCell: UICollectionViewCell {
    static let reuseID = "guide.programme"
    var info: GuideGridProgrammeInfo? {
        didSet { if info != oldValue { setNeedsUpdateConfiguration() } }
    }
    private var clip = GuideGridMath.ClipAppearance()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        isAccessibilityElement = true
        // A title sliding under the channel column must not draw over it.
        clipsToBounds = true
        contentView.clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        // Only the cells at the channel column see their clip change while
        // the grid slides, and only a change in what they draw (clipped or
        // not, the title's shift) rebuilds the SwiftUI content.
        let next = GuideGridMath.clipAppearance(leadingClip: (layoutAttributes as? GuideGridAttributes)?.leadingClip ?? 0,
                                                visibleWidth: layoutAttributes.frame.width)
        if next != clip {
            clip = next
            setNeedsUpdateConfiguration()
        }
    }

    // #360 (E1): the grid's layout fixes every frame (GuideGridLayout ignores preferred sizes), but UIKit asked each cell
    // coming on screen for its size: a SwiftUI size-to-fit of its content, text included (4.3 ms per press up or down,
    // 8.4 per press right, on the MacBook simulator), thrown away. The layout's own attributes are the answer.
    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        layoutAttributes
    }

    #if DEBUG
    /// Tests: content sized to fit (UIKit's self-sizing of a cell), counted.
    override func systemLayoutSizeFitting(_ targetSize: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                          verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        GuidePerf.cellSizingsForTesting += 1
        return super.systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: horizontal, verticalFittingPriority: vertical)
    }
    #endif

    override func updateConfiguration(using state: UICellConfigurationState) {
        guard let info else { contentConfiguration = nil; return }
        let measured = GuidePerf.cellBegan(); defer { GuidePerf.cellEnded(measured) } // #362
        #if os(tvOS)
        // Brand 1.8: only the focused cell stops clipping, so its ring (outside the cell) shows; its content still clips
        // itself (GuideGridProgrammeView's clipShape), so a title sliding under the channel column never draws over it.
        clipsToBounds = !state.isFocused
        contentView.clipsToBounds = !state.isFocused
        #endif
        contentConfiguration = UIHostingConfiguration {
            // Touch (iPad): the pressed cell takes the focus look.
            GuideGridProgrammeView(info: info, focused: state.isFocused || state.isHighlighted, clip: clip)
        }
        .margins(.all, 0)
        accessibilityLabel = info.programme.map { programme in
            ["\(info.channelName), \(programme.title)", ProgrammeTags(programme, onAir: info.progress != nil).spoken(title: programme.title)]
                .compactMap { $0 }.joined(separator: ", ")
        }
            ?? "No programme information"
        accessibilityValue = info.scheduleWords
    }
}

final class GuideGridTileCell: UICollectionViewCell {
    static let reuseID = "guide.tile"
    struct Info: Equatable {
        var channelID: String
        var number: String?
        var logo: String?
        var flaky: Bool
        var recording: Bool
        var quality: SportQuality? = nil
        var favourite = false
    }
    var info: Info? {
        didSet { if info != oldValue { setNeedsUpdateConfiguration() } }
    }
    var channel: GuideChannel?
    var client: APIClient?
    /// #360 (G4): whether the tile is on screen (the grid's willDisplay / didEndDisplaying). Its logo loads only while it
    /// is: a tile that leaves before its logo arrives cancels the fetch (ChannelArtwork reads this from the environment).
    let artworkLifetime = ArtworkLifetime()

    func setDisplayed(_ displayed: Bool) {
        if artworkLifetime.isDisplayed != displayed { artworkLifetime.isDisplayed = displayed }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // #360 (E1): as the programme cell: the layout's frame, never a SwiftUI size-to-fit.
    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        layoutAttributes
    }

    #if DEBUG
    override func systemLayoutSizeFitting(_ targetSize: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                          verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        GuidePerf.cellSizingsForTesting += 1
        return super.systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: horizontal, verticalFittingPriority: vertical)
    }
    #endif

    override func updateConfiguration(using state: UICellConfigurationState) {
        guard let info, let channel else { contentConfiguration = nil; return }
        let measured = GuidePerf.cellBegan(); defer { GuidePerf.cellEnded(measured) } // #362
        let client = client, lifetime = artworkLifetime
        contentConfiguration = UIHostingConfiguration {
            GuideGridTileView(channel: channel, logo: info.logo, client: client,
                              flaky: info.flaky, recording: info.recording, focused: state.isFocused || state.isHighlighted,
                              quality: info.quality, favourite: info.favourite)
                .environment(lifetime)
        }
        .margins(.all, 0)
        accessibilityLabel = info.number.map { "\($0) \(channel.name)" } ?? channel.name
        accessibilityValue = [info.favourite ? "Favourite" : nil, info.quality?.spoken, info.flaky ? GuideStatusMark.unreliable.words : nil,
                              info.recording ? GuideStatusMark.recording.words : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// #372 (Mark's option A): a divider channel as a slim section heading across the grid: its label in the detail pages'
/// eyebrow (small words in the accent text colour) at the channel column's left edge, then a hairline in the
/// border colour to the right edge. No tile, no programmes; it never takes focus.
struct GuideGridHeadingView: View {
    let label: String

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Eyebrow(text: label).lineLimit(1).truncationMode(.tail)
            Rectangle().fill(Color.pigBorder).frame(height: GuideGridMetrics.headingRule)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
    }
}

final class GuideGridHeadingCell: UICollectionViewCell {
    static let reuseID = "guide.heading"
    var label: String? {
        didSet { if label != oldValue { setNeedsUpdateConfiguration() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        isAccessibilityElement = true
        accessibilityTraits = .header
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeFocused: Bool { false }

    // As the other cells: the layout's frame, never a SwiftUI size-to-fit.
    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        layoutAttributes
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        guard let label else { contentConfiguration = nil; return }
        contentConfiguration = UIHostingConfiguration { GuideGridHeadingView(label: label) }.margins(.all, 0)
        accessibilityLabel = label
    }
}

/// The time header above the grid: half-hour labels on a strip that
/// follows the grid's horizontal offset. It is clipped at the timeline's
/// left edge, so labels slide under the channel column like the cells.
/// Plain UIKit: it moves on every scroll frame.
final class GuideGridTimeHeader: UIView {
    private let strip = UIView()
    private var labels: [UILabel] = []
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        addSubview(strip)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The system font's rounded design with monospaced digits (a figure, never running text).
    private static func roundedMonospacedDigits(ofSize size: CGFloat) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        // Keep the monospaced-digit feature explicitly: a new design can start from a fresh descriptor.
        let digits = rounded.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
            UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
        ]]])
        return UIFont(descriptor: digits, size: size)
    }

    /// Rebuilds the labels for a loaded day (origin or width changed).
    func configure(origin: Date, duration: TimeInterval, metrics: GuideGridMetrics) {
        labels.forEach { $0.removeFromSuperview() }
        placed = nil
        labels = GuideGridMath.headerMarks(origin: origin, duration: duration).map { mark in
            let label = UILabel()
            #if os(tvOS)
            label.font = Self.roundedMonospacedDigits(ofSize: PigType.secondary)
            #else
            label.font = Self.roundedMonospacedDigits(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize)
            #endif
            label.textColor = UIColor(named: "PigSecondary") ?? .secondaryLabel
            label.text = Self.formatter.string(from: mark)
            label.sizeToFit()
            // Position at offset 0; the strip carries the scroll offset.
            label.frame.origin = CGPoint(x: GuideGridMath.headerLabelX(mark: mark, origin: origin, offsetX: 0, metrics: metrics),
                                         y: (metrics.headerHeight - label.frame.height) / 2)
            strip.addSubview(label)
            return label
        }
    }

    /// Follows the grid's contentOffset.x.
    func follow(offsetX: CGFloat) {
        strip.frame = CGRect(x: -offsetX, y: 0, width: 1, height: bounds.height)
        // A vertical scroll calls this on every frame too: nothing in the header has moved then.
        guard placed != CGPoint(x: offsetX, y: bounds.width) else { return }
        self.offsetX = offsetX
        placeNow()
    }

    /// The offset (x) and header width (y) the pill and labels were last placed for; nil: place them again.
    private var placed: CGPoint?

    private var offsetX: CGFloat = 0
    /// The current time's place in the strip.
    private var nowX: CGFloat = 0

    /// Look review: the pill stays whole inside the header (it was cut at the left edge just after a half hour), and the
    /// half-hour label it meets is hidden (it covered half of it: "1 11:35").
    private func placeNow() {
        placed = CGPoint(x: offsetX, y: bounds.width)
        guard let pill = nowPill else { return }
        let x = GuideGridMath.nowPillMinX(x: nowX, width: pill.frame.width, offsetX: offsetX, visibleWidth: bounds.width)
        pill.isHidden = x == nil
        if let x { pill.frame.origin.x = x }
        let taken = pill.frame.insetBy(dx: -PigSpacing.xs, dy: 0)
        for label in labels {
            let hidden = x != nil && label.frame.intersects(taken)
            if label.isHidden != hidden { label.isHidden = hidden }
        }
    }

    /// 1.9.0 (SPEC-1.9.0, iPad; S13, the Apple TV too): the current time as a rose pill over its place in the header, the
    /// now line running down from it. Nothing on the iPhone.
    private var nowPill: UILabel?
    private static let pillFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm"
        return formatter
    }()

    func showNow(_ now: Date, origin: Date, metrics: GuideGridMetrics) {
        #if !os(tvOS)
        guard PadIdiom.isPad else { return }
        #endif
        let pill = nowPill ?? {
            let label = UILabel()
            #if os(tvOS)
            label.font = Self.roundedMonospacedDigits(ofSize: PigType.secondary)
            #else
            label.font = Self.roundedMonospacedDigits(ofSize: CGFloat(GuidePadLayout.lineSize))
            #endif
            label.textColor = .white
            label.textAlignment = .center
            label.backgroundColor = UIColor(named: "AccentColor") ?? .systemPink
            label.layer.masksToBounds = true
            label.accessibilityIdentifier = "guide.time.now"
            nowPill = label
            return label
        }()
        pill.text = Self.pillFormatter.string(from: now)
        let size = pill.sizeThatFits(CGSize(width: 200, height: metrics.headerHeight))
        let height = min(metrics.headerHeight - 4, size.height + 6)
        let width = size.width + 16
        nowX = GuideGridMath.headerLabelX(mark: now, origin: origin, offsetX: 0, metrics: metrics) - metrics.inset
        pill.frame = CGRect(x: nowX - width / 2, y: (metrics.headerHeight - height) / 2, width: width, height: height)
        pill.layer.cornerRadius = height / 2
        strip.addSubview(pill)
        placeNow()
    }
}

/// #265: the guide's quality badge, smaller than a picker's. D-85 (S7, relayed 10 Dec): UHD and SD are both neutral,
/// grey words on the raised fill (opaque: it sits over a logo); rose means follow, selection or recording, and only focus
/// draws a ring.
struct GuideQualityBadge: View {
    let quality: SportQuality
    var body: some View {
        Text(quality.rawValue)
            #if os(tvOS)
            .font(.system(size: PigType.caption, weight: .bold)).monospaced()
            #else
            .font(.caption2.weight(.bold)).monospaced()
            #endif
            .padding(.horizontal, PigSpacing.xs).padding(.vertical, PigSpacing.xxs)
            .foregroundStyle(Color.pigSecondary)
            .background(Color.pigRaised, in: Capsule())
            .accessibilityHidden(true)
            .accessibilityIdentifier("guide.quality.\(quality.rawValue)")
    }
}
