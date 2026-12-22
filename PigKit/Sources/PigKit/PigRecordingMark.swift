import SwiftUI

// D-85 (APP-STANDARDS-ROLLOUT.md P2, P3): the two marks every screen outside Sport shares. A recording mark is rose
// (rules 13, 14, 41): a ring for "will record", a dot for "recording now" or "recorded, not watched", a half dot for
// "partly watched". Live is a red dot and red words (S1), never a badge; red means live only. Sport draws the same shapes
// with its own sizes (SportRecMark, SportCardMarkIcon).

/// A recording mark's state, shape and words. Pure; tested (RecordingMarkTests).
nonisolated package enum PigRecordingState: String, CaseIterable, Equatable, Sendable {
    case willRecord, recording, recorded, partlyWatched

    package enum Shape: Equatable, Sendable { case ring, dot, half }

    package var shape: Shape {
        switch self {
        case .willRecord: .ring
        case .recording, .recorded: .dot
        case .partlyWatched: .half
        }
    }

    /// What VoiceOver reads (colour and shape are never the only cue).
    package var words: String {
        switch self {
        case .willRecord: "Set to record"
        case .recording: "Recording"
        case .recorded: "Recorded"
        case .partlyWatched: "Partly watched"
        }
    }

    /// The colour role's name: always the rose (`pigAccent`, or `pigMediaAccent` over video), never `pigDanger`.
    package static func colourRole(overVideo: Bool) -> String { overVideo ? "pigMediaAccent" : "pigAccent" }
}

/// Codex review of 465 (finding 2, 3): a schedule's mark comes from its status, never from the clock. Scheduled: the
/// ring; waiting (its slot has begun, capture has not): no mark, the words "Waiting to record"; recording: filled, only
/// while it captures; a completed recording: Recorded. Anything else (failed, missed, cancelled): nothing.
nonisolated package enum PigScheduleMark {
    package static func state(status: String?) -> PigRecordingState? {
        switch status {
        case "scheduled": .willRecord
        case "recording": .recording
        case "completed", "done", "finished": .recorded
        default: nil
        }
    }

    /// What is said (and, for waiting, shown) for the status.
    package static func words(status: String?) -> String? {
        if status == "waiting" { return waitingWords }
        return state(status: status)?.words
    }

    package static let waitingWords = "Waiting to record"
}

nonisolated package enum PigRecordingMarkMetrics {
    #if os(tvOS)
    /// Beside a line of text.
    package static let inline: CGFloat = 18
    #else
    package static let inline: CGFloat = 12
    #endif
    /// Rule 14: on a tile, a 12 pt mark on a 22 pt dark disc.
    package static let tileMark: CGFloat = 12
    package static let tileDisc: CGFloat = 22
    /// 1.11.1 (R2.4): the iPad banner's tiles (36 pt logos): a 7 pt mark on a 16 pt disc (the 22 pt disc covered its 22 pt
    /// logo). The Apple TV and the iPhone keep the tile pair above.
    package static let padBannerMark: CGFloat = 7
    package static let padBannerDisc: CGFloat = 16
}

/// The rose recording mark. `disc: true` puts it on the 22 pt dark disc for a tile's corner (rule 41); `discSize` and
/// `markSize` change that pair (the iPad banner's, 1.11.1 R2.4).
package struct PigRecordingMark: View {
    package let state: PigRecordingState
    package var disc = false
    package var overVideo = false
    package var size: CGFloat = PigRecordingMarkMetrics.inline
    package var discSize: CGFloat = PigRecordingMarkMetrics.tileDisc
    package var markSize: CGFloat = PigRecordingMarkMetrics.tileMark

    package var body: some View {
        let rose = overVideo ? Color.pigMediaAccent : Color.pigAccent
        let side = disc ? markSize : size
        ZStack {
            if disc {
                Circle().fill(Color.pigMediaCanvas.opacity(0.7))
                    .frame(width: discSize, height: discSize)
            }
            Group {
                switch state.shape {
                case .ring: Circle().strokeBorder(rose, lineWidth: max(2, side / 5))
                case .dot: Circle().fill(rose)
                case .half:
                    ZStack {
                        Circle().strokeBorder(rose, lineWidth: max(1.5, side / 6))
                        PigHalfDisc().fill(rose)
                    }
                }
            }
            .frame(width: side, height: side)
        }
        .accessibilityElement()
        .accessibilityLabel(state.words)
        .accessibilityIdentifier("recording.mark.\(state.rawValue)")
    }

    package init(
        state: PigRecordingState,
        disc: Bool = false,
        overVideo: Bool = false,
        size: CGFloat = PigRecordingMarkMetrics.inline,
        discSize: CGFloat = PigRecordingMarkMetrics.tileDisc,
        markSize: CGFloat = PigRecordingMarkMetrics.tileMark
    ) {
        self.state = state
        self.disc = disc
        self.overVideo = overVideo
        self.size = size
        self.discSize = discSize
        self.markSize = markSize
    }
}

/// The left half of a circle (the partly-watched mark).
nonisolated package struct PigHalfDisc: Shape {
    package func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// S1's live marker: a red dot (`pigDanger`) and the words in `pigLiveText`, semibold: "Live", or a live game's clock.
/// N7: a provider's "live" flag on a programme that has not started is `upcoming`: grey words, no dot.
package struct PigLiveLabel: View {
    package let text: String
    package var upcoming = false
    package var font: Font = PigLiveLabelMetrics.font
    package var identifier = "programme.live"

    package var body: some View {
        HStack(spacing: PigSpacing.xs) {
            if !upcoming {
                Circle().fill(Color.pigDanger)
                    .frame(width: PigLiveLabelMetrics.dot, height: PigLiveLabelMetrics.dot)
                    .accessibilityHidden(true)
            }
            Text(text).font(font).foregroundStyle(upcoming ? Color.pigSecondary : Color.pigLiveText).lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    package init(
        text: String,
        upcoming: Bool = false,
        font: Font = PigLiveLabelMetrics.font,
        identifier: String = "programme.live"
    ) {
        self.text = text
        self.upcoming = upcoming
        self.font = font
        self.identifier = identifier
    }
}

nonisolated package enum PigLiveLabelMetrics {
    #if os(tvOS)
    /// S1: a 9–12 pt dot.
    package static let dot: CGFloat = 12
    package static var font: Font { .system(size: PigType.caption, weight: .semibold) }
    #else
    package static let dot: CGFloat = 9
    package static var font: Font { .caption.weight(.semibold) }
    #endif
    /// Whether a live flag is drawn red: only once the programme is on air (N7).
    package static func onAir(start: Date?, now: Date) -> Bool { start.map { $0 <= now } ?? true }
}
