import SwiftUI
import PigBase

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

    package init(title: String, times: String?, detail: String, recording: Bool, mark: PigRecordingState? = nil) {
        self.title = title
        self.times = times
        self.detail = detail
        self.recording = recording
        self.mark = mark
    }
}
